-- =============================================================================
-- ASAMA 49 - Revizyon R13 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261226100000_revizyon_r13_test_hesabi_kullanim_raporu.sql sonrasi:
--   K1  test_accounts: RLS acik
--   K2  test_accounts: politika yok (dogrudan erisim kapali)
--   K3  test_accounts: anon ve authenticated icin tablo yetkisi yok
--   K4  uc fonksiyon SECURITY DEFINER ve search_path = public
--   K5  dort fonksiyonu girissiz (anon) calistiramaz
--   K6  dort fonksiyonu uyeler calistirir (yonetici denetimi govdede)
--   K7  kullanim_raporu STABLE (yazma yapmaz)
--   K8  BILGI: isaretli test hesabi sayisi
-- Hepsi ESIT olmali.
-- =============================================================================
WITH f AS (
  SELECT p.oid, p.proname, p.prosecdef, p.provolatile, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('test_hesabi_isaretle', 'test_hesabi_kaldir', 'kullanim_raporu', 'fn_r13_hafta_basi')
),
k(kontrol, deger, beklenen) AS (
  SELECT 'K1 test_accounts RLS acik',
         (SELECT relrowsecurity::text FROM pg_class WHERE oid = 'public.test_accounts'::regclass), 'true'
  UNION ALL
  SELECT 'K2 test_accounts politika sayisi',
         (SELECT count(*)::text FROM pg_policies WHERE schemaname = 'public' AND tablename = 'test_accounts'), '0'
  UNION ALL
  SELECT 'K3 test_accounts anon/authenticated tablo yetkisi',
         (SELECT count(*)::text FROM information_schema.role_table_grants
           WHERE table_schema = 'public' AND table_name = 'test_accounts'
             AND grantee IN ('anon', 'authenticated', 'PUBLIC')), '0'
  UNION ALL
  SELECT 'K4 SECURITY DEFINER + search_path=public (uc fonksiyon)',
         (SELECT count(*)::text FROM f
           WHERE proname <> 'fn_r13_hafta_basi' AND prosecdef
             AND proconfig @> ARRAY['search_path=public']), '3'
  UNION ALL
  SELECT 'K5 girissiz calistiramaz',
         (SELECT count(*)::text FROM f WHERE has_function_privilege('anon', oid, 'EXECUTE')), '0'
  UNION ALL
  SELECT 'K6 uyeler calistirir',
         (SELECT count(*)::text FROM f WHERE has_function_privilege('authenticated', oid, 'EXECUTE')), '4'
  UNION ALL
  SELECT 'K7 kullanim_raporu STABLE',
         (SELECT provolatile::text FROM f WHERE proname = 'kullanim_raporu'), 's'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K8 BILGI: isaretli test hesabi', count(*)::text, count(*)::text, 'BILGI'
  FROM public.test_accounts
 ORDER BY 1;
