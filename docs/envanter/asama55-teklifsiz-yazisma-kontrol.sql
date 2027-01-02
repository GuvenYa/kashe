-- =============================================================================
-- ASAMA 55 - Teklif ucreti: TEKLIFSIZ YAZISMA KAPISI - KONTROL - dal ve uretim
--
-- Salt okuma; hicbir sey yazmaz. Goc
-- 20270103100000_teklif_ucreti_teklifsiz_yazisma.sql uygulandiktan sonra calisir.
--   K01 conversations.opened_by_provider: boolean, bos olamaz, varsayilan false
--   K02 uyeler ve girissiz bu sutunu GUNCELLEYEMEZ (sutun yetkisi yok)
--   K03 bes tetikleyici kurulu ve acik
--   K04 besi de satir bazli ve islemden ONCE calisir
--   K05 sohbet guncelleme tetikleyicisi on tanitici sutunu izler
--   K06 alti ic fonksiyonu uyeler ve girissiz calistiramaz
--   K07 SECURITY DEFINER fonksiyonlarin hepsinde search_path = public
--   K08 kapali sohbette (saglayici acti, teklif yok, musteri yazmadi) istemcinin
--       yazdigi duz mesaj / dosya yok
--   K09 kapali sohbete bagli teklif dosyasi yok
--   K10 kapali sohbette ekip atamasi yok
--   K11 - K12 BILGI
-- K01 - K10 ESIT olmali.
-- =============================================================================
WITH ic AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('fn_tu_butce_araligi', 'fn_tu_sohbet_kapali', 'fn_tu_sohbet_alanlari',
                       'fn_tu_teklifsiz_mesaj', 'fn_tu_teklif_dosyasi_sohbeti', 'fn_tu_atama_sohbeti')
),
tet AS (
  SELECT tg.*
    FROM pg_trigger tg
   WHERE NOT tg.tgisinternal
     AND tg.tgname IN ('trg_tu_sohbet_ekleme', 'trg_tu_sohbet_guncelleme', 'trg_tu_teklifsiz_mesaj',
                       'trg_tu_teklif_dosyasi_sohbeti', 'trg_tu_atama_sohbeti')
),
kapali AS (
  SELECT c.id, c.professional_id
    FROM public.conversations c
   WHERE c.opened_by_provider
     AND NOT EXISTS (SELECT 1 FROM public.quotes q WHERE q.conversation_id = c.id)
     AND NOT EXISTS (SELECT 1 FROM public.messages m
                      WHERE m.conversation_id = c.id AND m.sender_id IS DISTINCT FROM c.professional_id)
),
k(kontrol, deger, beklenen) AS (
  SELECT 'K01 opened_by_provider: tur | bos olabilir | varsayilan',
         (SELECT c.data_type || ' | ' || c.is_nullable || ' | ' || COALESCE(c.column_default, '-')
            FROM information_schema.columns c
           WHERE c.table_schema = 'public' AND c.table_name = 'conversations'
             AND c.column_name = 'opened_by_provider'), 'boolean | NO | false'
  UNION ALL
  SELECT 'K02 sutunu guncelleyebilen: uye | girissiz',
         has_column_privilege('authenticated', 'public.conversations', 'opened_by_provider', 'UPDATE')::text
         || ' | ' || has_column_privilege('anon', 'public.conversations', 'opened_by_provider', 'UPDATE')::text,
         'false | false'
  UNION ALL
  SELECT 'K03 tetikleyiciler (acik)',
         (SELECT string_agg(t.tgname, ',' ORDER BY t.tgname) FROM tet t WHERE t.tgenabled = 'O'),
         'trg_tu_atama_sohbeti,trg_tu_sohbet_ekleme,trg_tu_sohbet_guncelleme,trg_tu_teklif_dosyasi_sohbeti,trg_tu_teklifsiz_mesaj'
  UNION ALL
  SELECT 'K04 satir bazli ve ONCE calisan tetikleyici sayisi',
         (SELECT count(*)::text FROM tet t WHERE (t.tgtype & 1) = 1 AND (t.tgtype & 2) = 2), '5'
  UNION ALL
  SELECT 'K05 sohbet guncelleme tetikleyicisinin izledigi sutunlar',
         (SELECT string_agg(a.attname, ',' ORDER BY a.attname)
            FROM tet t
            JOIN pg_attribute a ON a.attrelid = t.tgrelid AND a.attnum = ANY (t.tgattr::int2[])
           WHERE t.tgname = 'trg_tu_sohbet_guncelleme'),
         'brief_data,budget_range,end_time,event_date,event_id,event_type,guest_count,location,request_type,start_time'
  UNION ALL
  SELECT 'K06 ic fonksiyon: sayi | uye ya da girissiz calistirabilen',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('authenticated', ic.oid, 'EXECUTE')
                                        OR has_function_privilege('anon', ic.oid, 'EXECUTE'))::text
            FROM ic), '6 | 0'
  UNION ALL
  SELECT 'K07 SECURITY DEFINER: sayi | search_path = public olan',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE ic.proconfig @> ARRAY['search_path=public'])::text
            FROM ic WHERE ic.prosecdef), '5 | 5'
  UNION ALL
  SELECT 'K08 kapali sohbette istemcinin yazdigi duz mesaj / dosya',
         (SELECT count(*)::text FROM kapali k
            JOIN public.messages m ON m.conversation_id = k.id
           WHERE m.message_type::text IN ('text', 'file')), '0'
  UNION ALL
  SELECT 'K09 kapali sohbete bagli teklif dosyasi',
         (SELECT count(*)::text FROM kapali k
            JOIN public.proposals p ON p.source_conversation_id = k.id), '0'
  UNION ALL
  SELECT 'K10 kapali sohbette ekip atamasi',
         (SELECT count(*)::text FROM kapali k
            JOIN public.conversation_assignees a ON a.conversation_id = k.id), '0'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K11 BILGI: saglayicinin actigi sohbet sayisi (gocten once acilanlar sayilmaz)', x.v, x.v, 'BILGI'
  FROM (SELECT count(*)::text AS v FROM public.conversations c WHERE c.opened_by_provider) x
UNION ALL
SELECT 'K12 BILGI: kapali sohbet sayisi (teklif verilmeden kalan bos sohbet)', x.v, x.v, 'BILGI'
  FROM (SELECT count(*)::text AS v FROM kapali) x
 ORDER BY 1;
