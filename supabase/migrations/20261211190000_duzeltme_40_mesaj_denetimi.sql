-- =============================================================================
-- DUZELTME 40 - Mesaj denetimi (Tur 5 paket 40-A)
--
-- Kaynak: Fahri'nin oneri belgesi madde 12 ve Word yaniti 7 (5 Aralik):
--   1. Sohbete "Bu mesaji sikayet et" dugmesi; sikayet yonetici kuyruguna duser.
--   2. Gonderim aninda otomatik tarama (kufur, tehdit, iletisim bilgisi);
--      isaretlenen mesaj yonetici kuyruguna duser, KARARI INSAN verir.
--
-- BUGUNKU DURUM
--   * `reports` yalniz ilan / profil / yorum hedefi tasiyor; mesaj sikayet
--     edilemiyor.
--   * Yonetici `messages` satirlarini OKUYAMAZ (RLS: yalniz sohbetin taraflari).
--     Bu KORUNUR: yonetici sohbeti acamaz, yalniz sikayet edilen / isaretlenen
--     mesajin KOPYASINI (`reports.snapshot`) gorur.
--   * Telefon / IBAN / e-posta uygulama katmaninda gonderimde ENGELLENIYOR
--     (`app/lib/message-validation.ts`); kufur / tehdit taramasi yok.
--
-- BU GOC
--   1. `reports`: hedef turu `message`, `source` ('user' | 'auto'), `snapshot`
--      (mesajin sikayet anindaki kopyasi). Otomatik isarette sikayet eden yok
--      (`reporter_id` NULL).
--   2. `reports_insert_own` daraltildi: uye dogrudan YALNIZ kendi adina, bekleyen
--      durumda, kopyasiz ve mesaj DISI sikayet ekleyebilir. Mesaj sikayeti
--      yalniz RPC ile (kopya gercek mesajdan alinir; uydurulamaz). Eski politika
--      `status`, `admin_note`, `resolved_*` alanlarinin da uye tarafindan
--      doldurulmasina izin veriyordu.
--   3. `fn_duz40_mesaj_sikayet(mesaj, neden, aciklama)`: cagiran mesaji
--      OKUYABILIYORSA (messages SELECT politikalariyla ayni kural) ve mesaj
--      kendisinin degilse sikayet acar.
--   4. `moderation_terms`: tarama sozlugu (yalniz yonetici okur / yazar).
--   5. `fn_duz40_metin_tara(metin)`: sozluk + uc desen (e-posta, cep telefonu,
--      IBAN). Kimseye EXECUTE verilmez (sozlugu deneme yoluyla cikarmak icin
--      kullanilamasin); yalniz tetikleyici cagirir.
--   6. `trg_duz40_mesaj_tara` (AFTER INSERT ON messages): eslesme varsa
--      `source = 'auto'` sikayet satiri acar. MESAJI ENGELLEMEZ, gonderene bir
--      sey gostermez; tarama hatasi mesaj gonderimini DUSURMEZ.
--      "iletisim" kategorisi, sohbette onayli / tamamlanmis rezervasyon varsa
--      ISARETLENMEZ (anlasmadan sonra iletisim paylasimi serbest).
--
-- Mesaj icerigi platform DISINA cikmaz: tarama veritabaninda, kural tabanli.
-- Kontrol: docs/envanter/asama42 (yapi), asama42b (davranis, yalniz dal).
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1) reports: mesaj hedefi, kaynak, kopya
-- ---------------------------------------------------------------------------
ALTER TABLE public.reports DROP CONSTRAINT IF EXISTS reports_target_type_check;
ALTER TABLE public.reports ADD CONSTRAINT reports_target_type_check
  CHECK (target_type = ANY (ARRAY['listing'::text, 'profile'::text, 'review'::text, 'message'::text]));

ALTER TABLE public.reports ALTER COLUMN reporter_id DROP NOT NULL;

ALTER TABLE public.reports ADD COLUMN IF NOT EXISTS source text NOT NULL DEFAULT 'user';
ALTER TABLE public.reports ADD COLUMN IF NOT EXISTS snapshot jsonb;

ALTER TABLE public.reports DROP CONSTRAINT IF EXISTS reports_source_check;
ALTER TABLE public.reports ADD CONSTRAINT reports_source_check
  CHECK (source = ANY (ARRAY['user'::text, 'auto'::text]));

-- Kullanici sikayetinde sikayet eden ZORUNLU; otomatik isarette YOK.
ALTER TABLE public.reports DROP CONSTRAINT IF EXISTS reports_kaynak_tutarli;
ALTER TABLE public.reports ADD CONSTRAINT reports_kaynak_tutarli
  CHECK ((source = 'user' AND reporter_id IS NOT NULL)
      OR (source = 'auto' AND reporter_id IS NULL));

-- Mesaj sikayeti kopyasiz olmaz; diger hedeflerde kopya tutulmaz.
ALTER TABLE public.reports DROP CONSTRAINT IF EXISTS reports_mesaj_kopyasi;
ALTER TABLE public.reports ADD CONSTRAINT reports_mesaj_kopyasi
  CHECK ((target_type = 'message') = (snapshot IS NOT NULL));

-- Otomatik isaret bir mesaj icin en fazla bir kez.
CREATE UNIQUE INDEX IF NOT EXISTS reports_auto_target_uniq
  ON public.reports (target_type, target_id)
  WHERE source = 'auto';

COMMENT ON COLUMN public.reports.source IS
  'user = uye sikayeti, auto = gonderim anindaki otomatik tarama (Duzeltme 40)';
COMMENT ON COLUMN public.reports.snapshot IS
  'Mesaj sikayetinde mesajin o anki kopyasi (govde, gonderen, sohbet, tarih; otomatikte kategoriler / terimler). Yonetici sohbeti okuyamaz, yalniz bunu gorur.';

-- ---------------------------------------------------------------------------
-- 2) Uyenin dogrudan ekleyebildigi sikayet daraltilir
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "reports_insert_own" ON public.reports;
CREATE POLICY "reports_insert_own"
  ON public.reports
  FOR INSERT
  TO authenticated
  WITH CHECK (
    auth.uid() = reporter_id
    AND source = 'user'
    AND target_type <> 'message'
    AND snapshot IS NULL
    AND status = 'pending'
    AND resolved_by IS NULL
    AND resolved_at IS NULL
    AND admin_note IS NULL
  );

-- ---------------------------------------------------------------------------
-- 3) Mesaj sikayeti (RPC)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz40_mesaj_sikayet(
  p_mesaj uuid,
  p_neden text,
  p_aciklama text DEFAULT NULL
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ben uuid := auth.uid();
  v_m record;
  v_aciklama text := NULLIF(btrim(COALESCE(p_aciklama, '')), '');
  v_id uuid;
BEGIN
  IF v_ben IS NULL THEN
    RAISE EXCEPTION 'giris gerekli' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM public.profiles p
              WHERE p.id = v_ben AND p.suspended_at IS NOT NULL) THEN
    RAISE EXCEPTION 'hesap askida' USING ERRCODE = '42501';
  END IF;
  IF p_neden IS NULL
     OR p_neden NOT IN ('spam', 'inappropriate', 'fake', 'harassment', 'other') THEN
    RAISE EXCEPTION 'gecersiz neden' USING ERRCODE = '22023';
  END IF;
  IF v_aciklama IS NOT NULL AND length(v_aciklama) > 1000 THEN
    RAISE EXCEPTION 'aciklama cok uzun' USING ERRCODE = '22023';
  END IF;

  -- Kapi: `messages` SELECT politikalariyla AYNI kural (taraf, atanan
  -- profesyonel, kurum uyesi). Gormedigi mesaj "yok" gibi davranir.
  SELECT m.id, m.conversation_id, m.sender_id, m.body, m.message_type,
         m.created_at, m.attachment_name
    INTO v_m
    FROM public.messages m
    JOIN public.conversations c ON c.id = m.conversation_id
   WHERE m.id = p_mesaj
     AND (c.customer_id = v_ben
          OR c.professional_id = v_ben
          OR public.is_assignee(c.id, v_ben)
          OR public.is_business_member(c.customer_id));
  IF NOT FOUND THEN
    RAISE EXCEPTION 'mesaj bulunamadi' USING ERRCODE = 'P0002';
  END IF;
  IF v_m.sender_id = v_ben THEN
    RAISE EXCEPTION 'kendi mesaji sikayet edilemez' USING ERRCODE = '22023';
  END IF;
  IF v_m.message_type::text NOT IN ('text', 'file') THEN
    RAISE EXCEPTION 'bu mesaj turu sikayet edilemez' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.reports
    (reporter_id, target_type, target_id, reason, details, source, snapshot)
  VALUES
    (v_ben, 'message', v_m.id, p_neden, v_aciklama, 'user',
     jsonb_build_object(
       'govde', left(v_m.body, 2000),
       'gonderen', v_m.sender_id,
       'sohbet', v_m.conversation_id,
       'tarih', v_m.created_at,
       'tur', v_m.message_type::text,
       'ek_adi', v_m.attachment_name))
  RETURNING id INTO v_id;

  RETURN v_id;
END $$;

REVOKE ALL ON FUNCTION public.fn_duz40_mesaj_sikayet(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_duz40_mesaj_sikayet(uuid, text, text) TO authenticated;

-- ---------------------------------------------------------------------------
-- 4) Tarama sozlugu
--    term   : `tr_katla` ile katlanmis hali (kucuk harf, Turkce harfler ASCII)
--    match  : tam   = sozcuk aynen bu
--             kok   = sozcuk bununla BASLAR
--             ifade = metinde bu soz obegi geciyor (son sozcuk devam edebilir)
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.moderation_terms (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  term text NOT NULL,
  match text NOT NULL,
  category text NOT NULL,
  is_active boolean NOT NULL DEFAULT true,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT moderation_terms_match_check
    CHECK (match = ANY (ARRAY['tam'::text, 'kok'::text, 'ifade'::text])),
  CONSTRAINT moderation_terms_category_check
    CHECK (category = ANY (ARRAY['kufur'::text, 'tehdit'::text, 'iletisim'::text])),
  CONSTRAINT moderation_terms_term_check
    CHECK (term ~ '^[a-z0-9][a-z0-9 .]*$' AND length(term) BETWEEN 2 AND 60),
  CONSTRAINT moderation_terms_uniq UNIQUE (term, match)
);

ALTER TABLE public.moderation_terms ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.moderation_terms FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.moderation_terms TO authenticated;

DROP POLICY IF EXISTS "moderation_terms_admin" ON public.moderation_terms;
CREATE POLICY "moderation_terms_admin"
  ON public.moderation_terms
  FOR ALL
  TO authenticated
  USING (public.is_admin(auth.uid()))
  WITH CHECK (public.is_admin(auth.uid()));

INSERT INTO public.moderation_terms (term, match, category) VALUES
  -- kufur / hakaret
  ('orospu', 'kok', 'kufur'),
  ('orosbu', 'kok', 'kufur'),
  ('pezevenk', 'kok', 'kufur'),
  ('kahpe', 'kok', 'kufur'),
  ('kaltak', 'kok', 'kufur'),
  ('surtuk', 'kok', 'kufur'),
  ('yavsak', 'kok', 'kufur'),
  ('serefsiz', 'kok', 'kufur'),
  ('haysiyetsiz', 'kok', 'kufur'),
  ('namussuz', 'kok', 'kufur'),
  ('gerizekali', 'kok', 'kufur'),
  ('geri zekali', 'ifade', 'kufur'),
  ('dangalak', 'kok', 'kufur'),
  ('embesil', 'kok', 'kufur'),
  ('andaval', 'kok', 'kufur'),
  ('terbiyesiz', 'kok', 'kufur'),
  ('ahlaksiz', 'kok', 'kufur'),
  ('sapik', 'kok', 'kufur'),
  ('siktir', 'kok', 'kufur'),
  ('sikeyim', 'kok', 'kufur'),
  ('sikerim', 'kok', 'kufur'),
  ('sikicem', 'kok', 'kufur'),
  ('amk', 'tam', 'kufur'),
  ('aq', 'tam', 'kufur'),
  ('amina', 'kok', 'kufur'),
  ('amcik', 'kok', 'kufur'),
  ('yarrak', 'kok', 'kufur'),
  ('yarak', 'kok', 'kufur'),
  ('gotveren', 'kok', 'kufur'),
  ('gotlek', 'kok', 'kufur'),
  ('ibne', 'kok', 'kufur'),
  ('pust', 'tam', 'kufur'),
  ('pustluk', 'kok', 'kufur'),
  ('pic', 'tam', 'kufur'),
  ('pic kurusu', 'ifade', 'kufur'),
  ('salak', 'tam', 'kufur'),
  ('aptal', 'tam', 'kufur'),
  ('ahmak', 'tam', 'kufur'),
  ('allah belani', 'ifade', 'kufur'),
  ('fuck', 'kok', 'kufur'),
  ('motherfuck', 'kok', 'kufur'),
  ('bitch', 'tam', 'kufur'),
  ('asshole', 'tam', 'kufur'),
  -- tehdit
  ('seni oldur', 'ifade', 'tehdit'),
  ('oldururum', 'kok', 'tehdit'),
  ('oldurecegim', 'kok', 'tehdit'),
  ('gebertir', 'kok', 'tehdit'),
  ('geberteceg', 'kok', 'tehdit'),
  ('seni bulurum', 'ifade', 'tehdit'),
  ('evini biliyorum', 'ifade', 'tehdit'),
  ('adresini biliyorum', 'ifade', 'tehdit'),
  ('kafani kirar', 'ifade', 'tehdit'),
  ('agzini burnunu', 'ifade', 'tehdit'),
  ('seni mahveder', 'ifade', 'tehdit'),
  -- platform disina cekme (telefon / e-posta / IBAN ayrica desenle aranir)
  ('whatsapp', 'kok', 'iletisim'),
  ('watsap', 'kok', 'iletisim'),
  ('wa.me', 'kok', 'iletisim'),
  ('telegram', 'kok', 'iletisim'),
  ('t.me', 'tam', 'iletisim'),
  ('numarami', 'kok', 'iletisim'),
  ('numarani', 'kok', 'iletisim'),
  ('sifir bes', 'ifade', 'iletisim')
ON CONFLICT (term, match) DO NOTHING;

-- ---------------------------------------------------------------------------
-- 5) Metin taramasi
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz40_metin_tara(p_metin text)
RETURNS TABLE (kategori text, terim text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  WITH g AS (
    SELECT public.tr_katla(COALESCE(p_metin, '')) AS katli
  ),
  n AS (
    SELECT g.katli,
           -- soz obegi eslesmesi: yalniz harf / rakam, tek bosluk
           ' ' || btrim(regexp_replace(g.katli, '[^a-z0-9]+', ' ', 'g')) || ' ' AS duz,
           -- "wa.me" gibi noktali sozcukler icin
           btrim(regexp_replace(g.katli, '[^a-z0-9.]+', ' ', 'g')) AS noktali
      FROM g
  ),
  tok AS (
    SELECT DISTINCT btrim(x.k, '.') AS k
      FROM n,
           unnest(string_to_array(n.noktali, ' ') || string_to_array(btrim(n.duz), ' ')) AS x(k)
     WHERE btrim(x.k, '.') <> ''
  )
  SELECT t.category, t.term
    FROM public.moderation_terms t, n
   WHERE t.is_active
     AND ((t.match = 'tam' AND EXISTS (SELECT 1 FROM tok WHERE tok.k = t.term))
       OR (t.match = 'kok' AND EXISTS (SELECT 1 FROM tok
                                        WHERE left(tok.k, length(t.term)) = t.term))
       OR (t.match = 'ifade' AND position(' ' || t.term IN n.duz) > 0))
  UNION
  SELECT 'iletisim', 'e-posta' FROM n
   WHERE n.katli ~ '[a-z0-9._%+-]+ {0,3}@ {0,3}[a-z0-9.-]+ {0,2}\. {0,2}[a-z]{2,}'
  UNION
  SELECT 'iletisim', 'telefon' FROM n
   WHERE n.katli ~ '(^|[^0-9])(\+?90|0)?[ .()-]*5[0-9]{2}[ .()-]*[0-9]{3}[ .-]*[0-9]{2}[ .-]*[0-9]{2}([^0-9]|$)'
  UNION
  SELECT 'iletisim', 'iban' FROM n
   WHERE n.katli ~ 'tr ?[0-9]{2}( ?[0-9]){20,24}'
$$;

REVOKE ALL ON FUNCTION public.fn_duz40_metin_tara(text) FROM PUBLIC, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 6) Gonderim anindaki tarama
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz40_mesaj_tara()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_kat text[];
  v_terim text[];
BEGIN
  -- Sistem ve teklif mesajlari taranmaz (govdeyi platform yazar).
  IF NEW.message_type::text NOT IN ('text', 'file')
     OR NEW.body IS NULL OR btrim(NEW.body) = '' THEN
    RETURN NEW;
  END IF;

  BEGIN
    SELECT array_agg(DISTINCT x.kategori ORDER BY x.kategori),
           array_agg(DISTINCT x.terim ORDER BY x.terim)
      INTO v_kat, v_terim
      FROM public.fn_duz40_metin_tara(NEW.body) x
     WHERE x.kategori <> 'iletisim'
        -- Anlasma saglandiktan sonra iletisim paylasimi isaretlenmez.
        OR NOT EXISTS (SELECT 1 FROM public.bookings b
                        WHERE b.conversation_id = NEW.conversation_id
                          AND b.status::text IN ('confirmed', 'completed'));

    IF v_kat IS NOT NULL THEN
      INSERT INTO public.reports
        (reporter_id, target_type, target_id, reason, source, snapshot)
      VALUES
        (NULL, 'message', NEW.id,
         CASE WHEN v_kat && ARRAY['kufur', 'tehdit'] THEN 'harassment' ELSE 'other' END,
         'auto',
         jsonb_build_object(
           'govde', left(NEW.body, 2000),
           'gonderen', NEW.sender_id,
           'sohbet', NEW.conversation_id,
           'tarih', NEW.created_at,
           'tur', NEW.message_type::text,
           'ek_adi', NEW.attachment_name,
           'kategoriler', to_jsonb(v_kat),
           'terimler', to_jsonb(v_terim)))
      ON CONFLICT DO NOTHING;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    -- Tarama mesaj gonderimini ASLA dusurmez.
    RAISE WARNING '[duz40] mesaj taramasi atlandi: %', SQLERRM;
  END;

  RETURN NEW;
END $$;

REVOKE ALL ON FUNCTION public.fn_duz40_mesaj_tara() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_duz40_mesaj_tara ON public.messages;
CREATE TRIGGER trg_duz40_mesaj_tara
  AFTER INSERT ON public.messages
  FOR EACH ROW
  EXECUTE FUNCTION public.fn_duz40_mesaj_tara();
