-- =============================================================================
-- ASAMA 51b - Revizyon R12.2 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
--
-- Kurgu
--   Alti deneme uyesi dogrudan auth.users tablosuna eklenir (e-posta
--   GONDERILMEZ); kayit tetikleyicisi profili, R12.2 tetikleyicisi kaynak
--   satirini olusturur. Bir uye icin tetikleyici bilerek hataya dusurulur:
--   kayit yine tamamlanmalidir.
--   Bu adim "kayit kaynagi yazilamadi" uyarisi (WARNING) uretir: beklenen durumdur.
--
-- Sonuc tablosunda hepsi GECTI olmali (21 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regclass('public.signup_sources') IS NULL THEN
    RAISE EXCEPTION 'Revizyon R12.2 gocu uygulanmamis';
  END IF;
  IF to_regclass('public.test_accounts') IS NULL THEN
    RAISE EXCEPTION 'Revizyon R13 gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;

-- Bakan (NULL = girissiz) verilen komutu calistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN
    PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
    EXECUTE 'SET LOCAL ROLE anon';
  ELSE
    PERFORM set_config('request.jwt.claims', json_build_object('sub', p_bakan, 'role', 'authenticated')::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
  END IF;
  BEGIN
    EXECUTE p_sql;
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN v;
END $f$;

-- Yonetici olarak raporu alir.
CREATE FUNCTION pg_temp.rapor_al(p_bakan uuid) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_bakan, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v := public.kayit_kaynagi_raporu();
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN v;
END $f$;

-- Rapordaki beyan satirindan bir sayiyi verir (satir yoksa 0).
CREATE FUNCTION pg_temp.b(p_rapor jsonb, p_kaynak text, p_alan text) RETURNS integer LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT (e->>p_alan)::int FROM jsonb_array_elements(p_rapor->'beyan') e WHERE e->>'kaynak' = p_kaynak), 0)
$f$;

-- Kaynak satirini tek metin olarak verir ('YOK' = satir yok).
CREATE FUNCTION pg_temp.satir(p_id uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT concat_ws('|', COALESCE(self_reported, '-'), COALESCE(utm_source, '-'),
                                         COALESCE(utm_medium, '-'), COALESCE(utm_campaign, '-'))
                     FROM public.signup_sources WHERE profile_id = p_id), 'YOK')
$f$;

DO $$
DECLARE
  v_admin   uuid := '5a4e0000-0000-4000-8000-000000090001';
  v_musteri uuid := '5a4e0000-0000-4000-8000-000000040001';
  u1 uuid := '7e570000-0000-4000-8000-000000000001';
  u2 uuid := '7e570000-0000-4000-8000-000000000002';
  u3 uuid := '7e570000-0000-4000-8000-000000000003';
  u4 uuid := '7e570000-0000-4000-8000-000000000004';
  u5 uuid := '7e570000-0000-4000-8000-000000000005';
  u6 uuid := '7e570000-0000-4000-8000-000000000006';
  v_u5 text := 'OK';
  v_once jsonb; v_rapor jsonb; v_sonra jsonb;
  v_toplam integer;
BEGIN
  v_once := pg_temp.rapor_al(v_admin);

  INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
    (u1, 'r122test+1@kashe.net', '{"full_name":"R122 Bir","role":"client","signup_source":"tavsiye","utm_source":" Instagram ","utm_medium":"paid_social","utm_campaign":"r122-test-a"}'::jsonb),
    (u2, 'r122test+2@kashe.net', '{"full_name":"R122 Iki","role":"professional","signup_source":"<script>","utm_source":"a b","utm_campaign":{"x":1}}'::jsonb),
    (u3, 'r122test+3@kashe.net', '{"full_name":"R122 Uc","role":"client"}'::jsonb),
    (u4, 'r122test+4@kashe.net', '{"full_name":"R122 Dort","role":"agency","company_name":"R122 Ajans","signup_source":"uydurma","utm_campaign":"r122-test-b"}'::jsonb),
    (u6, 'r122test+6@kashe.net', '{"full_name":"R122 Alti","role":"professional","utm_source":"r122-test-d"}'::jsonb);

  -- tetikleyiciyi bilerek hataya dusur: bu etiket kisita takilir
  ALTER TABLE public.signup_sources
    ADD CONSTRAINT r122_test_patlat CHECK (utm_campaign IS DISTINCT FROM 'r122-patlat');
  BEGIN
    INSERT INTO auth.users (id, email, raw_user_meta_data) VALUES
      (u5, 'r122test+5@kashe.net', '{"full_name":"R122 Bes","role":"client","utm_campaign":"r122-patlat"}'::jsonb);
  EXCEPTION WHEN OTHERS THEN
    v_u5 := 'KAYIT DUSTU: ' || SQLSTATE;
  END;
  ALTER TABLE public.signup_sources DROP CONSTRAINT r122_test_patlat;

  v_rapor := pg_temp.rapor_al(v_admin);
  SELECT count(*) INTO v_toplam FROM public.profiles p
   WHERE NOT COALESCE(p.is_admin, false)
     AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id);

  INSERT INTO sonuc VALUES
    (1, 'gecerli kayit: beyan ve etiketler duzeltilerek yazilir', 'tavsiye|instagram|paid_social|r122-test-a', pg_temp.satir(u1)),
    (2, 'gecersiz degerler yazilmaz', 'YOK', pg_temp.satir(u2)),
    (3, 'gecersiz degerlerle kayit yine tamamlanir', '1',
        (SELECT count(*)::text FROM public.profiles WHERE id = u2)),
    (4, 'kaynak verilmeyen kayit: satir yok', 'YOK', pg_temp.satir(u3)),
    (5, 'kismi: gecersiz beyan atilir, gecerli etiket yazilir', '-|-|-|r122-test-b', pg_temp.satir(u4)),
    (6, 'tetikleyici hatasi kaydi dusurmez', 'OK|1|YOK',
        v_u5 || '|' || (SELECT count(*)::text FROM public.profiles WHERE id = u5) || '|' || pg_temp.satir(u5)),
    (7, 'tablo: girissiz okuyamaz', '42501', pg_temp.dene(NULL, 'SELECT count(*) FROM public.signup_sources')),
    (8, 'tablo: uye okuyamaz', '42501', pg_temp.dene(v_musteri, 'SELECT count(*) FROM public.signup_sources')),
    (9, 'tablo: uye yazamaz', '42501',
        pg_temp.dene(v_musteri, 'INSERT INTO public.signup_sources (profile_id, self_reported) VALUES (''5a4e0000-0000-4000-8000-000000040001'', ''tavsiye'')')),
    (10, 'tablo: uye degistiremez', '42501',
        pg_temp.dene(u1, 'UPDATE public.signup_sources SET self_reported = ''arama'' WHERE profile_id = ''7e570000-0000-4000-8000-000000000001''')),
    (11, 'rapor: girissiz calistiramaz', '42501', pg_temp.dene(NULL, 'SELECT public.kayit_kaynagi_raporu()')),
    (12, 'rapor: musteri calistiramaz', '42501', pg_temp.dene(v_musteri, 'SELECT public.kayit_kaynagi_raporu()')),
    (13, 'rapor: toplam kayit bagimsiz sayimla ayni', v_toplam::text, v_rapor->>'toplam_kayit'),
    (14, 'rapor: beyan satirlarinin toplami toplam kayit', v_rapor->>'toplam_kayit',
        (SELECT COALESCE(sum((e->>'kayit')::int), 0)::text FROM jsonb_array_elements(v_rapor->'beyan') e)),
    (15, 'rapor: alti yeni uyeden kaynagi olan uc kisi eklendi',
        ((v_once->>'toplam_kayit')::int + 6) || '|' || ((v_once->>'kaynagi_olan')::int + 3),
        (v_rapor->>'toplam_kayit') || '|' || (v_rapor->>'kaynagi_olan')),
    (16, 'rapor: etiket satirlari dogru sayilir (kayit|musteri|saglayici)', 'a:1|1|0 b:1|0|1 d:1|0|1',
        'a:' || COALESCE((SELECT concat_ws('|', e->>'kayit', e->>'musteri', e->>'saglayici')
                            FROM jsonb_array_elements(v_rapor->'utm') e
                           WHERE e->>'kaynak' = 'instagram' AND e->>'ortam' = 'paid_social' AND e->>'kampanya' = 'r122-test-a'), 'YOK')
        || ' b:' || COALESCE((SELECT concat_ws('|', e->>'kayit', e->>'musteri', e->>'saglayici')
                                FROM jsonb_array_elements(v_rapor->'utm') e
                               WHERE e->>'kaynak' IS NULL AND e->>'kampanya' = 'r122-test-b'), 'YOK')
        || ' d:' || COALESCE((SELECT concat_ws('|', e->>'kayit', e->>'musteri', e->>'saglayici')
                                FROM jsonb_array_elements(v_rapor->'utm') e
                               WHERE e->>'kaynak' = 'r122-test-d' AND e->>'kampanya' IS NULL), 'YOK')),
    (21, 'rapor: beyan satirlarindaki artis dogru (kayit|musteri|saglayici)', 'tavsiye:1|1|0 belirtilmedi:5|2|3',
        'tavsiye:' || concat_ws('|', pg_temp.b(v_rapor, 'tavsiye', 'kayit') - pg_temp.b(v_once, 'tavsiye', 'kayit'),
                                     pg_temp.b(v_rapor, 'tavsiye', 'musteri') - pg_temp.b(v_once, 'tavsiye', 'musteri'),
                                     pg_temp.b(v_rapor, 'tavsiye', 'saglayici') - pg_temp.b(v_once, 'tavsiye', 'saglayici'))
        || ' belirtilmedi:' || concat_ws('|', pg_temp.b(v_rapor, 'belirtilmedi', 'kayit') - pg_temp.b(v_once, 'belirtilmedi', 'kayit'),
                                              pg_temp.b(v_rapor, 'belirtilmedi', 'musteri') - pg_temp.b(v_once, 'belirtilmedi', 'musteri'),
                                              pg_temp.b(v_rapor, 'belirtilmedi', 'saglayici') - pg_temp.b(v_once, 'belirtilmedi', 'saglayici'))),
    (17, 'rapor: ciktida kisi bilgisi yok', 'true',
        (SELECT COALESCE(bool_and(NOT (e ?| ARRAY['id', 'profile_id', 'email', 'ad', 'full_name'])), true)::text
           FROM jsonb_array_elements((v_rapor->'beyan') || (v_rapor->'utm')) e));

  -- test hesabi isaretlenen uye rapordan duser
  INSERT INTO public.test_accounts (profile_id, note, created_by) VALUES (u1, 'asama51b', v_admin);
  v_sonra := pg_temp.rapor_al(v_admin);
  INSERT INTO sonuc VALUES
    (18, 'rapor: test hesabi isaretlenen uye sayilmaz',
        ((v_rapor->>'toplam_kayit')::int - 1) || '|' || ((v_rapor->>'kaynagi_olan')::int - 1) || '|0',
        (v_sonra->>'toplam_kayit') || '|' || (v_sonra->>'kaynagi_olan') || '|' ||
        (SELECT count(*)::text FROM jsonb_array_elements(v_sonra->'utm') e WHERE e->>'kampanya' = 'r122-test-a'));

  -- kaynak yalniz KAYIT aninda yazilir: sonradan degisen uye bilgisi ve profil guncellemesi satiri degistirmez
  UPDATE auth.users SET raw_user_meta_data = raw_user_meta_data || '{"signup_source":"arama","utm_campaign":"r122-test-c"}'::jsonb WHERE id = u4;
  UPDATE public.profiles SET company_name = 'R122 Ajans B' WHERE id = u4;
  INSERT INTO sonuc VALUES
    (19, 'kaynak yalniz kayit aninda yazilir (sonraki guncelleme degistirmez)', '-|-|-|r122-test-b', pg_temp.satir(u4));
  DELETE FROM auth.users WHERE id = u4;
  INSERT INTO sonuc VALUES
    (20, 'uye silinince kaynak satiri da silinir', 'YOK', pg_temp.satir(u4));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '21 GECTI / 21',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
