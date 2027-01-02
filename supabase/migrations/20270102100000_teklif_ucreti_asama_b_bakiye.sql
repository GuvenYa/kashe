-- =============================================================================
-- Teklif ucreti - Asama B, 1. kisim: BAKIYE, DEFTER, AYIRMA / KESIM / IADE
--
-- NEDEN
--   Asama A ucreti hesaplar ve kaydeder; para hareketi yoktur. Bu goc
--   tahsilatin veritabani cekirdegini kurar: saglayici bakiyesi, degismez
--   defter ve ucretin yasam dongusu. Odeme kurulusu, fatura ve iletisim
--   kapisi bu gocte YOKTUR (2. kisim; acik sorular yanitlaninca).
--   Tasarim: docs/envanter/59.
--
-- KAPALI GELIR
--   offer_fee_settings.charging_enabled = false. Kapaliyken davranis Asama A
--   ile aynidir: hicbir teklif bakiye istemez, hicbir ayirma yapilmaz.
--   Acildiginda da ucretsiz donem (free_until) bitmeden ayirma baslamaz.
--
-- NE DEGISIR
--   - offer_fee_settings: charging_enabled, min_topup.
--   - offer_fees: status ayrildi / kesildi / serbest / iade; paid_part,
--     gift_part, held_at, captured_at, released_at, refunded_at.
--   - provider_wallets (saglayici basina tek satir) ve wallet_ledger
--     (yalniz ekleme; UPDATE / DELETE / TRUNCATE engelli).
--   - fn_tu_hesap, fn_tu_teklif, teklif_ucreti_onizle, teklif_goruldu,
--     teklif_ucreti_ayar_guncelle, teklif_ucreti_ozeti yeniden tanimlanir.
--   - trg_tu_teklif_durum (quotes), trg_tu_ucret_silinirken (offer_fees),
--     trg_tu_cuzdan_silinirken (provider_wallets), defter koruma tetikleyicileri.
--   - RPC: bakiyem, bakiye_yukle, bakiye_cek, bakiye_duzelt,
--     teklif_ucreti_iade, teklif_talebi_iade. Zamanlanmis tarama:
--     teklif_ucreti_serbest_tara.
--
-- KURALLAR (ozet)
--   - Ayirma: ucretli teklif eklenirken ucret bakiyeden ayrilir; once hediye
--     kredisi, sonra odenmis bakiye. Yetmezse teklif eklenmez (SQLSTATE TU002).
--   - Kesim: musteri tarafi teklifin tutarini gordugunde (teklif_goruldu) ya
--     da suresi dolmamis teklifi kabul / reddettiginde.
--   - Serbest: ucret kesilmediyse ve isin bekleyen, suresi dolmamis teklifi
--     kalmadiysa (geri cekme, sure sonu, kaydin silinmesi).
--   - Serbest kalan ise yeni teklif gelirse ucret YENIDEN ayrilir (geri cekip
--     yeniden gondererek ucretsiz teklif verilemez).
--   - Iade: yonetici tek ucreti (teklif_ucreti_iade) ya da bir talebin butun
--     ucretlerini (teklif_talebi_iade; talebi de kapatir) iade eder. Para
--     ciktigi kovaya (odenmis / hediye) doner. Iade edilen ucret yeniden
--     ayrilmaz.
--   - Eksi bakiye yoktur.
--
-- Tekrar calistirilabilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) AYARLAR: tahsilat anahtari ve en az yukleme
-- -----------------------------------------------------------------------------
ALTER TABLE public.offer_fee_settings
  ADD COLUMN IF NOT EXISTS charging_enabled boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS min_topup numeric(10,2) NOT NULL DEFAULT 250
    CHECK (min_topup >= 1 AND min_topup <= 100000);

COMMENT ON COLUMN public.offer_fee_settings.charging_enabled IS
  'Tahsilat acik mi. false = Asama A davranisi (golge). true olsa da ucretsiz donem bitmeden ayirma baslamaz.';
COMMENT ON COLUMN public.offer_fee_settings.min_topup IS
  'Odenmis bakiye yuklemesinin en az tutari (TL).';

-- -----------------------------------------------------------------------------
-- 2) UCRET KAYDI: tahsilat durumlari ve ayrilan tutarin kovalari
-- -----------------------------------------------------------------------------
ALTER TABLE public.offer_fees
  ADD COLUMN IF NOT EXISTS paid_part numeric(10,2) NOT NULL DEFAULT 0 CHECK (paid_part >= 0),
  ADD COLUMN IF NOT EXISTS gift_part numeric(10,2) NOT NULL DEFAULT 0 CHECK (gift_part >= 0),
  ADD COLUMN IF NOT EXISTS held_at timestamptz,
  ADD COLUMN IF NOT EXISTS captured_at timestamptz,
  ADD COLUMN IF NOT EXISTS released_at timestamptz,
  ADD COLUMN IF NOT EXISTS refunded_at timestamptz;

ALTER TABLE public.offer_fees DROP CONSTRAINT IF EXISTS offer_fees_status_check;
ALTER TABLE public.offer_fees ADD CONSTRAINT offer_fees_status_check
  CHECK (status IN ('golge', 'ucretsiz', 'ayrildi', 'kesildi', 'serbest', 'iade'));

-- Golge ve ucretsiz kayitta para yoktur; tahsilat durumlarinda iki kovanin
-- toplami ucrete esittir.
ALTER TABLE public.offer_fees DROP CONSTRAINT IF EXISTS offer_fees_tahsilat_tutar;
ALTER TABLE public.offer_fees ADD CONSTRAINT offer_fees_tahsilat_tutar
  CHECK (CASE WHEN status IN ('golge', 'ucretsiz') THEN paid_part = 0 AND gift_part = 0
              ELSE paid_part + gift_part = fee END);

ALTER TABLE public.offer_fees DROP CONSTRAINT IF EXISTS offer_fees_tahsilat_zaman;
ALTER TABLE public.offer_fees ADD CONSTRAINT offer_fees_tahsilat_zaman
  CHECK (CASE status WHEN 'ayrildi' THEN held_at IS NOT NULL
                     WHEN 'kesildi' THEN captured_at IS NOT NULL
                     WHEN 'serbest' THEN released_at IS NOT NULL
                     WHEN 'iade'    THEN refunded_at IS NOT NULL
                     ELSE true END);

COMMENT ON TABLE public.offer_fees IS
  'Teklif ucreti kaydi: saglayici x is basina tek satir. status: golge / ucretsiz (para yok), ayrildi, kesildi, serbest, iade.';
COMMENT ON COLUMN public.offer_fees.paid_part IS
  'Ucretin odenmis bakiyeden karsilanan kismi (ayirma aninda belirlenir).';
COMMENT ON COLUMN public.offer_fees.gift_part IS
  'Ucretin hediye kredisinden karsilanan kismi (once hediye harcanir).';

CREATE INDEX IF NOT EXISTS offer_fees_ayrilan_idx
  ON public.offer_fees (provider_id, id) WHERE status = 'ayrildi';

-- -----------------------------------------------------------------------------
-- 3) BAKIYE: saglayici basina tek satir. Hicbir deger eksi olamaz; ayrilan
--    tutar kendi kovasinin bakiyesini asamaz.
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.provider_wallets (
  provider_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  paid_balance numeric(12,2) NOT NULL DEFAULT 0 CHECK (paid_balance >= 0),
  gift_balance numeric(12,2) NOT NULL DEFAULT 0 CHECK (gift_balance >= 0),
  held_paid numeric(12,2) NOT NULL DEFAULT 0 CHECK (held_paid >= 0),
  held_gift numeric(12,2) NOT NULL DEFAULT 0 CHECK (held_gift >= 0),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT provider_wallets_ayrilan_odenmis CHECK (held_paid <= paid_balance),
  CONSTRAINT provider_wallets_ayrilan_hediye CHECK (held_gift <= gift_balance)
);

COMMENT ON TABLE public.provider_wallets IS
  'Saglayici bakiyesi. paid = odenmis (iade edilebilir), gift = hediye kredisi (iade edilmez), held = bekleyen tekliflere ayrilan. Yalniz fn_tu_defter_yaz degistirir.';

-- -----------------------------------------------------------------------------
-- 4) DEFTER: yalniz ekleme. Her satir bakiyedeki degisimi ve degisimden
--    sonraki durumu tasir; bakiye her zaman defterden yeniden hesaplanabilir.
--    provider_id ve offer_fee_id bilerek yabanci anahtar DEGILDIR: hesap ya da
--    ucret kaydi silinse de defter satiri kalir.
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.wallet_ledger (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  provider_id uuid NOT NULL,
  entry_type text NOT NULL
    CHECK (entry_type IN ('yukleme', 'hediye', 'ayirma', 'serbest', 'kesim', 'iade', 'cekim', 'duzeltme')),
  paid_delta numeric(12,2) NOT NULL DEFAULT 0,
  gift_delta numeric(12,2) NOT NULL DEFAULT 0,
  held_paid_delta numeric(12,2) NOT NULL DEFAULT 0,
  held_gift_delta numeric(12,2) NOT NULL DEFAULT 0,
  paid_after numeric(12,2) NOT NULL,
  gift_after numeric(12,2) NOT NULL,
  held_paid_after numeric(12,2) NOT NULL,
  held_gift_after numeric(12,2) NOT NULL,
  offer_fee_id uuid,
  reference text CHECK (reference IS NULL OR char_length(reference) BETWEEN 1 AND 120),
  note text CHECK (note IS NULL OR char_length(note) <= 500),
  created_by uuid,
  created_at timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT wallet_ledger_bicim CHECK (
    CASE entry_type
      WHEN 'yukleme'  THEN paid_delta > 0 AND gift_delta = 0 AND held_paid_delta = 0 AND held_gift_delta = 0
      WHEN 'hediye'   THEN gift_delta > 0 AND paid_delta = 0 AND held_paid_delta = 0 AND held_gift_delta = 0
      WHEN 'cekim'    THEN paid_delta < 0 AND gift_delta = 0 AND held_paid_delta = 0 AND held_gift_delta = 0
      WHEN 'duzeltme' THEN (paid_delta <> 0 OR gift_delta <> 0) AND held_paid_delta = 0 AND held_gift_delta = 0
      WHEN 'ayirma'   THEN paid_delta = 0 AND gift_delta = 0 AND held_paid_delta >= 0 AND held_gift_delta >= 0
                           AND held_paid_delta + held_gift_delta > 0
      WHEN 'serbest'  THEN paid_delta = 0 AND gift_delta = 0 AND held_paid_delta <= 0 AND held_gift_delta <= 0
                           AND held_paid_delta + held_gift_delta < 0
      WHEN 'kesim'    THEN paid_delta = held_paid_delta AND gift_delta = held_gift_delta
                           AND paid_delta <= 0 AND gift_delta <= 0 AND paid_delta + gift_delta < 0
      WHEN 'iade'     THEN paid_delta >= 0 AND gift_delta >= 0 AND paid_delta + gift_delta > 0
                           AND held_paid_delta = 0 AND held_gift_delta = 0
    END),
  CONSTRAINT wallet_ledger_sonrasi CHECK (
    paid_after >= 0 AND gift_after >= 0 AND held_paid_after >= 0 AND held_gift_after >= 0
    AND held_paid_after <= paid_after AND held_gift_after <= gift_after)
);

COMMENT ON TABLE public.wallet_ledger IS
  'Bakiye defteri (yalniz ekleme). yukleme / hediye / cekim / duzeltme bakiyeyi, ayirma / serbest ayrilani, kesim ikisini, iade bakiyeyi degistirir.';
COMMENT ON COLUMN public.wallet_ledger.reference IS
  'Odeme ya da dekont referansi. Ayni referansla ikinci yukleme yazilamaz.';

CREATE INDEX IF NOT EXISTS wallet_ledger_saglayici_idx ON public.wallet_ledger (provider_id, id DESC);
CREATE INDEX IF NOT EXISTS wallet_ledger_ucret_idx ON public.wallet_ledger (offer_fee_id) WHERE offer_fee_id IS NOT NULL;
-- Ayni odeme iki kez bakiyeye yazilamaz; bir ucret en cok bir kez kesilir ve
-- en cok bir kez iade edilir.
CREATE UNIQUE INDEX IF NOT EXISTS wallet_ledger_yukleme_ref_uq
  ON public.wallet_ledger (reference) WHERE entry_type = 'yukleme' AND reference IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS wallet_ledger_kesim_uq
  ON public.wallet_ledger (offer_fee_id) WHERE entry_type = 'kesim' AND offer_fee_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS wallet_ledger_iade_uq
  ON public.wallet_ledger (offer_fee_id) WHERE entry_type = 'iade' AND offer_fee_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.fn_tu_defter_degismez()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'wallet_ledger yalniz ekleme kabul eder; satir degistirilemez ve silinemez.'
    USING ERRCODE = '42501';
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_defter_degismez ON public.wallet_ledger;
CREATE TRIGGER trg_tu_defter_degismez
  BEFORE UPDATE OR DELETE ON public.wallet_ledger
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_defter_degismez();

DROP TRIGGER IF EXISTS trg_tu_defter_bosaltilamaz ON public.wallet_ledger;
CREATE TRIGGER trg_tu_defter_bosaltilamaz
  BEFORE TRUNCATE ON public.wallet_ledger
  FOR EACH STATEMENT EXECUTE FUNCTION public.fn_tu_defter_degismez();

-- -----------------------------------------------------------------------------
-- 5) RLS VE TABLO YETKILERI
--    Saglayici yalniz kendi bakiyesini ve defterini okur; yonetici hepsini.
--    Yazma yalniz SECURITY DEFINER fonksiyonlarla olur.
-- -----------------------------------------------------------------------------
ALTER TABLE public.provider_wallets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.wallet_ledger ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.provider_wallets FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.wallet_ledger FROM PUBLIC, anon, authenticated;

GRANT SELECT ON public.provider_wallets TO authenticated;
GRANT SELECT ON public.wallet_ledger TO authenticated;

DROP POLICY IF EXISTS provider_wallets_oku ON public.provider_wallets;
CREATE POLICY provider_wallets_oku ON public.provider_wallets
  FOR SELECT TO authenticated
  USING (provider_id = auth.uid() OR public.is_admin(auth.uid()));

DROP POLICY IF EXISTS wallet_ledger_oku ON public.wallet_ledger;
CREATE POLICY wallet_ledger_oku ON public.wallet_ledger
  FOR SELECT TO authenticated
  USING (provider_id = auth.uid() OR public.is_admin(auth.uid()));

-- -----------------------------------------------------------------------------
-- 6) BAKIYE CEKIRDEGI (ic kullanim; uyeler dogrudan cagiramaz)
-- -----------------------------------------------------------------------------

-- TEK YAZICI. Cuzdani kilitler (yoksa acar), degisimi uygular, defter satirini
-- yazar. Butun para hareketleri buradan gecer. Sonuc eksiye dusecekse ya da
-- ayrilan bakiyeyi asacaksa TU002.
CREATE OR REPLACE FUNCTION public.fn_tu_defter_yaz(
  p_saglayici uuid, p_tur text,
  p_odenmis numeric, p_hediye numeric, p_ayr_odenmis numeric, p_ayr_hediye numeric,
  p_ucret uuid DEFAULT NULL, p_ref text DEFAULT NULL, p_not text DEFAULT NULL, p_kim uuid DEFAULT NULL)
RETURNS bigint
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  w public.provider_wallets%ROWTYPE;
  v_id bigint;
BEGIN
  INSERT INTO public.provider_wallets (provider_id) VALUES (p_saglayici)
  ON CONFLICT (provider_id) DO NOTHING;
  SELECT * INTO w FROM public.provider_wallets x WHERE x.provider_id = p_saglayici FOR UPDATE;

  w.paid_balance := w.paid_balance + COALESCE(p_odenmis, 0);
  w.gift_balance := w.gift_balance + COALESCE(p_hediye, 0);
  w.held_paid := w.held_paid + COALESCE(p_ayr_odenmis, 0);
  w.held_gift := w.held_gift + COALESCE(p_ayr_hediye, 0);

  IF w.paid_balance < 0 OR w.gift_balance < 0 OR w.held_paid < 0 OR w.held_gift < 0
     OR w.held_paid > w.paid_balance OR w.held_gift > w.gift_balance THEN
    RAISE EXCEPTION 'Bakiye bu islem icin yeterli degil.' USING ERRCODE = 'TU002';
  END IF;

  UPDATE public.provider_wallets x
     SET paid_balance = w.paid_balance, gift_balance = w.gift_balance,
         held_paid = w.held_paid, held_gift = w.held_gift, updated_at = now()
   WHERE x.provider_id = p_saglayici;

  INSERT INTO public.wallet_ledger
    (provider_id, entry_type, paid_delta, gift_delta, held_paid_delta, held_gift_delta,
     paid_after, gift_after, held_paid_after, held_gift_after,
     offer_fee_id, reference, note, created_by)
  VALUES
    (p_saglayici, p_tur, COALESCE(p_odenmis, 0), COALESCE(p_hediye, 0),
     COALESCE(p_ayr_odenmis, 0), COALESCE(p_ayr_hediye, 0),
     w.paid_balance, w.gift_balance, w.held_paid, w.held_gift,
     p_ucret, p_ref, p_not, p_kim)
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

-- Kullanilabilir bakiye: iki kovanin ayrilmamis kismi. Cuzdan yoksa 0.
CREATE OR REPLACE FUNCTION public.fn_tu_kullanilabilir(p_saglayici uuid)
RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE((SELECT (w.paid_balance - w.held_paid) + (w.gift_balance - w.held_gift)
                     FROM public.provider_wallets w WHERE w.provider_id = p_saglayici), 0)
$$;

-- Bakiye ozeti (cuzdan yoksa sifirlar).
CREATE OR REPLACE FUNCTION public.fn_tu_cuzdan_ozeti(p_saglayici uuid)
RETURNS jsonb
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT jsonb_build_object(
           'odenmis', COALESCE(w.paid_balance, 0),
           'hediye', COALESCE(w.gift_balance, 0),
           'ayrilan', COALESCE(w.held_paid + w.held_gift, 0),
           'kullanilabilir', COALESCE((w.paid_balance - w.held_paid) + (w.gift_balance - w.held_gift), 0),
           'cekilebilir', COALESCE(w.paid_balance - w.held_paid, 0))
    FROM (SELECT 1) x
    LEFT JOIN public.provider_wallets w ON w.provider_id = p_saglayici
$$;

-- Ayirma: once hediye kredisi, sonra odenmis bakiye. Yetmezse TU002.
CREATE OR REPLACE FUNCTION public.fn_tu_ayir(
  p_ucret uuid, p_saglayici uuid, p_tutar numeric, OUT odenmis numeric, OUT hediye numeric)
RETURNS record
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  w public.provider_wallets%ROWTYPE;
BEGIN
  INSERT INTO public.provider_wallets (provider_id) VALUES (p_saglayici)
  ON CONFLICT (provider_id) DO NOTHING;
  SELECT * INTO w FROM public.provider_wallets x WHERE x.provider_id = p_saglayici FOR UPDATE;

  hediye := LEAST(p_tutar, w.gift_balance - w.held_gift);
  odenmis := p_tutar - hediye;
  IF odenmis > w.paid_balance - w.held_paid THEN
    RAISE EXCEPTION 'Bakiye yetersiz: teklif ucreti % TL, kullanilabilir bakiye % TL.',
      p_tutar, (w.paid_balance - w.held_paid) + (w.gift_balance - w.held_gift)
      USING ERRCODE = 'TU002';
  END IF;

  PERFORM public.fn_tu_defter_yaz(p_saglayici, 'ayirma', 0, 0, odenmis, hediye, p_ucret);
END;
$$;

-- Isin bekleyen ve suresi dolmamis teklifi var mi.
CREATE OR REPLACE FUNCTION public.fn_tu_is_acik(p_sohbet uuid, p_talep_no integer)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.quotes q
                  WHERE q.conversation_id = p_sohbet AND q.request_no = p_talep_no
                    AND q.status = 'pending' AND q.expires_at > now())
$$;

-- Teklifin ucret kaydi: teklif isin ilk teklifiyse o kayit; duzeltilmis
-- teklifse ayni isin en yeni kaydi.
CREATE OR REPLACE FUNCTION public.fn_tu_teklifin_kaydi(p_teklif uuid, p_sohbet uuid, p_talep_no integer)
RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (SELECT f1.id FROM public.offer_fees f1 WHERE f1.quote_id = p_teklif LIMIT 1),
    (SELECT f2.id FROM public.offer_fees f2
      WHERE f2.conversation_id = p_sohbet AND f2.request_no = p_talep_no
      ORDER BY f2.created_at DESC, f2.id LIMIT 1))
$$;

-- Kesim: ayrilan tutar bakiyeden duser. Yalniz 'ayrildi' kayitta calisir.
CREATE OR REPLACE FUNCTION public.fn_tu_kes(p_ucret uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  f public.offer_fees%ROWTYPE;
BEGIN
  SELECT * INTO f FROM public.offer_fees x WHERE x.id = p_ucret FOR UPDATE;
  IF NOT FOUND OR f.status <> 'ayrildi' THEN
    RETURN false;
  END IF;
  PERFORM public.fn_tu_defter_yaz(f.provider_id, 'kesim', -f.paid_part, -f.gift_part,
                                  -f.paid_part, -f.gift_part, f.id);
  UPDATE public.offer_fees x
     SET status = 'kesildi', captured_at = now(), viewed_at = COALESCE(x.viewed_at, now())
   WHERE x.id = f.id;
  RETURN true;
END;
$$;

-- Serbest birakma: ayrilan tutar kullanilabilir bakiyeye doner. Kayit
-- kilitlendikten sonra isin acik teklifi yeniden denetlenir (araya yeni bir
-- teklif girdiyse birakilmaz).
CREATE OR REPLACE FUNCTION public.fn_tu_serbest(p_ucret uuid, p_not text DEFAULT NULL)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  f public.offer_fees%ROWTYPE;
BEGIN
  SELECT * INTO f FROM public.offer_fees x WHERE x.id = p_ucret FOR UPDATE;
  IF NOT FOUND OR f.status <> 'ayrildi' THEN
    RETURN false;
  END IF;
  IF public.fn_tu_is_acik(f.conversation_id, f.request_no) THEN
    RETURN false;
  END IF;
  PERFORM public.fn_tu_defter_yaz(f.provider_id, 'serbest', 0, 0, -f.paid_part, -f.gift_part,
                                  f.id, NULL, p_not);
  UPDATE public.offer_fees x SET status = 'serbest', released_at = now() WHERE x.id = f.id;
  RETURN true;
END;
$$;

-- Iade (yonetici karari). Kesilmis ucret bakiyeye, ciktigi kovalara doner;
-- ayrilmis ucret serbest kalir. Iki durumda da kayit 'iade' olur ve yeniden
-- ayrilmaz. Sonuc: 'iade' | 'serbest' | 'yok'.
CREATE OR REPLACE FUNCTION public.fn_tu_iade(p_ucret uuid, p_not text, p_kim uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  f public.offer_fees%ROWTYPE;
BEGIN
  SELECT * INTO f FROM public.offer_fees x WHERE x.id = p_ucret FOR UPDATE;
  IF NOT FOUND THEN
    RETURN 'yok';
  END IF;
  IF f.status = 'kesildi' THEN
    PERFORM public.fn_tu_defter_yaz(f.provider_id, 'iade', f.paid_part, f.gift_part, 0, 0,
                                    f.id, NULL, p_not, p_kim);
    UPDATE public.offer_fees x SET status = 'iade', refunded_at = now() WHERE x.id = f.id;
    RETURN 'iade';
  ELSIF f.status = 'ayrildi' THEN
    PERFORM public.fn_tu_defter_yaz(f.provider_id, 'serbest', 0, 0, -f.paid_part, -f.gift_part,
                                    f.id, NULL, p_not, p_kim);
    UPDATE public.offer_fees x
       SET status = 'iade', released_at = now(), refunded_at = now()
     WHERE x.id = f.id;
    RETURN 'serbest';
  END IF;
  RETURN 'yok';
END;
$$;

-- Serbest kalmis ise yeni teklif gelince ucret yeniden ayrilir. Tahsilat
-- kapaliysa ya da taraflardan biri test hesabiysa dokunulmaz.
CREATE OR REPLACE FUNCTION public.fn_tu_yeniden_ayir(p_ucret uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  f public.offer_fees%ROWTYPE;
  v_odenmis numeric;
  v_hediye numeric;
BEGIN
  SELECT * INTO f FROM public.offer_fees x WHERE x.id = p_ucret FOR UPDATE;
  IF NOT FOUND OR f.status <> 'serbest' THEN
    RETURN false;
  END IF;
  IF NOT COALESCE((SELECT s.charging_enabled FROM public.offer_fee_settings s), false) THEN
    RETURN false;
  END IF;
  IF EXISTS (SELECT 1 FROM public.test_accounts ta
              JOIN public.conversations c ON c.id = f.conversation_id
             WHERE ta.profile_id IN (f.provider_id, c.customer_id)) THEN
    RETURN false;
  END IF;
  SELECT a.odenmis, a.hediye INTO v_odenmis, v_hediye
    FROM public.fn_tu_ayir(f.id, f.provider_id, f.fee) a;
  UPDATE public.offer_fees x
     SET status = 'ayrildi', paid_part = v_odenmis, gift_part = v_hediye,
         held_at = now(), released_at = NULL
   WHERE x.id = f.id;
  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_tu_defter_degismez() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_defter_yaz(uuid, text, numeric, numeric, numeric, numeric, uuid, text, text, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_kullanilabilir(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_cuzdan_ozeti(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_ayir(uuid, uuid, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_is_acik(uuid, integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklifin_kaydi(uuid, uuid, integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_kes(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_serbest(uuid, text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_iade(uuid, text, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_yeniden_ayir(uuid) FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 7) UCRET HESABI VE TEKLIF TETIKLEYICISI (Asama A tanimlarinin yenisi)
-- -----------------------------------------------------------------------------

-- Bir teklifin ucret hesabi. p_talep bos = dogrudan teklif (sira 1).
--   durum / neden:
--     ucretsiz / test_hesabi   : saglayici ya da musteri test hesabi
--     golge    / lansman       : ucretsiz donem (free_until bos ya da gelmedi)
--     ucretsiz / ilk_teklifler : ucretsiz donemden sonra onaylanan saglayicinin
--                                ilk welcome_free_offers teklifi
--     ayrildi  / (bos)         : tahsilat acik; ucret bakiyeden ayrilir
--     golge    / (bos)         : tahsilat kapali; tahsil edilecekti
CREATE OR REPLACE FUNCTION public.fn_tu_hesap(
  p_saglayici uuid, p_musteri uuid, p_talep uuid, p_sohbet uuid,
  OUT sira integer, OUT verilen integer, OUT ust_sinir integer,
  OUT tutar numeric, OUT kaynak text, OUT ilk_ucret numeric, OUT ucret numeric,
  OUT durum text, OUT neden text)
RETURNS record
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  s public.offer_fee_settings%ROWTYPE;
  k record;
  t record;
  v_onay timestamptz;
BEGIN
  SELECT * INTO s FROM public.offer_fee_settings;

  IF p_talep IS NOT NULL THEN
    SELECT * INTO k FROM public.fn_tu_kontenjan(p_talep);
    verilen := k.verilen;
    ust_sinir := k.ust_sinir;
    sira := GREATEST(k.verilen, k.son_sira) + 1;
  ELSE
    verilen := 0;
    ust_sinir := NULL;
    sira := 1;
  END IF;

  SELECT * INTO t FROM public.fn_tu_is_tutari(p_talep, p_sohbet);
  tutar := t.tutar;
  kaynak := t.kaynak;
  -- Ayar ya da kademe eksikse varsayilanlar (50 TL, %15): ucret kaydi
  -- yazilamadigi icin teklifin reddedilmesi, yanlis kayittan daha zararlidir.
  ilk_ucret := COALESCE(public.fn_tu_ilk_ucret(t.tutar), 50);
  ucret := public.fn_tu_ucret(ilk_ucret, sira, COALESCE(s.step_pct, 0.15));

  IF EXISTS (SELECT 1 FROM public.test_accounts ta
              WHERE ta.profile_id IN (p_saglayici, p_musteri)) THEN
    durum := 'ucretsiz';
    neden := 'test_hesabi';
    RETURN;
  END IF;

  IF s.free_until IS NULL OR now() < s.free_until THEN
    durum := 'golge';
    neden := 'lansman';
    RETURN;
  END IF;

  SELECT COALESCE(pv.approved_at, pv.created_at, pr.created_at) INTO v_onay
    FROM public.profiles pr
    LEFT JOIN public.providers pv ON pv.id = pr.id
   WHERE pr.id = p_saglayici;

  IF v_onay >= s.free_until
     AND (SELECT count(*) FROM public.offer_fees f
           WHERE f.provider_id = p_saglayici AND f.free_reason = 'ilk_teklifler')
         < s.welcome_free_offers THEN
    durum := 'ucretsiz';
    neden := 'ilk_teklifler';
    RETURN;
  END IF;

  -- Tahsilat aciksa ucret bakiyeden AYRILIR; kapaliysa kayit golge kalir.
  durum := CASE WHEN COALESCE(s.charging_enabled, false) THEN 'ayrildi' ELSE 'golge' END;
  neden := NULL;
END;
$$;

-- Ucret kaydi, kontenjan ve (tahsilat aciksa) ayirma. AFTER INSERT: teklifin
-- talep numarasi kesinlesmistir; hata eklemeyi geri alir. Bakiye yetmezse
-- teklif eklenmez (TU002). Ayni isin sonraki teklifi yeni kayit dogurmaz;
-- isin ucreti serbest kalmissa yeniden ayrilir.
CREATE OR REPLACE FUNCTION public.fn_tu_teklif()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_musteri uuid;
  v_pro uuid;
  v_talep uuid;
  v_alici_durum text;
  v_talep_musteri uuid;
  v_talep_durum text;
  v_eski uuid;
  v_kayit uuid;
  v_odenmis numeric := 0;
  v_hediye numeric := 0;
  h record;
BEGIN
  SELECT c.customer_id, c.professional_id INTO v_musteri, v_pro
    FROM public.conversations c WHERE c.id = NEW.conversation_id;
  IF NOT FOUND THEN
    RETURN NULL;
  END IF;

  IF NEW.quote_request_id IS NOT NULL THEN
    -- (a) Uygulama talebi yazdi: dogrula.
    SELECT r.status::text, q.customer_id, q.status::text
      INTO v_alici_durum, v_talep_musteri, v_talep_durum
      FROM public.quote_request_recipients r
      JOIN public.quote_requests q ON q.id = r.request_id
     WHERE r.request_id = NEW.quote_request_id AND r.professional_id = v_pro;
    IF NOT FOUND OR v_talep_musteri IS DISTINCT FROM v_musteri THEN
      RAISE EXCEPTION 'Teklif, talebin alicisindan ve talep sahibiyle olan sohbette olmali.'
        USING ERRCODE = '42501';
    END IF;
    v_talep := NEW.quote_request_id;

    SELECT f.id INTO v_eski FROM public.offer_fees f
     WHERE f.provider_id = v_pro AND f.quote_request_id = v_talep;
    IF FOUND THEN
      PERFORM public.fn_tu_yeniden_ayir(v_eski);
      RETURN NULL;  -- duzeltilmis teklif (serbest kalmis ucret yeniden ayrilir)
    END IF;
    IF v_alici_durum = 'quoted' THEN
      RETURN NULL;  -- goc oncesinde yanitlanmis talep
    END IF;
    IF v_alici_durum = 'declined' THEN
      RAISE EXCEPTION 'Reddedilen talebe teklif verilemez.' USING ERRCODE = '42501';
    END IF;
    IF v_talep_durum <> 'active' THEN
      RAISE EXCEPTION 'Talep artik aktif degil.' USING ERRCODE = '22023';
    END IF;
  ELSE
    -- (b) Talep yazilmadi. Ayni isin ikinci teklifi ucret dogurmaz.
    PERFORM 1 FROM public.conversations c WHERE c.id = NEW.conversation_id FOR NO KEY UPDATE;
    SELECT f.id INTO v_eski FROM public.offer_fees f
     WHERE f.conversation_id = NEW.conversation_id AND f.request_no = NEW.request_no
     ORDER BY f.created_at DESC, f.id LIMIT 1;
    IF FOUND THEN
      PERFORM public.fn_tu_yeniden_ayir(v_eski);
      RETURN NULL;
    END IF;
    IF EXISTS (SELECT 1 FROM public.quotes q
                WHERE q.conversation_id = NEW.conversation_id
                  AND q.request_no = NEW.request_no AND q.id <> NEW.id) THEN
      RETURN NULL;
    END IF;
    v_talep := public.fn_tu_talep_coz(v_pro, v_musteri, NEW.conversation_id);
  END IF;

  IF v_talep IS NOT NULL THEN
    -- Ayni talebe ayni anda gelen teklifler siraya girer. NO KEY UPDATE:
    -- yabanci anahtar denetimlerinin KEY SHARE kilidiyle catismaz.
    SELECT q.status::text INTO v_talep_durum
      FROM public.quote_requests q WHERE q.id = v_talep FOR NO KEY UPDATE;
    IF EXISTS (SELECT 1 FROM public.offer_fees f
                WHERE f.provider_id = v_pro AND f.quote_request_id = v_talep) THEN
      RETURN NULL;
    END IF;
    -- Kilit beklenirken talep kapatilmis olabilir (ornegin yonetici iadesi).
    IF v_talep_durum IS DISTINCT FROM 'active' THEN
      RAISE EXCEPTION 'Talep artik aktif degil.' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO h FROM public.fn_tu_hesap(v_pro, v_musteri, v_talep, NEW.conversation_id);
    IF h.verilen >= h.ust_sinir THEN
      RAISE EXCEPTION 'Bu talep icin teklif kontenjani doldu (% / %).', h.verilen, h.ust_sinir
        USING ERRCODE = 'TU001';
    END IF;

    v_kayit := gen_random_uuid();
    IF h.durum = 'ayrildi' THEN
      SELECT a.odenmis, a.hediye INTO v_odenmis, v_hediye
        FROM public.fn_tu_ayir(v_kayit, v_pro, h.ucret) a;
    END IF;
    INSERT INTO public.offer_fees
      (id, provider_id, kind, quote_request_id, conversation_id, request_no, quote_id,
       ordinal, offer_cap, base_amount, base_source, first_fee, fee, status, free_reason,
       paid_part, gift_part, held_at)
    VALUES
      (v_kayit, v_pro, 'teklif_topla', v_talep, NEW.conversation_id, NEW.request_no, NEW.id,
       h.sira, h.ust_sinir, h.tutar, h.kaynak, h.ilk_ucret, h.ucret, h.durum, h.neden,
       v_odenmis, v_hediye, CASE WHEN h.durum = 'ayrildi' THEN now() END);
  ELSE
    SELECT * INTO h FROM public.fn_tu_hesap(v_pro, v_musteri, NULL, NEW.conversation_id);
    v_kayit := gen_random_uuid();
    IF h.durum = 'ayrildi' THEN
      SELECT a.odenmis, a.hediye INTO v_odenmis, v_hediye
        FROM public.fn_tu_ayir(v_kayit, v_pro, h.ucret) a;
    END IF;
    INSERT INTO public.offer_fees
      (id, provider_id, kind, quote_request_id, conversation_id, request_no, quote_id,
       ordinal, offer_cap, base_amount, base_source, first_fee, fee, status, free_reason,
       paid_part, gift_part, held_at)
    VALUES
      (v_kayit, v_pro, 'dogrudan', NULL, NEW.conversation_id, NEW.request_no, NEW.id,
       1, NULL, h.tutar, h.kaynak, h.ilk_ucret, h.ucret, h.durum, h.neden,
       v_odenmis, v_hediye, CASE WHEN h.durum = 'ayrildi' THEN now() END);
  END IF;

  RETURN NULL;
END;
$$;

-- -----------------------------------------------------------------------------
-- 8) ONIZLEME, GORULME, AYAR VE OZET (Asama A tanimlarinin yenisi)
-- -----------------------------------------------------------------------------

-- Teklif yazmadan once: sira, ucret, kontenjan, musteri hakkinda iki bilgi.
-- Ek alanlar: tahsilat (bu teklif bakiyeden ayirma yapacak mi) ve bakiye
-- (yeterli mi; kullanilabilir tutar yalniz hesap sahibine gosterilir, ekip
-- uyesine gosterilmez).
CREATE OR REPLACE FUNCTION public.teklif_ucreti_onizle(p_alici uuid DEFAULT NULL, p_sohbet uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_pro uuid;
  v_musteri uuid;
  v_talep uuid;
  v_sohbet uuid;
  v_sayac integer;
  f public.offer_fees%ROWTYPE;
  h record;
  v_mevcut boolean := false;
  v_ucretsiz_bitis timestamptz;
  v_tahsilat boolean := false;
  v_kul numeric;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Oturum gerekli' USING ERRCODE = '42501';
  END IF;
  IF (p_alici IS NULL) = (p_sohbet IS NULL) THEN
    RAISE EXCEPTION 'p_alici ya da p_sohbet (yalniz biri) verilmeli' USING ERRCODE = '22023';
  END IF;

  IF p_alici IS NOT NULL THEN
    SELECT r.professional_id, q.customer_id, r.request_id
      INTO v_pro, v_musteri, v_talep
      FROM public.quote_request_recipients r
      JOIN public.quote_requests q ON q.id = r.request_id
     WHERE r.id = p_alici AND r.professional_id = v_uid;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Talep bulunamadi' USING ERRCODE = '42501';
    END IF;
    SELECT * INTO f FROM public.offer_fees x
     WHERE x.provider_id = v_pro AND x.quote_request_id = v_talep;
    v_mevcut := FOUND;
  ELSE
    SELECT c.professional_id, c.customer_id, c.request_count
      INTO v_pro, v_musteri, v_sayac
      FROM public.conversations c
     WHERE c.id = p_sohbet
       AND (c.professional_id = v_uid OR public.is_assignee(c.id, v_uid));
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Sohbet bulunamadi' USING ERRCODE = '42501';
    END IF;
    v_sohbet := p_sohbet;
    SELECT * INTO f FROM public.offer_fees x
     WHERE x.conversation_id = p_sohbet AND x.request_no = v_sayac
     ORDER BY x.created_at DESC, x.id LIMIT 1;
    v_mevcut := FOUND;
    IF NOT v_mevcut THEN
      IF EXISTS (SELECT 1 FROM public.quotes q
                  WHERE q.conversation_id = p_sohbet AND q.request_no = v_sayac) THEN
        -- goc oncesinde teklif verilmis is: yeni teklif ucret dogurmaz
        RETURN jsonb_build_object('tur', 'dogrudan', 'mevcut', true, 'ucret', NULL);
      END IF;
      v_talep := public.fn_tu_talep_coz(v_pro, v_musteri, p_sohbet);
    END IF;
  END IF;

  SELECT s.free_until INTO v_ucretsiz_bitis FROM public.offer_fee_settings s;
  v_kul := public.fn_tu_kullanilabilir(v_pro);

  IF v_mevcut THEN
    v_tahsilat := f.status = 'serbest'
      AND COALESCE((SELECT s.charging_enabled FROM public.offer_fee_settings s), false)
      AND NOT EXISTS (SELECT 1 FROM public.test_accounts ta
                       WHERE ta.profile_id IN (v_pro, v_musteri));
    RETURN jsonb_build_object(
      'tur', f.kind, 'mevcut', true,
      'sira', f.ordinal, 'ucret', f.fee, 'ilk_ucret', f.first_fee,
      'tutar', f.base_amount, 'kaynak', f.base_source,
      'durum', f.status, 'neden', f.free_reason,
      'ust_sinir', f.offer_cap, 'goruldu', f.viewed_at IS NOT NULL,
      'ucretsiz_bitis', v_ucretsiz_bitis,
      'tahsilat', v_tahsilat,
      'bakiye', CASE WHEN v_tahsilat THEN jsonb_build_object(
                  'yeterli', v_kul >= f.fee,
                  'kullanilabilir', CASE WHEN v_uid = v_pro THEN v_kul END) END);
  END IF;

  SELECT * INTO h FROM public.fn_tu_hesap(v_pro, v_musteri, v_talep, v_sohbet);

  RETURN jsonb_build_object(
    'tur', CASE WHEN v_talep IS NULL THEN 'dogrudan' ELSE 'teklif_topla' END,
    'mevcut', false,
    'sira', h.sira, 'ucret', h.ucret, 'ilk_ucret', h.ilk_ucret,
    'tutar', h.tutar, 'kaynak', h.kaynak,
    'durum', h.durum, 'neden', h.neden,
    'verilen', h.verilen, 'ust_sinir', h.ust_sinir,
    'kalan', CASE WHEN h.ust_sinir IS NULL THEN NULL ELSE GREATEST(h.ust_sinir - h.verilen, 0) END,
    'dolu', COALESCE(h.verilen >= h.ust_sinir, false),
    'ucretsiz_bitis', v_ucretsiz_bitis,
    'tahsilat', h.durum = 'ayrildi',
    'bakiye', CASE WHEN h.durum = 'ayrildi' THEN jsonb_build_object(
                'yeterli', v_kul >= h.ucret,
                'kullanilabilir', CASE WHEN v_uid = v_pro THEN v_kul END) END,
    'musteri', jsonb_build_object(
      'uye_tarihi', (SELECT pr.created_at::date FROM public.profiles pr WHERE pr.id = v_musteri),
      'tamamlanan_is', (SELECT count(*) FROM public.bookings b
                         WHERE b.customer_id = v_musteri AND b.status = 'completed')));
END;
$$;

-- Teklif goruldu: gorulme kaydi ve (ayrilmis ucrette) kesim.
CREATE OR REPLACE FUNCTION public.teklif_goruldu(p_teklifler uuid[])
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_isaretli uuid[];
  r record;
BEGIN
  IF v_uid IS NULL OR p_teklifler IS NULL OR cardinality(p_teklifler) = 0 THEN
    RETURN 0;
  END IF;
  IF cardinality(p_teklifler) > 200 THEN
    RAISE EXCEPTION 'tek cagrida en cok 200 teklif' USING ERRCODE = '22023';
  END IF;

  WITH guncel AS (
    UPDATE public.quotes q
       SET first_viewed_at = now()
      FROM public.conversations c
     WHERE q.id = ANY (p_teklifler)
       AND q.first_viewed_at IS NULL
       AND c.id = q.conversation_id
       AND (c.customer_id = v_uid OR public.is_business_member(c.customer_id))
    RETURNING q.id
  )
  SELECT array_agg(g.id) INTO v_isaretli FROM guncel g;

  IF v_isaretli IS NULL THEN
    RETURN 0;
  END IF;

  -- Ucret kaydi (fn_tu_teklifin_kaydi): gorulme zamani yazilir; ucret
  -- ayrilmissa ve isin acik teklifi varsa KESILIR, acik teklif kalmadiysa
  -- (suresi gecmis teklif sonradan gorulduyse) serbest birakilir. Kilitler
  -- saglayici sirasiyla alinir.
  FOR r IN
    SELECT DISTINCT f.id, f.provider_id, f.conversation_id, f.request_no
      FROM public.quotes q
      JOIN public.offer_fees f
        ON f.id = public.fn_tu_teklifin_kaydi(q.id, q.conversation_id, q.request_no)
     WHERE q.id = ANY (v_isaretli)
     ORDER BY f.provider_id, f.id
  LOOP
    UPDATE public.offer_fees x SET viewed_at = now() WHERE x.id = r.id AND x.viewed_at IS NULL;
    IF public.fn_tu_is_acik(r.conversation_id, r.request_no) THEN
      PERFORM public.fn_tu_kes(r.id);
    ELSE
      PERFORM public.fn_tu_serbest(r.id, 'teklif sona erdikten sonra goruldu');
    END IF;
  END LOOP;

  RETURN cardinality(v_isaretli);
END;
$$;

-- Ayar guncelleme: charging_enabled ve min_topup eklendi.
CREATE OR REPLACE FUNCTION public.teklif_ucreti_ayar_guncelle(p_ayar jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_izinli text[] := ARRAY['step_pct', 'max_offers', 'max_offers_wide',
                           'wide_recipient_threshold', 'free_until', 'welcome_free_offers',
                           'charging_enabled', 'min_topup'];
  v_once jsonb;
  v_sonra jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: teklif_ucreti_ayar_guncelle icin admin gerekir'
      USING ERRCODE = '42501';
  END IF;
  IF p_ayar IS NULL OR jsonb_typeof(p_ayar) <> 'object' OR p_ayar = '{}'::jsonb THEN
    RAISE EXCEPTION 'ayar nesnesi gerekir' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_object_keys(p_ayar) a WHERE a <> ALL (v_izinli)) THEN
    RAISE EXCEPTION 'bilinmeyen ayar anahtari' USING ERRCODE = '22023';
  END IF;

  SELECT to_jsonb(s) - 'id' - 'updated_at' - 'updated_by' INTO v_once
    FROM public.offer_fee_settings s;

  UPDATE public.offer_fee_settings s SET
    step_pct = CASE WHEN p_ayar ? 'step_pct' THEN (p_ayar ->> 'step_pct')::numeric ELSE s.step_pct END,
    max_offers = CASE WHEN p_ayar ? 'max_offers' THEN (p_ayar ->> 'max_offers')::integer ELSE s.max_offers END,
    max_offers_wide = CASE WHEN p_ayar ? 'max_offers_wide' THEN (p_ayar ->> 'max_offers_wide')::integer ELSE s.max_offers_wide END,
    wide_recipient_threshold = CASE WHEN p_ayar ? 'wide_recipient_threshold' THEN (p_ayar ->> 'wide_recipient_threshold')::integer ELSE s.wide_recipient_threshold END,
    free_until = CASE WHEN p_ayar ? 'free_until' THEN (p_ayar ->> 'free_until')::timestamptz ELSE s.free_until END,
    welcome_free_offers = CASE WHEN p_ayar ? 'welcome_free_offers' THEN (p_ayar ->> 'welcome_free_offers')::integer ELSE s.welcome_free_offers END,
    charging_enabled = CASE WHEN p_ayar ? 'charging_enabled' THEN (p_ayar ->> 'charging_enabled')::boolean ELSE s.charging_enabled END,
    min_topup = CASE WHEN p_ayar ? 'min_topup' THEN (p_ayar ->> 'min_topup')::numeric ELSE s.min_topup END,
    updated_at = now(),
    updated_by = v_uid;

  SELECT to_jsonb(s) - 'id' - 'updated_at' - 'updated_by' INTO v_sonra
    FROM public.offer_fee_settings s;

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (v_uid, 'offer_fee_settings_update', 'offer_fee_settings', NULL,
          left('onceki: ' || v_once::text || ' yeni: ' || v_sonra::text, 2000));

  RETURN v_sonra;
END;
$$;

-- Yonetici ozeti: bakiye toplamlari ve defter hareketleri eklendi.
CREATE OR REPLACE FUNCTION public.teklif_ucreti_ozeti(p_gun integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_gun integer := LEAST(GREATEST(COALESCE(p_gun, 30), 1), 730);
  v_bas timestamptz;
  v jsonb;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: teklif_ucreti_ozeti icin admin gerekir'
      USING ERRCODE = '42501';
  END IF;
  v_bas := now() - make_interval(days => v_gun);

  WITH k AS (
    SELECT f.*,
           COALESCE(f.free_reason, '') = 'test_hesabi' AS test,
           EXISTS (SELECT 1 FROM public.quotes q
                    WHERE q.conversation_id = f.conversation_id
                      AND q.request_no = f.request_no AND q.status = 'accepted') AS kabul
      FROM public.offer_fees f
     WHERE f.created_at >= v_bas
  ),
  g AS (SELECT * FROM k WHERE NOT k.test),
  t AS (
    SELECT g.quote_request_id, count(*) AS adet, max(g.offer_cap) AS ust
      FROM g WHERE g.quote_request_id IS NOT NULL GROUP BY g.quote_request_id
  )
  SELECT jsonb_build_object(
    'gun', v_gun,
    'baslangic', v_bas,
    'ayar', (SELECT to_jsonb(s) - 'id' - 'updated_by' FROM public.offer_fee_settings s),
    'toplam', jsonb_build_object(
      'kayit', (SELECT count(*) FROM g),
      'ucret', (SELECT COALESCE(sum(g.fee), 0) FROM g),
      'goruldu', (SELECT count(*) FROM g WHERE g.viewed_at IS NOT NULL),
      'kabul', (SELECT count(*) FROM g WHERE g.kabul),
      'test', (SELECT count(*) FROM k WHERE k.test)),
    'durum', COALESCE((SELECT jsonb_agg(x ORDER BY x.durum, x.neden)
                FROM (SELECT g.status AS durum, COALESCE(g.free_reason, '') AS neden,
                             count(*) AS kayit, sum(g.fee) AS ucret
                        FROM g GROUP BY 1, 2) x), '[]'::jsonb),
    'tur', COALESCE((SELECT jsonb_agg(x ORDER BY x.tur)
                FROM (SELECT g.kind AS tur, count(*) AS kayit, sum(g.fee) AS ucret,
                             count(*) FILTER (WHERE g.viewed_at IS NOT NULL) AS goruldu,
                             count(*) FILTER (WHERE g.kabul) AS kabul
                        FROM g GROUP BY 1) x), '[]'::jsonb),
    'sira', COALESCE((SELECT jsonb_agg(x ORDER BY x.sira)
                FROM (SELECT g.ordinal AS sira, count(*) AS kayit, sum(g.fee) AS ucret
                        FROM g WHERE g.kind = 'teklif_topla' GROUP BY 1) x), '[]'::jsonb),
    'kademe', COALESCE((SELECT jsonb_agg(x ORDER BY x.ilk_ucret)
                FROM (SELECT g.first_fee AS ilk_ucret, count(*) AS kayit, sum(g.fee) AS ucret
                        FROM g GROUP BY 1) x), '[]'::jsonb),
    'kaynak', COALESCE((SELECT jsonb_agg(x ORDER BY x.kaynak)
                FROM (SELECT g.base_source AS kaynak, count(*) AS kayit
                        FROM g GROUP BY 1) x), '[]'::jsonb),
    'talep', jsonb_build_object(
      'talep', (SELECT count(*) FROM t),
      'teklif_ortalama', (SELECT round(avg(t.adet), 2) FROM t),
      'dolu', (SELECT count(*) FROM t WHERE t.adet >= t.ust)),
    -- Bakiye: donemden bagimsiz, bugunku toplam yukumluluk.
    'bakiye', (SELECT jsonb_build_object(
                 'cuzdan', count(*),
                 'odenmis', COALESCE(sum(w.paid_balance), 0),
                 'hediye', COALESCE(sum(w.gift_balance), 0),
                 'ayrilan', COALESCE(sum(w.held_paid + w.held_gift), 0))
                 FROM public.provider_wallets w),
    -- Defter: donemdeki hareketler, ture gore.
    'defter', COALESCE((SELECT jsonb_agg(x ORDER BY x.tur)
                FROM (SELECT l.entry_type AS tur, count(*) AS kayit,
                             sum(l.paid_delta) AS odenmis, sum(l.gift_delta) AS hediye
                        FROM public.wallet_ledger l
                       WHERE l.created_at >= v_bas GROUP BY 1) x), '[]'::jsonb)
  ) INTO v;

  RETURN v;
END;
$$;

-- -----------------------------------------------------------------------------
-- 9) TEKLIF DURUMU DEGISINCE: kesim ya da serbest birakma
--    Musteri tarafi suresi dolmamis teklifi kabul / reddettiyse teklifi gormus
--    sayilir: ucret kesilir. Diger butun gecislerde (geri cekme, sure sonu,
--    sistem ya da yonetici islemi) isin acik teklifi kalmadiysa ucret serbest
--    kalir. Bakiye islemi basarisiz olursa teklifin durum degisimi ENGELLENMEZ
--    (uyari yazilir); kalan ayirmayi tarama serbest birakir.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_tu_teklif_durum()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_kayit uuid;
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NULL;
  END IF;
  v_kayit := public.fn_tu_teklifin_kaydi(NEW.id, NEW.conversation_id, NEW.request_no);
  IF v_kayit IS NULL
     OR NOT EXISTS (SELECT 1 FROM public.offer_fees f WHERE f.id = v_kayit AND f.status = 'ayrildi') THEN
    RETURN NULL;
  END IF;

  BEGIN
    IF NEW.status IN ('accepted', 'declined')
       AND v_uid IS NOT NULL AND NOT public.is_admin(v_uid)
       AND OLD.expires_at > now() THEN
      PERFORM public.fn_tu_kes(v_kayit);
    ELSE
      PERFORM public.fn_tu_serbest(v_kayit, 'teklif sona erdi: ' || NEW.status::text);
    END IF;
  EXCEPTION WHEN OTHERS THEN
    RAISE WARNING 'teklif ucreti: durum degisiminde bakiye islemi yapilamadi (teklif %, %): %',
      NEW.id, SQLSTATE, SQLERRM;
  END;

  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_teklif_durum ON public.quotes;
CREATE TRIGGER trg_tu_teklif_durum
  AFTER UPDATE OF status ON public.quotes
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_teklif_durum();

-- Ucret kaydi silinirken (sohbet ya da hesap silinmesi) ayrilan tutar serbest
-- kalir. Cuzdan da siliniyorsa (saglayici hesabi) yapilacak is yoktur.
CREATE OR REPLACE FUNCTION public.fn_tu_ucret_silinirken()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF OLD.status = 'ayrildi'
     AND EXISTS (SELECT 1 FROM public.provider_wallets w WHERE w.provider_id = OLD.provider_id) THEN
    PERFORM public.fn_tu_defter_yaz(OLD.provider_id, 'serbest', 0, 0, -OLD.paid_part, -OLD.gift_part,
                                    OLD.id, NULL, 'ucret kaydi silindi');
  END IF;
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_ucret_silinirken ON public.offer_fees;
CREATE TRIGGER trg_tu_ucret_silinirken
  BEFORE DELETE ON public.offer_fees
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_ucret_silinirken();

-- Odenmis bakiyesi olan saglayicinin cuzdani (dolayisiyla hesabi) silinemez:
-- once bakiye iade edilmelidir (bakiye_cek).
CREATE OR REPLACE FUNCTION public.fn_tu_cuzdan_silinirken()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF OLD.paid_balance > 0 THEN
    RAISE EXCEPTION 'Saglayicinin odenmis bakiyesi var (% TL). Hesap silinmeden once bakiye iade edilmeli (bakiye_cek).',
      OLD.paid_balance USING ERRCODE = '55000';
  END IF;
  RETURN OLD;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_cuzdan_silinirken ON public.provider_wallets;
CREATE TRIGGER trg_tu_cuzdan_silinirken
  BEFORE DELETE ON public.provider_wallets
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_cuzdan_silinirken();

REVOKE ALL ON FUNCTION public.fn_tu_teklif_durum() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_ucret_silinirken() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_cuzdan_silinirken() FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 10) ZAMANLANMIS TARAMA: acik teklifi kalmamis ayirmalari serbest birakir.
--     Olagan yol tetikleyicidir; tarama, durumu degismeden suresi gecen ya da
--     teklifi silinen kayitlar icin guvenlik agidir. Kilitler saglayici
--     sirasiyla alinir.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.teklif_ucreti_serbest_tara()
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  r record;
  n integer := 0;
BEGIN
  FOR r IN
    SELECT f.id
      FROM public.offer_fees f
     WHERE f.status = 'ayrildi'
       AND NOT public.fn_tu_is_acik(f.conversation_id, f.request_no)
     ORDER BY f.provider_id, f.id
  LOOP
    IF public.fn_tu_serbest(r.id, 'tarama: acik teklif kalmadi') THEN
      n := n + 1;
    END IF;
  END LOOP;
  RETURN n;
END;
$$;

REVOKE ALL ON FUNCTION public.teklif_ucreti_serbest_tara() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_serbest_tara() TO service_role;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_cron') THEN
    EXECUTE 'SELECT cron.unschedule(jobid) FROM cron.job WHERE jobname = ''teklif-ucreti-serbest-daily''';
    EXECUTE 'SELECT cron.schedule(''teklif-ucreti-serbest-daily'', ''40 0 * * *'', ''SELECT public.teklif_ucreti_serbest_tara();'')';
  END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 11) SAGLAYICI RPC'SI: bakiyem
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.bakiyem()
RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Oturum gerekli' USING ERRCODE = '42501';
  END IF;
  RETURN public.fn_tu_cuzdan_ozeti(v_uid)
    || (SELECT jsonb_build_object(
                 'tahsilat_acik', COALESCE(s.charging_enabled, false),
                 'en_az_yukleme', COALESCE(s.min_topup, 250),
                 'ucretsiz_bitis', s.free_until)
          FROM (SELECT 1) x
          LEFT JOIN public.offer_fee_settings s ON true);
END;
$$;

-- -----------------------------------------------------------------------------
-- 12) YONETICI RPC'LERI: yukleme, cekim, duzeltme, iade
--     Hepsi admin_audit_log'a yazar. Odeme kurulusu baglanana kadar odenmis
--     bakiye yalniz buradan (ornegin havale dekontuyla) yuklenir.
-- -----------------------------------------------------------------------------

-- Bakiye yukleme. p_hediye = true: hediye kredisi (iade edilmez, en az tutar
-- aranmaz, aciklama zorunlu). false: odenmis bakiye (en az min_topup).
CREATE OR REPLACE FUNCTION public.bakiye_yukle(
  p_saglayici uuid, p_tutar numeric, p_hediye boolean DEFAULT false,
  p_ref text DEFAULT NULL, p_not text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ref text := NULLIF(btrim(COALESCE(p_ref, '')), '');
  v_not text := NULLIF(btrim(COALESCE(p_not, '')), '');
  v_hediye boolean := COALESCE(p_hediye, false);
  v_en_az numeric;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: bakiye_yukle icin admin gerekir' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr
                  WHERE pr.id = p_saglayici AND pr.role IN ('professional', 'agency')) THEN
    RAISE EXCEPTION 'saglayici bulunamadi' USING ERRCODE = 'no_data_found';
  END IF;
  IF p_tutar IS NULL OR p_tutar <= 0 OR p_tutar > 1000000 OR p_tutar <> round(p_tutar, 2) THEN
    RAISE EXCEPTION 'tutar 0 ile 1.000.000 TL arasinda ve en cok iki kusurat haneli olmali'
      USING ERRCODE = '22023';
  END IF;
  IF char_length(COALESCE(v_ref, '')) > 120 OR char_length(COALESCE(v_not, '')) > 500 THEN
    RAISE EXCEPTION 'referans en cok 120, aciklama en cok 500 karakter olabilir' USING ERRCODE = '22023';
  END IF;

  IF v_hediye THEN
    IF v_not IS NULL OR char_length(v_not) < 5 THEN
      RAISE EXCEPTION 'hediye kredisi icin aciklama gerekir' USING ERRCODE = '22023';
    END IF;
    PERFORM public.fn_tu_defter_yaz(p_saglayici, 'hediye', 0, p_tutar, 0, 0, NULL, v_ref, v_not, v_uid);
  ELSE
    v_en_az := COALESCE((SELECT s.min_topup FROM public.offer_fee_settings s), 250);
    IF p_tutar < v_en_az THEN
      RAISE EXCEPTION 'en az yukleme tutari % TL', v_en_az USING ERRCODE = '22023';
    END IF;
    IF v_ref IS NOT NULL
       AND EXISTS (SELECT 1 FROM public.wallet_ledger l
                    WHERE l.entry_type = 'yukleme' AND l.reference = v_ref) THEN
      RAISE EXCEPTION 'bu referansla yukleme zaten kayitli' USING ERRCODE = '23505';
    END IF;
    PERFORM public.fn_tu_defter_yaz(p_saglayici, 'yukleme', p_tutar, 0, 0, 0, NULL, v_ref, v_not, v_uid);
  END IF;

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (v_uid, CASE WHEN v_hediye THEN 'wallet_gift' ELSE 'wallet_topup' END, 'profile', p_saglayici,
          left(p_tutar::text || ' TL' || COALESCE(' ref: ' || v_ref, '') || COALESCE(' not: ' || v_not, ''), 2000));

  RETURN public.fn_tu_cuzdan_ozeti(p_saglayici);
END;
$$;

-- Kullanilmayan ODENMIS bakiyenin saglayiciya geri odenmesi. Ayrilmis tutar
-- ve hediye kredisi cekilemez. Odemenin kendisi platform disinda yapilir;
-- bu fonksiyon kaydini dusler.
CREATE OR REPLACE FUNCTION public.bakiye_cek(
  p_saglayici uuid, p_tutar numeric, p_ref text DEFAULT NULL, p_not text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_ref text := NULLIF(btrim(COALESCE(p_ref, '')), '');
  v_not text := NULLIF(btrim(COALESCE(p_not, '')), '');
  v_cek numeric;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: bakiye_cek icin admin gerekir' USING ERRCODE = '42501';
  END IF;
  IF p_tutar IS NULL OR p_tutar <= 0 OR p_tutar <> round(p_tutar, 2) THEN
    RAISE EXCEPTION 'tutar sifirdan buyuk ve en cok iki kusurat haneli olmali' USING ERRCODE = '22023';
  END IF;
  IF v_not IS NULL OR char_length(v_not) < 5 THEN
    RAISE EXCEPTION 'aciklama gerekir' USING ERRCODE = '22023';
  END IF;
  IF char_length(COALESCE(v_ref, '')) > 120 OR char_length(v_not) > 500 THEN
    RAISE EXCEPTION 'referans en cok 120, aciklama en cok 500 karakter olabilir' USING ERRCODE = '22023';
  END IF;

  SELECT w.paid_balance - w.held_paid INTO v_cek
    FROM public.provider_wallets w WHERE w.provider_id = p_saglayici FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'saglayicinin bakiyesi yok' USING ERRCODE = 'no_data_found';
  END IF;
  IF p_tutar > v_cek THEN
    RAISE EXCEPTION 'cekilebilir odenmis bakiye % TL', v_cek USING ERRCODE = '22023';
  END IF;

  PERFORM public.fn_tu_defter_yaz(p_saglayici, 'cekim', -p_tutar, 0, 0, 0, NULL, v_ref, v_not, v_uid);

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (v_uid, 'wallet_payout', 'profile', p_saglayici,
          left(p_tutar::text || ' TL' || COALESCE(' ref: ' || v_ref, '') || ' not: ' || v_not, 2000));

  RETURN public.fn_tu_cuzdan_ozeti(p_saglayici);
END;
$$;

-- Duzeltme: defter satiri degistirilemedigi icin yanlis kayit ters kayitla
-- duzeltilir. Tutarlar isaretlidir; ayrilmis tutarin altina inilemez.
CREATE OR REPLACE FUNCTION public.bakiye_duzelt(
  p_saglayici uuid, p_odenmis numeric, p_hediye numeric, p_not text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_not text := NULLIF(btrim(COALESCE(p_not, '')), '');
  v_o numeric := COALESCE(p_odenmis, 0);
  v_h numeric := COALESCE(p_hediye, 0);
  w public.provider_wallets%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: bakiye_duzelt icin admin gerekir' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles pr
                  WHERE pr.id = p_saglayici AND pr.role IN ('professional', 'agency')) THEN
    RAISE EXCEPTION 'saglayici bulunamadi' USING ERRCODE = 'no_data_found';
  END IF;
  IF (v_o = 0 AND v_h = 0) OR abs(v_o) > 1000000 OR abs(v_h) > 1000000
     OR v_o <> round(v_o, 2) OR v_h <> round(v_h, 2) THEN
    RAISE EXCEPTION 'en az bir tutar sifirdan farkli, en cok 1.000.000 TL ve iki kusurat haneli olmali'
      USING ERRCODE = '22023';
  END IF;
  IF v_not IS NULL OR char_length(v_not) < 5 OR char_length(v_not) > 500 THEN
    RAISE EXCEPTION 'aciklama gerekir (5 - 500 karakter)' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.provider_wallets (provider_id) VALUES (p_saglayici)
  ON CONFLICT (provider_id) DO NOTHING;
  SELECT * INTO w FROM public.provider_wallets x WHERE x.provider_id = p_saglayici FOR UPDATE;
  IF w.paid_balance + v_o < w.held_paid OR w.gift_balance + v_h < w.held_gift THEN
    RAISE EXCEPTION 'duzeltme, ayrilmis tutarin altina indiremez (odenmis % / ayrilan %, hediye % / ayrilan %)',
      w.paid_balance, w.held_paid, w.gift_balance, w.held_gift USING ERRCODE = '22023';
  END IF;

  PERFORM public.fn_tu_defter_yaz(p_saglayici, 'duzeltme', v_o, v_h, 0, 0, NULL, NULL, v_not, v_uid);

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (v_uid, 'wallet_adjust', 'profile', p_saglayici,
          left('odenmis ' || v_o::text || ' hediye ' || v_h::text || ' not: ' || v_not, 2000));

  RETURN public.fn_tu_cuzdan_ozeti(p_saglayici);
END;
$$;

-- Tek bir ucretin iadesi. Sonuc 'iade' (kesilmisti, bakiyeye dondu),
-- 'serbest' (ayrilmisti, birakildi) ya da 'yok' (para hareketi yoktu).
CREATE OR REPLACE FUNCTION public.teklif_ucreti_iade(p_ucret uuid, p_not text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_not text := NULLIF(btrim(COALESCE(p_not, '')), '');
  v_pro uuid;
  v_tutar numeric;
  v_sonuc text;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: teklif_ucreti_iade icin admin gerekir' USING ERRCODE = '42501';
  END IF;
  IF v_not IS NULL OR char_length(v_not) < 5 OR char_length(v_not) > 500 THEN
    RAISE EXCEPTION 'aciklama gerekir (5 - 500 karakter)' USING ERRCODE = '22023';
  END IF;
  SELECT f.provider_id, f.fee INTO v_pro, v_tutar FROM public.offer_fees f WHERE f.id = p_ucret;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'ucret kaydi bulunamadi' USING ERRCODE = 'no_data_found';
  END IF;

  v_sonuc := public.fn_tu_iade(p_ucret, v_not, v_uid);

  IF v_sonuc <> 'yok' THEN
    INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
    VALUES (v_uid, 'offer_fee_refund', 'offer_fee', p_ucret,
            left(v_sonuc || ' ' || v_tutar::text || ' TL not: ' || v_not, 2000));
  END IF;

  RETURN jsonb_build_object('sonuc', v_sonuc, 'ucret', v_tutar, 'saglayici', v_pro);
END;
$$;

-- Bir talebin butun ucretlerinin iadesi (sahte, yinelenen ya da deneme diye
-- kaldirilan talep). Talep aktifse kapatilir; yeni teklif alamaz.
CREATE OR REPLACE FUNCTION public.teklif_talebi_iade(p_talep uuid, p_not text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_not text := NULLIF(btrim(COALESCE(p_not, '')), '');
  v_durum text;
  v_kapandi boolean := false;
  v_iade integer := 0;
  v_serbest integer := 0;
  v_tutar numeric := 0;
  v_s text;
  r record;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: teklif_talebi_iade icin admin gerekir' USING ERRCODE = '42501';
  END IF;
  IF v_not IS NULL OR char_length(v_not) < 5 OR char_length(v_not) > 500 THEN
    RAISE EXCEPTION 'aciklama gerekir (5 - 500 karakter)' USING ERRCODE = '22023';
  END IF;

  -- Talep satiri, teklif ekleme ile ayni kilitle (NO KEY UPDATE) alinir:
  -- iade surerken bu talebe yeni teklif eklenemez.
  SELECT q.status::text INTO v_durum
    FROM public.quote_requests q WHERE q.id = p_talep FOR NO KEY UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'talep bulunamadi' USING ERRCODE = 'no_data_found';
  END IF;
  IF v_durum = 'active' THEN
    UPDATE public.quote_requests q SET status = 'closed' WHERE q.id = p_talep;
    v_kapandi := true;
  END IF;

  FOR r IN
    SELECT f.id, f.fee FROM public.offer_fees f
     WHERE f.quote_request_id = p_talep
     ORDER BY f.provider_id, f.id
  LOOP
    v_s := public.fn_tu_iade(r.id, v_not, v_uid);
    IF v_s = 'iade' THEN
      v_iade := v_iade + 1;
      v_tutar := v_tutar + r.fee;
    ELSIF v_s = 'serbest' THEN
      v_serbest := v_serbest + 1;
    END IF;
  END LOOP;

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (v_uid, 'quote_request_refund', 'quote_request', p_talep,
          left('kapatildi: ' || v_kapandi::text || ' iade: ' || v_iade || ' (' || v_tutar::text
               || ' TL) serbest: ' || v_serbest || ' not: ' || v_not, 2000));

  RETURN jsonb_build_object('kapatildi', v_kapandi, 'iade', v_iade, 'serbest', v_serbest, 'tutar', v_tutar);
END;
$$;

REVOKE ALL ON FUNCTION public.bakiyem() FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.bakiye_yukle(uuid, numeric, boolean, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.bakiye_cek(uuid, numeric, text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.bakiye_duzelt(uuid, numeric, numeric, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_ucreti_iade(uuid, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_talebi_iade(uuid, text) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.bakiyem() TO authenticated;
GRANT EXECUTE ON FUNCTION public.bakiye_yukle(uuid, numeric, boolean, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.bakiye_cek(uuid, numeric, text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.bakiye_duzelt(uuid, numeric, numeric, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_iade(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_talebi_iade(uuid, text) TO authenticated;

-- Asama A'da verilmis yetkiler CREATE OR REPLACE ile korunur; yine de acik yazilir.
REVOKE ALL ON FUNCTION public.fn_tu_hesap(uuid, uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklif() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.teklif_ucreti_onizle(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_goruldu(uuid[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_ucreti_ayar_guncelle(jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_ucreti_ozeti(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_onizle(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_goruldu(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_ayar_guncelle(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_ozeti(integer) TO authenticated;
