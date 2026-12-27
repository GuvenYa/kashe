-- =============================================================================
-- ASAMA 52 - Revizyon R6.4 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261229100000_revizyon_r64_isletim_etiketleri.sql sonrasi:
--   K1  uc etiket fonksiyonu var
--   K2  hicbirini girissiz calistiramaz
--   K3  uyeler cagirabilir (icinde yetki kontrolu)
--   K4  satir donduren iki fonksiyonun ciktisinda kimlik (uuid) sutunu yok
--   K5  bolum kurali: 1000 ornek kimligin yaklasik %20'si test
--   K6  bolum kurali: bos kimlik bos doner, ayni kimlik hep ayni bolume duser
--   K7  uc fonksiyon da yetki kontrolunu cagiriyor
-- Hepsi ESIT olmali.
-- =============================================================================
WITH f AS (
  SELECT p.oid, p.proname FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('isletim_siralama_etiketleri', 'isletim_duzeltme_etiketleri', 'isletim_etiket_ozeti')
),
k(kontrol, deger, beklenen) AS (
  SELECT 'K1 fonksiyon sayisi', (SELECT count(*)::text FROM f), '3'
  UNION ALL
  SELECT 'K2 girissiz calistirabilen', (SELECT count(*)::text FROM f WHERE has_function_privilege('anon', f.oid, 'EXECUTE')), '0'
  UNION ALL
  SELECT 'K3 uyenin cagirabildigi', (SELECT count(*)::text FROM f WHERE has_function_privilege('authenticated', f.oid, 'EXECUTE')), '3'
  UNION ALL
  SELECT 'K4 ciktisinda uuid olan fonksiyon',
         (SELECT count(*)::text FROM f WHERE f.proname <> 'isletim_etiket_ozeti' AND pg_get_function_result(f.oid) ~* 'uuid'), '0'
  UNION ALL
  SELECT 'K5 test payi %15-%25 arasinda',
         (SELECT (count(*) FILTER (WHERE public.fn_r64_bolum(md5(g::text)::uuid) = 'test') BETWEEN 150 AND 250)::text
            FROM generate_series(1, 1000) g), 'true'
  UNION ALL
  SELECT 'K6 bos kimlik ve tekrar',
         concat_ws('|', COALESCE(public.fn_r64_bolum(NULL), 'BOS'),
                        (public.fn_r64_bolum('5a4e0000-0000-4000-8000-000000090001') = public.fn_r64_bolum('5a4e0000-0000-4000-8000-000000090001'))::text,
                        (public.fn_r64_bolum('5a4e0000-0000-4000-8000-000000090001') IN ('egitim', 'test'))::text),
         'BOS|true|true'
  UNION ALL
  SELECT 'K7 yetki kontrolunu cagiran fonksiyon',
         (SELECT count(*)::text FROM pg_proc p JOIN f ON f.oid = p.oid WHERE p.prosrc ~ 'fn_r64_yetkili\(\)'), '3'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
 ORDER BY 1;
