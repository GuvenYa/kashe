-- =============================================================================
-- ASAMA 50 - Revizyon R8.3 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261227100000_revizyon_r83_fiyat_kiyasi_anonimlik.sql sonrasi:
--   K1  price_benchmarks: provider_count ve top_provider_share sutunlari var
--   K2  en az saglayici sayisi 5
--   K3  en buyuk pay siniri 0.50
--   K4  fn_faz9b_gozlemler donusunde provider_id var
--   K5  gozlemler ve hesap fonksiyonunu girissiz ve uyeler calistiramaz
--   K6  hesap fonksiyonu iki yeni kosulu arar ve bench-v1 yazar
--   K7  kurali cigneyen yayinda hucre yok
--   K8  yonetici ozeti anonimlik listesini ve iki siniri donduruyor
--   K9  BILGI: yayindaki hucre sayisi
-- Hepsi ESIT olmali.
-- =============================================================================
WITH k(kontrol, deger, beklenen) AS (
  SELECT 'K1 yeni sutun sayisi',
         (SELECT count(*)::text FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'price_benchmarks'
             AND column_name IN ('provider_count', 'top_provider_share')), '2'
  UNION ALL
  SELECT 'K2 en az saglayici', public.fn_r83_en_az_saglayici()::text, '5'
  UNION ALL
  SELECT 'K3 en buyuk pay', public.fn_r83_en_cok_pay()::text, '0.50'
  UNION ALL
  SELECT 'K4 gozlemlerde provider_id',
         (SELECT (pg_get_function_result(oid) ~ 'provider_id uuid')::text FROM pg_proc
           WHERE proname = 'fn_faz9b_gozlemler' AND pronamespace = 'public'::regnamespace), 'true'
  UNION ALL
  SELECT 'K5 girissiz ya da uye calistirabilen fonksiyon',
         (SELECT count(*)::text FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace
             AND p.proname IN ('fn_faz9b_gozlemler', 'price_benchmarks_compute')
             AND (has_function_privilege('anon', p.oid, 'EXECUTE')
                  OR has_function_privilege('authenticated', p.oid, 'EXECUTE'))), '0'
  UNION ALL
  SELECT 'K6 hesap iki kosulu ariyor ve bench-v1',
         (SELECT (prosrc ~ 'fn_r83_en_az_saglayici' AND prosrc ~ 'fn_r83_en_cok_pay' AND prosrc ~ 'bench-v1')::text
            FROM pg_proc WHERE proname = 'price_benchmarks_compute' AND pronamespace = 'public'::regnamespace), 'true'
  UNION ALL
  SELECT 'K7 kurali cigneyen yayinda hucre',
         (SELECT count(*)::text FROM public.price_benchmarks b
           WHERE b.is_published
             AND (b.provider_count IS NULL
                  OR b.sample_size < public.fn_faz9b_yayin_esigi()
                  OR b.provider_count < public.fn_r83_en_az_saglayici()
                  OR b.top_provider_share > public.fn_r83_en_cok_pay())), '0'
  UNION ALL
  SELECT 'K8 ozet anonimlik alanlari',
         (SELECT (prosrc ~ 'blocked_by_anonymity' AND prosrc ~ 'min_providers' AND prosrc ~ 'max_top_share')::text
            FROM pg_proc WHERE proname = 'price_benchmarks_summary' AND pronamespace = 'public'::regnamespace), 'true'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K9 BILGI: yayindaki hucre', count(*)::text, count(*)::text, 'BILGI'
  FROM public.price_benchmarks WHERE is_published
 ORDER BY 1;
