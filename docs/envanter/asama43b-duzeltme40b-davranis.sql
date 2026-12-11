-- =============================================================================
-- ASAMA 43b - Duzeltme 40-B DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu: yonetici (090001), bir profesyonel ("p", kaydin konusu) ve baska bir
-- uye ("y"). On degerlendirme kaydini yalniz yoneticinin ekleyip okuyabildigi,
-- profil sahibinin kendi kaydini GOREMEDIGI, kaydin degistirilemedigi ve
-- onay durumuna dokunmadigi; tarama sarmalayicisinin yalniz yoneticiye
-- calistigi kanitlanir.
--
-- Sonuc tablosunda hepsi GECTI olmali (16 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regclass('public.profile_prechecks') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 40-B gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid) ON COMMIT DROP;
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

-- Bakan (NULL = girissiz) kayit eklemeyi dener: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.ekle(p_bakan uuid, p_konu uuid, p_ekleyen uuid, p_sonuc text DEFAULT 'dikkat')
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    INSERT INTO public.profile_prechecks (provider_id, created_by, model, sonuc, bulgular, girdi_ozeti, gorsel_sayisi)
    VALUES (p_konu, p_ekleyen, 'deneme-modeli', p_sonuc,
            jsonb_build_object('ozet', 'deneme', 'olcutler', '[]'::jsonb), 'deneme-ozeti-0001', 2);
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakanin gorebildigi, konuya ait kayit sayisi ('ENGEL' = tabloya erisim yok).
CREATE FUNCTION pg_temp.gorur(p_bakan uuid, p_konu uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    SELECT count(*)::text INTO v FROM public.profile_prechecks r WHERE r.provider_id = p_konu;
  EXCEPTION WHEN insufficient_privilege THEN
    v := 'ENGEL';
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakan tarama sarmalayicisini cagirir: "kategori:terim,..." / '(temiz)' / SQLSTATE.
CREATE FUNCTION pg_temp.tara(p_bakan uuid, p_metin text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    SELECT COALESCE(string_agg(t.kategori || ':' || t.terim, ',' ORDER BY t.kategori, t.terim), '(temiz)')
      INTO v
      FROM public.fn_duz40_yonetici_metin_tara(p_metin) t;
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- ---------------------------------------------------------------- fikstur
DO $$
BEGIN
  INSERT INTO fx VALUES ('admin', '5a4e0000-0000-4000-8000-000000090001');
  INSERT INTO fx
  SELECT 'p', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'y', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  IF (SELECT count(*) FROM fx) <> 3 THEN
    RAISE EXCEPTION 'fikstur eksik: % / 3', (SELECT count(*) FROM fx);
  END IF;
  IF EXISTS (SELECT 1 FROM public.profile_prechecks r WHERE r.provider_id = pg_temp.fx('p')) THEN
    RAISE EXCEPTION 'secilen profesyonelin on degerlendirme kaydi var; test 0 ile baslamali';
  END IF;
END $$;

-- ---------------------------------------------------------------- ekleme
DO $$ BEGIN
  INSERT INTO sonuc VALUES (1, 'girissiz ekleyemez', '42501',
    pg_temp.ekle(NULL, pg_temp.fx('p'), NULL));
  INSERT INTO sonuc VALUES (2, 'uye baskasi icin ekleyemez', '42501',
    pg_temp.ekle(pg_temp.fx('y'), pg_temp.fx('p'), pg_temp.fx('y')));
  INSERT INTO sonuc VALUES (3, 'profil sahibi kendine "sorun yok" kaydi ekleyemez', '42501',
    pg_temp.ekle(pg_temp.fx('p'), pg_temp.fx('p'), pg_temp.fx('p'), 'sorun_yok'));
  INSERT INTO sonuc VALUES (4, 'yonetici baskasinin adina ekleyemez', '42501',
    pg_temp.ekle(pg_temp.fx('admin'), pg_temp.fx('p'), pg_temp.fx('y')));
  INSERT INTO sonuc VALUES (5, 'gecersiz sonuc degeri', '23514',
    pg_temp.ekle(pg_temp.fx('admin'), pg_temp.fx('p'), pg_temp.fx('admin'), 'onayla'));
  INSERT INTO sonuc VALUES (6, 'yonetici kendi adina ekler', 'OK',
    pg_temp.ekle(pg_temp.fx('admin'), pg_temp.fx('p'), pg_temp.fx('admin')));
  INSERT INTO sonuc VALUES (7, 'yeniden degerlendirme yeni satir acar (gecmis kalir)', 'OK',
    pg_temp.ekle(pg_temp.fx('admin'), pg_temp.fx('p'), pg_temp.fx('admin'), 'sorun_yok'));
END $$;

-- ---------------------------------------------------------------- okuma / degistirme
DO $$
DECLARE
  v text;
  v_onceki text;
BEGIN
  INSERT INTO sonuc VALUES (8, 'okuma: yonetici 2, profil sahibi 0, baska uye 0, girissiz ENGEL', '2|0|0|ENGEL',
    pg_temp.gorur(pg_temp.fx('admin'), pg_temp.fx('p')) || '|' ||
    pg_temp.gorur(pg_temp.fx('p'), pg_temp.fx('p')) || '|' ||
    pg_temp.gorur(pg_temp.fx('y'), pg_temp.fx('p')) || '|' ||
    pg_temp.gorur(NULL, pg_temp.fx('p')));

  -- Kayit degistirilemez: yoneticide bile UPDATE yetkisi yok.
  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  BEGIN
    UPDATE public.profile_prechecks SET sonuc = 'sorun_yok' WHERE provider_id = pg_temp.fx('p');
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (9, 'kayit degistirilemez (yonetici dahil)', '42501', v);

  -- Profil sahibi silemez (satiri gormez); yonetici siler.
  PERFORM pg_temp.kimlik(pg_temp.fx('p'));
  DELETE FROM public.profile_prechecks WHERE provider_id = pg_temp.fx('p');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (10, 'profil sahibinin silmesi islemez', '2',
    (SELECT count(*)::text FROM public.profile_prechecks WHERE provider_id = pg_temp.fx('p')));

  -- Onay durumuna dokunmaz: kayit eklemek profilin durumunu degistirmedi.
  SELECT approval_status::text INTO v_onceki FROM public.profiles WHERE id = pg_temp.fx('p');
  v := pg_temp.ekle(pg_temp.fx('admin'), pg_temp.fx('p'), pg_temp.fx('admin'), 'ciddi');
  INSERT INTO sonuc VALUES (11, '"ciddi" kayit onay durumunu degistirmez', 'OK|ayni',
    v || '|' || CASE WHEN (SELECT approval_status::text FROM public.profiles WHERE id = pg_temp.fx('p'))
                          IS NOT DISTINCT FROM v_onceki THEN 'ayni' ELSE 'degisti' END);

  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  DELETE FROM public.profile_prechecks
   WHERE id = (SELECT id FROM public.profile_prechecks WHERE provider_id = pg_temp.fx('p')
                ORDER BY created_at DESC, id LIMIT 1);
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (12, 'yonetici kaydi silebilir', '2',
    (SELECT count(*)::text FROM public.profile_prechecks WHERE provider_id = pg_temp.fx('p')));
END $$;

-- ---------------------------------------------------------------- tarama sarmalayicisi
DO $$ BEGIN
  INSERT INTO sonuc VALUES (13, 'tarama: girissiz cagiramaz', '42501',
    pg_temp.tara(NULL, 'amk'));
  INSERT INTO sonuc VALUES (14, 'tarama: uye cagiramaz', '42501',
    pg_temp.tara(pg_temp.fx('y'), 'amk'));
  INSERT INTO sonuc VALUES (15, 'tarama: yonetici eslesmeleri gorur', 'iletisim:telefon,iletisim:whatsapp,kufur:amk',
    pg_temp.tara(pg_temp.fx('admin'), 'amk, whatsapptan yaz: 0532 123 45 67'));
  INSERT INTO sonuc VALUES (16, 'tarama: temiz metin', '(temiz)',
    pg_temp.tara(pg_temp.fx('admin'), 'Dugun ve kurumsal etkinliklerde 10 yildir canli muzik yapiyoruz.'));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '16 GECTI / 16',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
