-- =============================================================================
-- Teklif ucreti: GORULMEDEN ICERIK ULASMAZ
--
-- NEDEN
--   Onceki goc (20270103100000) saglayicinin HIC teklif vermeden musteriye
--   yazmasini kapatti. Teklif verdikten sonra ise icerik, ucret kesilmeden
--   musteriye ulasabiliyordu (normal arayuzden):
--     1) teklifin notu ayri bir duz mesajdi; saglayici nota iletisim bilgisi
--        yazip musteri gormeden teklifi geri cekince ucret serbest kaliyor,
--        not musteride kaliyordu;
--     2) not, musteriye e-postada onizlemeyle gidiyordu (gorulme kaydi yok);
--     3) hic gorulmeden geri cekilen ya da suresi dolan teklifin tutari ve
--        aciklamasi musteriye gorunmeye devam ediyordu.
--   Guven 2 Ocak 2027'de kurali onayladi. Tasarim: docs/envanter/59 bolum 6c.
--
-- KURAL
--   - Saglayicinin actigi sohbet, musteri tarafi yazana ya da saglayicinin bir
--     teklifini GORENE (ya da kabul / reddedene) kadar KAPALIDIR. Teklif
--     vermek sohbeti artik acmaz. Kapali sohbete saglayici tarafi duz mesaj ve
--     dosya yazamaz, teklif dosyasi baglayamaz, ekip uyesi atayamaz (TU003).
--     Saglayici tarafi = sohbetin saglayicisi ve atanmis ekip uyeleri.
--   - Teklifin notu teklifin icindedir (quotes.note); ayri mesaj degildir.
--   - Teklif mesajinin govdesi sabittir (istemci serbest metin yazamaz).
--   - Hic gorulmeden sona eren teklifi (geri cekildi, suresi doldu) musteri
--     tarafi OKUYAMAZ; teklifin sohbetteki mesaj satirini ve ekini de. Durum
--     satiri ("Teklif geri cekildi") gorunur kalir. Saglayici tarafi kendi
--     teklifini gormeye devam eder.
--   - Suresi gecen teklifler saatte bir 'expired' olarak isaretlenir
--     (onceden gunde bir).
--
-- NE DEGISMEZ
--   - Bu gocten once olusturulmus teklifler gizlenmez (gecmis gorunur kalir).
--   - Musterinin actigi ve onceden acilmis sohbetlerde yazisma kurali ayni.
--   - teklif_goruldu ve ucretin yasam dongusu (Asama B) degismedi.
--
-- Tekrar calistirilabilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) SUTUNLAR
-- -----------------------------------------------------------------------------
ALTER TABLE public.quotes
  ADD COLUMN IF NOT EXISTS note text
    CONSTRAINT quotes_note_len CHECK (note IS NULL OR char_length(note) <= 2000);

COMMENT ON COLUMN public.quotes.note IS
  'Saglayicinin teklifle birlikte yazdigi not. Teklifle birlikte gorunur ve gizlenir; ayri mesaj degildir.';

-- Gizleme kurali yalniz bu andan sonra olusturulan tekliflere uygulanir.
ALTER TABLE public.offer_fee_settings
  ADD COLUMN IF NOT EXISTS unseen_hidden_from timestamptz NOT NULL DEFAULT now();

COMMENT ON COLUMN public.offer_fee_settings.unseen_hidden_from IS
  'Gorulmeden sona eren tekliflerin musteriden gizlenmesi bu andan sonra olusturulan tekliflere uygulanir.';

-- -----------------------------------------------------------------------------
-- 2) POLITIKA YARDIMCILARI (politikalar cagirdigi icin uyeler calistirabilir)
-- -----------------------------------------------------------------------------
-- Cagiran, sohbetin saglayici tarafinda mi (saglayici ya da atanmis uye).
CREATE OR REPLACE FUNCTION public.fn_tu_saglayici_tarafi(p_sohbet uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.conversations c
     WHERE c.id = p_sohbet
       AND (c.professional_id = auth.uid() OR public.is_assignee(c.id, auth.uid())))
$$;

CREATE OR REPLACE FUNCTION public.fn_tu_gizleme_baslangici()
RETURNS timestamptz
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT s.unseen_hidden_from FROM public.offer_fee_settings s LIMIT 1
$$;

-- Teklif gorulmeden sona erdi mi (geri cekildi, suresi doldu ya da suresi
-- gecti ama henuz isaretlenmedi). Politikadaki kosulla AYNI olmalidir.
CREATE OR REPLACE FUNCTION public.fn_tu_teklif_gizli(p_teklif uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1
      FROM public.quotes q
     WHERE q.id = p_teklif
       AND q.first_viewed_at IS NULL
       AND (q.status IN ('withdrawn', 'expired')
            OR (q.status = 'pending' AND q.expires_at <= now()))
       AND q.created_at >= public.fn_tu_gizleme_baslangici())
$$;

-- -----------------------------------------------------------------------------
-- 3) POLITIKALAR: gorulmeden sona eren teklifi musteri tarafi okuyamaz
--    (kisitlayici politika: var olan okuma politikalarina EK kosul)
-- -----------------------------------------------------------------------------
DROP POLICY IF EXISTS quotes_gorulmeden_biten_gizli ON public.quotes;
CREATE POLICY quotes_gorulmeden_biten_gizli ON public.quotes
  AS RESTRICTIVE
  FOR SELECT
  USING (
    first_viewed_at IS NOT NULL
    OR status IN ('accepted', 'declined')
    OR (status = 'pending' AND expires_at > now())
    OR created_at < public.fn_tu_gizleme_baslangici()
    OR public.fn_tu_saglayici_tarafi(conversation_id)
  );

-- Teklifin sohbetteki mesaj satiri (kart ve sozlesme eki) teklifle birlikte
-- gizlenir. Durum satirlari (sistem mesaji) gorunur kalir.
DROP POLICY IF EXISTS messages_gizli_teklif_mesaji ON public.messages;
CREATE POLICY messages_gizli_teklif_mesaji ON public.messages
  AS RESTRICTIVE
  FOR SELECT
  USING (
    message_type <> 'quote'
    OR quote_id IS NULL
    OR NOT public.fn_tu_teklif_gizli(quote_id)
    OR public.fn_tu_saglayici_tarafi(conversation_id)
  );

-- -----------------------------------------------------------------------------
-- 4) KAPALI SOHBET: teklif vermek yetmez; musteri yazmali ya da teklifi gormeli
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_tu_sohbet_kapali(p_sohbet uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE((
    SELECT c.opened_by_provider
           AND NOT EXISTS (SELECT 1 FROM public.quotes q
                            WHERE q.conversation_id = c.id
                              AND (q.first_viewed_at IS NOT NULL
                                   OR q.status IN ('accepted', 'declined')))
           AND NOT EXISTS (SELECT 1 FROM public.messages m
                            WHERE m.conversation_id = c.id
                              AND m.sender_id IS DISTINCT FROM c.professional_id
                              AND NOT public.is_assignee(c.id, m.sender_id))
      FROM public.conversations c
     WHERE c.id = p_sohbet), false)
$$;

-- Saglayici tarafinin ekrani icin: bu sohbette yazisma kapali mi.
-- Saglayici tarafinda olmayan herkese false doner.
CREATE OR REPLACE FUNCTION public.sohbet_kapali(p_sohbet uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT public.fn_tu_saglayici_tarafi(p_sohbet) AND public.fn_tu_sohbet_kapali(p_sohbet)
$$;

-- -----------------------------------------------------------------------------
-- 5) MESAJ: saglayici tarafi kapali sohbete yazamaz; teklif mesajinin govdesi sabit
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

  -- Teklif mesajinin govdesi sabittir. Serbest metin olsaydi musteriye sohbet
  -- listesinde ve e-posta onizlemesinde, teklif gorulmeden ulasirdi.
  IF NEW.message_type::text = 'quote' THEN
    NEW.body := U&'Teklif g\00F6nderildi';
    RETURN NEW;
  END IF;
  -- Sistem mesajini istemci yazamaz (fn_guv05_mesaj_turu).
  IF NEW.message_type::text NOT IN ('text', 'file') THEN
    RETURN NEW;
  END IF;

  SELECT c.professional_id INTO v_pro
    FROM public.conversations c
   WHERE c.id = NEW.conversation_id;
  IF NOT FOUND
     OR (NEW.sender_id IS DISTINCT FROM v_pro
         AND NOT public.is_assignee(NEW.conversation_id, NEW.sender_id)) THEN
    RETURN NEW;
  END IF;

  IF public.fn_tu_sohbet_kapali(NEW.conversation_id) THEN
    RAISE EXCEPTION 'Bu sohbette yazisma, musteri teklifi gordugunde ya da yazdiginda acilir.'
      USING ERRCODE = 'TU003';
  END IF;
  RETURN NEW;
END;
$$;

-- -----------------------------------------------------------------------------
-- 6) TEKLIF DOSYASI ve EKIP ATAMASI: ayni kapi (yalniz ileti degisti)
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
    RAISE EXCEPTION 'Bu sohbete teklif dosyasi, musteri teklifi gordugunde ya da yazdiginda baglanabilir.'
      USING ERRCODE = 'TU003';
  END IF;
  RETURN NEW;
END;
$$;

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
    RAISE EXCEPTION 'Bu sohbete ekip uyesi, musteri teklifi gordugunde ya da yazdiginda atanabilir.'
      USING ERRCODE = 'TU003';
  END IF;
  RETURN NEW;
END;
$$;

-- -----------------------------------------------------------------------------
-- 7) SURE SONU: saatlik isaretleme
--    Suresi gecen gorulmemis teklif musteriden hemen gizlenir; "Teklif suresi
--    doldu" satiri ise durum 'expired' olunca yazilir. Gunluk is (00:20 UTC)
--    yerinde kalir; saatlik is aradaki boslugu bir saatin altina indirir.
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    EXECUTE 'SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = ''quotes-expire-hourly''';
    EXECUTE 'SELECT cron.schedule(''quotes-expire-hourly'', ''5 * * * *'', ''SELECT public.quotes_expire_stale();'')';
  END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 8) YETKILER
-- -----------------------------------------------------------------------------
-- Politika yardimcilari: politikayi degerlendiren rol calistirabilmelidir.
REVOKE ALL ON FUNCTION public.fn_tu_saglayici_tarafi(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_tu_gizleme_baslangici() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_tu_teklif_gizli(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_tu_saglayici_tarafi(uuid) TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_tu_gizleme_baslangici() TO anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_tu_teklif_gizli(uuid) TO anon, authenticated;

REVOKE ALL ON FUNCTION public.sohbet_kapali(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.sohbet_kapali(uuid) TO authenticated;

-- Ic fonksiyonlar (CREATE OR REPLACE yetkiyi korur; yine de acik yazilir).
REVOKE ALL ON FUNCTION public.fn_tu_sohbet_kapali(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklifsiz_mesaj() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklif_dosyasi_sohbeti() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_atama_sohbeti() FROM PUBLIC, anon, authenticated;
