-- =============================================================================
-- ASAMA 47 - Guvenlik 12 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261225100000_guvenlik_12_hedef_kontrolu.sql sonrasi:
--   K1  fn_guv12_saglayici_ulasilir: SECURITY DEFINER + search_path, STABLE; rol
--       (profesyonel / ajans), yayin ve iliski (`fn_guv10_saglayici_iliskili`)
--       arar; uyeler cagirir, girissiz ve PUBLIC cagiramaz
--   K2  fn_guv12_ekip_uyesi_uygun: ayni ozellikler; havuz kaydindan tureyen
--       saglayiciyi, yayini ve iliskiyi arar
--   K3  `conversations_insert_customer`: eski iki kosul + hedef denetimi
--   K4  "Customers add recipients to own requests": eski iki kosul + hedef denetimi
--   K5  `crew_members_insert`: ekip yetkisi + saglayici denetimi
--   K6  ekleme politikasi sayilari degismedi (sohbet 2, alici 1, ekip uyesi 1)
--   K7  `rfp_invite`: yayin / iliski kosulu tur kontrolunden ONCE; definer;
--       uyeler cagirir, girissiz cagiramaz
--   K8  `service_addons` okuma politikalari tam uc tane (sahibi, yayindaki
--       profilin etkin satirlari, yonetici); "herkes okur" yok
--   K9  `agency_members`: "herkese acik" politika yok; okuma politikasi yalniz
--       yonetici
--   K10 bu iki tabloda kosulu `true` olan okuma politikasi yok
--   K11 BILGI: hedefi saglayici OLMAYAN sohbet (gecmis veri)
--   K12 BILGI: hedefi yayinda olmayan saglayici olan sohbet (gecmis veri)
--   K13 BILGI: saglayici olmayan ya da yayinda olmayan alici satiri (gecmis veri)
--   K14 BILGI: yayinda olmayan saglayicili ekip uyesi (gecmis veri)
--   K15 BILGI: yayinda olmayan profillerin ek hizmet satiri (artik yabanciya kapali)
--   K16 BILGI: eski uyelik tablosundaki satir (artik yabanciya kapali)
-- K1-K10 ESIT olmali. Davranis testi: asama47b (YALNIZ dal).
-- Gecmis veri (K11 - K14) DEGISMEZ: kural yalniz yeni yazimlara uygulanir.
-- =============================================================================

WITH pol AS (
  SELECT po.polname, po.polcmd, po.polroles, c.relname,
         pg_get_expr(po.polqual, po.polrelid) AS kullan,
         pg_get_expr(po.polwithcheck, po.polrelid) AS kosul
    FROM pg_policy po
    JOIN pg_class c ON c.oid = po.polrelid
   WHERE po.polrelid IN (to_regclass('public.conversations'), to_regclass('public.quote_request_recipients'),
                         to_regclass('public.crew_members'), to_regclass('public.service_addons'),
                         to_regclass('public.agency_members'))
),
fu AS (
  SELECT p.* FROM pg_proc p WHERE p.oid = to_regprocedure('public.fn_guv12_saglayici_ulasilir(uuid)')
),
fe AS (
  SELECT p.* FROM pg_proc p WHERE p.oid = to_regprocedure('public.fn_guv12_ekip_uyesi_uygun(uuid,uuid)')
),
fr AS (
  SELECT p.* FROM pg_proc p WHERE p.oid = to_regprocedure('public.rfp_invite(uuid,uuid)')
),
k AS (
  SELECT 'K1 hedef fonksiyonu: definer, search_path, stable, yalniz uyeler; rol + yayin + iliski' AS kontrol,
         (SELECT count(*) FROM fu
           WHERE fu.prosecdef
             AND fu.provolatile = 's'
             AND EXISTS (SELECT 1 FROM unnest(fu.proconfig) c WHERE c LIKE 'search_path=%')
             AND fu.prosrc LIKE '%NOT IN (''professional'', ''agency'')%'
             AND fu.prosrc LIKE '%v_yayinda IS TRUE%'
             AND fu.prosrc LIKE '%fn_guv10_saglayici_iliskili(p_hedef)%'
             AND has_function_privilege('authenticated', fu.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fu.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(fu.proacl, acldefault('f', fu.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')) AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 ekip fonksiyonu: definer, search_path, stable, yalniz uyeler; havuz + yayin + iliski',
         (SELECT count(*) FROM fe
           WHERE fe.prosecdef
             AND fe.provolatile = 's'
             AND EXISTS (SELECT 1 FROM unnest(fe.proconfig) c WHERE c LIKE 'search_path=%')
             AND fe.prosrc LIKE '%pr.talent_id = r.talent_id%'
             AND fe.prosrc LIKE '%pr.is_published%'
             AND fe.prosrc LIKE '%fn_guv10_saglayici_iliskili(p_saglayici)%'
             AND has_function_privilege('authenticated', fe.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fe.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(fe.proacl, acldefault('f', fe.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 1
  UNION ALL
  SELECT 'K3 sohbet (musteri tarafi): eski iki kosul + hedef denetimi',
         (SELECT count(*) FROM pol
           WHERE pol.relname = 'conversations' AND pol.polname = 'conversations_insert_customer' AND pol.polcmd = 'a'
             AND pol.kosul LIKE '%auth.uid() = customer_id%'
             AND pol.kosul LIKE '%has_business_role(customer_id%'
             AND pol.kosul LIKE '%fn_guv12_saglayici_ulasilir(professional_id)%'), 1
  UNION ALL
  SELECT 'K4 teklif talebi alicisi: eski iki kosul + hedef denetimi',
         (SELECT count(*) FROM pol
           WHERE pol.relname = 'quote_request_recipients'
             AND pol.polname = 'Customers add recipients to own requests' AND pol.polcmd = 'a'
             AND pol.kosul LIKE '%owns_quote_request(request_id, auth.uid())%'
             AND pol.kosul LIKE '%has_business_role_on_request(request_id%'
             AND pol.kosul LIKE '%fn_guv12_saglayici_ulasilir(professional_id)%'), 1
  UNION ALL
  SELECT 'K5 ekip uyesi: ekip yetkisi + saglayici denetimi',
         (SELECT count(*) FROM pol
           WHERE pol.relname = 'crew_members' AND pol.polname = 'crew_members_insert' AND pol.polcmd = 'a'
             AND pol.kosul LIKE '%can_access_crew(crew_id, ''crew.manage''%'
             AND pol.kosul LIKE '%fn_guv12_ekip_uyesi_uygun(talent_record_id, provider_id)%'), 1
  UNION ALL
  SELECT 'K6 ekleme politikasi sayilari: sohbet 2, alici 1, ekip uyesi 1',
         (SELECT count(*) FROM pol WHERE pol.relname = 'conversations' AND pol.polcmd IN ('a', '*')) * 100
         + (SELECT count(*) FROM pol WHERE pol.relname = 'quote_request_recipients' AND pol.polcmd IN ('a', '*')) * 10
         + (SELECT count(*) FROM pol WHERE pol.relname = 'crew_members' AND pol.polcmd IN ('a', '*')), 211
  UNION ALL
  SELECT 'K7 rfp_invite: yayin / iliski kosulu tur kontrolunden once; definer; yalniz uyeler',
         (SELECT count(*) FROM fr
           WHERE fr.prosecdef
             AND fr.prosrc LIKE '%COALESCE(pr.is_published, false) OR public.fn_guv10_saglayici_iliskili(pr.id)%'
             AND position('fn_guv10_saglayici_iliskili(pr.id)' IN fr.prosrc)
                 < position('yalniz ajans kuruluslari davet edilir' IN fr.prosrc)
             AND has_function_privilege('authenticated', fr.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fr.oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K8 ek hizmet okuma politikalari: sahibi + yayindaki etkin + yonetici (tam 3)',
         (SELECT count(*) FROM pol WHERE pol.relname = 'service_addons' AND pol.polcmd = 'r') * 1000
         + (SELECT count(*) FROM pol
             WHERE pol.relname = 'service_addons' AND pol.polname = 'service_addons_read_own' AND pol.polcmd = 'r'
               AND pol.kullan LIKE '%profile_id = auth.uid()%') * 100
         + (SELECT count(*) FROM pol
             WHERE pol.relname = 'service_addons' AND pol.polname = 'service_addons_read_published' AND pol.polcmd = 'r'
               AND pol.kullan LIKE '%is_active = true%'
               AND pol.kullan LIKE '%profiles.is_published = true%') * 10
         + (SELECT count(*) FROM pol
             WHERE pol.relname = 'service_addons' AND pol.polname = 'service_addons_admin_read' AND pol.polcmd = 'r'), 3111
  UNION ALL
  SELECT 'K9 eski uyelik tablosu: okuma politikasi yalniz yonetici',
         (SELECT count(*) FROM pol WHERE pol.relname = 'agency_members' AND pol.polcmd = 'r') * 10
         + (SELECT count(*) FROM pol
             WHERE pol.relname = 'agency_members' AND pol.polname = 'agency_members_admin_read' AND pol.polcmd = 'r'), 11
  UNION ALL
  SELECT 'K10 iki tabloda kosulu true olan okuma politikasi yok',
         (SELECT count(*) FROM pol
           WHERE pol.relname IN ('service_addons', 'agency_members') AND pol.polcmd IN ('r', '*')
             AND btrim(pol.kullan) = 'true'), 0
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K11 BILGI: hedefi saglayici olmayan sohbet', count(*), count(*), 'BILGI'
  FROM public.conversations c
  JOIN public.profiles p ON p.id = c.professional_id
 WHERE p.role::text NOT IN ('professional', 'agency')
UNION ALL
SELECT 'K12 BILGI: hedefi yayinda olmayan saglayici olan sohbet', count(*), count(*), 'BILGI'
  FROM public.conversations c
  JOIN public.profiles p ON p.id = c.professional_id
 WHERE p.role::text IN ('professional', 'agency') AND p.is_published IS NOT TRUE
UNION ALL
SELECT 'K13 BILGI: saglayici olmayan ya da yayinda olmayan alici satiri', count(*), count(*), 'BILGI'
  FROM public.quote_request_recipients r
  JOIN public.profiles p ON p.id = r.professional_id
 WHERE p.role::text NOT IN ('professional', 'agency') OR p.is_published IS NOT TRUE
UNION ALL
SELECT 'K14 BILGI: yayinda olmayan saglayicili ekip uyesi', count(*), count(*), 'BILGI'
  FROM public.crew_members cm
  JOIN public.providers pr ON pr.id = cm.provider_id
 WHERE NOT pr.is_published
UNION ALL
SELECT 'K15 BILGI: yayinda olmayan profillerin ek hizmet satiri', count(*), count(*), 'BILGI'
  FROM public.service_addons a
  JOIN public.profiles p ON p.id = a.profile_id
 WHERE p.is_published IS NOT TRUE
UNION ALL
SELECT 'K16 BILGI: eski uyelik tablosundaki satir', count(*), count(*), 'BILGI'
  FROM public.agency_members;
