-- =============================================================================
-- ASAMA 41 - Duzeltme 33 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261211150000_duzeltme_33_iptal_gecmisi.sql sonrasi:
--   K1  fn_duz33_iptal_gecmisi(uuid[]) var: SECURITY DEFINER + search_path,
--       STABLE
--   K2  uyeler cagirabilir
--   K3  girissiz rol cagiramaz
--   K4  PUBLIC'e acik degil (proacl'de herkese EXECUTE yok)
--   K5  donus yalniz iki sutun: musteri_id uuid, iptal_sayisi integer
--   K6  kapi: sohbette MUSTERI TARAFININ mesaji araniyor (tek tarafli sohbet
--       yetmez) ve teklif topla alicisi dali var
--   K7  sayim: iptal eden musteri tarafi, saglayici haric, son 12 ay
--   K8  quote_requests(customer_id) indeksi var
--   K9  BILGI: son 12 ayda musteri tarafinin iptal ettigi rezervasyon
--   K10 BILGI: rozeti "Son 12 ayda N iptal" (N >= 1) cikacak musteri
-- K1-K8 ESIT olmali. Davranis testi: asama41b (YALNIZ dal).
-- =============================================================================

WITH f AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz33_iptal_gecmisi(uuid[])')
),
k AS (
  SELECT 'K1 fonksiyon: SECURITY DEFINER, search_path, STABLE' AS kontrol,
         (SELECT count(*) FROM f
           WHERE f.prosecdef AND f.provolatile = 's'
             AND EXISTS (SELECT 1 FROM unnest(f.proconfig) c WHERE c LIKE 'search_path=%')) AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 uyeler cagirabilir',
         (SELECT count(*) FROM f WHERE has_function_privilege('authenticated', f.oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K3 girissiz rol cagiramaz',
         (SELECT count(*) FROM f WHERE has_function_privilege('anon', f.oid, 'EXECUTE')), 0
  UNION ALL
  SELECT 'K4 PUBLIC''e acik degil',
         (SELECT count(*) FROM f, aclexplode(COALESCE(f.proacl, acldefault('f', f.proowner))) a
           WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE'), 0
  UNION ALL
  SELECT 'K5 donus: musteri_id uuid, iptal_sayisi integer',
         (SELECT count(*) FROM f
           WHERE f.proretset
             AND f.proargnames = ARRAY['p_musteriler', 'musteri_id', 'iptal_sayisi']
             AND f.proallargtypes = ARRAY['uuid[]'::regtype::oid, 'uuid'::regtype::oid, 'integer'::regtype::oid]
             AND f.proargmodes = ARRAY['i', 't', 't']::"char"[]), 1
  UNION ALL
  SELECT 'K6 kapi: musteri mesaji + teklif topla alicisi',
         (SELECT count(*) FROM f
           WHERE f.prosrc LIKE '%ms.sender_id = c.customer_id%'
             AND f.prosrc LIKE '%ms.sender_id <> auth.uid()%'
             AND f.prosrc LIKE '%quote_request_recipients%'
             AND f.prosrc LIKE '%conversation_assignees%'), 1
  UNION ALL
  SELECT 'K7 sayim: musteri tarafi, saglayici haric, 12 ay',
         (SELECT count(*) FROM f
           WHERE f.prosrc LIKE '%b.cancelled_by = z.id%'
             AND f.prosrc LIKE '%b.cancelled_by IS DISTINCT FROM b.professional_id%'
             AND f.prosrc LIKE '%interval ''12 months''%'), 1
  UNION ALL
  SELECT 'K8 quote_requests(customer_id) indeksi',
         (SELECT count(*) FROM pg_indexes
           WHERE schemaname = 'public' AND indexname = 'quote_requests_customer_id_idx'), 1
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K9 BILGI: son 12 ayda musteri tarafinin iptali', count(*), count(*), 'BILGI'
  FROM public.bookings b
 WHERE b.status = 'cancelled' AND b.cancelled_by IS NOT NULL
   AND COALESCE(b.cancelled_at, b.created_at) >= now() - interval '12 months'
   AND b.cancelled_by IS DISTINCT FROM b.professional_id
   AND b.cancelled_by IS DISTINCT FROM b.seller_provider_id
   AND (b.cancelled_by = b.customer_id
        OR EXISTS (SELECT 1 FROM public.organizations o
                     JOIN public.organization_memberships om ON om.organization_id = o.id
                    WHERE o.legacy_profile_id = b.customer_id AND om.user_id = b.cancelled_by))
UNION ALL
SELECT 'K10 BILGI: en az bir kendi iptali olan musteri', count(DISTINCT b.customer_id), count(DISTINCT b.customer_id), 'BILGI'
  FROM public.bookings b
 WHERE b.status = 'cancelled' AND b.cancelled_by IS NOT NULL
   AND COALESCE(b.cancelled_at, b.created_at) >= now() - interval '12 months'
   AND b.cancelled_by IS DISTINCT FROM b.professional_id
   AND b.cancelled_by IS DISTINCT FROM b.seller_provider_id
   AND (b.cancelled_by = b.customer_id
        OR EXISTS (SELECT 1 FROM public.organizations o
                     JOIN public.organization_memberships om ON om.organization_id = o.id
                    WHERE o.legacy_profile_id = b.customer_id AND om.user_id = b.cancelled_by));
