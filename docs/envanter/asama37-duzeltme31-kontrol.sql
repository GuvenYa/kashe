-- =============================================================================
-- ASAMA 37 - Duzeltme 31 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261201120000_duzeltme_31_ekip_isleri_ve_donusum.sql ve
-- 20261202110000_duzeltme_31b_tekrar_engeli_yetkiden_sonra.sql sonrasi:
--   K1  my_crew_jobs: SECURITY DEFINER + STABLE + search_path; oturumu soruyor;
--       girissize kapali, uyelere acik
--   K2  fn_duz31_kisa_ad: istemciye (anon / authenticated) kapali
--   K3  tekrar engeli tetikleyicisi: crew_members AFTER INSERT (Duzeltme 31-B:
--       yetki kontrolunden SONRA calisir; BEFORE iken yetkisiz cagirana
--       "bu kisi ekipte var" bilgisi siziyordu, bulgu 189)
--   K4  eski BEFORE INSERT tetikleyicisi kalmadi (0 beklenir)
--   K5  tekrar engeli fonksiyonu: SECURITY DEFINER + search_path; istemciye kapali
--   K6  ekip bildirimleri is ozeti sayfasina gidiyor (iki fonksiyon; govdede
--       '/islerim/ekip/' var, '/profil' yok)
--   K7  admin_conversion_summary: SECURITY DEFINER + STABLE + search_path;
--       yonetici kontrolu var; girissize kapali, uyelere acik
--   K8  BILGI: tetikleyiciden ONCE olusmus mukerrer uye (ayni ekip + rol + kisi)
--   K9  BILGI: saglayiciya bagli etkin ekip uyeligi (ekip isi gorecek satir)
-- K1-K7 ESIT olmali. Davranis testi: asama37b (YALNIZ dal).
-- =============================================================================

WITH k AS (
  SELECT 'K1 my_crew_jobs' AS kontrol,
         (SELECT count(*) FROM pg_proc
           WHERE proname = 'my_crew_jobs' AND prosecdef AND provolatile = 's'
             AND proconfig::text LIKE '%search_path=public%'
             AND prosrc LIKE '%auth.uid()%' AND prosrc LIKE '%cm.provider_id = v_ben%'
             AND NOT has_function_privilege('anon', oid, 'EXECUTE')
             AND has_function_privilege('authenticated', oid, 'EXECUTE')) AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 kisa ad yardimcisi istemciye kapali',
         (SELECT count(*) FROM pg_proc
           WHERE proname = 'fn_duz31_kisa_ad'
             AND NOT has_function_privilege('anon', oid, 'EXECUTE')
             AND NOT has_function_privilege('authenticated', oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K3 tekrar engeli tetikleyicisi (AFTER INSERT)',
         (SELECT count(*) FROM pg_trigger t
           WHERE t.tgrelid = 'public.crew_members'::regclass
             AND t.tgname = 'trg_duz31_uye_tekrar_engeli' AND NOT t.tgisinternal
             AND t.tgenabled = 'O'
             AND pg_get_triggerdef(t.oid) LIKE '%AFTER INSERT ON public.crew_members FOR EACH ROW%'), 1
  UNION ALL
  SELECT 'K4 eski BEFORE tetikleyicisi kalmadi',
         (SELECT count(*) FROM pg_trigger t
           WHERE t.tgrelid = 'public.crew_members'::regclass
             AND t.tgname = 'trg_faz6_member_z_tekrar_engeli' AND NOT t.tgisinternal), 0
  UNION ALL
  SELECT 'K5 tekrar engeli fonksiyonu',
         (SELECT count(*) FROM pg_proc
           WHERE proname = 'fn_duz31_uye_tekrar_engeli' AND prosecdef
             AND proconfig::text LIKE '%search_path=public%'
             AND NOT has_function_privilege('anon', oid, 'EXECUTE')
             AND NOT has_function_privilege('authenticated', oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K6 ekip bildirim baglantilari',
         (SELECT count(*) FROM pg_proc
           WHERE proname IN ('fn_duz_crew_member_notify', 'fn_duz_booking_crew_notify')
             AND prosrc LIKE '%''/islerim/ekip/''%'
             AND prosrc NOT LIKE '%''/profil''%'), 2
  UNION ALL
  SELECT 'K7 admin_conversion_summary',
         (SELECT count(*) FROM pg_proc
           WHERE proname = 'admin_conversion_summary' AND prosecdef AND provolatile = 's'
             AND proconfig::text LIKE '%search_path=public%'
             AND prosrc LIKE '%is_admin(auth.uid())%'
             AND NOT has_function_privilege('anon', oid, 'EXECUTE')
             AND has_function_privilege('authenticated', oid, 'EXECUTE')), 1
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K8 BILGI: eski mukerrer uye (ekip + rol + kisi)', count(*), count(*), 'BILGI'
  FROM (SELECT 1
          FROM public.crew_members
         WHERE provider_id IS NOT NULL
         GROUP BY crew_id, role_id, provider_id
        HAVING count(*) > 1
        UNION ALL
        SELECT 1
          FROM public.crew_members
         WHERE talent_record_id IS NOT NULL
         GROUP BY crew_id, role_id, talent_record_id
        HAVING count(*) > 1) m
UNION ALL
SELECT 'K9 BILGI: saglayiciya bagli etkin ekip uyeligi', count(*), count(*), 'BILGI'
  FROM public.crew_members
 WHERE provider_id IS NOT NULL
   AND status IN ('proposed', 'contacted', 'confirmed');
