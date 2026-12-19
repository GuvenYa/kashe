-- =============================================================================
-- ASAMA 45 - Duzeltme 41 kontrolu (YAPI + veri durumu, salt okuma) - dal ve uretim
--
-- Migration 20261219100000_duzeltme_41_ilanlar_kapanir_herkese_gonder.sql sonrasi:
--   K1  acik ilan (yayinda / onay bekleyen / revizyonda) kalmadi
--   K2  yanit bekleyen ilan daveti kalmadi
--   K3  kapi fonksiyonu fn_duz41_ilanlar_kapali: search_path sabit; oturumsuz
--       baglam serbest; yeniden yayin / onay gecisini ve eklemeyi reddeder
--   K4  uc kapi tetikleyicisi ACIK: listings (ekleme + guncelleme),
--       applications (ekleme), listing_invitations (ekleme)
--   K5  ust sinir fonksiyonu fn_duz41_alici_ust_siniri: SECURITY DEFINER +
--       search_path; 50; talep basina kilit
--   K6  ust sinir tetikleyicisi ACIK: quote_request_recipients (ekleme)
--   K7  iki fonksiyon da dogrudan cagrilamaz (PUBLIC / girissiz / uye)
--   K8  50'den cok alicisi olan talep yok
--   K9  onceki koruma tetikleyicileri yerinde (Guvenlik 02): ilan gecisi,
--       basvuru ekleme, talep alicisi gecisi
--   K10 fn_guv04_profil_gorunur: "ilan sahibi herkese acik" kurali yok; yorum
--       yazari ve basvuru / davet iliskisi kurallari yerinde; yetkiler ayni
--   K11 BILGI: kapali ('closed') ilan
--   K12 BILGI: kapanis bildirimi (baglantisi /ilanlar)
--   K13 BILGI: bir talebin en cok alici sayisi
--   K14 BILGI: iptal edilmis ilan daveti
-- K1-K10 ESIT olmali. Davranis testi: asama45b (YALNIZ dal).
-- =============================================================================

WITH fk AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz41_ilanlar_kapali()')
),
fu AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz41_alici_ust_siniri()')
),
fg AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_guv04_profil_gorunur(uuid)')
),
tg AS (
  SELECT t.tgname, t.tgrelid::regclass::text AS tablo, t.tgtype, t.tgenabled,
         t.tgfoid::regproc::text AS fonksiyon
    FROM pg_trigger t
   WHERE NOT t.tgisinternal
     AND t.tgrelid IN (to_regclass('public.listings'), to_regclass('public.applications'),
                       to_regclass('public.listing_invitations'),
                       to_regclass('public.quote_request_recipients'))
),
k AS (
  SELECT 'K1 acik ilan kalmadi' AS kontrol,
         (SELECT count(*) FROM public.listings
           WHERE status IN ('published', 'pending_approval', 'revision')) AS deger,
         0::bigint AS beklenen
  UNION ALL
  SELECT 'K2 yanit bekleyen ilan daveti kalmadi',
         (SELECT count(*) FROM public.listing_invitations WHERE status = 'pending'), 0
  UNION ALL
  SELECT 'K3 kapi fonksiyonu: search_path, oturumsuz serbest, yayin / onay / ekleme kapali',
         (SELECT count(*) FROM fk
           WHERE EXISTS (SELECT 1 FROM unnest(fk.proconfig) c WHERE c LIKE 'search_path=%')
             AND fk.prosrc LIKE '%IF auth.uid() IS NULL THEN%'
             AND fk.prosrc LIKE '%NEW.status IN (''published'', ''pending_approval'')%'
             AND fk.prosrc LIKE '%Ilanlar bolumu kapandi.%'), 1
  UNION ALL
  SELECT 'K4 uc kapi tetikleyicisi acik (ilan ekleme+guncelleme, basvuru, davet)',
         (SELECT count(*) FROM tg
           WHERE tg.fonksiyon IN ('fn_duz41_ilanlar_kapali', 'public.fn_duz41_ilanlar_kapali')
             AND tg.tgenabled = 'O'
             AND (   (tg.tgname = 'trg_duz41_ilan_kapali'    AND tg.tablo IN ('listings', 'public.listings') AND tg.tgtype = 23)
                  OR (tg.tgname = 'trg_duz41_basvuru_kapali' AND tg.tablo IN ('applications', 'public.applications') AND tg.tgtype = 7)
                  OR (tg.tgname = 'trg_duz41_davet_kapali'   AND tg.tablo IN ('listing_invitations', 'public.listing_invitations') AND tg.tgtype = 7))), 3
  UNION ALL
  SELECT 'K5 ust sinir fonksiyonu: definer, search_path, 50, kilit',
         (SELECT count(*) FROM fu
           WHERE fu.prosecdef
             AND EXISTS (SELECT 1 FROM unnest(fu.proconfig) c WHERE c LIKE 'search_path=%')
             AND fu.prosrc LIKE '%IF auth.uid() IS NULL THEN%'
             AND fu.prosrc LIKE '%r.request_id = NEW.request_id%'
             AND fu.prosrc LIKE '%v_sayi >= 50%'
             AND fu.prosrc LIKE '%pg_advisory_xact_lock%'), 1
  UNION ALL
  SELECT 'K6 ust sinir tetikleyicisi acik (talep alicisi ekleme)',
         (SELECT count(*) FROM tg
           WHERE tg.tgname = 'trg_duz41_alici_ust_siniri'
             AND tg.fonksiyon IN ('fn_duz41_alici_ust_siniri', 'public.fn_duz41_alici_ust_siniri')
             AND tg.tablo IN ('quote_request_recipients', 'public.quote_request_recipients')
             AND tg.tgtype = 7 AND tg.tgenabled = 'O'), 1
  UNION ALL
  SELECT 'K7 fonksiyonlar dogrudan cagrilamaz (PUBLIC, girissiz, uye)',
         (SELECT count(*) FROM (SELECT * FROM fk UNION ALL SELECT * FROM fu) f
           WHERE NOT has_function_privilege('anon', f.oid, 'EXECUTE')
             AND NOT has_function_privilege('authenticated', f.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(f.proacl, acldefault('f', f.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 2
  UNION ALL
  SELECT 'K8 50''den cok alicili talep yok',
         (SELECT count(*) FROM (SELECT r.request_id FROM public.quote_request_recipients r
                                 GROUP BY r.request_id HAVING count(*) > 50) s), 0
  UNION ALL
  SELECT 'K9 onceki korumalar yerinde (Guvenlik 02 tetikleyicileri)',
         (SELECT count(*) FROM tg
           WHERE tg.tgenabled = 'O'
             AND tg.tgname IN ('trg_guv02_ilan_gecis', 'trg_guv02_basvuru_ekleme', 'trg_guv02_talep_alici_gecis')), 3
  UNION ALL
  SELECT 'K10 profil gorunurlugu: ilan sahibi kurali yok, diger kurallar ve yetkiler yerinde',
         (SELECT count(*) FROM fg
           WHERE fg.prosecdef
             AND fg.provolatile = 's'
             AND EXISTS (SELECT 1 FROM unnest(fg.proconfig) c WHERE c LIKE 'search_path=%')
             AND fg.prosrc NOT LIKE '%l.status IN (''published'', ''filled'', ''closed'')%'
             AND fg.prosrc LIKE '%FROM public.reviews r WHERE r.customer_id = p_hedef%'
             AND fg.prosrc LIKE '%a.applicant_id = ANY (v_kimlik)%'
             AND fg.prosrc LIKE '%i.professional_id = ANY (v_kimlik)%'
             AND fg.prosrc LIKE '%c.customer_id = p_hedef AND c.professional_id = ANY (v_kimlik)%'
             AND has_function_privilege('anon', fg.oid, 'EXECUTE')
             AND has_function_privilege('authenticated', fg.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(fg.proacl, acldefault('f', fg.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 1
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K11 BILGI: kapali ilan', count(*), count(*), 'BILGI'
  FROM public.listings WHERE status = 'closed'
UNION ALL
SELECT 'K12 BILGI: kapanis bildirimi', count(*), count(*), 'BILGI'
  FROM public.notifications WHERE type = 'message' AND link = '/ilanlar'
UNION ALL
SELECT 'K13 BILGI: bir talebin en cok alici sayisi', COALESCE(max(s.n), 0), COALESCE(max(s.n), 0), 'BILGI'
  FROM (SELECT count(*) AS n FROM public.quote_request_recipients GROUP BY request_id) s
UNION ALL
SELECT 'K14 BILGI: iptal edilmis ilan daveti', count(*), count(*), 'BILGI'
  FROM public.listing_invitations WHERE status = 'cancelled';
