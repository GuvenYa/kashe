-- =============================================================================
-- ASAMA 40 - Guvenlik 10 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261211120000_guvenlik_10_saglayici_gorunurlugu.sql sonrasi:
--   K1  dort tabloda (providers, professional_profiles, organization_profiles,
--       profiles) tam dort okuma politikasi var, hepsi Guvenlik 10 adiyla
--   K2  bu tablolarda "herkese acik" (USING true) okuma politikasi yok (0)
--   K3  eski politikalar yok: providers_select_all, ..._select_all,
--       profiles_okuma_guv04, profiles_read_published (0)
--   K4  fn_guv10_saglayici_iliskili: SECURITY DEFINER + search_path, STABLE;
--       girissiz ve uyeler cagirabilir (politika icin gerekli)
--   K5  providers politikasi: yayinda / kendi satiri / iliski
--   K6  profiles politikasi dort dal, SIRALI: yayinda, kendi satiri,
--       Guvenlik 04 iliskisi, Guvenlik 10 iliskisi
--   K7  alt tablolar providers satirina bagli (kendi "true" kurali yok)
--   K8  uc yeni indeks var
--   K9  ayna: profiles.is_published = providers.is_published (kayma 0)
--   K10 fonksiyon favori / kisa liste / tedarikci baglantisini iliski SAYMAZ
--   K11 BILGI: yayinda olmayan saglayici (artik yabanciya kapali)
--   K12 BILGI: yayinda olmayip kamu iliskisiyle (yayindaki ilan / yorum)
--       profiles satiri girissize acik kalan profesyonel / ajans
--   K13 BILGI: yonetici (is_admin) hesap
--   K14 BILGI: yonetici olup profiles satiri girissize acik kalan (yayinda ya
--       da kamu iliskili); is_admin sutunu ayri pakette kapanacak
-- K1-K10 ESIT olmali. Davranis testi: asama40b (YALNIZ dal).
-- =============================================================================

WITH k AS (
  SELECT 'K1 dort tabloda dort Guvenlik 10 okuma politikasi' AS kontrol,
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND cmd = 'SELECT'
             AND tablename IN ('providers', 'professional_profiles', 'organization_profiles', 'profiles')
             AND policyname = tablename || '_okuma_guv10') AS deger,
         4::bigint AS beklenen
  UNION ALL
  SELECT 'K1b bu dort tabloda baska okuma politikasi yok',
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND cmd = 'SELECT'
             AND tablename IN ('providers', 'professional_profiles', 'organization_profiles', 'profiles')
             AND policyname <> tablename || '_okuma_guv10'), 0
  UNION ALL
  SELECT 'K2 herkese acik (USING true) okuma politikasi yok',
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND cmd = 'SELECT' AND qual = 'true'
             AND tablename IN ('providers', 'professional_profiles', 'organization_profiles', 'profiles')), 0
  UNION ALL
  SELECT 'K3 eski politikalar kalkti',
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public'
             AND policyname IN ('providers_select_all', 'professional_profiles_select_all',
                                'organization_profiles_select_all', 'profiles_okuma_guv04',
                                'profiles_read_published', 'Profiles are viewable by everyone')), 0
  UNION ALL
  SELECT 'K4 iliski fonksiyonu (DEFINER, search_path, STABLE, anon + uye cagirir)',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.fn_guv10_saglayici_iliskili(uuid)')
             AND p.prosecdef AND p.provolatile = 's'
             AND EXISTS (SELECT 1 FROM unnest(p.proconfig) c WHERE c LIKE 'search_path=%')
             AND has_function_privilege('anon', p.oid, 'EXECUTE')
             AND has_function_privilege('authenticated', p.oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K5 providers politikasi: yayinda / kendi / iliski',
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND tablename = 'providers' AND policyname = 'providers_okuma_guv10'
             AND qual LIKE '%is_published%'
             AND qual LIKE '%auth.uid()%'
             AND qual LIKE '%fn_guv10_saglayici_iliskili(id)%'), 1
  UNION ALL
  SELECT 'K6 profiles politikasi dort dal, sirali',
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND tablename = 'profiles' AND policyname = 'profiles_okuma_guv10'
             AND position('is_published' IN qual) > 0
             AND position('is_published' IN qual) < position('auth.uid()' IN qual)
             AND position('auth.uid()' IN qual) < position('fn_guv04_profil_gorunur(id)' IN qual)
             AND position('fn_guv04_profil_gorunur(id)' IN qual) < position('fn_guv10_saglayici_iliskili(id)' IN qual)), 1
  UNION ALL
  SELECT 'K7 alt tablolar providers satirina bagli',
         (SELECT count(*) FROM pg_policies
           WHERE schemaname = 'public' AND cmd = 'SELECT'
             AND tablename IN ('professional_profiles', 'organization_profiles')
             AND qual LIKE '%FROM providers pr%' AND qual LIKE '%provider_id%'), 2
  UNION ALL
  SELECT 'K8 uc yeni indeks',
         (SELECT count(*) FROM pg_indexes
           WHERE schemaname = 'public'
             AND indexname IN ('quote_request_recipients_professional_id_idx',
                               'proposals_seller_provider_id_idx',
                               'organization_talent_records_talent_id_idx')), 3
  UNION ALL
  SELECT 'K9 ayna: is_published kaymasi yok',
         (SELECT count(*) FROM public.providers pr JOIN public.profiles p ON p.id = pr.id
           WHERE p.is_published IS DISTINCT FROM pr.is_published), 0
  UNION ALL
  SELECT 'K10 tek tarafli baglar (favori, kisa liste, tedarikci) iliski sayilmaz',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.fn_guv10_saglayici_iliskili(uuid)')
             AND (p.prosrc LIKE '%public.favorites%'
                  OR p.prosrc LIKE '%supplier_shortlist_items%'
                  OR p.prosrc LIKE '%public.suppliers%')), 0
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K11 BILGI: yayinda olmayan saglayici', count(*), count(*), 'BILGI'
  FROM public.providers WHERE NOT is_published
UNION ALL
SELECT 'K12 BILGI: yayinda degil, kamu iliskisiyle profiles satiri acik', count(*), count(*), 'BILGI'
  FROM public.profiles x
 WHERE x.role IN ('professional', 'agency') AND NOT x.is_published
   AND (EXISTS (SELECT 1 FROM public.listings l
                 WHERE l.creator_id = x.id AND l.status IN ('published', 'filled', 'closed'))
        OR EXISTS (SELECT 1 FROM public.reviews r WHERE r.customer_id = x.id OR r.created_by = x.id))
UNION ALL
SELECT 'K13 BILGI: yonetici hesap', count(*), count(*), 'BILGI'
  FROM public.profiles WHERE is_admin
UNION ALL
SELECT 'K14 BILGI: yonetici olup profiles satiri girissize acik', count(*), count(*), 'BILGI'
  FROM public.profiles x
 WHERE x.is_admin
   AND (x.is_published
        OR EXISTS (SELECT 1 FROM public.listings l
                    WHERE l.creator_id = x.id AND l.status IN ('published', 'filled', 'closed'))
        OR EXISTS (SELECT 1 FROM public.reviews r WHERE r.customer_id = x.id OR r.created_by = x.id));
