-- =============================================================================
-- ASAMA 42 - Duzeltme 40 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261211190000_duzeltme_40_mesaj_denetimi.sql sonrasi:
--   K1  reports.target_type 'message' kabul ediyor
--   K2  reports.source (NOT NULL, varsayilan 'user', 'user' | 'auto') ve
--       reports.snapshot (jsonb) var; reporter_id bos olabilir
--   K3  tutarlilik kisitlari: kaynak <-> sikayet eden, mesaj <-> kopya
--   K4  otomatik isaret mesaj basina tek (kismi benzersiz indeks)
--   K5  reports_insert_own: yalniz uyeler; mesaj disi, kopyasiz, bekleyen,
--       kullanici kaynakli
--   K6  fn_duz40_mesaj_sikayet: SECURITY DEFINER + search_path; uyeler
--       cagirir, girissiz ve PUBLIC cagiramaz
--   K7  fn_duz40_mesaj_sikayet kapisi: taraf / atanan / kurum uyesi, kendi
--       mesaji ve mesaj turu kontrolu
--   K8  fn_duz40_metin_tara: SECURITY DEFINER; uye, girissiz ve PUBLIC
--       cagiramaz
--   K9  trg_duz40_mesaj_tara: messages uzerinde AFTER INSERT, acik
--   K10 tetikleyici fonksiyonu: SECURITY DEFINER, hata yutuluyor (mesaj
--       dusmez), rezervasyon sonrasi iletisim haric
--   K11 moderation_terms: RLS acik, tek politika (yonetici), girissiz rolun
--       hicbir yetkisi yok
--   K12 yonetici `messages` satirlarini okuyamaz (politikalarda is_admin yok)
--   K13 tutarsiz satir yok (mesaj hedefi kopyasiz / otomatikte sikayet eden)
--   K14 BILGI: acik terim sayisi
--   K15 BILGI: mesaj sikayeti (uye)
--   K16 BILGI: mesaj isareti (otomatik)
-- K1-K13 ESIT olmali. Davranis testi: asama42b (YALNIZ dal).
-- =============================================================================

WITH fs AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz40_mesaj_sikayet(uuid, text, text)')
),
ft AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz40_metin_tara(text)')
),
fg AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_duz40_mesaj_tara()')
),
pol AS (
  SELECT po.*, pg_get_expr(po.polwithcheck, po.polrelid) AS kosul
    FROM pg_policy po
   WHERE po.polrelid = 'public.reports'::regclass AND po.polname = 'reports_insert_own'
),
k AS (
  SELECT 'K1 reports.target_type: message' AS kontrol,
         (SELECT count(*) FROM pg_constraint c
           WHERE c.conrelid = 'public.reports'::regclass AND c.conname = 'reports_target_type_check'
             AND pg_get_constraintdef(c.oid) LIKE '%''message''%') AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 reports.source / snapshot / reporter_id',
         (SELECT count(*) FROM information_schema.columns c
           WHERE c.table_schema = 'public' AND c.table_name = 'reports'
             AND ((c.column_name = 'source' AND c.is_nullable = 'NO' AND c.column_default LIKE '''user''%')
               OR (c.column_name = 'snapshot' AND c.data_type = 'jsonb')
               OR (c.column_name = 'reporter_id' AND c.is_nullable = 'YES'))), 3
  UNION ALL
  SELECT 'K3 tutarlilik kisitlari (3)',
         (SELECT count(*) FROM pg_constraint c
           WHERE c.conrelid = 'public.reports'::regclass AND c.contype = 'c'
             AND c.conname IN ('reports_source_check', 'reports_kaynak_tutarli', 'reports_mesaj_kopyasi')), 3
  UNION ALL
  SELECT 'K4 otomatik isaret mesaj basina tek',
         (SELECT count(*) FROM pg_indexes i
           WHERE i.schemaname = 'public' AND i.indexname = 'reports_auto_target_uniq'
             AND i.indexdef LIKE 'CREATE UNIQUE INDEX%' AND i.indexdef LIKE '%source = ''auto''%'), 1
  UNION ALL
  SELECT 'K5 reports_insert_own daraltilmis',
         (SELECT count(*) FROM pol
           WHERE pol.polroles = ARRAY['authenticated'::regrole::oid]
             AND pol.kosul LIKE '%target_type <> ''message''%'
             AND pol.kosul LIKE '%snapshot IS NULL%'
             AND pol.kosul LIKE '%status = ''pending''%'
             AND pol.kosul LIKE '%source = ''user''%'
             AND pol.kosul LIKE '%admin_note IS NULL%'), 1
  UNION ALL
  SELECT 'K6 mesaj sikayeti RPC: yetkiler',
         (SELECT count(*) FROM fs
           WHERE fs.prosecdef
             AND EXISTS (SELECT 1 FROM unnest(fs.proconfig) c WHERE c LIKE 'search_path=%')
             AND has_function_privilege('authenticated', fs.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fs.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(fs.proacl, acldefault('f', fs.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 1
  UNION ALL
  SELECT 'K7 mesaj sikayeti RPC: kapi',
         (SELECT count(*) FROM fs
           WHERE fs.prosrc LIKE '%c.customer_id = v_ben%'
             AND fs.prosrc LIKE '%c.professional_id = v_ben%'
             AND fs.prosrc LIKE '%is_assignee(c.id, v_ben)%'
             AND fs.prosrc LIKE '%is_business_member(c.customer_id)%'
             AND fs.prosrc LIKE '%v_m.sender_id = v_ben%'
             AND fs.prosrc LIKE '%NOT IN (''text'', ''file'')%'
             AND fs.prosrc LIKE '%suspended_at IS NOT NULL%'), 1
  UNION ALL
  SELECT 'K8 tarama fonksiyonu kimseye acik degil',
         (SELECT count(*) FROM ft
           WHERE ft.prosecdef
             AND NOT has_function_privilege('authenticated', ft.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', ft.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(ft.proacl, acldefault('f', ft.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 1
  UNION ALL
  SELECT 'K9 tetikleyici: messages AFTER INSERT, acik',
         (SELECT count(*) FROM pg_trigger t
           WHERE t.tgrelid = 'public.messages'::regclass AND t.tgname = 'trg_duz40_mesaj_tara'
             AND NOT t.tgisinternal AND t.tgenabled = 'O'
             AND (t.tgtype & 1) = 1      -- satir basina
             AND (t.tgtype & 2) = 0      -- AFTER
             AND (t.tgtype & 4) = 4      -- INSERT
             AND (t.tgtype & 24) = 0),   -- UPDATE / DELETE degil
         1
  UNION ALL
  SELECT 'K10 tetikleyici fonksiyonu: hata yutulur, rezervasyon kurali',
         (SELECT count(*) FROM fg
           WHERE fg.prosecdef
             AND EXISTS (SELECT 1 FROM unnest(fg.proconfig) c WHERE c LIKE 'search_path=%')
             AND fg.prosrc LIKE '%EXCEPTION WHEN OTHERS%'
             AND fg.prosrc LIKE '%ON CONFLICT DO NOTHING%'
             AND fg.prosrc LIKE '%x.kategori <> ''iletisim''%'
             AND fg.prosrc LIKE '%IN (''confirmed'', ''completed'')%'), 1
  UNION ALL
  SELECT 'K11 moderation_terms: RLS, tek politika, girissize kapali',
         (SELECT count(*) FROM pg_class c
           WHERE c.oid = to_regclass('public.moderation_terms') AND c.relrowsecurity
             AND (SELECT count(*) FROM pg_policy po WHERE po.polrelid = c.oid) = 1
             AND EXISTS (SELECT 1 FROM pg_policy po
                          WHERE po.polrelid = c.oid AND po.polcmd = '*'
                            AND po.polroles = ARRAY['authenticated'::regrole::oid]
                            AND pg_get_expr(po.polqual, po.polrelid) LIKE '%is_admin(auth.uid())%'
                            AND pg_get_expr(po.polwithcheck, po.polrelid) LIKE '%is_admin(auth.uid())%')
             AND NOT has_table_privilege('anon', c.oid, 'SELECT, INSERT, UPDATE, DELETE')), 1
  UNION ALL
  SELECT 'K12 yonetici messages satirlarini okuyamaz',
         (SELECT count(*) FROM pg_policy po
           WHERE po.polrelid = 'public.messages'::regclass
             AND COALESCE(pg_get_expr(po.polqual, po.polrelid), '') LIKE '%is_admin%'), 0
  UNION ALL
  SELECT 'K13 tutarsiz satir yok',
         (SELECT count(*) FROM public.reports r
           WHERE (r.target_type = 'message') <> (r.snapshot IS NOT NULL)
              OR (r.source = 'auto' AND r.reporter_id IS NOT NULL)
              OR (r.source = 'user' AND r.reporter_id IS NULL)), 0
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K14 BILGI: acik terim', count(*), count(*), 'BILGI'
  FROM public.moderation_terms t WHERE t.is_active
UNION ALL
SELECT 'K15 BILGI: mesaj sikayeti (uye)', count(*), count(*), 'BILGI'
  FROM public.reports r WHERE r.target_type = 'message' AND r.source = 'user'
UNION ALL
SELECT 'K16 BILGI: mesaj isareti (otomatik)', count(*), count(*), 'BILGI'
  FROM public.reports r WHERE r.target_type = 'message' AND r.source = 'auto';
