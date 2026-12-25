-- =============================================================================
-- ASAMA 49b - Revizyon R13 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu
--   Bakanlar: yonetici, bir musteri, girissiz ziyaretci.
--   "saglayici": Sahne'de son 52 haftada sohbet teklifi olan bir profesyonel.
--   Once rapor olculur; saglayici test hesabi olarak isaretlenir ve raporun
--   onu disarida biraktigi gosterilir; isaret kaldirilinca rapor eski haline
--   doner. Yetkisiz cagrilar ve dogrudan tablo erisimi reddedilir.
--
-- Sonuc tablosunda hepsi GECTI olmali (24 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.kullanim_raporu(integer)') IS NULL THEN
    RAISE EXCEPTION 'Revizyon R13 gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid, metin text) ON COMMIT DROP;
GRANT ALL ON fx TO anon, authenticated;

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
  RETURN v;
END $f$;

-- Yonetici olarak raporu alir.
CREATE FUNCTION pg_temp.rapor(p_hafta int) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE
  v jsonb;
BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  v := public.kullanim_raporu(p_hafta);
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

CREATE FUNCTION pg_temp.toplam(p jsonb, p_alan text) RETURNS int LANGUAGE sql AS $f$
  SELECT COALESCE(sum((x ->> p_alan)::int), 0)::int FROM jsonb_array_elements(p -> 'satirlar') x
$f$;

-- ================================================================ KURGU
DO $$
DECLARE
  v_ilk date;
BEGIN
  INSERT INTO fx VALUES
    ('admin',   '5a4e0000-0000-4000-8000-000000090001', NULL),
    ('musteri', '5a4e0000-0000-4000-8000-000000040001', NULL);

  v_ilk := public.fn_r13_hafta_basi(now()) - 51 * 7;

  -- son 52 haftada, yonetici olmayan bir musteriyle sohbet teklifi olan profesyonel
  INSERT INTO fx
  SELECT 'saglayici', p.id, p.email
    FROM public.profiles p
   WHERE p.role = 'professional' AND p.email IS NOT NULL AND NOT COALESCE(p.is_admin, false)
     AND EXISTS (SELECT 1
                   FROM public.conversations c
                   JOIN public.quotes q ON q.conversation_id = c.id
                   JOIN public.profiles m ON m.id = c.customer_id
                  WHERE c.professional_id = p.id AND NOT COALESCE(m.is_admin, false)
                    AND public.fn_r13_hafta_basi(q.created_at) >= v_ilk)
   ORDER BY p.id LIMIT 1;

  IF (SELECT count(*) FROM fx) <> 3 THEN
    RAISE EXCEPTION 'kurgu eksik: son 52 haftada teklifi olan profesyonel bulunamadi';
  END IF;

  -- beklenen dusus: saglayicinin pencere icindeki teklifleri
  INSERT INTO fx
  SELECT 'beklenen_teklif', NULL, count(*)::text
    FROM public.conversations c
    JOIN public.quotes q ON q.conversation_id = c.id
    JOIN public.profiles m ON m.id = c.customer_id
   WHERE c.professional_id = pg_temp.fx('saglayici') AND NOT COALESCE(m.is_admin, false)
     AND public.fn_r13_hafta_basi(q.created_at) >= v_ilk;
END $$;

-- ================================================================ YETKI
DO $$
DECLARE
  q_isaret text := format('SELECT public.test_hesabi_isaretle(%L, %L)', pg_temp.fxm('saglayici'), 'asama49b');
BEGIN
  INSERT INTO sonuc VALUES
    (1, 'rapor: yonetici cagirir',             'OK',    pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.kullanim_raporu(8)')),
    (2, 'rapor: musteri cagiramaz',            '42501', pg_temp.dene(pg_temp.fx('musteri'), 'SELECT public.kullanim_raporu(8)')),
    (3, 'rapor: girissiz cagiramaz',           '42501', pg_temp.dene(NULL, 'SELECT public.kullanim_raporu(8)')),
    (4, 'test_accounts: yonetici bile dogrudan okuyamaz', '42501',
        pg_temp.sayi(pg_temp.fx('admin'), 'SELECT count(*) FROM public.test_accounts')),
    (5, 'isaretle: musteri',                   '42501', pg_temp.dene(pg_temp.fx('musteri'), q_isaret)),
    (6, 'isaretle: girissiz',                  '42501', pg_temp.dene(NULL, q_isaret)),
    (7, 'isaretle: olmayan e-posta',           'P0002',
        pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.test_hesabi_isaretle(''yok-boyle-biri@example.invalid'', NULL)')),
    (8, 'isaretle: bos e-posta',               '22023',
        pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.test_hesabi_isaretle(''  '', NULL)'));
END $$;

-- ================================================================ RAPORUN BICIMI
DO $$
DECLARE
  r jsonb := pg_temp.rapor(8);
BEGIN
  INSERT INTO sonuc VALUES
    (9,  'rapor: 8 hafta icin 8 satir',        '8',  jsonb_array_length(r -> 'satirlar')::text),
    (10, 'rapor: hafta 0 bir satira cekilir',  '1',  jsonb_array_length(pg_temp.rapor(0) -> 'satirlar')::text),
    (11, 'rapor: hafta 400 en cok 52 satir',   '52', jsonb_array_length(pg_temp.rapor(400) -> 'satirlar')::text),
    (12, 'rapor: her hafta Pazartesi baslar',  'true',
         (SELECT bool_and(extract(isodow FROM (x ->> 'hafta_basi')::date) = 1)::text
            FROM jsonb_array_elements(r -> 'satirlar') x)),
    (13, 'rapor: tahsilat her satirda olculmedi (null)', 'true',
         (SELECT bool_and(x -> 'tahsilat' = 'null'::jsonb)::text
            FROM jsonb_array_elements(r -> 'satirlar') x));
END $$;

-- ================================================================ ISARETIN ETKISI
DO $$
DECLARE
  r0 jsonb := pg_temp.rapor(52);
  r1 jsonb; r2 jsonb;
  q_isaret text := format('SELECT public.test_hesabi_isaretle(%L, %L)', pg_temp.fxm('saglayici'), 'asama49b');
  q_kaldir text := format('SELECT public.test_hesabi_kaldir(%L)', pg_temp.fx('saglayici'));
  v text;
BEGIN
  INSERT INTO sonuc VALUES
    (14, 'kurgu: saglayicinin pencere icinde teklifi var', 'true', (pg_temp.fxm('beklenen_teklif')::int > 0)::text);

  v := pg_temp.dene(pg_temp.fx('admin'), q_isaret);
  INSERT INTO sonuc VALUES (15, 'isaretle: yonetici saglayiciyi isaretler', 'OK', v);
  r1 := pg_temp.rapor(52);

  INSERT INTO sonuc VALUES
    (16, 'rapor: test hesabi sayisi 1',        '1', r1 -> 'ozet' ->> 'test_hesabi'),
    (17, 'rapor: gercek saglayici bir azalir', '1',
         ((r0 -> 'ozet' ->> 'gercek_saglayici')::int - (r1 -> 'ozet' ->> 'gercek_saglayici')::int)::text),
    (18, 'rapor: isaretlenen saglayicinin teklifleri dusulur', pg_temp.fxm('beklenen_teklif'),
         (pg_temp.toplam(r0, 'teklif') - pg_temp.toplam(r1, 'teklif'))::text),
    (19, 'rapor: test hesaplari listesinde saglayici var', 'true',
         (SELECT count(*) = 1 FROM jsonb_array_elements(r1 -> 'test_hesaplari') x
           WHERE (x ->> 'id')::uuid = pg_temp.fx('saglayici'))::text);

  v := pg_temp.dene(pg_temp.fx('admin'), q_isaret);
  INSERT INTO sonuc VALUES
    (20, 'isaretle: ikinci kez isaretlemek cift kayit acmaz', '1', pg_temp.rapor(1) -> 'ozet' ->> 'test_hesabi'),
    (21, 'kaldir: musteri',                    '42501', pg_temp.dene(pg_temp.fx('musteri'), q_kaldir)),
    (22, 'kaldir: yonetici',                   'true',  pg_temp.sayi(pg_temp.fx('admin'), q_kaldir));

  r2 := pg_temp.rapor(52);
  INSERT INTO sonuc VALUES
    (23, 'rapor: isaret kalkinca teklif toplami eski haline doner', 'true',
         (pg_temp.toplam(r2, 'teklif') = pg_temp.toplam(r0, 'teklif')
          AND (r2 -> 'ozet' ->> 'test_hesabi') = '0')::text),
    (24, 'denetim kaydi: iki isaretleme ve bir kaldirma yazildi', '3',
         (SELECT count(*)::text FROM public.admin_audit_log
           WHERE target_id = pg_temp.fx('saglayici')
             AND action IN ('test_account_mark', 'test_account_unmark')));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '24 GECTI / 24',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
