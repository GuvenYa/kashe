-- =============================================================================
-- ASAMA 56 - Teklif ucreti: GORULMEDEN ICERIK ULASMAZ - KONTROL - dal ve uretim
--
-- Salt okuma; hicbir sey yazmaz. Goc
-- 20270104100000_teklif_ucreti_gorulmeden_icerik.sql uygulandiktan sonra calisir.
--   K01 quotes.note: metin, bos olabilir; uzunluk kisiti kurulu
--   K02 uyeler ve girissiz teklif notunu GUNCELLEYEMEZ
--   K03 gizleme baslangici yazili ve gecmiste
--   K04 iki kisitlayici okuma politikasi kurulu (quotes, messages)
--   K05 uc politika yardimcisini uyeler ve girissiz calistirabilir
--   K06 sohbet_kapali: uyeler calistirir, girissiz calistiramaz
--   K07 dort ic fonksiyonu uyeler ve girissiz calistiramaz
--   K08 SECURITY DEFINER fonksiyonlarin hepsinde search_path = public
--   K09 kapali sohbette (saglayici acti, musteri yazmadi, teklif gorulmedi /
--       yanitlanmadi) saglayici tarafinin duz mesaji / dosyasi yok
--   K10 kapali sohbete bagli teklif dosyasi ve kapali sohbette ekip atamasi yok
--   K11 - K15 BILGI
-- K01 - K10 ESIT olmali.
-- =============================================================================
WITH yardimci AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('fn_tu_saglayici_tarafi', 'fn_tu_gizleme_baslangici', 'fn_tu_teklif_gizli')
),
ic AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('fn_tu_sohbet_kapali', 'fn_tu_teklifsiz_mesaj',
                       'fn_tu_teklif_dosyasi_sohbeti', 'fn_tu_atama_sohbeti')
),
rpc AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'sohbet_kapali'
),
kapali AS (
  SELECT c.id, c.professional_id
    FROM public.conversations c
   WHERE c.opened_by_provider
     AND NOT EXISTS (SELECT 1 FROM public.quotes q
                      WHERE q.conversation_id = c.id
                        AND (q.first_viewed_at IS NOT NULL OR q.status IN ('accepted', 'declined')))
     AND NOT EXISTS (SELECT 1 FROM public.messages m
                      WHERE m.conversation_id = c.id
                        AND m.sender_id IS DISTINCT FROM c.professional_id
                        AND NOT EXISTS (SELECT 1 FROM public.conversation_assignees a
                                         WHERE a.conversation_id = c.id AND a.professional_id = m.sender_id))
),
k(kontrol, deger, beklenen) AS (
  SELECT 'K01 quotes.note: tur | bos olabilir | uzunluk kisiti',
         (SELECT c.data_type || ' | ' || c.is_nullable FROM information_schema.columns c
           WHERE c.table_schema = 'public' AND c.table_name = 'quotes' AND c.column_name = 'note')
         || ' | ' || (SELECT count(*)::text FROM pg_constraint x
                       WHERE x.conrelid = 'public.quotes'::regclass AND x.conname = 'quotes_note_len'),
         'text | YES | 1'
  UNION ALL
  SELECT 'K02 notu guncelleyebilen: uye | girissiz',
         has_column_privilege('authenticated', 'public.quotes', 'note', 'UPDATE')::text
         || ' | ' || has_column_privilege('anon', 'public.quotes', 'note', 'UPDATE')::text,
         'false | false'
  UNION ALL
  SELECT 'K03 gizleme baslangici: satir | gecmiste',
         (SELECT count(*)::text || ' | ' || bool_and(s.unseen_hidden_from <= now())::text
            FROM public.offer_fee_settings s), '1 | true'
  UNION ALL
  SELECT 'K04 kisitlayici okuma politikalari',
         (SELECT string_agg(pp.tablename || '.' || pp.policyname, ',' ORDER BY pp.tablename)
            FROM pg_policies pp
           WHERE pp.schemaname = 'public' AND pp.permissive = 'RESTRICTIVE' AND pp.cmd = 'SELECT'
             AND pp.policyname IN ('quotes_gorulmeden_biten_gizli', 'messages_gizli_teklif_mesaji')),
         'messages.messages_gizli_teklif_mesaji,quotes.quotes_gorulmeden_biten_gizli'
  UNION ALL
  SELECT 'K05 politika yardimcisi: sayi | uye calistirir | girissiz calistirir',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('authenticated', y.oid, 'EXECUTE'))::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('anon', y.oid, 'EXECUTE'))::text
            FROM yardimci y), '3 | 3 | 3'
  UNION ALL
  SELECT 'K06 sohbet_kapali: uye | girissiz',
         (SELECT has_function_privilege('authenticated', r.oid, 'EXECUTE')::text || ' | '
                 || has_function_privilege('anon', r.oid, 'EXECUTE')::text FROM rpc r), 'true | false'
  UNION ALL
  SELECT 'K07 ic fonksiyon: sayi | uye ya da girissiz calistirabilen',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('authenticated', ic.oid, 'EXECUTE')
                                        OR has_function_privilege('anon', ic.oid, 'EXECUTE'))::text
            FROM ic), '4 | 0'
  UNION ALL
  SELECT 'K08 SECURITY DEFINER: sayi | search_path = public olan',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE x.proconfig @> ARRAY['search_path=public'])::text
            FROM (SELECT * FROM yardimci UNION ALL SELECT * FROM ic UNION ALL SELECT * FROM rpc) x
           WHERE x.prosecdef), '8 | 8'
  UNION ALL
  SELECT 'K09 kapali sohbette saglayici tarafinin duz mesaji / dosyasi',
         (SELECT count(*)::text FROM kapali k
            JOIN public.messages m ON m.conversation_id = k.id
           WHERE m.message_type::text IN ('text', 'file')), '0'
  UNION ALL
  SELECT 'K10 kapali sohbete bagli teklif dosyasi | kapali sohbette ekip atamasi',
         (SELECT count(*)::text FROM kapali k JOIN public.proposals p ON p.source_conversation_id = k.id)
         || ' | ' ||
         (SELECT count(*)::text FROM kapali k JOIN public.conversation_assignees a ON a.conversation_id = k.id),
         '0 | 0'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K11 BILGI: gizleme baslangici (bu andan sonra olusturulan teklifler)', x.v, x.v, 'BILGI'
  FROM (SELECT to_char(s.unseen_hidden_from AT TIME ZONE 'UTC', 'YYYY-MM-DD HH24:MI') || ' UTC' AS v
          FROM public.offer_fee_settings s) x
UNION ALL
SELECT 'K12 BILGI: musteriden gizlenen teklif sayisi (gorulmeden sona ermis)', x.v, x.v, 'BILGI'
  FROM (SELECT count(*)::text AS v FROM public.quotes q
         WHERE q.first_viewed_at IS NULL
           AND (q.status IN ('withdrawn', 'expired') OR (q.status = 'pending' AND q.expires_at <= now()))
           AND q.created_at >= (SELECT s.unseen_hidden_from FROM public.offer_fee_settings s LIMIT 1)) x
UNION ALL
SELECT 'K13 BILGI: notu olan teklif sayisi', x.v, x.v, 'BILGI'
  FROM (SELECT count(*)::text AS v FROM public.quotes q WHERE q.note IS NOT NULL) x
UNION ALL
SELECT 'K14 BILGI: kapali sohbet sayisi (musteri henuz yazmadi, teklifi gormedi)', x.v, x.v, 'BILGI'
  FROM (SELECT count(*)::text AS v FROM kapali) x
UNION ALL
SELECT 'K15 BILGI: saatlik sure sonu isi kurulu mu (pg_cron)', x.v, x.v, 'BILGI'
  FROM (SELECT CASE WHEN to_regclass('cron.job') IS NULL THEN 'pg_cron yok'
                    ELSE (xpath('/row/c/text()', query_to_xml(
                           'SELECT count(*) AS c FROM cron.job WHERE jobname = ''quotes-expire-hourly''',
                           false, true, '')))[1]::text END AS v) x
 ORDER BY 1;
