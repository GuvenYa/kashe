-- =============================================================================
-- ASAMA 53 - Teklif ucreti Asama A kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20270101100000_teklif_ucreti_asama_a.sql sonrasi:
--   K01 dort tabloda RLS acik
--   K02 dort tabloda yalniz SELECT politikasi (yazma politikasi yok)
--   K03 girissiz (anon) icin tablo yetkisi yok
--   K04 uyeler icin yalniz SELECT yetkisi
--   K05 ayar satiri tek ve varsayilan degerlerde
--   K06 alti kademe
--   K07 ucret tablosu (6 kademe x 8 sira) belge 59 ile ayni
--   K08 kademe sinirlari (ust sinir dahil)
--   K09 quotes: iki yeni sutun var, uyeler guncelleyemez
--   K10 uc tetikleyici kurulu ve acik
--   K11 ic fonksiyonlari uyeler ve girissiz calistiramaz
--   K12 alti RPC: uyeler calistirir, girissiz calistiramaz
--   K13 SECURITY DEFINER fonksiyonlarin hepsinde search_path = public
--   K14 uc tekillik indeksi
--   K15 ucret kaydinin saglayicisi = sohbetin saglayicisi
--   K16 - K18 BILGI
-- K01 - K15 ESIT olmali.
-- =============================================================================
WITH tablo(ad) AS (
  VALUES ('offer_fee_settings'), ('offer_fee_bands'), ('category_reference_amounts'), ('offer_fees')
),
ic AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('fn_tu_ucret', 'fn_tu_ilk_ucret', 'fn_tu_en_az_gozlem', 'fn_tu_referans_tutar',
                       'fn_tu_is_tutari', 'fn_tu_kontenjan', 'fn_tu_hesap', 'fn_tu_talep_coz',
                       'fn_tu_teklif_once', 'fn_tu_teklif', 'fn_tu_alici_teklif')
),
rpc AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('teklif_ucreti_onizle', 'teklif_kontenjanlari', 'teklif_goruldu',
                       'teklif_ucreti_ayar_guncelle', 'kategori_referans_tutari_yaz', 'teklif_ucreti_ozeti')
),
k(kontrol, deger, beklenen) AS (
  SELECT 'K01 dort tabloda RLS acik',
         (SELECT count(*)::text FROM pg_class c JOIN tablo t ON c.oid = ('public.' || t.ad)::regclass
           WHERE c.relrowsecurity), '4'
  UNION ALL
  SELECT 'K02 politikalar: toplam | SELECT disi',
         (SELECT count(*)::text || ' | ' || count(*) FILTER (WHERE pp.cmd <> 'SELECT')::text
            FROM pg_policies pp JOIN tablo t ON t.ad = pp.tablename WHERE pp.schemaname = 'public'), '4 | 0'
  UNION ALL
  SELECT 'K03 girissiz tablo yetkisi',
         (SELECT count(*)::text FROM information_schema.role_table_grants g JOIN tablo t ON t.ad = g.table_name
           WHERE g.table_schema = 'public' AND g.grantee IN ('anon', 'PUBLIC')), '0'
  UNION ALL
  SELECT 'K04 uye tablo yetkisi: SELECT | diger',
         (SELECT count(*) FILTER (WHERE g.privilege_type = 'SELECT')::text || ' | '
                 || count(*) FILTER (WHERE g.privilege_type <> 'SELECT')::text
            FROM information_schema.role_table_grants g JOIN tablo t ON t.ad = g.table_name
           WHERE g.table_schema = 'public' AND g.grantee = 'authenticated'), '4 | 0'
  UNION ALL
  SELECT 'K05 ayar: satir | adim | ust sinir | genis ust sinir | esik | ucretsiz teklif',
         (SELECT count(*)::text || ' | ' || min(s.step_pct)::text || ' | ' || min(s.max_offers)::text || ' | '
                 || min(s.max_offers_wide)::text || ' | ' || min(s.wide_recipient_threshold)::text || ' | '
                 || min(s.welcome_free_offers)::text
            FROM public.offer_fee_settings s), '1 | 0.1500 | 5 | 8 | 20 | 3'
  UNION ALL
  SELECT 'K06 kademeler',
         (SELECT string_agg(COALESCE(b.upper_amount::int::text, '-') || ':' || b.first_offer_fee::int::text, ','
                            ORDER BY b.upper_amount NULLS LAST)
            FROM public.offer_fee_bands b), '10000:50,25000:100,50000:200,100000:400,250000:750,-:1000'
  UNION ALL
  SELECT 'K07 ucret tablosu (kademe x sira 1-8)',
         (SELECT string_agg(satir, '|' ORDER BY ust NULLS LAST)
            FROM (SELECT b.upper_amount AS ust,
                         (SELECT string_agg(public.fn_tu_ucret(b.first_offer_fee, n, 0.15)::int::text, ',' ORDER BY n)
                            FROM generate_series(1, 8) n) AS satir
                    FROM public.offer_fee_bands b) x),
         '50,60,65,75,80,90,95,105|100,115,130,145,160,175,190,205|200,230,260,290,320,350,380,410|400,460,520,580,640,700,760,820|750,865,975,1090,1200,1315,1425,1540|1000,1150,1300,1450,1600,1750,1900,2050'
  UNION ALL
  SELECT 'K08 kademe sinirlari (bos, 0, 10000, 10000.01, 25000, 50000.01, 250000, 250000.01)',
         concat_ws(',', public.fn_tu_ilk_ucret(NULL)::int, public.fn_tu_ilk_ucret(0)::int,
                   public.fn_tu_ilk_ucret(10000)::int, public.fn_tu_ilk_ucret(10000.01)::int,
                   public.fn_tu_ilk_ucret(25000)::int, public.fn_tu_ilk_ucret(50000.01)::int,
                   public.fn_tu_ilk_ucret(250000)::int, public.fn_tu_ilk_ucret(250000.01)::int),
         '50,50,50,100,100,400,750,1000'
  UNION ALL
  SELECT 'K09 quotes: yeni sutun sayisi | uye guncelleyebilir mi',
         (SELECT count(*)::text FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'quotes'
             AND column_name IN ('quote_request_id', 'first_viewed_at'))
         || ' | ' || has_column_privilege('authenticated', 'public.quotes', 'quote_request_id', 'UPDATE')::text
         || ' | ' || has_column_privilege('authenticated', 'public.quotes', 'first_viewed_at', 'UPDATE')::text,
         '2 | false | false'
  UNION ALL
  SELECT 'K10 tetikleyiciler (acik)',
         (SELECT string_agg(tg.tgname, ',' ORDER BY tg.tgname) FROM pg_trigger tg
           WHERE NOT tg.tgisinternal AND tg.tgenabled = 'O'
             AND tg.tgname IN ('trg_tu_teklif_once', 'trg_tu_teklif', 'trg_tu_alici_teklif')),
         'trg_tu_alici_teklif,trg_tu_teklif,trg_tu_teklif_once'
  UNION ALL
  SELECT 'K11 ic fonksiyon: sayi | uye ya da girissiz calistirabilen',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('authenticated', ic.oid, 'EXECUTE')
                                        OR has_function_privilege('anon', ic.oid, 'EXECUTE'))::text
            FROM ic), '11 | 0'
  UNION ALL
  SELECT 'K12 RPC: uye calistirir | girissiz calistirir',
         (SELECT count(*) FILTER (WHERE has_function_privilege('authenticated', rpc.oid, 'EXECUTE'))::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('anon', rpc.oid, 'EXECUTE'))::text
            FROM rpc), '6 | 0'
  UNION ALL
  SELECT 'K13 SECURITY DEFINER ama search_path=public degil',
         (SELECT count(*)::text FROM (SELECT * FROM ic UNION ALL SELECT * FROM rpc) f
           WHERE f.prosecdef AND NOT COALESCE(f.proconfig @> ARRAY['search_path=public'], false)), '0'
  UNION ALL
  SELECT 'K14 tekillik indeksleri',
         (SELECT count(*)::text FROM pg_indexes
           WHERE schemaname = 'public' AND tablename = 'offer_fees' AND indexdef LIKE 'CREATE UNIQUE INDEX%'
             AND indexname IN ('offer_fees_saglayici_talep_uq', 'offer_fees_talep_sira_uq', 'offer_fees_dogrudan_is_uq')), '3'
  UNION ALL
  SELECT 'K15 saglayicisi sohbetle uyusmayan ucret kaydi',
         (SELECT count(*)::text FROM public.offer_fees f JOIN public.conversations c ON c.id = f.conversation_id
           WHERE c.professional_id <> f.provider_id), '0'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K16 BILGI: ucret kaydi sayisi', count(*)::text, count(*)::text, 'BILGI' FROM public.offer_fees
UNION ALL
SELECT 'K17 BILGI: ucretsiz donem bitisi (bos = suruyor)', COALESCE(s.free_until::text, 'bos'),
       COALESCE(s.free_until::text, 'bos'), 'BILGI' FROM public.offer_fee_settings s
UNION ALL
SELECT 'K18 BILGI: yoneticinin yazdigi referans tutar sayisi', count(*)::text, count(*)::text, 'BILGI'
  FROM public.category_reference_amounts
 ORDER BY 1;
