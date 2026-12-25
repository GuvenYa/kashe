-- =============================================================================
-- ASAMA 51 - Revizyon R12.2 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261228100000_revizyon_r122_kayit_kaynagi.sql sonrasi:
--   K1  signup_sources tablosu var ve satir guvenligi acik
--   K2  tabloda politika yok (dogrudan okuma kapali)
--   K3  girissiz ve uyelerin tabloda hicbir yetkisi yok
--   K4  profil tetikleyicisi kurulu ve etkin
--   K5  raporu girissiz calistiramaz, uye cagirabilir (icinde yonetici kontrolu)
--   K6  tetikleyici fonksiyonunu girissiz ve uyeler calistiramaz
--   K7  etiket dogrulamasi: duzeltir ve uymayani reddeder
--   K8  beyan dogrulamasi: yalniz sabit liste
--   K9  BILGI: kayitli kaynak satiri
-- Hepsi ESIT olmali.
-- =============================================================================
WITH k(kontrol, deger, beklenen) AS (
  SELECT 'K1 tablo ve satir guvenligi',
         (SELECT relrowsecurity::text FROM pg_class WHERE oid = to_regclass('public.signup_sources')), 'true'
  UNION ALL
  SELECT 'K2 politika sayisi',
         (SELECT count(*)::text FROM pg_policies WHERE schemaname = 'public' AND tablename = 'signup_sources'), '0'
  UNION ALL
  SELECT 'K3 girissiz ya da uye tablo yetkisi',
         (SELECT count(*)::text FROM information_schema.role_table_grants
           WHERE table_schema = 'public' AND table_name = 'signup_sources'
             AND grantee IN ('anon', 'authenticated', 'PUBLIC')), '0'
  UNION ALL
  SELECT 'K4 tetikleyici etkin',
         (SELECT count(*)::text FROM pg_trigger
           WHERE tgrelid = 'public.profiles'::regclass AND tgname = 'trg_r122_kayit_kaynagi' AND tgenabled = 'O'), '1'
  UNION ALL
  SELECT 'K5 rapor yetkisi (girissiz|uye)',
         (SELECT has_function_privilege('anon', p.oid, 'EXECUTE')::text || '|' || has_function_privilege('authenticated', p.oid, 'EXECUTE')::text
            FROM pg_proc p WHERE p.proname = 'kayit_kaynagi_raporu' AND p.pronamespace = 'public'::regnamespace), 'false|true'
  UNION ALL
  SELECT 'K6 tetikleyici fonksiyonu (girissiz|uye)',
         (SELECT has_function_privilege('anon', p.oid, 'EXECUTE')::text || '|' || has_function_privilege('authenticated', p.oid, 'EXECUTE')::text
            FROM pg_proc p WHERE p.proname = 'fn_r122_kayit_kaynagi' AND p.pronamespace = 'public'::regnamespace), 'false|false'
  UNION ALL
  SELECT 'K7 etiket dogrulamasi',
         concat_ws('|', COALESCE(public.fn_r122_etiket('  Instagram '), 'BOS'),
                        COALESCE(public.fn_r122_etiket('a b'), 'BOS'),
                        COALESCE(public.fn_r122_etiket('<script>'), 'BOS'),
                        COALESCE(public.fn_r122_etiket(repeat('a', 61)), 'BOS'),
                        (COALESCE(public.fn_r122_etiket(repeat('a', 60)), 'BOS') = repeat('a', 60))::text,
                        COALESCE(public.fn_r122_etiket(''), 'BOS')),
         'instagram|BOS|BOS|BOS|true|BOS'
  UNION ALL
  SELECT 'K8 beyan dogrulamasi',
         concat_ws('|', COALESCE(public.fn_r122_beyan('tavsiye'), 'BOS'),
                        COALESCE(public.fn_r122_beyan('Tavsiye'), 'BOS'),
                        COALESCE(public.fn_r122_beyan('baska'), 'BOS')),
         'tavsiye|BOS|BOS'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K9 BILGI: kaynak satiri', count(*)::text, count(*)::text, 'BILGI'
  FROM public.signup_sources
 ORDER BY 1;
