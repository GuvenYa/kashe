-- =============================================================================
-- ASAMA 46 - Duzeltme 44 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261222100000_duzeltme_44_musteri_adi_kisa.sql sonrasi:
--   K1  fn_duz44_kamu_adi: degismez (IMMUTABLE), search_path sabit, ilk kelime +
--       son kelimenin bas harfi
--   K2  fn_duz44_taraf_adi: degismez, search_path sabit; unvan / ajans / kamu adi
--   K3  iki yardimci: uyeler cagirir, girissiz ve PUBLIC cagiramaz
--   K4  teklif yaniti bildirimi musteri adini taraf adi kuraliyla yazar
--   K5  yeni teklif bildirimi profesyonel adini taraf adi kuraliyla yazar
--   K6  teklif dosyasini talebe baglama alici adini taraf adi kuraliyla yazar
--   K7  uc fonksiyon hala SECURITY DEFINER + search_path; baglama fonksiyonunu
--       uyeler cagirir, girissiz cagiramaz
--   K8  iki bildirim tetikleyicisi yerinde ve ACIK
--   K9  BILGI: kamu adi ile tam adi FARKLI olan musteri / kurumsal profil sayisi
-- K1-K8 ESIT olmali. Davranis testi: asama46b (YALNIZ dal).
-- =============================================================================

WITH f AS (
  SELECT p.oid, p.proname, p.prosrc, p.prosecdef, p.provolatile, p.proconfig, p.proacl, p.proowner
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('fn_duz44_kamu_adi', 'fn_duz44_taraf_adi',
                       'on_quote_responded_notify_professional',
                       'on_quote_insert_notify_customer', 'proposal_link_conversation')
),
k AS (
  SELECT 'K1 kamu adi fonksiyonu: degismez, search_path, ilk kelime + bas harf' AS kontrol,
         (SELECT count(*) FROM f
           WHERE f.proname = 'fn_duz44_kamu_adi' AND f.provolatile = 'i'
             AND EXISTS (SELECT 1 FROM unnest(f.proconfig) c WHERE c LIKE 'search_path=%')
             AND f.prosrc LIKE '%p[1] || '' '' || upper(translate(left(p[n], 1)%') AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 taraf adi fonksiyonu: degismez, search_path, unvan / ajans / kamu adi',
         (SELECT count(*) FROM f
           WHERE f.proname = 'fn_duz44_taraf_adi' AND f.provolatile = 'i'
             AND EXISTS (SELECT 1 FROM unnest(f.proconfig) c WHERE c LIKE 'search_path=%')
             AND f.prosrc LIKE '%p_rol IN (''business'', ''agency'')%'
             AND f.prosrc LIKE '%WHEN p_rol = ''agency'' THEN%'
             AND f.prosrc LIKE '%ELSE public.fn_duz44_kamu_adi(p_ad)%'), 1
  UNION ALL
  SELECT 'K3 yardimcilar: uyeler cagirir, girissiz ve PUBLIC cagiramaz',
         (SELECT count(*) FROM f
           WHERE f.proname IN ('fn_duz44_kamu_adi', 'fn_duz44_taraf_adi')
             AND has_function_privilege('authenticated', f.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', f.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(f.proacl, acldefault('f', f.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 2
  UNION ALL
  SELECT 'K4 teklif yaniti bildirimi: musteri adi taraf adi kuraliyla',
         (SELECT count(*) FROM f
           WHERE f.proname = 'on_quote_responded_notify_professional'
             AND f.prosrc LIKE '%fn_duz44_taraf_adi(p.role::text, p.full_name, p.company_name)%'
             AND f.prosrc NOT LIKE '%SELECT p.full_name INTO customer_name%'), 1
  UNION ALL
  SELECT 'K5 yeni teklif bildirimi: profesyonel adi taraf adi kuraliyla',
         (SELECT count(*) FROM f
           WHERE f.proname = 'on_quote_insert_notify_customer'
             AND f.prosrc LIKE '%fn_duz44_taraf_adi(p.role::text, p.full_name, p.company_name)%'
             AND f.prosrc NOT LIKE '%SELECT c.customer_id, p.full_name%'), 1
  UNION ALL
  SELECT 'K6 teklif dosyasi baglama: alici adi taraf adi kuraliyla',
         (SELECT count(*) FROM f
           WHERE f.proname = 'proposal_link_conversation'
             AND f.prosrc LIKE '%fn_duz44_taraf_adi(pf.role::text, pf.full_name, pf.company_name)%'
             AND f.prosrc NOT LIKE '%ELSE NULLIF(trim(pf.full_name), '''') END%'), 1
  UNION ALL
  SELECT 'K7 uc fonksiyon: definer + search_path; baglamayi uyeler cagirir, girissiz cagiramaz',
         (SELECT count(*) FROM f
           WHERE f.proname IN ('on_quote_responded_notify_professional',
                               'on_quote_insert_notify_customer', 'proposal_link_conversation')
             AND f.prosecdef
             AND EXISTS (SELECT 1 FROM unnest(f.proconfig) c WHERE c LIKE 'search_path=%'))
         + (SELECT count(*) FROM f
             WHERE f.proname = 'proposal_link_conversation'
               AND has_function_privilege('authenticated', f.oid, 'EXECUTE')
               AND NOT has_function_privilege('anon', f.oid, 'EXECUTE')) * 10, 13
  UNION ALL
  SELECT 'K8 iki bildirim tetikleyicisi yerinde ve acik',
         (SELECT count(*) FROM pg_trigger t
           WHERE t.tgrelid = to_regclass('public.quotes') AND NOT t.tgisinternal AND t.tgenabled = 'O'
             AND (   (t.tgname = 'on_quote_insert_notify_customer'
                      AND t.tgfoid = to_regprocedure('public.on_quote_insert_notify_customer()'))
                  OR (t.tgname = 'on_quote_responded_notify_professional'
                      AND t.tgfoid = to_regprocedure('public.on_quote_responded_notify_professional()')))), 2
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K9 BILGI: adi kisalan musteri / kurumsal profil', count(*), count(*), 'BILGI'
  FROM public.profiles pf
 WHERE pf.role IN ('client', 'business')
   AND btrim(COALESCE(pf.full_name, '')) LIKE '% %';
