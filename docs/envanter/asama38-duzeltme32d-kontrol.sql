-- =============================================================================
-- ASAMA 38 - Duzeltme 32-D kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261202120000_duzeltme_32d_teklif_alicisi.sql sonrasi:
--   K1  dort yeni kolon var; hepsi bos gecilebilir, FK ON DELETE SET NULL
--   K2  uyeler events.source_conversation_id kolonunu dogrudan yazamasin diye
--       koruma tetikleyicisi: BEFORE INSERT OR UPDATE, cagiranin yetkisiyle
--       (SECURITY INVOKER) ve current_user'a bakiyor
--   K3  messages.proposal_id korumasi: YALNIZ BEFORE INSERT (okundu isareti
--       engellenmesin), cagiranin yetkisiyle
--   K4  uyelerin kolon yetkisi: proposals'ta kaynak sohbet / alici, messages'ta
--       proposal_id GUNCELLENEMEZ (0 satir beklenir)
--   K5  portal_access_links: buyer_user_id okunur, token_hash okunmaz
--   K6  uc RPC: SECURITY DEFINER + search_path; girissize kapali, uyelere acik;
--       oturumu / yetkiyi soruyor
--   K7  dort tetikleyici fonksiyonu istemciye (anon / authenticated) kapali
--   K8  surum tetikleyicisi: proposal_versions AFTER UPDATE OF sent_at
--   K9  durum tetikleyicisi: proposals AFTER UPDATE OF status
--   K10 proposal_send bu pakette degismedi (govdesinde yeni kolonlar yok)
--   K11 BILGI: talebe bagli etkinlik
--   K12 BILGI: talebe bagli teklif
--   K13 BILGI: sohbetteki teklif satiri
--   K14 BILGI: alicinin urettigi (uygulama ici) baglanti
-- K1-K10 ESIT olmali. Davranis testi: asama38b (YALNIZ dal).
-- =============================================================================

WITH k AS (
  SELECT 'K1 yeni kolonlar (bos gecilebilir, SET NULL)' AS kontrol,
         (SELECT count(*)
            FROM pg_constraint c
            JOIN pg_attribute a ON a.attrelid = c.conrelid AND a.attnum = c.conkey[1]
           WHERE c.contype = 'f' AND c.confdeltype = 'n' AND NOT a.attnotnull
             AND (c.conrelid::regclass::text, a.attname::text, c.confrelid::regclass::text) IN (
                   ('events', 'source_conversation_id', 'conversations'),
                   ('proposals', 'source_conversation_id', 'conversations'),
                   ('messages', 'proposal_id', 'proposals'),
                   ('portal_access_links', 'buyer_user_id', 'profiles'))) AS deger,
         4::bigint AS beklenen
  UNION ALL
  SELECT 'K2 etkinlik kaynak korumasi',
         (SELECT count(*) FROM pg_trigger t
            JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE t.tgrelid = 'public.events'::regclass
             AND t.tgname = 'trg_duz32_etkinlik_kaynak_korumasi' AND NOT t.tgisinternal
             AND t.tgenabled = 'O'
             AND pg_get_triggerdef(t.oid) LIKE '%BEFORE INSERT OR UPDATE ON public.events FOR EACH ROW%'
             AND NOT p.prosecdef
             AND p.prosrc LIKE '%current_user NOT IN (''anon'', ''authenticated'')%'), 1
  UNION ALL
  SELECT 'K3 mesaj teklif korumasi (yalniz INSERT)',
         (SELECT count(*) FROM pg_trigger t
            JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE t.tgrelid = 'public.messages'::regclass
             AND t.tgname = 'trg_duz32_mesaj_teklif_korumasi' AND NOT t.tgisinternal
             AND t.tgenabled = 'O'
             AND pg_get_triggerdef(t.oid) LIKE '%BEFORE INSERT ON public.messages FOR EACH ROW%'
             AND NOT p.prosecdef
             AND p.prosrc LIKE '%current_user IN (''anon'', ''authenticated'')%'), 1
  UNION ALL
  SELECT 'K4 uyeler yeni kolonlari guncelleyemez',
         (SELECT count(*) FROM (VALUES
              ('public.proposals', 'source_conversation_id'),
              ('public.proposals', 'buyer_user_id'),
              ('public.messages', 'proposal_id'),
              ('public.portal_access_links', 'buyer_user_id')) v(tablo, kolon)
           CROSS JOIN (VALUES ('anon'), ('authenticated')) r(rol)
           WHERE has_column_privilege(r.rol, v.tablo::regclass, v.kolon, 'UPDATE')), 0
  UNION ALL
  SELECT 'K5 baglanti tablosu: alici okunur, jeton ozeti okunmaz',
         (SELECT count(*) FROM (SELECT 1) x
           WHERE has_column_privilege('authenticated', 'public.portal_access_links', 'buyer_user_id', 'SELECT')
             AND NOT has_column_privilege('authenticated', 'public.portal_access_links', 'token_hash', 'SELECT')
             AND NOT has_column_privilege('anon', 'public.portal_access_links', 'token_hash', 'SELECT')), 1
  UNION ALL
  SELECT 'K6 uc RPC (definer, search_path, yetki)',
         (SELECT count(*) FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace
             AND p.proname IN ('event_link_conversation', 'proposal_link_conversation', 'proposal_buyer_link')
             AND p.prosecdef
             AND p.proconfig::text LIKE '%search_path=public%'
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
             AND (p.prosrc LIKE '%assert_org_permission%' OR p.prosrc LIKE '%p.buyer_user_id = v_ben%')), 3
  UNION ALL
  SELECT 'K7 tetikleyici fonksiyonlari istemciye kapali',
         (SELECT count(*) FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace
             AND p.proname IN ('fn_duz32_etkinlik_kaynak_korumasi', 'fn_duz32_mesaj_teklif_korumasi',
                               'fn_duz32_teklif_sohbete', 'fn_duz32_teklif_durum_sohbete')
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')), 4
  UNION ALL
  SELECT 'K8 surum tetikleyicisi (sent_at)',
         (SELECT count(*) FROM pg_trigger t
            JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE t.tgrelid = 'public.proposal_versions'::regclass
             AND t.tgname = 'trg_duz32_teklif_sohbete' AND NOT t.tgisinternal AND t.tgenabled = 'O'
             AND pg_get_triggerdef(t.oid) LIKE '%AFTER UPDATE OF sent_at ON public.proposal_versions FOR EACH ROW%'
             AND p.prosecdef AND p.proconfig::text LIKE '%search_path=public%'), 1
  UNION ALL
  SELECT 'K9 durum tetikleyicisi (status)',
         (SELECT count(*) FROM pg_trigger t
            JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE t.tgrelid = 'public.proposals'::regclass
             AND t.tgname = 'trg_duz32_teklif_durum_sohbete' AND NOT t.tgisinternal AND t.tgenabled = 'O'
             AND pg_get_triggerdef(t.oid) LIKE '%AFTER UPDATE OF status ON public.proposals FOR EACH ROW%'
             AND p.prosecdef AND p.proconfig::text LIKE '%search_path=public%'), 1
  UNION ALL
  SELECT 'K10 proposal_send degismedi',
         (SELECT count(*) FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'proposal_send'
             AND p.prosrc NOT LIKE '%source_conversation_id%'
             AND p.prosrc NOT LIKE '%buyer_user_id%'), 1
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K11 BILGI: talebe bagli etkinlik', count(*), count(*), 'BILGI'
  FROM public.events WHERE source_conversation_id IS NOT NULL
UNION ALL
SELECT 'K12 BILGI: talebe bagli teklif', count(*), count(*), 'BILGI'
  FROM public.proposals WHERE source_conversation_id IS NOT NULL
UNION ALL
SELECT 'K13 BILGI: sohbetteki teklif satiri', count(*), count(*), 'BILGI'
  FROM public.messages WHERE proposal_id IS NOT NULL
UNION ALL
SELECT 'K14 BILGI: alicinin urettigi baglanti', count(*), count(*), 'BILGI'
  FROM public.portal_access_links WHERE buyer_user_id IS NOT NULL;
