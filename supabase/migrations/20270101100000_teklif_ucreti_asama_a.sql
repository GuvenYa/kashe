-- =============================================================================
-- Teklif ucreti - Asama A (GOLGE)
--
-- NEDEN
--   1 Ocak 2027 kurucu karari: islemden komisyon alinmaz; saglayici teklif
--   verebilmek icin ucret oder. Ilk teklif is tutarinin yaklasik binde 5'i,
--   her sonraki teklif ilk ucretin %15'i kadar pahali; bir talebe en cok 5
--   (20'den cok aliciya giden talepte 8) teklif verilir. Canliya cikistan
--   sonraki 3 ay ucret alinmaz.
--   Asama A para hareketi ICERMEZ: ucret hesaplanir, kaydedilir, kontenjan
--   uygulanir, teklifin musterice goruldugu kaydedilir. Tahsilat (bakiye,
--   ayirma, kesim, iade) Asama B'dir. Tasarim: docs/envanter/59.
--
-- NE DEGISIR
--   - offer_fee_settings (tek satir), offer_fee_bands (alti kademe),
--     category_reference_amounts (yonetici gecersiz kilmasi), offer_fees
--     (saglayici x is basina tek satir).
--   - quotes.quote_request_id (teklifin yanitladigi Teklif Topla talebi;
--     uygulama yazar, veritabani dogrular) ve quotes.first_viewed_at.
--   - trg_tu_teklif_once / trg_tu_teklif (quotes): ucret kaydi ve kontenjan.
--     Kontenjan doluysa teklif eklenmez (SQLSTATE TU001).
--   - trg_tu_alici_teklif (quote_request_recipients): alici satiri ancak
--     ucret kaydi olan teklifle 'quoted' olur.
--   - RPC: teklif_ucreti_onizle, teklif_kontenjanlari, teklif_goruldu,
--     teklif_ucreti_ozeti, teklif_ucreti_ayar_guncelle,
--     kategori_referans_tutari_yaz.
--
-- NE DEGISMEZ
--   - Teklif dosyasi (proposals) ve kurumsal teklif cagrisi (rfps) bu gocun
--     disindadir; ucret dogurmaz.
--   - Goc oncesinde verilmis tekliflere ucret kaydi yazilmaz; goc oncesinde
--     'quoted' olmus alicilar kontenjanda sayilir.
--   - Mesaj suzgeci ve iletisim kapisi (Asama B'de ele alinir).
--
-- KURALLAR (ozet)
--   - Ucret, bir isin (sohbet x talep numarasi) ILK teklifinde dogar.
--     Duzeltilmis teklif yeni kayit dogurmaz.
--   - Teklifin bir Teklif Topla talebine yanit oldugu iki yolla anlasilir:
--     (a) uygulama quotes.quote_request_id yazar; (b) yazmadiysa, gonderenin
--     o musteriden acik (sent / viewed) bir talebi varsa ve musteri talepten
--     sonra o sohbete yazmadiysa en yeni acik talep. Ikisi de degilse teklif
--     DOGRUDAN tekliftir (sira 1, kontenjan yok).
--   - Sira bir kez verilir; geri cekilen teklif kontenjani bosaltmaz.
--   - free_until bos = ucretsiz donem suruyor (bitis tarihi canliya
--     cikista yazilir).
--
-- Tekrar calistirilabilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) AYARLAR (tek satir)
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.offer_fee_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  step_pct numeric(5,4) NOT NULL DEFAULT 0.15 CHECK (step_pct >= 0 AND step_pct <= 1),
  max_offers integer NOT NULL DEFAULT 5 CHECK (max_offers BETWEEN 1 AND 50),
  max_offers_wide integer NOT NULL DEFAULT 8 CHECK (max_offers_wide BETWEEN 1 AND 50),
  wide_recipient_threshold integer NOT NULL DEFAULT 20 CHECK (wide_recipient_threshold BETWEEN 1 AND 50),
  free_until timestamptz,
  welcome_free_offers integer NOT NULL DEFAULT 3 CHECK (welcome_free_offers BETWEEN 0 AND 100),
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  CONSTRAINT offer_fee_settings_genis_ust CHECK (max_offers_wide >= max_offers)
);

COMMENT ON TABLE public.offer_fee_settings IS
  'Teklif ucreti ayarlari (tek satir). free_until bos = ucretsiz donem suruyor.';
COMMENT ON COLUMN public.offer_fee_settings.step_pct IS
  'Her sonraki teklifin, ilk teklif ucretine gore artisi (0.15 = %15, dogrusal).';
COMMENT ON COLUMN public.offer_fee_settings.max_offers_wide IS
  'wide_recipient_threshold degerinden COK aliciya giden talepte teklif ust siniri.';

INSERT INTO public.offer_fee_settings (id) VALUES (true) ON CONFLICT (id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 2) KADEMELER: is tutari -> ilk teklif ucreti
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.offer_fee_bands (
  id smallint PRIMARY KEY,
  upper_amount numeric(12,2) CHECK (upper_amount IS NULL OR upper_amount > 0),
  first_offer_fee numeric(10,2) NOT NULL CHECK (first_offer_fee > 0)
);

COMMENT ON TABLE public.offer_fee_bands IS
  'Teklif ucreti kademeleri. upper_amount dahildir; bos = ust sinir yok.';

CREATE UNIQUE INDEX IF NOT EXISTS offer_fee_bands_ust_uq
  ON public.offer_fee_bands ((COALESCE(upper_amount, -1)));

INSERT INTO public.offer_fee_bands (id, upper_amount, first_offer_fee) VALUES
  (1,  10000,   50),
  (2,  25000,  100),
  (3,  50000,  200),
  (4, 100000,  400),
  (5, 250000,  750),
  (6,   NULL, 1000)
ON CONFLICT (id) DO NOTHING;

-- -----------------------------------------------------------------------------
-- 3) KATEGORI REFERANS TUTARI (yalniz yonetici gecersiz kilmasi)
--    Gecersiz kilma yoksa fn_tu_referans_tutar kategorinin teklif medyanini
--    kullanir (en az 15 is, 5 saglayici, tek saglayici payi en cok %50).
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.category_reference_amounts (
  category_id integer PRIMARY KEY REFERENCES public.service_categories(id) ON DELETE CASCADE,
  amount numeric(12,2) NOT NULL CHECK (amount > 0 AND amount <= 100000000),
  note text CHECK (note IS NULL OR char_length(note) <= 300),
  updated_at timestamptz NOT NULL DEFAULT now(),
  updated_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL
);

COMMENT ON TABLE public.category_reference_amounts IS
  'Butce bilinmeyen taleplerde ucret kademesini belirleyen tutar; yonetici yazar. Satir yoksa kategori medyani, o da yoksa en alt kademe.';

-- -----------------------------------------------------------------------------
-- 4) UCRET KAYITLARI
-- -----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.offer_fees (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('teklif_topla', 'dogrudan')),
  quote_request_id uuid REFERENCES public.quote_requests(id) ON DELETE SET NULL,
  conversation_id uuid NOT NULL REFERENCES public.conversations(id) ON DELETE CASCADE,
  request_no integer NOT NULL,
  quote_id uuid REFERENCES public.quotes(id) ON DELETE SET NULL,
  ordinal integer NOT NULL CHECK (ordinal >= 1),
  offer_cap integer,
  base_amount numeric(12,2),
  base_source text NOT NULL CHECK (base_source IN ('butce', 'referans', 'taban')),
  first_fee numeric(10,2) NOT NULL CHECK (first_fee > 0),
  fee numeric(10,2) NOT NULL CHECK (fee >= 0),
  status text NOT NULL CHECK (status IN ('golge', 'ucretsiz')),
  free_reason text CHECK (free_reason IN ('lansman', 'ilk_teklifler', 'test_hesabi')),
  created_at timestamptz NOT NULL DEFAULT now(),
  viewed_at timestamptz,
  CONSTRAINT offer_fees_dogrudan_talepsiz CHECK (kind = 'teklif_topla' OR quote_request_id IS NULL),
  CONSTRAINT offer_fees_dogrudan_sira CHECK (kind = 'teklif_topla' OR ordinal = 1),
  CONSTRAINT offer_fees_ucretsiz_neden CHECK (status <> 'ucretsiz' OR free_reason IS NOT NULL)
);

COMMENT ON TABLE public.offer_fees IS
  'Teklif ucreti kaydi: saglayici x is basina tek satir. Asama A: status golge (para hareketi yok) ya da ucretsiz.';
COMMENT ON COLUMN public.offer_fees.ordinal IS
  'Teklifin talepteki sirasi (dogrudan teklifte 1). Bir kez verilir, yeniden kullanilmaz.';
COMMENT ON COLUMN public.offer_fees.base_source IS
  'butce = musterinin paylastigi butce; referans = kategori referans tutari; taban = bilgi yok, en alt kademe.';
COMMENT ON COLUMN public.offer_fees.fee IS
  'Hesaplanan ucret (TL). Ucretsiz ve golge satirlarda da yazilir; tahsil edilmemistir.';
COMMENT ON COLUMN public.offer_fees.free_reason IS
  'lansman = ucretsiz donem; ilk_teklifler = yeni saglayicinin ucretsiz teklifleri; test_hesabi. Bos + golge = tahsil edilecekti.';

CREATE UNIQUE INDEX IF NOT EXISTS offer_fees_saglayici_talep_uq
  ON public.offer_fees (provider_id, quote_request_id) WHERE quote_request_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS offer_fees_talep_sira_uq
  ON public.offer_fees (quote_request_id, ordinal) WHERE quote_request_id IS NOT NULL;
CREATE UNIQUE INDEX IF NOT EXISTS offer_fees_dogrudan_is_uq
  ON public.offer_fees (conversation_id, request_no) WHERE kind = 'dogrudan';
CREATE INDEX IF NOT EXISTS offer_fees_saglayici_idx ON public.offer_fees (provider_id, created_at DESC);
CREATE INDEX IF NOT EXISTS offer_fees_sohbet_idx ON public.offer_fees (conversation_id, request_no);
CREATE INDEX IF NOT EXISTS offer_fees_teklif_idx ON public.offer_fees (quote_id) WHERE quote_id IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 5) QUOTES: talep bagi ve gorulme zamani
--    Uyeler bu iki sutunu GUNCELLEYEMEZ (quotes'ta yalniz status sutununun
--    UPDATE yetkisi var). Eklemede dogrulama asagidaki tetikleyicilerdedir.
-- -----------------------------------------------------------------------------
ALTER TABLE public.quotes
  ADD COLUMN IF NOT EXISTS quote_request_id uuid REFERENCES public.quote_requests(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS first_viewed_at timestamptz;

COMMENT ON COLUMN public.quotes.quote_request_id IS
  'Teklifin yanitladigi Teklif Topla talebi (uygulama yazar, fn_tu_teklif dogrular). Bos = sohbet ici teklif.';
COMMENT ON COLUMN public.quotes.first_viewed_at IS
  'Musterinin teklif tutarini uygulamada ilk gordugu an (teklif_goruldu yazar).';

CREATE INDEX IF NOT EXISTS quotes_quote_request_idx
  ON public.quotes (quote_request_id) WHERE quote_request_id IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 6) RLS VE TABLO YETKILERI
-- -----------------------------------------------------------------------------
ALTER TABLE public.offer_fee_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.offer_fee_bands ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.category_reference_amounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.offer_fees ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.offer_fee_settings FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.offer_fee_bands FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.category_reference_amounts FROM PUBLIC, anon, authenticated;
REVOKE ALL ON public.offer_fees FROM PUBLIC, anon, authenticated;

GRANT SELECT ON public.offer_fee_settings TO authenticated;
GRANT SELECT ON public.offer_fee_bands TO authenticated;
GRANT SELECT ON public.category_reference_amounts TO authenticated;
GRANT SELECT ON public.offer_fees TO authenticated;

DROP POLICY IF EXISTS offer_fee_settings_oku ON public.offer_fee_settings;
CREATE POLICY offer_fee_settings_oku ON public.offer_fee_settings
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS offer_fee_bands_oku ON public.offer_fee_bands;
CREATE POLICY offer_fee_bands_oku ON public.offer_fee_bands
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS category_reference_amounts_yonetici ON public.category_reference_amounts;
CREATE POLICY category_reference_amounts_yonetici ON public.category_reference_amounts
  FOR SELECT TO authenticated USING (public.is_admin(auth.uid()));

-- Saglayici yalniz kendi kayitlarini, yonetici hepsini okur. Musteri okuyamaz.
DROP POLICY IF EXISTS offer_fees_oku ON public.offer_fees;
CREATE POLICY offer_fees_oku ON public.offer_fees
  FOR SELECT TO authenticated
  USING (provider_id = auth.uid() OR public.is_admin(auth.uid()));

-- -----------------------------------------------------------------------------
-- 7) HESAP FONKSIYONLARI (ic kullanim; uyeler dogrudan cagiramaz)
-- -----------------------------------------------------------------------------

-- Sira ucreti: ilk ucret x (1 + adim x (sira - 1)), 5 TL'ye yuvarlanir.
-- Icteki yuvarlama kusurat hatasini giderir (57,4999 -> 57,50 -> 60).
CREATE OR REPLACE FUNCTION public.fn_tu_ucret(p_ilk numeric, p_sira integer, p_adim numeric)
RETURNS numeric
LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$
  SELECT round(round(p_ilk * (1 + p_adim * (GREATEST(p_sira, 1) - 1)), 2) / 5) * 5
$$;

-- Is tutarina karsilik gelen kademenin ilk teklif ucreti. Tutar bos = en alt kademe.
CREATE OR REPLACE FUNCTION public.fn_tu_ilk_ucret(p_tutar numeric)
RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT b.first_offer_fee
    FROM public.offer_fee_bands b
   WHERE p_tutar IS NULL OR b.upper_amount IS NULL OR p_tutar <= b.upper_amount
   ORDER BY b.upper_amount NULLS LAST
   LIMIT 1
$$;

CREATE OR REPLACE FUNCTION public.fn_tu_en_az_gozlem()
RETURNS integer LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$ SELECT 15 $$;

-- Kategorinin referans tutari: yonetici yazdiysa o; yoksa son 12 ayin teklif
-- medyani (is basina son teklif; test hesaplari ve geri cekilenler haric).
-- Anonimlik esikleri R8.3 ile aynidir. Kosul saglanmiyorsa NULL.
CREATE OR REPLACE FUNCTION public.fn_tu_referans_tutar(p_kategori integer)
RETURNS numeric
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  WITH g AS (
    SELECT DISTINCT ON (q.conversation_id, q.request_no)
           q.total_amount AS tutar, c.professional_id AS saglayici
      FROM public.quotes q
      JOIN public.conversations c ON c.id = q.conversation_id
      JOIN public.profiles pr ON pr.id = c.professional_id
     WHERE pr.primary_category_id = p_kategori
       AND q.status <> 'withdrawn'
       AND q.total_amount > 0
       AND q.created_at >= now() - interval '12 months'
       AND NOT EXISTS (SELECT 1 FROM public.test_accounts t
                        WHERE t.profile_id IN (c.professional_id, c.customer_id))
     ORDER BY q.conversation_id, q.request_no, q.created_at DESC, q.id DESC
  ),
  o AS (
    SELECT count(*) AS n,
           count(DISTINCT g.saglayici) AS ns,
           percentile_cont(0.5) WITHIN GROUP (ORDER BY g.tutar) AS medyan
      FROM g
  ),
  p AS (
    SELECT COALESCE(max(x.adet), 0) AS en_cok
      FROM (SELECT count(*) AS adet FROM g GROUP BY g.saglayici) x
  )
  SELECT COALESCE(
    (SELECT r.amount FROM public.category_reference_amounts r WHERE r.category_id = p_kategori),
    (SELECT CASE WHEN o.n >= public.fn_tu_en_az_gozlem()
                  AND o.ns >= public.fn_r83_en_az_saglayici()
                  AND p.en_cok::numeric / o.n <= public.fn_r83_en_cok_pay()
                 THEN round(o.medyan::numeric, 2) END
       FROM o, p)
  )
$$;

-- Is tutari ve kaynagi.
--   Talep: butce paylasildiysa aralik ortasi (tek rakam varsa o rakam).
--   Dogrudan: sohbetin butce araliginin ortasi (50 bin ustu icin 50.001).
--   Yoksa kategori referansi; o da yoksa tutar bos, kaynak 'taban'.
-- share_budget = false iken butce HIC okunmaz: ucret butceyi ele vermez.
CREATE OR REPLACE FUNCTION public.fn_tu_is_tutari(
  p_talep uuid, p_sohbet uuid, OUT tutar numeric, OUT kaynak text)
RETURNS record
LANGUAGE plpgsql STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_min numeric;
  v_max numeric;
  v_paylas boolean;
  v_kategori integer;
  v_aralik text;
BEGIN
  IF p_talep IS NOT NULL THEN
    SELECT q.budget_min, q.budget_max, q.share_budget, q.category_id
      INTO v_min, v_max, v_paylas, v_kategori
      FROM public.quote_requests q WHERE q.id = p_talep;
    IF v_paylas THEN
      tutar := CASE WHEN v_min IS NOT NULL AND v_max IS NOT NULL THEN round((v_min + v_max) / 2, 2)
                    ELSE COALESCE(v_max, v_min) END;
    END IF;
  ELSIF p_sohbet IS NOT NULL THEN
    SELECT c.budget_range, pr.primary_category_id
      INTO v_aralik, v_kategori
      FROM public.conversations c
      JOIN public.profiles pr ON pr.id = c.professional_id
     WHERE c.id = p_sohbet;
    tutar := CASE v_aralik
               WHEN 'under_5k' THEN 2500
               WHEN '5k_15k'   THEN 10000
               WHEN '15k_30k'  THEN 22500
               WHEN '30k_50k'  THEN 40000
               WHEN 'over_50k' THEN 50001
             END;
  END IF;

  IF tutar IS NOT NULL AND tutar > 0 THEN
    kaynak := 'butce';
    RETURN;
  END IF;

  tutar := public.fn_tu_referans_tutar(v_kategori);
  kaynak := CASE WHEN tutar IS NULL THEN 'taban' ELSE 'referans' END;
END;
$$;

-- Talebin kontenjani: verilen teklif, ust sinir, verilmis en buyuk sira.
-- Verilen = ucret kaydi olanlar + goc oncesinde 'quoted' olmus alicilar.
-- Ayar satiri yoksa ust sinir 5 sayilir (teklif akisi ayar eksigi yuzunden durmaz).
CREATE OR REPLACE FUNCTION public.fn_tu_kontenjan(
  p_talep uuid, OUT verilen integer, OUT ust_sinir integer, OUT son_sira integer)
RETURNS record
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT
    ((SELECT count(*) FROM public.offer_fees f WHERE f.quote_request_id = p_talep)
     + (SELECT count(*) FROM public.quote_request_recipients r
         WHERE r.request_id = p_talep AND r.status = 'quoted'
           AND NOT EXISTS (SELECT 1 FROM public.offer_fees f
                            WHERE f.quote_request_id = p_talep
                              AND f.provider_id = r.professional_id)))::integer,
    COALESCE((SELECT CASE WHEN (SELECT count(*) FROM public.quote_request_recipients r
                                 WHERE r.request_id = p_talep) > s.wide_recipient_threshold
                          THEN s.max_offers_wide ELSE s.max_offers END
                FROM public.offer_fee_settings s), 5),
    (SELECT COALESCE(max(f.ordinal), 0) FROM public.offer_fees f
      WHERE f.quote_request_id = p_talep)::integer
$$;

-- Bir teklifin ucret hesabi. p_talep bos = dogrudan teklif (sira 1).
--   durum / neden:
--     ucretsiz / test_hesabi   : saglayici ya da musteri test hesabi
--     golge    / lansman       : ucretsiz donem (free_until bos ya da gelmedi)
--     ucretsiz / ilk_teklifler : ucretsiz donemden sonra onaylanan saglayicinin
--                                ilk welcome_free_offers teklifi
--     golge    / (bos)         : tahsil edilecekti (Asama B'de 'ayrildi' olur)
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

  durum := 'golge';
  neden := NULL;
END;
$$;

-- Talep baglantisi yazilmamis bir teklifin yanitladigi talep (yoksa NULL):
-- gonderenin bu musteriden acik talebi var ve musteri talepten sonra bu
-- sohbete yazmamis. Birden cok aday varsa en yeni talep.
CREATE OR REPLACE FUNCTION public.fn_tu_talep_coz(p_saglayici uuid, p_musteri uuid, p_sohbet uuid)
RETURNS uuid
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT r.request_id
    FROM public.quote_request_recipients r
    JOIN public.quote_requests q ON q.id = r.request_id
   WHERE r.professional_id = p_saglayici
     AND q.customer_id = p_musteri
     AND q.status = 'active'
     AND r.status IN ('sent', 'viewed')
     AND NOT EXISTS (SELECT 1 FROM public.offer_fees f
                      WHERE f.provider_id = p_saglayici AND f.quote_request_id = r.request_id)
     AND NOT EXISTS (SELECT 1 FROM public.messages m
                      WHERE m.conversation_id = p_sohbet
                        AND m.message_type IN ('text', 'file')
                        AND m.sender_id <> p_saglayici
                        AND NOT public.is_assignee(p_sohbet, m.sender_id)
                        AND m.created_at > q.created_at)
   ORDER BY q.created_at DESC, q.id
   LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.fn_tu_ucret(numeric, integer, numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_ilk_ucret(numeric) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_en_az_gozlem() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_referans_tutar(integer) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_is_tutari(uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_kontenjan(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_hesap(uuid, uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_talep_coz(uuid, uuid, uuid) FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 8) TEKLIF TETIKLEYICILERI
-- -----------------------------------------------------------------------------

-- Uye teklif eklerken gorulme zamanini kendisi yazamaz.
CREATE OR REPLACE FUNCTION public.fn_tu_teklif_once()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NOT NULL THEN
    NEW.first_viewed_at := NULL;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_teklif_once ON public.quotes;
CREATE TRIGGER trg_tu_teklif_once
  BEFORE INSERT ON public.quotes
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_teklif_once();

-- Ucret kaydi ve kontenjan. AFTER INSERT: teklifin talep numarasi (request_no)
-- kesinlesmis ve satir yazilmistir; hata eklemeyi geri alir.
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

    IF EXISTS (SELECT 1 FROM public.offer_fees f
                WHERE f.provider_id = v_pro AND f.quote_request_id = v_talep) THEN
      RETURN NULL;  -- duzeltilmis teklif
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
    IF EXISTS (SELECT 1 FROM public.offer_fees f
                WHERE f.conversation_id = NEW.conversation_id AND f.request_no = NEW.request_no)
       OR EXISTS (SELECT 1 FROM public.quotes q
                   WHERE q.conversation_id = NEW.conversation_id
                     AND q.request_no = NEW.request_no AND q.id <> NEW.id) THEN
      RETURN NULL;
    END IF;
    v_talep := public.fn_tu_talep_coz(v_pro, v_musteri, NEW.conversation_id);
  END IF;

  IF v_talep IS NOT NULL THEN
    -- Ayni talebe ayni anda gelen teklifler siraya girer. NO KEY UPDATE:
    -- yabanci anahtar denetimlerinin KEY SHARE kilidiyle catismaz.
    PERFORM 1 FROM public.quote_requests q WHERE q.id = v_talep FOR NO KEY UPDATE;
    IF EXISTS (SELECT 1 FROM public.offer_fees f
                WHERE f.provider_id = v_pro AND f.quote_request_id = v_talep) THEN
      RETURN NULL;
    END IF;

    SELECT * INTO h FROM public.fn_tu_hesap(v_pro, v_musteri, v_talep, NEW.conversation_id);
    IF h.verilen >= h.ust_sinir THEN
      RAISE EXCEPTION 'Bu talep icin teklif kontenjani doldu (% / %).', h.verilen, h.ust_sinir
        USING ERRCODE = 'TU001';
    END IF;

    INSERT INTO public.offer_fees
      (provider_id, kind, quote_request_id, conversation_id, request_no, quote_id,
       ordinal, offer_cap, base_amount, base_source, first_fee, fee, status, free_reason)
    VALUES
      (v_pro, 'teklif_topla', v_talep, NEW.conversation_id, NEW.request_no, NEW.id,
       h.sira, h.ust_sinir, h.tutar, h.kaynak, h.ilk_ucret, h.ucret, h.durum, h.neden);
  ELSE
    SELECT * INTO h FROM public.fn_tu_hesap(v_pro, v_musteri, NULL, NEW.conversation_id);
    INSERT INTO public.offer_fees
      (provider_id, kind, quote_request_id, conversation_id, request_no, quote_id,
       ordinal, offer_cap, base_amount, base_source, first_fee, fee, status, free_reason)
    VALUES
      (v_pro, 'dogrudan', NULL, NEW.conversation_id, NEW.request_no, NEW.id,
       1, NULL, h.tutar, h.kaynak, h.ilk_ucret, h.ucret, h.durum, h.neden);
  END IF;

  RETURN NULL;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_teklif ON public.quotes;
CREATE TRIGGER trg_tu_teklif
  AFTER INSERT ON public.quotes
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_teklif();

-- Alici satiri ancak o talebe ucret kaydi olan teklifle 'quoted' olur.
-- (Eski bir teklifi gosterip talebi yanitlanmis saymak kontenjani dolanirdi.)
CREATE OR REPLACE FUNCTION public.fn_tu_alici_teklif()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.is_admin(v_uid) THEN
    RETURN NEW;
  END IF;
  IF NEW.status = 'quoted' AND OLD.status IS DISTINCT FROM 'quoted'
     AND NOT EXISTS (SELECT 1 FROM public.offer_fees f
                      WHERE f.provider_id = OLD.professional_id
                        AND f.quote_request_id = OLD.request_id) THEN
    RAISE EXCEPTION 'Bu talebe bagli teklif kaydi yok; once teklif gonderilmeli.'
      USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_tu_alici_teklif ON public.quote_request_recipients;
CREATE TRIGGER trg_tu_alici_teklif
  BEFORE UPDATE OF status ON public.quote_request_recipients
  FOR EACH ROW EXECUTE FUNCTION public.fn_tu_alici_teklif();

REVOKE ALL ON FUNCTION public.fn_tu_teklif_once() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_teklif() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_tu_alici_teklif() FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 9) SAGLAYICI RPC'LERI
-- -----------------------------------------------------------------------------

-- Teklif yazmadan once: sira, ucret, kontenjan, musteri hakkinda iki bilgi.
-- p_alici = Teklif Topla alici satiri; p_sohbet = sohbet ici teklif.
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

  IF v_mevcut THEN
    RETURN jsonb_build_object(
      'tur', f.kind, 'mevcut', true,
      'sira', f.ordinal, 'ucret', f.fee, 'ilk_ucret', f.first_fee,
      'tutar', f.base_amount, 'kaynak', f.base_source,
      'durum', f.status, 'neden', f.free_reason,
      'ust_sinir', f.offer_cap, 'goruldu', f.viewed_at IS NOT NULL,
      'ucretsiz_bitis', v_ucretsiz_bitis);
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
    'musteri', jsonb_build_object(
      'uye_tarihi', (SELECT pr.created_at::date FROM public.profiles pr WHERE pr.id = v_musteri),
      'tamamlanan_is', (SELECT count(*) FROM public.bookings b
                         WHERE b.customer_id = v_musteri AND b.status = 'completed')));
END;
$$;

-- Talep kartlari icin: cagiranin alicisi oldugu taleplerde verilen / ust sinir.
CREATE OR REPLACE FUNCTION public.teklif_kontenjanlari(p_talepler uuid[])
RETURNS TABLE (talep uuid, verilen integer, ust_sinir integer, kendi boolean)
LANGUAGE sql STABLE SECURITY DEFINER
SET search_path = public
AS $$
  SELECT r.request_id, k.verilen, k.ust_sinir,
         EXISTS (SELECT 1 FROM public.offer_fees f
                  WHERE f.provider_id = r.professional_id AND f.quote_request_id = r.request_id)
    FROM public.quote_request_recipients r
    CROSS JOIN LATERAL public.fn_tu_kontenjan(r.request_id) k
   WHERE auth.uid() IS NOT NULL
     AND r.professional_id = auth.uid()
     AND r.request_id = ANY (p_talepler)
$$;

-- -----------------------------------------------------------------------------
-- 10) MUSTERI RPC'SI: teklif goruldu
--     Tutarin gosterildigi her sayfa sunucu tarafinda cagirir. Yalniz sohbetin
--     musteri tarafi icin calisir; baskasinin cagrisi hicbir sey degistirmez.
--     Ayni teklif icin ikinci cagri hicbir sey degistirmez.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.teklif_goruldu(p_teklifler uuid[])
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_isaretli uuid[];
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

  -- Ucret kaydi: teklif isin ilk teklifiyse o kayit; duzeltilmis teklifse
  -- ayni isin en yeni kaydi.
  UPDATE public.offer_fees f
     SET viewed_at = now()
    FROM public.quotes q
   WHERE q.id = ANY (v_isaretli)
     AND f.viewed_at IS NULL
     AND f.id = COALESCE(
           (SELECT f1.id FROM public.offer_fees f1 WHERE f1.quote_id = q.id LIMIT 1),
           (SELECT f2.id FROM public.offer_fees f2
             WHERE f2.conversation_id = q.conversation_id AND f2.request_no = q.request_no
             ORDER BY f2.created_at DESC, f2.id LIMIT 1));

  RETURN cardinality(v_isaretli);
END;
$$;

-- -----------------------------------------------------------------------------
-- 11) YONETICI RPC'LERI
-- -----------------------------------------------------------------------------

-- Ayar guncelleme. Yalniz verilen anahtarlar degisir; free_until null olabilir.
CREATE OR REPLACE FUNCTION public.teklif_ucreti_ayar_guncelle(p_ayar jsonb)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_izinli text[] := ARRAY['step_pct', 'max_offers', 'max_offers_wide',
                           'wide_recipient_threshold', 'free_until', 'welcome_free_offers'];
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

-- Kategori referans tutari: yaz ya da (p_tutar bos ise) kaldir.
CREATE OR REPLACE FUNCTION public.kategori_referans_tutari_yaz(
  p_kategori integer, p_tutar numeric, p_not text DEFAULT NULL)
RETURNS numeric
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_once numeric;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin(v_uid) THEN
    RAISE EXCEPTION 'yetkisiz erisim: kategori_referans_tutari_yaz icin admin gerekir'
      USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.service_categories sc WHERE sc.id = p_kategori) THEN
    RAISE EXCEPTION 'kategori bulunamadi' USING ERRCODE = 'no_data_found';
  END IF;

  SELECT r.amount INTO v_once FROM public.category_reference_amounts r WHERE r.category_id = p_kategori;

  IF p_tutar IS NULL THEN
    DELETE FROM public.category_reference_amounts r WHERE r.category_id = p_kategori;
  ELSE
    INSERT INTO public.category_reference_amounts (category_id, amount, note, updated_at, updated_by)
    VALUES (p_kategori, p_tutar, NULLIF(btrim(p_not), ''), now(), v_uid)
    ON CONFLICT (category_id) DO UPDATE
      SET amount = EXCLUDED.amount, note = EXCLUDED.note,
          updated_at = EXCLUDED.updated_at, updated_by = EXCLUDED.updated_by;
  END IF;

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (v_uid, 'category_reference_amount_set', 'service_category', NULL,
          'kategori ' || p_kategori || ': ' || COALESCE(v_once::text, 'yok') || ' -> ' || COALESCE(p_tutar::text, 'yok'));

  RETURN public.fn_tu_referans_tutar(p_kategori);
END;
$$;

-- Yonetici ozeti: son p_gun gunun ucret kayitlari. Test hesaplari ayri sayilir.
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
      'dolu', (SELECT count(*) FROM t WHERE t.adet >= t.ust))
  ) INTO v;

  RETURN v;
END;
$$;

REVOKE ALL ON FUNCTION public.teklif_ucreti_onizle(uuid, uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_kontenjanlari(uuid[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_goruldu(uuid[]) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_ucreti_ayar_guncelle(jsonb) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.kategori_referans_tutari_yaz(integer, numeric, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.teklif_ucreti_ozeti(integer) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.teklif_ucreti_onizle(uuid, uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_kontenjanlari(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_goruldu(uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_ayar_guncelle(jsonb) TO authenticated;
GRANT EXECUTE ON FUNCTION public.kategori_referans_tutari_yaz(integer, numeric, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.teklif_ucreti_ozeti(integer) TO authenticated;
