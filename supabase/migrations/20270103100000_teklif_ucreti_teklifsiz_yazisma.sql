-- =============================================================================
-- Teklif ucreti: TEKLIFSIZ YAZISMA KAPISI
--
-- NEDEN
--   Teklif topla talebinin alicisi olan saglayici, teklif vermeden de
--   musteriyle sohbet satiri acabiliyor (conversations_insert_teklif_topla_alicisi)
--   ve o sohbete duz mesaj / dosya yazabiliyordu. Arayuz buna izin vermez;
--   veritabani veriyordu. Dogrudan API cagrisiyla fiyat ve iletisim bilgisi
--   teklif ucreti dogmadan musteriye ulasabiliyordu. Ayni sohbetin serbest
--   metin alanlari (yer, brief) ve ajanslar icin teklif dosyasi / ekip atamasi
--   ayni isi goruyordu. Tasarim: docs/envanter/59.
--
-- KURAL
--   Saglayicinin KENDI actigi sohbet, icinde saglayicinin bir teklifi ya da
--   musteri tarafinin bir mesaji olana kadar KAPALIDIR. Kapali sohbete
--   saglayici tarafi icerik koyamaz:
--     - duz mesaj ve dosya eklenemez (SQLSTATE TU003),
--     - teklif dosyasi baglanamaz (TU003),
--     - ekip uyesi atanamaz (TU003).
--   Teklif (quotes) her zaman eklenebilir; ucreti Asama A / B uygular.
--   Saglayici sohbetin tanitici alanlarini (tarih, tur, yer, butce araligi,
--   brief, etkinlik bagi) yalniz alicisi oldugu bir teklif talebinin
--   degerleriyle yazabilir; kisi sayisi ve saat yazamaz (SQLSTATE TU004).
--   Actigi sohbetin olusturma ve son mesaj zamani sunucu saatidir.
--
-- NE DEGISMEZ
--   - Musterinin actigi ve bu gocten once acilmis sohbetler: kural onlara
--     uygulanmaz (opened_by_provider = false).
--   - Uygulamanin teklif akisi: sohbet -> teklif -> not mesaji sirasi kurala
--     uyar; ek bir cagri gerekmez.
--   - Sistem, zamanlanmis isler ve servis rolu (auth.uid() bos) kapsam disidir.
--
-- KAPSAM DISI (belge 59, acik konular)
--   Teklif verildikten sonra ya da musterinin yazdigi sohbette duz mesajla
--   fiyat / iletisim paylasimi bu gocun konusu degildir (iletisim kapisi).
--   Geri cekilen teklif de sohbeti acik tutar.
--
-- Tekrar calistirilabilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) SOHBETI KIM ACTI
-- -----------------------------------------------------------------------------
ALTER TABLE public.conversations
  ADD COLUMN IF NOT EXISTS opened_by_provider boolean NOT NULL DEFAULT false;

COMMENT ON COLUMN public.conversations.opened_by_provider IS
  'Satiri saglayici tarafi mi ekledi (teklif topla yaniti). Istemci yazamaz; fn_tu_sohbet_alanlari belirler.';

-- -----------------------------------------------------------------------------
-- 2) YARDIMCILAR
-- -----------------------------------------------------------------------------
-- Talebin butcesinden sohbetin butce araligi. Uygulamadaki budgetToRangeKey
-- ile ayni esikler (app/mesajlar/data.ts); paylasim kapaliysa bos.
CREATE OR REPLACE FUNCTION public.fn_tu_butce_araligi(p_paylas boolean, p_min numeric, p_max numeric)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
           WHEN NOT COALESCE(p_paylas, false) THEN NULL
           WHEN COALESCE(p_max, p_min) IS NULL THEN 'open'
           WHEN COALESCE(p_max, p_min) <= 5000 THEN 'under_5k'
           WHEN COALESCE(p_max, p_min) <= 15000 THEN '5k_15k'
           WHEN COALESCE(p_max, p_min) <= 30000 THEN '15k_30k'
           WHEN COALESCE(p_max, p_min) <= 50000 THEN '30k_50k'
           ELSE 'over_50k'
         END
$$;

-- Sohbet kapali mi: saglayici acti, icinde teklif yok, musteri tarafi yazmadi.
-- Tetikleyicilerin yazdigi sistem mesajlarinin gondereni saglayicidir; gondereni
-- saglayici olmayan her mesaj musteri tarafindandir (musteri ya da kurumunun
-- yoneticisi).
CREATE OR REPLACE FUNCTION public.fn_tu_sohbet_kapali(p_sohbet uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE((
    SELECT c.opened_by_provider
           AND NOT EXISTS (SELECT 1 FROM public.quotes q WHERE q.conversation_id = c.id)
           AND NOT EXISTS (SELECT 1 FROM public.messages m
                            WHERE m.conversation_id = c.id
                              AND m.sender_id IS DISTINCT FROM c.professional_id)
      FROM public.conversations c
     WHERE c.id = p_sohbet), false)
$$;

-- -----------------------------------------------------------------------------
-- 3) SOHBET SATIRI: kim acti + saglayicinin yazabilecegi alanlar
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_tu_sohbet_alanlari()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ben uuid := auth.uid();
  d_tarih boolean;
  d_tur boolean;
  d_yer boolean;
  d_kisi boolean;
  d_butce boolean;
  d_brief boolean;
  d_talep_turu boolean;
  d_bas boolean;
  d_bit boolean;
  d_etkinlik boolean;
BEGIN
  -- Sistem, zamanlanmis is, servis rolu: kapsam disi.
  IF v_ben IS NULL THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    -- Istemci bu alani secemez.
    NEW.opened_by_provider := (v_ben IS NOT DISTINCT FROM NEW.professional_id);
  END IF;

  -- Musteri tarafi (musteri ya da kurumunun yoneticisi): alanlar onundur.
  IF v_ben IS DISTINCT FROM NEW.professional_id THEN
    RETURN NEW;
  END IF;

  IF TG_OP = 'INSERT' THEN
    -- Sohbetin zamanlari sunucu saatidir: saglayici sohbeti ileri tarihli
    -- acip musterinin listesinin basina sabitleyemez.
    NEW.created_at := now();
    NEW.last_message_at := now();
    d_tarih := NEW.event_date IS NOT NULL;
    d_tur := NEW.event_type IS NOT NULL;
    d_yer := NEW.location IS NOT NULL;
    d_kisi := NEW.guest_count IS NOT NULL;
    d_butce := NEW.budget_range IS NOT NULL;
    d_brief := NEW.brief_data IS NOT NULL;
    d_talep_turu := NEW.request_type IS DISTINCT FROM 'quote';
    d_bas := NEW.start_time IS NOT NULL;
    d_bit := NEW.end_time IS NOT NULL;
    d_etkinlik := NEW.event_id IS NOT NULL;
  ELSE
    d_tarih := NEW.event_date IS DISTINCT FROM OLD.event_date;
    d_tur := NEW.event_type IS DISTINCT FROM OLD.event_type;
    d_yer := NEW.location IS DISTINCT FROM OLD.location;
    d_kisi := NEW.guest_count IS DISTINCT FROM OLD.guest_count;
    d_butce := NEW.budget_range IS DISTINCT FROM OLD.budget_range;
    d_brief := NEW.brief_data IS DISTINCT FROM OLD.brief_data;
    d_talep_turu := NEW.request_type IS DISTINCT FROM OLD.request_type;
    d_bas := NEW.start_time IS DISTINCT FROM OLD.start_time;
    d_bit := NEW.end_time IS DISTINCT FROM OLD.end_time;
    d_etkinlik := NEW.event_id IS DISTINCT FROM OLD.event_id;
  END IF;

  -- Teklif topla talebinde olmayan alanlar: saglayici yalniz bosaltabilir
  -- (yeni is onceki isin kisi sayisini ve saatini devralmaz).
  IF (d_kisi AND NEW.guest_count IS NOT NULL)
     OR (d_bas AND NEW.start_time IS NOT NULL)
     OR (d_bit AND NEW.end_time IS NOT NULL)
     OR (d_talep_turu AND NEW.request_type IS DISTINCT FROM 'quote') THEN
    RAISE EXCEPTION 'Sohbetin kisi sayisi, saat ve talep turu alanlarini saglayici yazamaz.'
      USING ERRCODE = 'TU004';
  END IF;

  -- Talepten gelen alanlar: degisenlerin hepsi, saglayicinin alicisi oldugu
  -- AYNI talebin degerleri olmali. Yer, talebin konum metninin parcasidir
  -- (uygulama kirpip 200 karaktere keser). Yer ve butce araligi bos da
  -- birakilabilir; butce paylasiliyorsa 'open' da yazilabilir (uygulama
  -- tutari okuyamazsa boyle yazar).
  IF (d_tarih OR d_tur OR d_yer OR d_butce OR d_brief OR d_etkinlik)
     AND NOT EXISTS (
       SELECT 1
         FROM public.quote_request_recipients a
         JOIN public.quote_requests r ON r.id = a.request_id
        WHERE a.professional_id = NEW.professional_id
          AND r.customer_id = NEW.customer_id
          AND (NOT d_tarih OR NEW.event_date IS NOT DISTINCT FROM r.event_date)
          AND (NOT d_tur OR NEW.event_type IS NOT DISTINCT FROM r.event_type)
          AND (NOT d_brief
               OR NULLIF(NEW.brief_data, 'null'::jsonb) IS NOT DISTINCT FROM NULLIF(r.brief_data, 'null'::jsonb))
          AND (NOT d_yer
               OR NEW.location IS NULL
               OR (NEW.location <> ''
                   AND position(NEW.location IN (r.brief_data ->> 'location')) > 0))
          AND (NOT d_butce
               OR NEW.budget_range IS NULL
               OR NEW.budget_range = public.fn_tu_butce_araligi(r.share_budget, r.budget_min, r.budget_max)
               OR (COALESCE(r.share_budget, false) AND NEW.budget_range = 'open'))
          AND (NOT d_etkinlik OR NEW.event_id IS NOT DISTINCT FROM r.event_id)) THEN
    RAISE EXCEPTION 'Sohbet bilgileri yalniz yanitlanan teklif talebinden alinabilir.'
      USING ERRCODE = 'TU004';
  END IF;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_sohbet_ekleme ON public.conversations;
CREATE TRIGGER trg_tu_sohbet_ekleme
  BEFORE INSERT ON public.conversations
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_sohbet_alanlari();

DROP TRIGGER IF EXISTS trg_tu_sohbet_guncelleme ON public.conversations;
CREATE TRIGGER trg_tu_sohbet_guncelleme
  BEFORE UPDATE OF event_date, event_type, location, guest_count, budget_range,
                   brief_data, request_type, start_time, end_time, event_id
  ON public.conversations
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_sohbet_alanlari();

-- -----------------------------------------------------------------------------
-- 4) MESAJ: kapali sohbete saglayici duz mesaj ve dosya yazamaz
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_tu_teklifsiz_mesaj()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_pro uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  -- Teklif mesaji gercek bir teklif ister (fn_guv05_mesaj_turu); sistem
  -- mesajini istemci yazamaz.
  IF NEW.message_type::text NOT IN ('text', 'file') THEN
    RETURN NEW;
  END IF;

  SELECT c.professional_id INTO v_pro
    FROM public.conversations c
   WHERE c.id = NEW.conversation_id;
  IF NOT FOUND OR NEW.sender_id IS DISTINCT FROM v_pro THEN
    RETURN NEW;
  END IF;

  IF public.fn_tu_sohbet_kapali(NEW.conversation_id) THEN
    RAISE EXCEPTION 'Bu sohbette yazabilmek icin once teklif vermelisin.'
      USING ERRCODE = 'TU003';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_teklifsiz_mesaj ON public.messages;
CREATE TRIGGER trg_tu_teklifsiz_mesaj
  BEFORE INSERT ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_teklifsiz_mesaj();

-- -----------------------------------------------------------------------------
-- 5) TEKLIF DOSYASI ve EKIP ATAMASI: kapali sohbete baglanamaz
--    (ikisi de sohbete saglayici adina sistem mesaji yazar; teklif dosyasi
--    musteriye basligiyla bildirim de gonderir)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_tu_teklif_dosyasi_sohbeti()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NEW.source_conversation_id IS NULL THEN
    RETURN NEW;
  END IF;
  IF public.fn_tu_sohbet_kapali(NEW.source_conversation_id) THEN
    RAISE EXCEPTION 'Bu sohbete teklif dosyasi baglamak icin once teklif vermelisin.'
      USING ERRCODE = 'TU003';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_teklif_dosyasi_sohbeti ON public.proposals;
CREATE TRIGGER trg_tu_teklif_dosyasi_sohbeti
  BEFORE INSERT OR UPDATE OF source_conversation_id ON public.proposals
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_teklif_dosyasi_sohbeti();

CREATE OR REPLACE FUNCTION public.fn_tu_atama_sohbeti()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;
  IF public.fn_tu_sohbet_kapali(NEW.conversation_id) THEN
    RAISE EXCEPTION 'Bu sohbete ekip uyesi atamak icin once teklif vermelisin.'
      USING ERRCODE = 'TU003';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_atama_sohbeti ON public.conversation_assignees;
CREATE TRIGGER trg_tu_atama_sohbeti
  BEFORE INSERT ON public.conversation_assignees
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_atama_sohbeti();

-- -----------------------------------------------------------------------------
-- 6) YETKILER: hepsi ic fonksiyon; istemci dogrudan calistiramaz
-- -----------------------------------------------------------------------------
REVOKE ALL ON FUNCTION public.fn_tu_butce_araligi(boolean, numeric, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_sohbet_kapali(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_sohbet_alanlari() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklifsiz_mesaj() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklif_dosyasi_sohbeti() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_atama_sohbeti() FROM PUBLIC, anon, authenticated;
