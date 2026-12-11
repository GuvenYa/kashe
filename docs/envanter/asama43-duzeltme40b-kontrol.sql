-- =============================================================================
-- ASAMA 43 - Duzeltme 40-B kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261211210000_duzeltme_40b_profil_on_degerlendirme.sql sonrasi:
--   K1  profile_prechecks var, RLS acik
--   K2  politikalar: SELECT / INSERT / DELETE, ucu de yalniz yonetici;
--       UPDATE politikasi yok
--   K3  INSERT: ekleyen = cagiran (created_by = auth.uid())
--   K4  uyenin tablo yetkisi: SELECT, INSERT, DELETE var; UPDATE yok
--   K5  girissiz rolun hicbir yetkisi yok
--   K6  sonuc kisiti: sorun_yok | dikkat | ciddi
--   K7  (provider_id, created_at) indeksi
--   K8  fn_duz40_yonetici_metin_tara: SECURITY DEFINER + search_path, icinde
--       yonetici kontrolu; uyeler cagirir, girissiz ve PUBLIC cagiramaz
--   K9  asil tarama fonksiyonu hala kimseye acik degil
--   K10 BILGI: kayit sayisi
--   K11 BILGI: en az bir kaydi olan profil
-- K1-K9 ESIT olmali. Davranis testi: asama43b (YALNIZ dal).
-- =============================================================================

WITH t AS (
  SELECT c.* FROM pg_class c WHERE c.oid = to_regclass('public.profile_prechecks')
),
pol AS (
  SELECT po.*,
         pg_get_expr(po.polqual, po.polrelid) AS kullan,
         pg_get_expr(po.polwithcheck, po.polrelid) AS kosul
    FROM pg_policy po, t WHERE po.polrelid = t.oid
),
fy AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz40_yonetici_metin_tara(text)')
),
ft AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz40_metin_tara(text)')
),
k AS (
  SELECT 'K1 tablo var, RLS acik' AS kontrol,
         (SELECT count(*) FROM t WHERE t.relrowsecurity) AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 politikalar: oku / ekle / sil, yalniz yonetici',
         (SELECT count(*) FROM pol
           WHERE pol.polroles = ARRAY['authenticated'::regrole::oid]
             AND ((pol.polcmd = 'r' AND pol.kullan LIKE '%is_admin(auth.uid())%')
               OR (pol.polcmd = 'a' AND pol.kosul LIKE '%is_admin(auth.uid())%')
               OR (pol.polcmd = 'd' AND pol.kullan LIKE '%is_admin(auth.uid())%')))
         + (SELECT count(*) FROM pol WHERE pol.polcmd IN ('w', '*')) * 100, 3
  UNION ALL
  SELECT 'K3 ekleyen = cagiran',
         (SELECT count(*) FROM pol
           WHERE pol.polcmd = 'a' AND pol.kosul LIKE '%created_by = auth.uid()%'), 1
  UNION ALL
  SELECT 'K4 uye: SELECT, INSERT, DELETE var; UPDATE yok',
         (SELECT count(*) FROM t
           WHERE has_table_privilege('authenticated', t.oid, 'SELECT')
             AND has_table_privilege('authenticated', t.oid, 'INSERT')
             AND has_table_privilege('authenticated', t.oid, 'DELETE')
             AND NOT has_table_privilege('authenticated', t.oid, 'UPDATE')), 1
  UNION ALL
  SELECT 'K5 girissiz rolun yetkisi yok',
         (SELECT count(*) FROM t
           WHERE has_table_privilege('anon', t.oid, 'SELECT, INSERT, UPDATE, DELETE')), 0
  UNION ALL
  SELECT 'K6 sonuc kisiti',
         (SELECT count(*) FROM pg_constraint c, t
           WHERE c.conrelid = t.oid AND c.conname = 'profile_prechecks_sonuc_check'
             AND pg_get_constraintdef(c.oid) LIKE '%sorun_yok%'
             AND pg_get_constraintdef(c.oid) LIKE '%dikkat%'
             AND pg_get_constraintdef(c.oid) LIKE '%ciddi%'), 1
  UNION ALL
  SELECT 'K7 (provider_id, created_at) indeksi',
         (SELECT count(*) FROM pg_indexes i
           WHERE i.schemaname = 'public' AND i.indexname = 'profile_prechecks_provider_idx'), 1
  UNION ALL
  SELECT 'K8 yonetici tarama sarmalayicisi',
         (SELECT count(*) FROM fy
           WHERE fy.prosecdef
             AND EXISTS (SELECT 1 FROM unnest(fy.proconfig) c WHERE c LIKE 'search_path=%')
             AND fy.prosrc LIKE '%NOT public.is_admin(auth.uid())%'
             AND has_function_privilege('authenticated', fy.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fy.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(fy.proacl, acldefault('f', fy.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 1
  UNION ALL
  SELECT 'K9 asil tarama fonksiyonu kimseye acik degil',
         (SELECT count(*) FROM ft
           WHERE NOT has_function_privilege('authenticated', ft.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', ft.oid, 'EXECUTE')), 1
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K10 BILGI: on degerlendirme kaydi', count(*), count(*), 'BILGI'
  FROM public.profile_prechecks
UNION ALL
SELECT 'K11 BILGI: kaydi olan profil', count(DISTINCT provider_id), count(DISTINCT provider_id), 'BILGI'
  FROM public.profile_prechecks;
