-- =============================================================================
-- ASAMA 53b - Teklif ucreti Asama A DAVRANIS testi - YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu (hepsi islem icinde kurulur)
--   Musteriler: m (...040001), m2 (...040002), m3 (...040003, test musterisi).
--   Saglayicilar: bu uc musteriyle sohbeti ve talebi olmayan, yayindaki 26
--   profesyonel (sag 1 - 26). Kategori: islem icinde acilan bos bir kategori
--   (referans tutari yok).
--   Talepler m'den: t1 (butce 30-50 bin, 7 alici), t2 ve t5 (butce gizli),
--   t3 (yalniz ust sinir), t4 (22 alici), t18 (20 alici), t7 / t8 (musteri
--   sohbete talepten sonra / once yazmis), t9 - t17 durum ve dogrulama.
--   Teklifler saglayici kimligiyle, alici satiri ve sohbet kurali gercek
--   akistaki gibi eklenir.
--
-- Sonuc tablosunda hepsi GECTI olmali (101 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regclass('public.offer_fees') IS NULL
     OR to_regprocedure('public.teklif_goruldu(uuid[])') IS NULL THEN
    RAISE EXCEPTION 'Teklif ucreti Asama A gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid, metin text) ON COMMIT DROP;
GRANT ALL ON fx TO anon, authenticated;
CREATE TEMP TABLE sag (n int PRIMARY KEY, id uuid) ON COMMIT DROP;
GRANT ALL ON sag TO anon, authenticated;

CREATE FUNCTION pg_temp.kimlik(p uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p IS NULL THEN
    EXECUTE 'RESET ROLE';
    PERFORM set_config('request.jwt.claims', '', true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
  ELSE
    PERFORM set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', p::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
  END IF;
END $f$;

CREATE FUNCTION pg_temp.anonim() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  EXECUTE 'SET LOCAL ROLE anon';
END $f$;

CREATE FUNCTION pg_temp.fx(p text) RETURNS uuid LANGUAGE sql AS $f$ SELECT id FROM fx WHERE ad = p $f$;
CREATE FUNCTION pg_temp.fxm(p text) RETURNS text LANGUAGE sql AS $f$ SELECT metin FROM fx WHERE ad = p $f$;
CREATE FUNCTION pg_temp.s(p int) RETURNS uuid LANGUAGE sql AS $f$ SELECT id FROM sag WHERE n = p $f$;

-- Bakan (NULL = girissiz) verilen komutu calistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql;
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakan (NULL = girissiz) verilen tek degerli sorgunun sonucunu okur.
CREATE FUNCTION pg_temp.sayi(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN COALESCE(v, '-');
END $f$;

-- Sistem: musteri x saglayici sohbeti (yoksa acar).
CREATE FUNCTION pg_temp.sohbet(p_musteri uuid, p_pro uuid, p_aralik text DEFAULT NULL) RETURNS uuid
LANGUAGE plpgsql AS $f$
DECLARE
  v uuid;
BEGIN
  SELECT c.id INTO v FROM public.conversations c
   WHERE c.customer_id = p_musteri AND c.professional_id = p_pro;
  IF v IS NULL THEN
    INSERT INTO public.conversations (customer_id, professional_id, budget_range)
    VALUES (p_musteri, p_pro, p_aralik) RETURNING id INTO v;
  END IF;
  RETURN v;
END $f$;

-- Sistem: m'den talep; alicilar sag numaralariyla. Talep p_saat saat once acilmis sayilir.
CREATE FUNCTION pg_temp.talep(p_ad text, p_musteri uuid, p_min numeric, p_max numeric,
                              p_paylas boolean, p_alicilar int[], p_saat int DEFAULT 2) RETURNS uuid
LANGUAGE plpgsql AS $f$
DECLARE
  v uuid;
BEGIN
  INSERT INTO public.quote_requests (customer_id, category_id, budget_min, budget_max, share_budget,
                                     recipient_count, created_at)
  VALUES (p_musteri, pg_temp.fxm('kat0')::int, p_min, p_max, p_paylas,
          cardinality(p_alicilar), now() - make_interval(hours => p_saat))
  RETURNING id INTO v;
  INSERT INTO public.quote_request_recipients (request_id, professional_id)
  SELECT v, g.id FROM sag g WHERE g.n = ANY (p_alicilar);
  INSERT INTO fx VALUES (p_ad, v, NULL);
  RETURN v;
END $f$;

-- Saglayici kimligiyle teklif ekler (p_talep bos = talep bagi yazilmaz).
-- Basariliysa teklifin kimligi fx'e p_ad ile yazilir.
CREATE FUNCTION pg_temp.teklif(p_ad text, p_pro uuid, p_sohbet uuid, p_talep uuid, p_tutar numeric) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid := gen_random_uuid();
  v text;
BEGIN
  v := pg_temp.dene(p_pro, format(
    'INSERT INTO public.quotes (id, conversation_id, sender_id, total_amount, services_description, expires_at, quote_request_id)
     VALUES (%L, %L, %L, %s, %L, now() + interval ''3 days'', %L)',
    v_id, p_sohbet, p_pro, p_tutar, 'Asama 53b test teklifi', p_talep));
  IF v = 'OK' AND p_ad IS NOT NULL THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL)
    ON CONFLICT (ad) DO UPDATE SET id = EXCLUDED.id;
  END IF;
  RETURN v;
END $f$;

-- Saglayici kimligiyle alici satirini 'quoted' yapar; sonuc satirin son durumudur.
CREATE FUNCTION pg_temp.yanitla(p_pro uuid, p_talep uuid, p_sohbet uuid) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  v := pg_temp.dene(p_pro, format(
    'UPDATE public.quote_request_recipients SET status = ''quoted'', conversation_id = %L, responded_at = now()
      WHERE request_id = %L AND professional_id = %L', p_sohbet, p_talep, p_pro));
  RETURN v || ' ' || (SELECT r.status::text FROM public.quote_request_recipients r
                       WHERE r.request_id = p_talep AND r.professional_id = p_pro);
END $f$;

-- Sistem: ucret kaydinin ozeti.
CREATE FUNCTION pg_temp.ozet(f public.offer_fees) RETURNS text LANGUAGE sql AS $f$
  SELECT concat_ws('|', f.kind, f.ordinal::text, f.fee::int::text, COALESCE(f.base_amount::int::text, '-'),
                   f.base_source, f.status, COALESCE(f.free_reason, '-'), COALESCE(f.offer_cap::text, '-'))
$f$;
CREATE FUNCTION pg_temp.kayit(p_pro uuid, p_talep uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT pg_temp.ozet(f) FROM public.offer_fees f
                    WHERE f.provider_id = p_pro AND f.quote_request_id = p_talep), 'yok')
$f$;
CREATE FUNCTION pg_temp.kayit_sohbet(p_sohbet uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT string_agg(pg_temp.ozet(f), ' ; ' ORDER BY f.kind, f.ordinal)
                     FROM public.offer_fees f WHERE f.conversation_id = p_sohbet), 'yok')
$f$;
CREATE FUNCTION pg_temp.alici(p_talep uuid, p_pro uuid) RETURNS uuid LANGUAGE sql AS $f$
  SELECT r.id FROM public.quote_request_recipients r WHERE r.request_id = p_talep AND r.professional_id = p_pro
$f$;

-- Saglayici kimligiyle onizleme; tek satir ozet ya da SQLSTATE.
CREATE FUNCTION pg_temp.onizle(p_bakan uuid, p_alici uuid, p_sohbet uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  j jsonb;
  v text;
BEGIN
  PERFORM pg_temp.kimlik(p_bakan);
  BEGIN
    j := public.teklif_ucreti_onizle(p_alici, p_sohbet);
    v := concat_ws('|', j ->> 'tur', j ->> 'mevcut', COALESCE(j ->> 'sira', '-'),
                   COALESCE((j ->> 'ucret')::numeric::int::text, '-'),
                   COALESCE((j ->> 'tutar')::numeric::int::text, '-'),
                   COALESCE(j ->> 'kaynak', '-'), COALESCE(j ->> 'durum', '-'), COALESCE(j ->> 'neden', '-'),
                   COALESCE(j ->> 'verilen', '-'), COALESCE(j ->> 'ust_sinir', '-'),
                   COALESCE(j ->> 'kalan', '-'), COALESCE(j ->> 'dolu', '-'));
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Sistem sayimi: son 30 gunun test disi kayitlari (kayit, ucret, gorulen, dogrudan).
CREATE FUNCTION pg_temp.sistem_sayimi() RETURNS int[] LANGUAGE sql AS $f$
  SELECT ARRAY[count(*)::int, COALESCE(sum(f.fee), 0)::int, count(f.viewed_at)::int,
               count(*) FILTER (WHERE f.kind = 'dogrudan')::int]
    FROM public.offer_fees f
   WHERE f.created_at >= now() - interval '30 days'
     AND f.free_reason IS DISTINCT FROM 'test_hesabi'
$f$;

-- Yonetici ozeti (yonetici kimligiyle).
CREATE FUNCTION pg_temp.yonetici_ozeti() RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE
  j jsonb;
BEGIN
  PERFORM pg_temp.kimlik('5a4e0000-0000-4000-8000-000000090001');
  j := public.teklif_ucreti_ozeti(30);
  PERFORM pg_temp.kimlik(NULL);
  RETURN j;
END $f$;

-- ================================================================ KURGU
DO $$
DECLARE
  v_kat int;
BEGIN
  INSERT INTO fx VALUES
    ('admin',       '5a4e0000-0000-4000-8000-000000090001', NULL),
    ('m',           '5a4e0000-0000-4000-8000-000000040001', NULL),
    ('m2',          '5a4e0000-0000-4000-8000-000000040002', NULL),
    ('m3',          '5a4e0000-0000-4000-8000-000000040003', NULL),
    ('kurum',       '5a4e0000-0000-4000-8000-000000030003', NULL),
    ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003', NULL);

  IF EXISTS (SELECT 1 FROM public.test_accounts t
              WHERE t.profile_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3'))) THEN
    RAISE EXCEPTION 'kurgu: musteri hesaplarindan biri test hesabi olarak isaretli';
  END IF;

  INSERT INTO sag
  SELECT row_number() OVER (ORDER BY p.id), p.id
    FROM public.profiles p
    JOIN public.providers v ON v.id = p.id
   WHERE p.role = 'professional' AND p.is_published AND v.approval_status = 'approved'
     AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.professional_id = p.id
                        AND c.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3')))
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                      JOIN public.quote_requests q ON q.id = r.request_id
                     WHERE r.professional_id = p.id
                       AND q.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3')))
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om
                      WHERE om.user_id = p.id AND om.status = 'active')
   ORDER BY p.id
   LIMIT 26;
  IF (SELECT count(*) FROM sag) <> 26 THEN
    RAISE EXCEPTION 'kurgu: 26 uygun saglayici bulunamadi (% bulundu)', (SELECT count(*) FROM sag);
  END IF;

  INSERT INTO public.service_categories (slug, name_tr)
  VALUES ('asama53b-test', 'Asama 53b test') RETURNING id INTO v_kat;
  INSERT INTO fx VALUES ('kat0', NULL, v_kat::text);

  -- Baslangic: ucretsiz donem suruyor, ayarlar varsayilan
  UPDATE public.offer_fee_settings
     SET free_until = NULL, step_pct = 0.15, max_offers = 5, max_offers_wide = 8,
         wide_recipient_threshold = 20, welcome_free_offers = 3;

  INSERT INTO fx VALUES ('ozet0', NULL, pg_temp.yonetici_ozeti()::text),
                        ('say0', NULL, array_to_string(pg_temp.sistem_sayimi(), ','));
END $$;

-- ====================================================== A. UCRET VE KADEME
DO $$
BEGIN
  INSERT INTO sonuc VALUES
    (1, 'ucret tablosu: 6 kademe x 8 sira',
        '50,60,65,75,80,90,95,105|100,115,130,145,160,175,190,205|200,230,260,290,320,350,380,410|400,460,520,580,640,700,760,820|750,865,975,1090,1200,1315,1425,1540|1000,1150,1300,1450,1600,1750,1900,2050',
        (SELECT string_agg(satir, '|' ORDER BY ust NULLS LAST)
           FROM (SELECT b.upper_amount AS ust,
                        (SELECT string_agg(public.fn_tu_ucret(b.first_offer_fee, n, 0.15)::int::text, ',' ORDER BY n)
                           FROM generate_series(1, 8) n) AS satir
                   FROM public.offer_fee_bands b) x)),
    (2, 'kademe sinirlari: ust sinir dahil; tutar bos ise en alt kademe',
        '50,50,100,100,200,400,750,1000',
        concat_ws(',', public.fn_tu_ilk_ucret(NULL)::int, public.fn_tu_ilk_ucret(10000)::int,
                  public.fn_tu_ilk_ucret(10000.01)::int, public.fn_tu_ilk_ucret(25000)::int,
                  public.fn_tu_ilk_ucret(25000.01)::int, public.fn_tu_ilk_ucret(50000.01)::int,
                  public.fn_tu_ilk_ucret(250000)::int, public.fn_tu_ilk_ucret(250000.01)::int)),
    (3, 'kusurat: 50 TL x 1,15 = 57,50 -> 60 (57,4999 gibi asagi yuvarlanmaz)',
        '60', public.fn_tu_ucret(50, 2, 0.15)::int::text);
END $$;

-- ============================================ B. REFERANS TUTARI (MEDYAN)
DO $$
DECLARE
  v_fark int;
  v_n_fn int;
  v_n_bagimsiz int;
BEGIN
  -- Bagimsiz hesap: is basina son teklif, ortadaki iki degerin ortalamasi.
  CREATE TEMP TABLE ref_beklenen ON COMMIT DROP AS
  WITH tum AS (
    SELECT pr.primary_category_id AS kat, c.professional_id AS sg, q.total_amount AS t,
           row_number() OVER (PARTITION BY q.conversation_id, q.request_no
                              ORDER BY q.created_at DESC, q.id DESC) AS rn
      FROM public.quotes q
      JOIN public.conversations c ON c.id = q.conversation_id
      JOIN public.profiles pr ON pr.id = c.professional_id
     WHERE q.status <> 'withdrawn' AND q.total_amount > 0
       AND q.created_at >= now() - interval '12 months'
       AND c.professional_id NOT IN (SELECT profile_id FROM public.test_accounts)
       AND c.customer_id NOT IN (SELECT profile_id FROM public.test_accounts)
  ),
  g AS (SELECT kat, sg, t FROM tum WHERE rn = 1),
  sirali AS (SELECT kat, t, row_number() OVER (PARTITION BY kat ORDER BY t) AS i,
                    count(*) OVER (PARTITION BY kat) AS n FROM g),
  med AS (SELECT kat, avg(t) AS medyan FROM sirali WHERE i IN ((n + 1) / 2, (n + 2) / 2) GROUP BY kat),
  say AS (SELECT kat, count(*) AS n, count(DISTINCT sg) AS ns FROM g GROUP BY kat),
  pay AS (SELECT kat, max(a) AS en_cok FROM (SELECT kat, sg, count(*) AS a FROM g GROUP BY kat, sg) x GROUP BY kat)
  SELECT sc.id AS kat,
         CASE WHEN say.n >= 15 AND say.ns >= 5 AND pay.en_cok * 2 <= say.n THEN round(med.medyan, 2) END AS beklenen
    FROM public.service_categories sc
    LEFT JOIN say ON say.kat = sc.id
    LEFT JOIN pay ON pay.kat = sc.id
    LEFT JOIN med ON med.kat = sc.id;

  SELECT count(*) FILTER (WHERE public.fn_tu_referans_tutar(b.kat) IS DISTINCT FROM b.beklenen),
         count(*) FILTER (WHERE public.fn_tu_referans_tutar(b.kat) IS NOT NULL),
         count(*) FILTER (WHERE b.beklenen IS NOT NULL)
    INTO v_fark, v_n_fn, v_n_bagimsiz
    FROM ref_beklenen b;

  INSERT INTO sonuc VALUES
    (4, 'referans: butun kategorilerde bagimsiz medyan hesabiyla ayni (fark sayisi)', '0', v_fark::text),
    (5, 'referans: kosulu saglayan kategori sayisi bagimsiz hesapla ayni', v_n_bagimsiz::text, v_n_fn::text),
    (6, 'referans: bos kategoride tutar yok', '-',
        COALESCE(public.fn_tu_referans_tutar(pg_temp.fxm('kat0')::int)::text, '-'));
END $$;

-- ============================ C. TEKLIF TOPLA: SIRA, UCRET, KONTENJAN (t1)
DO $$
DECLARE
  t1 uuid;
  v text;
  i int;
  c uuid;
BEGIN
  t1 := pg_temp.talep('t1', pg_temp.fx('m'), 30000, 50000, true, ARRAY[1, 2, 3, 4, 5, 6, 7]);

  -- P1: yeni uygulama akisi (sohbeti saglayici acar, talep bagi yazilir)
  v := pg_temp.dene(pg_temp.s(1), format(
    'INSERT INTO public.conversations (customer_id, professional_id) VALUES (%L, %L)', pg_temp.fx('m'), pg_temp.s(1)));
  INSERT INTO sonuc VALUES (7, 'alici saglayici musteriyle sohbeti kendi acar', 'OK', v);
  INSERT INTO fx VALUES ('c1', pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(1)), NULL);

  INSERT INTO sonuc VALUES
    (8, 'onizleme: ilk teklif, 40.000 TL is -> 200 TL, kontenjan 0/5',
        'teklif_topla|false|1|200|40000|butce|golge|lansman|0|5|5|false',
        pg_temp.onizle(pg_temp.s(1), pg_temp.alici(t1, pg_temp.s(1)), NULL));

  INSERT INTO sonuc VALUES
    (9, 'P1 teklif verir (talep bagi yazili)', 'OK',
        pg_temp.teklif('q1', pg_temp.s(1), pg_temp.fx('c1'), t1, 38000));
  INSERT INTO sonuc VALUES
    (10, 'ucret kaydi: sira 1, 200 TL, butce 40.000, golge / lansman, ust sinir 5',
         'teklif_topla|1|200|40000|butce|golge|lansman|5', pg_temp.kayit(pg_temp.s(1), t1)),
    (11, 'ucret kaydi ilk teklife bagli', 'true',
         (SELECT (f.quote_id = pg_temp.fx('q1'))::text FROM public.offer_fees f
           WHERE f.provider_id = pg_temp.s(1) AND f.quote_request_id = t1)),
    (12, 'P1 alici satirini yanitlandi yapar', 'OK quoted',
         pg_temp.yanitla(pg_temp.s(1), t1, pg_temp.fx('c1')));

  -- P2: eski uygulama akisi (talep bagi yazilmaz; veritabani talebi bulur)
  v := pg_temp.dene(pg_temp.s(2), format(
    'INSERT INTO public.conversations (customer_id, professional_id) VALUES (%L, %L)', pg_temp.fx('m'), pg_temp.s(2)));
  INSERT INTO fx VALUES ('c2', pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(2)), NULL);
  INSERT INTO sonuc VALUES
    (13, 'P2 talep bagi yazmadan teklif verir', 'OK OK',
         v || ' ' || pg_temp.teklif('q2', pg_temp.s(2), pg_temp.fx('c2'), NULL, 41000));
  INSERT INTO sonuc VALUES
    (14, 'veritabani talebi bulur: sira 2, 230 TL',
         'teklif_topla|2|230|40000|butce|golge|lansman|5', pg_temp.kayit(pg_temp.s(2), t1)),
    (15, 'P2 alici satirini yanitlandi yapar', 'OK quoted',
         pg_temp.yanitla(pg_temp.s(2), t1, pg_temp.fx('c2')));

  -- P3, P4, P5
  v := '';
  FOR i IN 3 .. 5 LOOP
    c := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(i));
    INSERT INTO fx VALUES ('c' || i, c, NULL);
    v := v || pg_temp.teklif('q' || i, pg_temp.s(i), c, t1, 40000 + i) || ' ';
  END LOOP;
  INSERT INTO sonuc VALUES
    (16, 'P3, P4, P5 teklif verir', 'OK OK OK ', v),
    (17, 'bes teklif: siralar ve ucretler',
         '1:200,2:230,3:260,4:290,5:320',
         (SELECT string_agg(f.ordinal || ':' || f.fee::int, ',' ORDER BY f.ordinal)
            FROM public.offer_fees f WHERE f.quote_request_id = t1));

  -- Altinci teklif
  INSERT INTO fx VALUES ('c6', pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(6)), NULL),
                        ('c7', pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(7)), NULL);
  INSERT INTO sonuc VALUES
    (18, 'altinci teklif (talep bagi yazili) reddedilir', 'TU001',
         pg_temp.teklif('q6', pg_temp.s(6), pg_temp.fx('c6'), t1, 39000)),
    (19, 'altinci teklif (talep bagi yazilmamis) da reddedilir', 'TU001',
         pg_temp.teklif('q7', pg_temp.s(7), pg_temp.fx('c7'), NULL, 39000));
  INSERT INTO sonuc VALUES
    (20, 'reddedilen teklif yazilmaz; ucret kaydi 5 kalir', '0|5',
         (SELECT count(*)::text FROM public.quotes q
           WHERE q.conversation_id IN (pg_temp.fx('c6'), pg_temp.fx('c7')))
         || '|' || (SELECT count(*)::text FROM public.offer_fees f WHERE f.quote_request_id = t1)),
    (21, 'onizleme: kontenjan dolu (5/5), sira 6 olurdu',
         'teklif_topla|false|6|350|40000|butce|golge|lansman|5|5|0|true',
         pg_temp.onizle(pg_temp.s(6), pg_temp.alici(t1, pg_temp.s(6)), NULL));

  -- Duzeltilmis teklif
  INSERT INTO sonuc VALUES
    (22, 'P1 duzeltilmis teklif verir (talep bagi yok, sonra var)', 'OK OK',
         pg_temp.teklif('q1b', pg_temp.s(1), pg_temp.fx('c1'), NULL, 36000) || ' '
         || pg_temp.teklif('q1c', pg_temp.s(1), pg_temp.fx('c1'), t1, 35000));
  INSERT INTO sonuc VALUES
    (23, 'duzeltilmis teklif yeni ucret kaydi dogurmaz (talep 5, P1 1)', '5|1',
         (SELECT count(*)::text FROM public.offer_fees f WHERE f.quote_request_id = t1)
         || '|' || (SELECT count(*)::text FROM public.offer_fees f WHERE f.conversation_id = pg_temp.fx('c1'))),
    (24, 'onizleme: P1 icin kayit zaten var',
         'teklif_topla|true|1|200|40000|butce|golge|lansman|-|5|-|-',
         pg_temp.onizle(pg_temp.s(1), pg_temp.alici(t1, pg_temp.s(1)), NULL));

  -- Geri cekilen ve silinen teklif kontenjani bosaltmaz
  v := pg_temp.dene(pg_temp.s(5), format(
    'UPDATE public.quotes SET status = ''withdrawn'' WHERE id = %L', pg_temp.fx('q5')));
  INSERT INTO sonuc VALUES
    (25, 'P5 teklifini geri ceker; altinci teklif yine reddedilir', 'OK withdrawn TU001',
         v || ' ' || (SELECT q.status::text FROM public.quotes q WHERE q.id = pg_temp.fx('q5')) || ' '
         || pg_temp.teklif('q6', pg_temp.s(6), pg_temp.fx('c6'), t1, 39000));
  DELETE FROM public.quotes WHERE id = pg_temp.fx('q4');
  INSERT INTO sonuc VALUES
    (26, 'teklif silinse de ucret kaydi ve kontenjan kalir (teklif bagi bosalir)', 'true|5',
         (SELECT (f.quote_id IS NULL)::text FROM public.offer_fees f
           WHERE f.provider_id = pg_temp.s(4) AND f.quote_request_id = t1)
         || '|' || (SELECT k.verilen::text FROM public.fn_tu_kontenjan(t1) k));
  v := pg_temp.teklif('q4b', pg_temp.s(4), pg_temp.fx('c4'), NULL, 40400);
  INSERT INTO sonuc VALUES
    (27, 'teklifi silinen iste yeni teklif ikinci ucret kaydi dogurmaz', 'OK 1',
         v || ' ' || (SELECT count(*)::text FROM public.offer_fees f WHERE f.conversation_id = pg_temp.fx('c4')));
END $$;

-- ================================================= D. IS TUTARI KURALLARI
DO $$
DECLARE
  t2 uuid; t3 uuid; t5 uuid;
  c8 uuid;
  v text;
  j text;
BEGIN
  t2 := pg_temp.talep('t2', pg_temp.fx('m'), 200000, 300000, false, ARRAY[8, 9]);
  t5 := pg_temp.talep('t5', pg_temp.fx('m'), 200000, 300000, false, ARRAY[10]);
  t3 := pg_temp.talep('t3', pg_temp.fx('m'), NULL, 20000, true, ARRAY[1]);

  -- Butce gizli, referans yok: en alt kademe
  INSERT INTO sonuc VALUES
    (28, 'butce gizli + referans yok: en alt kademe (50 TL), tutar gosterilmez',
         'teklif_topla|false|1|50|-|taban|golge|lansman|0|5|5|false',
         pg_temp.onizle(pg_temp.s(8), pg_temp.alici(t2, pg_temp.s(8)), NULL));
  PERFORM pg_temp.kimlik(pg_temp.s(8));
  j := public.teklif_ucreti_onizle(pg_temp.alici(t2, pg_temp.s(8)), NULL)::text;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES
    (29, 'onizleme gizli butceyi ele vermez', 'temiz',
         CASE WHEN j ~ '(200000|300000|250000)' THEN 'SIZDI' ELSE 'temiz' END);
  c8 := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(8));
  INSERT INTO fx VALUES ('c8', c8, NULL);
  INSERT INTO sonuc VALUES
    (30, 'butce gizli: teklif verilir', 'OK', pg_temp.teklif('q8', pg_temp.s(8), c8, t2, 240000));
  INSERT INTO sonuc VALUES
    (31, 'ucret kaydinda butce yok: taban, 50 TL',
         'teklif_topla|1|50|-|taban|golge|lansman|5', pg_temp.kayit(pg_temp.s(8), t2));

  -- Yalniz ust sinir verilmis butce; ayni sohbette yeni is (#2)
  v := pg_temp.dene(pg_temp.s(1), format(
    'SELECT public.sistem_mesaji_ekle(%L, ''teklif_topla'', %L)', pg_temp.fx('c1'), t3));
  INSERT INTO sonuc VALUES
    (32, 'P1 ayni sohbette ikinci talebi yanitlar', 'OK OK',
         v || ' ' || pg_temp.teklif('q1t3', pg_temp.s(1), pg_temp.fx('c1'), t3, 19000));
  INSERT INTO sonuc VALUES
    (33, 'tek rakamli butce (20.000) -> 100 TL; kayit yeni isin numarasini tasir',
         'teklif_topla|1|100|20000|butce|golge|lansman|5 #2',
         pg_temp.kayit(pg_temp.s(1), t3) || ' #' ||
         (SELECT f.request_no::text FROM public.offer_fees f
           WHERE f.provider_id = pg_temp.s(1) AND f.quote_request_id = t3));

  -- Yonetici referans tutari yazar
  INSERT INTO sonuc VALUES
    (34, 'referans tutarini uye yazamaz', '42501',
         pg_temp.dene(pg_temp.s(1), format('SELECT public.kategori_referans_tutari_yaz(%s, 60000)', pg_temp.fxm('kat0')))),
    (35, 'yonetici referans tutari yazar (60.000)', '60000.00',
         pg_temp.sayi(pg_temp.fx('admin'), format('SELECT public.kategori_referans_tutari_yaz(%s, 60000, ''test'')', pg_temp.fxm('kat0'))));
  INSERT INTO sonuc VALUES
    (36, 'butce gizli + referans var: 60.000 -> 400 TL',
         'teklif_topla|false|1|400|60000|referans|golge|lansman|0|5|5|false',
         pg_temp.onizle(pg_temp.s(10), pg_temp.alici(t5, pg_temp.s(10)), NULL)),
    (37, 'ayni talepte ikinci sira: 400 x 1,15 = 460 TL',
         'teklif_topla|false|2|460|60000|referans|golge|lansman|1|5|4|false',
         pg_temp.onizle(pg_temp.s(9), pg_temp.alici(t2, pg_temp.s(9)), NULL));
  INSERT INTO sonuc VALUES
    (38, 'yonetici referans tutarini kaldirir', '-',
         pg_temp.sayi(pg_temp.fx('admin'), format('SELECT public.kategori_referans_tutari_yaz(%s, NULL)', pg_temp.fxm('kat0'))));
  INSERT INTO sonuc VALUES
    (39, 'referans kalkinca yine en alt kademe',
         'teklif_topla|false|1|50|-|taban|golge|lansman|0|5|5|false',
         pg_temp.onizle(pg_temp.s(10), pg_temp.alici(t5, pg_temp.s(10)), NULL)),
    (40, 'iki referans degisikligi denetim kaydina yazildi', '2',
         (SELECT count(*)::text FROM public.admin_audit_log a
           WHERE a.admin_id = pg_temp.fx('admin') AND a.action = 'category_reference_amount_set'
             AND a.created_at >= now()));
END $$;

-- ========================================= E. GENIS TALEP: 22 ALICI, 8 TEKLIF
DO $$
DECLARE
  t4 uuid; t18 uuid;
  v text := '';
  i int;
BEGIN
  t4 := pg_temp.talep('t4', pg_temp.fx('m'), 5000, 9000, true,
                      ARRAY[1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26]);
  INSERT INTO sonuc VALUES
    (41, '22 aliciya giden talepte ust sinir 8',
         'teklif_topla|false|1|50|7000|butce|golge|lansman|0|8|8|false',
         pg_temp.onizle(pg_temp.s(1), pg_temp.alici(t4, pg_temp.s(1)), NULL));
  FOR i IN 1 .. 8 LOOP
    v := v || pg_temp.teklif('q4_' || i, pg_temp.s(i), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(i)), t4, 7000 + i) || ' ';
  END LOOP;
  INSERT INTO sonuc VALUES
    (42, 'sekiz teklif verilir', 'OK OK OK OK OK OK OK OK ', v),
    (43, 'sekiz teklifin sira ve ucretleri (6 - 8. carpanlar 1,75 / 1,90 / 2,05)',
         '1:50,2:60,3:65,4:75,5:80,6:90,7:95,8:105',
         (SELECT string_agg(f.ordinal || ':' || f.fee::int, ',' ORDER BY f.ordinal)
            FROM public.offer_fees f WHERE f.quote_request_id = t4)),
    (44, 'dokuzuncu teklif reddedilir', 'TU001',
         pg_temp.teklif('q4_9', pg_temp.s(9), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(9)), t4, 7009));

  INSERT INTO sonuc VALUES
    (45, 'kontenjan listesi: saglayici yalniz alicisi oldugu talepleri gorur', 't4:8/8:false',
         pg_temp.sayi(pg_temp.s(9), format(
           'SELECT string_agg(x.satir, '','' ORDER BY x.satir)
              FROM (SELECT CASE k.talep WHEN %L THEN ''t1'' ELSE ''t4'' END || '':'' || k.verilen || ''/'' || k.ust_sinir || '':'' || k.kendi AS satir
                      FROM public.teklif_kontenjanlari(ARRAY[%L, %L]::uuid[]) k) x', pg_temp.fx('t1'), pg_temp.fx('t1'), t4))),
    (46, 'kontenjan listesi: P1 iki talebi de gorur, ikisinde de teklifi var', 't1:5/5:true,t4:8/8:true',
         pg_temp.sayi(pg_temp.s(1), format(
           'SELECT string_agg(x.satir, '','' ORDER BY x.satir)
              FROM (SELECT CASE k.talep WHEN %L THEN ''t1'' ELSE ''t4'' END || '':'' || k.verilen || ''/'' || k.ust_sinir || '':'' || k.kendi AS satir
                      FROM public.teklif_kontenjanlari(ARRAY[%L, %L]::uuid[]) k) x', pg_temp.fx('t1'), pg_temp.fx('t1'), t4))),
    (47, 'kontenjan listesi: musteri icin bos', '0',
         pg_temp.sayi(pg_temp.fx('m'), format(
           'SELECT count(*) FROM public.teklif_kontenjanlari(ARRAY[%L, %L]::uuid[])', pg_temp.fx('t1'), t4)));

  t18 := pg_temp.talep('t18', pg_temp.fx('m'), 5000, 9000, true,
                       ARRAY[1, 2, 3, 4, 5, 6, 8, 9, 10, 11, 16, 17, 18, 19, 20, 21, 22, 23, 24, 25]);
  INSERT INTO sonuc VALUES
    (48, 'tam 20 aliciya giden talepte ust sinir 5 (8 icin 20''den COK alici gerekir)',
         'teklif_topla|false|1|50|7000|butce|golge|lansman|0|5|5|false',
         pg_temp.onizle(pg_temp.s(1), pg_temp.alici(t18, pg_temp.s(1)), NULL));
END $$;

-- ================================== F. DOGRUDAN TEKLIF VE TALEP CIKARIMI
DO $$
DECLARE
  c24 uuid; c25 uuid; c26 uuid; c12 uuid; c13 uuid;
  t7 uuid; t8 uuid;
  v text;
BEGIN
  -- sag 12, 13, 25: birincil kategori bos kategori (referans tutari olmasin)
  UPDATE public.profiles SET primary_category_id = pg_temp.fxm('kat0')::int
   WHERE id IN (pg_temp.s(12), pg_temp.s(13), pg_temp.s(25));

  c24 := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(24), '15k_30k');
  c25 := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(25), NULL);
  c26 := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(26), 'over_50k');
  INSERT INTO public.messages (conversation_id, sender_id, body) VALUES
    (c24, pg_temp.fx('m2'), 'Merhaba, fiyat alabilir miyim?'),
    (c25, pg_temp.fx('m2'), 'Merhaba, fiyat alabilir miyim?'),
    (c26, pg_temp.fx('m2'), 'Merhaba, fiyat alabilir miyim?');
  INSERT INTO fx VALUES ('c24', c24, NULL);

  INSERT INTO sonuc VALUES
    (49, 'dogrudan teklif: onizleme (butce araligi yok, referans yok -> 50 TL, kontenjan yok)',
         'dogrudan|false|1|50|-|taban|golge|lansman|0|-|-|false',
         pg_temp.onizle(pg_temp.s(25), NULL, c25));
  INSERT INTO sonuc VALUES
    (50, 'dogrudan teklifler verilir', 'OK OK OK',
         pg_temp.teklif('q24', pg_temp.s(24), c24, NULL, 21000) || ' '
         || pg_temp.teklif('q25', pg_temp.s(25), c25, NULL, 8000) || ' '
         || pg_temp.teklif('q26', pg_temp.s(26), c26, NULL, 90000));
  INSERT INTO sonuc VALUES
    (51, 'dogrudan: 15-30 bin araligi -> 22.500 -> 100 TL, sira 1, kontenjan yok',
         'dogrudan|1|100|22500|butce|golge|lansman|-', pg_temp.kayit_sohbet(c24)),
    (52, 'dogrudan: aralik yok, referans yok -> 50 TL',
         'dogrudan|1|50|-|taban|golge|lansman|-', pg_temp.kayit_sohbet(c25)),
    (53, 'dogrudan: 50 bin ustu -> 400 TL',
         'dogrudan|1|400|50001|butce|golge|lansman|-', pg_temp.kayit_sohbet(c26));
  v := pg_temp.teklif('q24b', pg_temp.s(24), c24, NULL, 20000);
  INSERT INTO sonuc VALUES
    (54, 'dogrudan: ayni isin ikinci teklifi yeni kayit dogurmaz', 'OK 1',
         v || ' ' || (SELECT count(*)::text FROM public.offer_fees f WHERE f.conversation_id = c24)),
    (55, 'dogrudan: onizleme kaydin var oldugunu soyler',
         'dogrudan|true|1|100|22500|butce|golge|lansman|-|-|-|-',
         pg_temp.onizle(pg_temp.s(24), NULL, c24));

  -- t7: musteri talepten SONRA sohbete yazmis -> teklif dogrudan sayilir
  t7 := pg_temp.talep('t7', pg_temp.fx('m'), 12000, 12000, true, ARRAY[12]);
  c12 := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(12));
  INSERT INTO public.messages (conversation_id, sender_id, body)
  VALUES (c12, pg_temp.fx('m'), 'Merhaba, dogrudan yaziyorum.');
  INSERT INTO sonuc VALUES
    (56, 'musteri talepten sonra yazdiysa bagsiz teklif dogrudan sayilir', 'OK dogrudan|1|50|-|taban|golge|lansman|-',
         pg_temp.teklif('q12', pg_temp.s(12), c12, NULL, 11000) || ' ' || pg_temp.kayit_sohbet(c12));
  INSERT INTO sonuc VALUES
    (57, 'dogrudan teklifle alici satiri yanitlandi yapilamaz (kontenjan dolanilmaz)', '42501 sent',
         pg_temp.yanitla(pg_temp.s(12), t7, c12));
  v := pg_temp.dene(pg_temp.s(12), format('SELECT public.sistem_mesaji_ekle(%L, ''teklif_topla'', %L)', c12, t7));
  INSERT INTO sonuc VALUES
    (58, 'ayni saglayici talebi ayrica yanitlar: sira 1, 100 TL; alici satiri yanitlandi olur',
         'OK OK teklif_topla|1|100|12000|butce|golge|lansman|5 OK quoted',
         v || ' ' || pg_temp.teklif('q12b', pg_temp.s(12), c12, t7, 11500) || ' '
         || pg_temp.kayit(pg_temp.s(12), t7) || ' ' || pg_temp.yanitla(pg_temp.s(12), t7, c12));

  -- t8: musteri talepten ONCE yazmis -> bagsiz teklif talebe baglanir
  t8 := pg_temp.talep('t8', pg_temp.fx('m'), 12000, 12000, true, ARRAY[13]);
  c13 := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(13));
  INSERT INTO public.messages (conversation_id, sender_id, body, created_at)
  VALUES (c13, pg_temp.fx('m'), 'Eski bir mesaj.', now() - interval '3 hours');
  INSERT INTO sonuc VALUES
    (59, 'musteri yalniz talepten once yazdiysa bagsiz teklif talebe baglanir',
         'OK teklif_topla|1|100|12000|butce|golge|lansman|5',
         pg_temp.teklif('q13', pg_temp.s(13), c13, NULL, 12500) || ' ' || pg_temp.kayit(pg_temp.s(13), t8));
END $$;

-- ===================================================== G. DURUM KURALLARI
DO $$
DECLARE
  t9 uuid; t10 uuid; t11 uuid; t12 uuid; t13 uuid; t14 uuid;
  v text;
  i int;
BEGIN
  t9  := pg_temp.talep('t9',  pg_temp.fx('m'),  5000, 5000, true, ARRAY[14]);
  t10 := pg_temp.talep('t10', pg_temp.fx('m3'), 5000, 5000, true, ARRAY[15]);
  t11 := pg_temp.talep('t11', pg_temp.fx('m'),  5000, 5000, true, ARRAY[16, 17, 18]);
  t12 := pg_temp.talep('t12', pg_temp.fx('m'),  5000, 5000, true, ARRAY[16, 17]);
  t13 := pg_temp.talep('t13', pg_temp.fx('m'),  5000, 5000, true, ARRAY[16]);
  t14 := pg_temp.talep('t14', pg_temp.fx('m'),  5000, 5000, true, ARRAY[16]);

  -- Test hesaplari
  INSERT INTO public.test_accounts (profile_id, note) VALUES
    (pg_temp.s(14), 'asama53b'), (pg_temp.fx('m3'), 'asama53b');
  INSERT INTO sonuc VALUES
    (60, 'test hesabi saglayicinin teklifi ucretsiz / test_hesabi',
         'OK teklif_topla|1|50|5000|butce|ucretsiz|test_hesabi|5',
         pg_temp.teklif('q14', pg_temp.s(14), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(14)), t9, 5000)
         || ' ' || pg_temp.kayit(pg_temp.s(14), t9));
  INSERT INTO sonuc VALUES
    (61, 'test hesabi musterinin talebine teklif ucretsiz / test_hesabi',
         'OK teklif_topla|1|50|5000|butce|ucretsiz|test_hesabi|5',
         pg_temp.teklif('q15', pg_temp.s(15), pg_temp.sohbet(pg_temp.fx('m3'), pg_temp.s(15)), t10, 5000)
         || ' ' || pg_temp.kayit(pg_temp.s(15), t10));

  -- Ayar RPC'si
  INSERT INTO sonuc VALUES
    (62, 'ayarlari uye degistiremez', '42501',
         pg_temp.dene(pg_temp.s(1), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"max_offers": 50}'')')),
    (63, 'bilinmeyen ayar anahtari reddedilir', '22023',
         pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"bedava": true}'')')),
    (64, 'gecersiz deger reddedilir (ust sinir 0; genis ust sinir normalden kucuk)', '23514 23514',
         pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"max_offers": 0}'')') || ' '
         || pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"max_offers_wide": 4}'')'));

  -- Ucretsiz donem biter
  v := pg_temp.dene(pg_temp.fx('admin'),
         'SELECT public.teklif_ucreti_ayar_guncelle(jsonb_build_object(''free_until'', now() - interval ''1 day''))');
  INSERT INTO sonuc VALUES
    (65, 'yonetici ucretsiz donemi bitirir (bitis = dun)', 'OK true',
         v || ' ' || COALESCE((SELECT (s.free_until = now() - interval '1 day')::text
                                 FROM public.offer_fee_settings s), 'bos'));

  -- sag 17: donem bitmeden onaylanmis; sag 16: donem bittikten sonra onaylanmis (yeni).
  -- Onay tarihi korumali alandir; kurgu icin koruma islem icinde gecici kapatilir.
  PERFORM set_config('kashe.sync_bypass', 'on', true);
  UPDATE public.providers SET approved_at = now() - interval '30 days' WHERE id = pg_temp.s(17);
  UPDATE public.providers SET approved_at = now() WHERE id = pg_temp.s(16);
  PERFORM set_config('kashe.sync_bypass', 'off', true);
  IF (SELECT count(*) FROM public.providers pv
       WHERE (pv.id = pg_temp.s(17) AND pv.approved_at = now() - interval '30 days')
          OR (pv.id = pg_temp.s(16) AND pv.approved_at = now())) <> 2 THEN
    RAISE EXCEPTION 'kurgu: saglayici onay tarihleri yazilamadi';
  END IF;

  INSERT INTO sonuc VALUES
    (66, 'ucretsiz donemden sonra eski saglayici: golge, neden yok (tahsil edilecekti)',
         'OK teklif_topla|1|50|5000|butce|golge|-|5',
         pg_temp.teklif('q17', pg_temp.s(17), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(17)), t11, 5000)
         || ' ' || pg_temp.kayit(pg_temp.s(17), t11));

  v := '';
  FOR i IN 1 .. 4 LOOP
    v := v || pg_temp.teklif('q16_' || i, pg_temp.s(16), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(16)),
                             (ARRAY[t11, t12, t13, t14])[i], 5000) || ' ';
  END LOOP;
  INSERT INTO sonuc VALUES
    (67, 'yeni saglayicinin ilk 3 teklifi ucretsiz, dorduncusu ucretli', 'OK OK OK OK ', v),
    (68, 'yeni saglayici: durum sirasi',
         'ucretsiz/ilk_teklifler,ucretsiz/ilk_teklifler,ucretsiz/ilk_teklifler,golge/-',
         (SELECT string_agg(f.status || '/' || COALESCE(f.free_reason, '-'), ',' ORDER BY x.i)
            FROM unnest(ARRAY[t11, t12, t13, t14]) WITH ORDINALITY x(talep, i)
            JOIN public.offer_fees f ON f.quote_request_id = x.talep AND f.provider_id = pg_temp.s(16)));

  -- Ucretsiz donem yeniden acilir
  INSERT INTO sonuc VALUES
    (69, 'yonetici bitis tarihini bosaltir: yine lansman', 'OK OK teklif_topla|2|60|5000|butce|golge|lansman|5',
         pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"free_until": null}'')') || ' '
         || pg_temp.teklif('q17b', pg_temp.s(17), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(17)), t12, 5000)
         || ' ' || pg_temp.kayit(pg_temp.s(17), t12));

  -- Hesabi silinen saglayicinin ucret kaydi da silinir; sira yeniden kullanilmaz
  DELETE FROM public.offer_fees WHERE provider_id = pg_temp.s(17) AND quote_request_id = t11;
  v := pg_temp.teklif('q18', pg_temp.s(18), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(18)), t11, 5000);
  INSERT INTO sonuc VALUES
    (70, 'ucret kaydi silinen talepte sira yeniden kullanilmaz: 1 ve 2 verilmisti, siradaki 3 olur',
          'OK teklif_topla|3|65|5000|butce|golge|lansman|5', v || ' ' || pg_temp.kayit(pg_temp.s(18), t11));

  -- Ust sinir 6 yapilir: t1'e altinci teklif girer, sira 6
  INSERT INTO sonuc VALUES
    (71, 'ust sinir 6 olunca t1''e altinci teklif girer: sira 6, 350 TL',
         'OK OK teklif_topla|6|350|40000|butce|golge|lansman|6',
         pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"max_offers": 6}'')') || ' '
         || pg_temp.teklif('q6', pg_temp.s(6), pg_temp.fx('c6'), pg_temp.fx('t1'), 39000)
         || ' ' || pg_temp.kayit(pg_temp.s(6), pg_temp.fx('t1')));
  INSERT INTO sonuc VALUES
    (72, 'yedinci teklif reddedilir; ust sinir 5''e doner', 'TU001 OK',
         pg_temp.teklif('q7', pg_temp.s(7), pg_temp.fx('c7'), pg_temp.fx('t1'), 39000) || ' '
         || pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"max_offers": 5}'')'));
  INSERT INTO sonuc VALUES
    (73, 'dort ayar degisikligi denetim kaydina yazildi', '4',
         (SELECT count(*)::text FROM public.admin_audit_log a
           WHERE a.admin_id = pg_temp.fx('admin') AND a.action = 'offer_fee_settings_update'
             AND a.created_at >= now()));
END $$;

-- =============================================== H. TALEP BAGI DOGRULAMASI
DO $$
DECLARE
  t15 uuid; t16 uuid; t17 uuid;
  c19 uuid; c20 uuid; c18 uuid; c21 uuid;
  v text;
  v_eski uuid; v_eski_pro uuid;
BEGIN
  t15 := pg_temp.talep('t15', pg_temp.fx('m'), 5000, 5000, true, ARRAY[13, 14]);
  t16 := pg_temp.talep('t16', pg_temp.fx('m'), 5000, 5000, true, ARRAY[15]);
  c19 := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(19));
  c20 := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(13));
  c18 := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(14));
  c21 := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(15));

  v := pg_temp.dene(pg_temp.s(14), format(
    'UPDATE public.quote_request_recipients SET status = ''declined'', responded_at = now()
      WHERE request_id = %L AND professional_id = %L', t15, pg_temp.s(14)));
  UPDATE public.quote_requests SET status = 'closed' WHERE id = t16;

  INSERT INTO sonuc VALUES
    (74, 'talebin alicisi olmayan saglayici talep bagi yazamaz', '42501',
         pg_temp.teklif('qx1', pg_temp.s(19), c19, t15, 5000)),
    (75, 'alici, baska musteriyle olan sohbette bu talebe teklif yazamaz', '42501',
         pg_temp.teklif('qx2', pg_temp.s(13), c20, t15, 5000)),
    (76, 'talebi reddeden saglayici o talebe teklif yazamaz', 'OK 42501',
         v || ' ' || pg_temp.teklif('qx3', pg_temp.s(14), c18, t15, 5000)),
    (77, 'kapanmis talebe teklif yazilamaz', '22023',
         pg_temp.teklif('qx4', pg_temp.s(15), c21, t16, 5000));
  INSERT INTO sonuc VALUES
    (78, 'reddedilen dort denemede teklif ve ucret kaydi yazilmadi', '0|0',
         (SELECT count(*)::text FROM public.quotes q WHERE q.quote_request_id IN (t15, t16))
         || '|' || (SELECT count(*)::text FROM public.offer_fees f WHERE f.quote_request_id IN (t15, t16)));

  -- Kapanan talep: daha once teklif vermis saglayici duzeltilmis teklif verebilir
  UPDATE public.quote_requests SET status = 'closed' WHERE id = pg_temp.fx('t13');
  v := pg_temp.teklif('q16r', pg_temp.s(16), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(16)), pg_temp.fx('t13'), 4900);
  INSERT INTO sonuc VALUES
    (79, 'kapanan talebe duzeltilmis teklif yazilir, yeni ucret kaydi dogmaz', 'OK 1',
          v || ' ' || (SELECT count(*)::text FROM public.offer_fees f
                        WHERE f.provider_id = pg_temp.s(16) AND f.quote_request_id = pg_temp.fx('t13')));
  -- Kapanan talebin teklif vermemis alicisi bagsiz teklif yazarsa dogrudan sayilir
  v := pg_temp.teklif('q15d', pg_temp.s(15), c21, NULL, 5100);
  INSERT INTO sonuc VALUES
    (80, 'kapanan talebin alicisinin bagsiz teklifi talebe baglanmaz (dogrudan)', 'OK dogrudan 0',
          v || ' ' || split_part(pg_temp.kayit_sohbet(c21), '|', 1) || ' '
          || (SELECT count(*)::text FROM public.offer_fees f WHERE f.quote_request_id = t16));

  -- Goc oncesinde yanitlanmis alici kontenjanda sayilir
  t17 := pg_temp.talep('t17', pg_temp.fx('m'), 5000, 5000, true, ARRAY[22, 23]);
  UPDATE public.quote_request_recipients SET status = 'quoted', responded_at = now()
   WHERE request_id = t17 AND professional_id = pg_temp.s(22);
  INSERT INTO sonuc VALUES
    (81, 'goc oncesinde yanitlanmis alici kontenjanda sayilir: siradaki teklif 2. olur',
         'teklif_topla|false|2|60|5000|butce|golge|lansman|1|5|4|false OK teklif_topla|2|60|5000|butce|golge|lansman|5',
         pg_temp.onizle(pg_temp.s(23), pg_temp.alici(t17, pg_temp.s(23)), NULL) || ' '
         || pg_temp.teklif('q23', pg_temp.s(23), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(23)), t17, 5000)
         || ' ' || pg_temp.kayit(pg_temp.s(23), t17));

  -- Goc oncesinde yanitlamis alicinin yeni teklifi (talep bagi yazili) ucret dogurmaz
  v := pg_temp.teklif('q22', pg_temp.s(22), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(22)), t17, 5000);
  INSERT INTO sonuc VALUES
    (82, 'goc oncesinde yanitlanmis talebe duzeltilmis teklif: kayit dogmaz, kontenjan degismez', 'OK yok 2',
         v || ' ' || pg_temp.kayit(pg_temp.s(22), t17) || ' '
         || (SELECT k.verilen::text FROM public.fn_tu_kontenjan(t17) k));

  -- Goc oncesinde teklif verilmis is: yeni teklif ucret dogurmaz
  SELECT c.id, c.professional_id INTO v_eski, v_eski_pro
    FROM public.conversations c
   WHERE c.customer_id NOT IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3'))
     AND c.professional_id NOT IN (SELECT g.id FROM sag g)
     AND EXISTS (SELECT 1 FROM public.quotes q WHERE q.conversation_id = c.id AND q.request_no = c.request_count)
     AND NOT EXISTS (SELECT 1 FROM public.quotes q
                      WHERE q.conversation_id = c.id AND q.request_no = c.request_count AND q.status <> 'pending')
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                      JOIN public.quote_requests qr ON qr.id = r.request_id
                     WHERE r.professional_id = c.professional_id AND qr.customer_id = c.customer_id)
   ORDER BY c.id LIMIT 1;
  IF v_eski IS NULL THEN
    RAISE EXCEPTION 'kurgu: bekleyen teklifli eski bir sohbet bulunamadi';
  END IF;
  -- Goc oncesi durum: bu sohbetin ucret kaydi yok (varsa islem icinde silinir)
  DELETE FROM public.offer_fees WHERE conversation_id = v_eski;
  v := pg_temp.teklif('qeski', v_eski_pro, v_eski, NULL, 12345);
  INSERT INTO sonuc VALUES
    (83, 'ucret kaydi olmayan eski iste yeni teklif ucret dogurmaz (teklif yazilir)', 'OK 0 true',
         v || ' ' || (SELECT count(*)::text FROM public.offer_fees f WHERE f.conversation_id = v_eski)
         || ' ' || (SELECT EXISTS (SELECT 1 FROM public.quotes q WHERE q.id = pg_temp.fx('qeski')))::text);
END $$;

-- ========================================================= I. TEKLIF GORULDU
DO $$
DECLARE
  v_once text;
  v_sonra text;
  v_kurum_teklif uuid;
  v_id uuid := gen_random_uuid();
  v text;
BEGIN
  v := pg_temp.sayi(pg_temp.fx('m2'), format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', pg_temp.fx('q1'))) || ' '
       || pg_temp.sayi(pg_temp.s(1), format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', pg_temp.fx('q1'))) || ' '
       || pg_temp.sayi(NULL, format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', pg_temp.fx('q1')));
  INSERT INTO sonuc VALUES
    (84, 'goruldu: baska musteri, teklifin sahibi ve girissiz ziyaretci isaretleyemez', '0 0 42501 true',
         v || ' ' || (SELECT (q.first_viewed_at IS NULL)::text FROM public.quotes q WHERE q.id = pg_temp.fx('q1')));

  v_once := (SELECT count(*) FROM public.messages)::text || '|' || (SELECT count(*) FROM public.notifications)::text
            || '|' || (SELECT count(*) FROM public.bookings)::text;
  v := pg_temp.sayi(pg_temp.fx('m'), format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', pg_temp.fx('q1')));
  v_sonra := (SELECT count(*) FROM public.messages)::text || '|' || (SELECT count(*) FROM public.notifications)::text
             || '|' || (SELECT count(*) FROM public.bookings)::text;
  INSERT INTO sonuc VALUES
    (85, 'goruldu: musteri isaretler; teklif ve ucret kaydi gorulmus olur', '1 true|true',
         v || ' ' || (SELECT (q.first_viewed_at IS NOT NULL)::text FROM public.quotes q WHERE q.id = pg_temp.fx('q1')) || '|'
         || (SELECT (f.viewed_at IS NOT NULL)::text FROM public.offer_fees f
              WHERE f.provider_id = pg_temp.s(1) AND f.quote_request_id = pg_temp.fx('t1'))),
    (86, 'goruldu: mesaj, bildirim ya da rezervasyon dogurmaz', v_once, v_sonra);
  INSERT INTO sonuc VALUES
    (87, 'goruldu: ikinci cagri hicbir sey degistirmez', '0',
         pg_temp.sayi(pg_temp.fx('m'), format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', pg_temp.fx('q1'))));

  -- Duzeltilmis teklif gorulunce ayni isin ucret kaydi gorulmus olur
  v := pg_temp.teklif('q13b', pg_temp.s(13), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(13)), NULL, 12000);
  v := v || ' ' || pg_temp.sayi(pg_temp.fx('m'), format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', pg_temp.fx('q13b')));
  INSERT INTO sonuc VALUES
    (88, 'goruldu: duzeltilmis teklif gorulunce isin ucret kaydi gorulmus olur; ilk teklif isaretlenmez',
         'OK 1 true|true',
         v || ' ' || (SELECT (f.viewed_at IS NOT NULL)::text FROM public.offer_fees f
              WHERE f.provider_id = pg_temp.s(13) AND f.quote_request_id = pg_temp.fx('t8')) || '|'
         || (SELECT (q.first_viewed_at IS NULL)::text FROM public.quotes q WHERE q.id = pg_temp.fx('q13'))),
    (89, 'goruldu: tek cagrida 200''den cok teklif reddedilir', '22023',
         pg_temp.dene(pg_temp.fx('m'),
           'SELECT public.teklif_goruldu(ARRAY(SELECT gen_random_uuid() FROM generate_series(1, 201)))'));

  -- Saglayici gorulme zamanini kendisi yazamaz
  v := pg_temp.dene(pg_temp.s(2), format(
    'INSERT INTO public.quotes (id, conversation_id, sender_id, total_amount, services_description, expires_at, first_viewed_at)
     VALUES (%L, %L, %L, 40500, ''Asama 53b test teklifi'', now() + interval ''3 days'', now())',
    v_id, pg_temp.fx('c2'), pg_temp.s(2)));
  INSERT INTO sonuc VALUES
    (90, 'saglayici gorulme zamanini eklerken yazamaz, sonradan da degistiremez', 'OK true 42501 42501',
         v || ' ' || (SELECT (q.first_viewed_at IS NULL)::text FROM public.quotes q WHERE q.id = v_id) || ' '
         || pg_temp.dene(pg_temp.s(2), format('UPDATE public.quotes SET first_viewed_at = now() WHERE id = %L', v_id)) || ' '
         || pg_temp.dene(pg_temp.s(2), format('UPDATE public.quotes SET quote_request_id = NULL WHERE id = %L', pg_temp.fx('q2'))));

  -- Kurum ekibi uyesi kurumun sohbetindeki teklifi isaretler
  SELECT q.id INTO v_kurum_teklif
    FROM public.quotes q JOIN public.conversations c ON c.id = q.conversation_id
   WHERE c.customer_id = pg_temp.fx('kurum')
   ORDER BY q.id LIMIT 1;
  IF v_kurum_teklif IS NULL THEN
    RAISE EXCEPTION 'kurgu: kurumun sohbetinde teklif bulunamadi';
  END IF;
  UPDATE public.quotes SET first_viewed_at = NULL WHERE id = v_kurum_teklif;
  INSERT INTO sonuc VALUES
    (91, 'goruldu: kurum ekibi uyesi kurumun teklifini isaretler', '1',
         pg_temp.sayi(pg_temp.fx('kurum_uyesi'),
           format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])', v_kurum_teklif)));
END $$;

-- ================================================== J. ERISIM VE YONETICI
DO $$
DECLARE
  j0 jsonb := pg_temp.fxm('ozet0')::jsonb;
  j1 jsonb;
BEGIN
  INSERT INTO sonuc VALUES
    (92, 'ucret kayitlari: saglayici yalniz kendininkini, yonetici hepsini, musteri hicbirini gorur; girissiz erisemez',
         (SELECT count(*)::text FROM public.offer_fees f WHERE f.provider_id = pg_temp.s(1)) || '|0|'
         || (SELECT count(*)::text FROM public.offer_fees) || '|0|42501',
         pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.offer_fees') || '|'
         || pg_temp.sayi(pg_temp.s(1), format('SELECT count(*) FROM public.offer_fees WHERE provider_id = %L', pg_temp.s(2))) || '|'
         || pg_temp.sayi(pg_temp.fx('admin'), 'SELECT count(*) FROM public.offer_fees') || '|'
         || pg_temp.sayi(pg_temp.fx('m'), 'SELECT count(*) FROM public.offer_fees') || '|'
         || pg_temp.sayi(NULL, 'SELECT count(*) FROM public.offer_fees')),
    (93, 'ucret kaydina uye yazamaz (ekleme, guncelleme, silme)', '42501 42501 42501',
         pg_temp.dene(pg_temp.s(1), format(
           'INSERT INTO public.offer_fees (provider_id, kind, conversation_id, request_no, ordinal, base_source, first_fee, fee, status, free_reason)
            VALUES (%L, ''dogrudan'', %L, 99, 1, ''taban'', 50, 0, ''ucretsiz'', ''lansman'')', pg_temp.s(1), pg_temp.fx('c1'))) || ' '
         || pg_temp.dene(pg_temp.s(1), 'UPDATE public.offer_fees SET fee = 0') || ' '
         || pg_temp.dene(pg_temp.s(1), 'DELETE FROM public.offer_fees')),
    (94, 'kademe ve ayar: uye okur (6 kademe, 1 ayar), yazamaz', '6|1 42501 42501',
         pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.offer_fee_bands') || '|'
         || pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.offer_fee_settings') || ' '
         || pg_temp.dene(pg_temp.s(1), 'UPDATE public.offer_fee_bands SET first_offer_fee = 1') || ' '
         || pg_temp.dene(pg_temp.s(1), 'UPDATE public.offer_fee_settings SET max_offers = 50')),
    (95, 'ic fonksiyonlari uye cagiramaz', '42501 42501 42501',
         pg_temp.dene(pg_temp.s(1), format('SELECT * FROM public.fn_tu_hesap(%L, %L, %L, NULL)',
                                           pg_temp.s(1), pg_temp.fx('m'), pg_temp.fx('t1'))) || ' '
         || pg_temp.dene(pg_temp.s(1), 'SELECT public.fn_tu_ucret(50, 1, 0.15)') || ' '
         || pg_temp.dene(pg_temp.s(1), format('SELECT public.fn_tu_referans_tutar(%s)', pg_temp.fxm('kat0')))),
    (96, 'onizleme: baskasinin alici satiri, musteri, ilgisiz sohbet ve hatali cagri reddedilir',
         '42501 42501 42501 22023 22023',
         pg_temp.onizle(pg_temp.s(2), pg_temp.alici(pg_temp.fx('t1'), pg_temp.s(1)), NULL) || ' '
         || pg_temp.onizle(pg_temp.fx('m'), pg_temp.alici(pg_temp.fx('t1'), pg_temp.s(1)), NULL) || ' '
         || pg_temp.onizle(pg_temp.s(2), NULL, pg_temp.fx('c1')) || ' '
         || pg_temp.onizle(pg_temp.s(1), NULL, NULL) || ' '
         || pg_temp.onizle(pg_temp.s(1), pg_temp.alici(pg_temp.fx('t1'), pg_temp.s(1)), pg_temp.fx('c1')));

  -- Referans tablosu: uye satir goremez
  PERFORM pg_temp.dene(pg_temp.fx('admin'), format('SELECT public.kategori_referans_tutari_yaz(%s, 15000)', pg_temp.fxm('kat0')));
  INSERT INTO sonuc VALUES
    (97, 'referans tablosu: uye satir goremez, yonetici gorur', '0|1',
         pg_temp.sayi(pg_temp.s(1), format('SELECT count(*) FROM public.category_reference_amounts WHERE category_id = %s', pg_temp.fxm('kat0'))) || '|'
         || pg_temp.sayi(pg_temp.fx('admin'), format('SELECT count(*) FROM public.category_reference_amounts WHERE category_id = %s', pg_temp.fxm('kat0'))));

  -- Yonetici ozeti: bu kosunun kayitlari
  j1 := pg_temp.yonetici_ozeti();
  INSERT INTO sonuc VALUES
    (98, 'yonetici ozetini uye alamaz', '42501',
         pg_temp.dene(pg_temp.s(1), 'SELECT public.teklif_ucreti_ozeti(30)')),
    (99, 'yonetici ozeti: kayit | ucret toplami | gorulen | dogrudan - kosu oncesi ve sonrasi fark, tablo sayimiyla ayni',
         (SELECT string_agg((x.son - x.ilk)::text, '|' ORDER BY x.i)
            FROM unnest(pg_temp.sistem_sayimi(), string_to_array(pg_temp.fxm('say0'), ',')::int[])
                 WITH ORDINALITY x(son, ilk, i)),
         ((j1 #>> '{toplam,kayit}')::int - (j0 #>> '{toplam,kayit}')::int)::text || '|'
         || ((j1 #>> '{toplam,ucret}')::numeric - (j0 #>> '{toplam,ucret}')::numeric)::int::text || '|'
         || ((j1 #>> '{toplam,goruldu}')::int - (j0 #>> '{toplam,goruldu}')::int)::text || '|'
         || (COALESCE((SELECT (x ->> 'kayit')::int FROM jsonb_array_elements(j1 -> 'tur') x WHERE x ->> 'tur' = 'dogrudan'), 0)
             - COALESCE((SELECT (x ->> 'kayit')::int FROM jsonb_array_elements(j0 -> 'tur') x WHERE x ->> 'tur' = 'dogrudan'), 0))::text),
    (100, 'yonetici ozeti: test kaydi 2, kontenjani dolan talep 2 (t1, t4); kosuda dogan dogrudan kayit 5', '2|2|5',
         ((j1 #>> '{toplam,test}')::int - (j0 #>> '{toplam,test}')::int)::text || '|'
         || ((j1 #>> '{talep,dolu}')::int - (j0 #>> '{talep,dolu}')::int)::text || '|'
         || (SELECT count(*)::text FROM public.offer_fees f
              WHERE f.created_at >= now() AND f.kind = 'dogrudan' AND f.free_reason IS DISTINCT FROM 'test_hesabi'));
END $$;

-- ================================================ K. AYAR EKSIGINE DAYANIKLILIK
DO $$
DECLARE
  t19 uuid;
  v text;
BEGIN
  t19 := pg_temp.talep('t19', pg_temp.fx('m'), 5000, 5000, true, ARRAY[19]);
  DELETE FROM public.offer_fee_settings;
  DELETE FROM public.offer_fee_bands;
  v := pg_temp.teklif('q19', pg_temp.s(19), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(19)), t19, 5000);
  INSERT INTO sonuc VALUES
    (101, 'ayar ve kademe tablolari bos olsa da teklif yazilir (varsayilan: 50 TL, ust sinir 5)',
          'OK teklif_topla|1|50|5000|butce|golge|lansman|5', v || ' ' || pg_temp.kayit(pg_temp.s(19), t19));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 999, 'OZET', '101 GECTI / 101',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
