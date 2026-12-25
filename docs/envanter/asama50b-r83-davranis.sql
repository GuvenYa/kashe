-- =============================================================================
-- ASAMA 50b - Revizyon R8.3 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
--
-- Kurgu
--   Hesap, Sahne gecmisinin yogun oldugu bir gun icin (2026-12-01) yeniden
--   calistirilir. Her hucrenin yayin karari, gozlemlerden BAGIMSIZ olarak bu
--   dosyada yeniden turetilir ve tabloyla karsilastirilir. Yetkisiz cagrilar
--   reddedilir. Yonetici ozeti icin son hesap gunu de yeniden hesaplanir ve
--   ozetin anonimlik listesi tabloyla karsilastirilir. Gozlemlerdeki saglayici
--   kimligi kaynak kayitla (teklifin saticisi, sohbet teklifinin gondereni)
--   karsilastirilir.
--
-- Sonuc tablosunda hepsi GECTI olmali (20 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_r83_en_az_saglayici()') IS NULL THEN
    RAISE EXCEPTION 'Revizyon R8.3 gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;

-- Bakan (NULL = girissiz) verilen komutu calistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN
    PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
    EXECUTE 'SET LOCAL ROLE anon';
  ELSE
    PERFORM set_config('request.jwt.claims', json_build_object('sub', p_bakan, 'role', 'authenticated')::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
  END IF;
  BEGIN
    EXECUTE p_sql;
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN v;
END $f$;

-- Yonetici olarak ozeti alir.
CREATE FUNCTION pg_temp.ozet_al(p_bakan uuid) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_bakan, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  v := public.price_benchmarks_summary();
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN v;
END $f$;

DO $$
DECLARE
  v_gun date := '2026-12-01';
  v_son date;
  v_ozet jsonb;
  v_n integer;
  v_musteri uuid := '5a4e0000-0000-4000-8000-000000040001';
  v_admin uuid := '5a4e0000-0000-4000-8000-000000090001';
BEGIN
  v_n := public.price_benchmarks_compute(v_gun);
  -- ozet en son hesap gununu okur: o gun de yeni kuralla yeniden hesaplanir
  SELECT max(period_end) INTO v_son FROM public.price_benchmarks;
  PERFORM public.price_benchmarks_compute(v_son);
  v_ozet := pg_temp.ozet_al(v_admin);

  -- bagimsiz turetme: hucre basina gozlem, farkli saglayici ve en buyuk pay
  CREATE TEMP TABLE beklenen ON COMMIT DROP AS
  WITH g AS (
    SELECT o.role_id, o.city_id, o.event_type,
           COALESCE(o.provider_id, '00000000-0000-0000-0000-000000000000'::uuid) AS provider_id
      FROM public.fn_faz9b_gozlemler(v_gun - 89, v_gun) o
  ),
  g3 AS (
    SELECT role_id, city_id, event_type, provider_id FROM g WHERE city_id IS NOT NULL AND event_type IS NOT NULL
    UNION ALL
    SELECT role_id, city_id, NULL::text, provider_id FROM g WHERE city_id IS NOT NULL
    UNION ALL
    SELECT role_id, NULL::integer, NULL::text, provider_id FROM g
  ),
  sp AS (
    SELECT role_id, city_id, event_type, provider_id, count(*) AS c
      FROM g3 GROUP BY role_id, city_id, event_type, provider_id
  )
  SELECT role_id, city_id, event_type,
         sum(c)::int AS n, count(*)::int AS ns, round(max(c)::numeric / sum(c), 4) AS pay,
         (sum(c) >= 15 AND count(*) >= 5 AND max(c)::numeric / sum(c) <= 0.50) AS yayin
    FROM sp
   GROUP BY role_id, city_id, event_type;

  INSERT INTO sonuc VALUES
    (1, 'hesap satir yazdi', 'true', (v_n > 0)::text),
    (2, 'hucre sayisi bagimsiz turetmeyle ayni', (SELECT count(*)::text FROM beklenen),
        (SELECT count(*)::text FROM public.price_benchmarks WHERE period_end = v_gun)),
    (3, 'yayin karari bagimsiz turetmeyle ayni (farkli hucre sayisi)', '0',
        (SELECT count(*)::text
           FROM public.price_benchmarks b
           JOIN beklenen e ON e.role_id = b.role_id
                          AND e.city_id IS NOT DISTINCT FROM b.city_id
                          AND e.event_type IS NOT DISTINCT FROM b.event_type
          WHERE b.period_end = v_gun AND b.is_published IS DISTINCT FROM e.yayin)),
    (4, 'saglayici sayisi ve pay bagimsiz turetmeyle ayni (farkli hucre sayisi)', '0',
        (SELECT count(*)::text
           FROM public.price_benchmarks b
           JOIN beklenen e ON e.role_id = b.role_id
                          AND e.city_id IS NOT DISTINCT FROM b.city_id
                          AND e.event_type IS NOT DISTINCT FROM b.event_type
          WHERE b.period_end = v_gun
            AND (b.provider_count IS DISTINCT FROM e.ns OR b.top_provider_share IS DISTINCT FROM e.pay
                 OR b.sample_size IS DISTINCT FROM e.n))),
    (5, 'kurgu: gozlemi yeten ama saglayicisi az hucre var', 'true',
        (SELECT (count(*) > 0)::text FROM public.price_benchmarks
          WHERE period_end = v_gun AND sample_size >= 15 AND provider_count < 5)),
    (6, 'gozlemi yeten ama saglayicisi az hucre yayimlanmaz', '0',
        (SELECT count(*)::text FROM public.price_benchmarks
          WHERE period_end = v_gun AND is_published AND provider_count < 5)),
    (7, 'tek saglayicinin baskin oldugu hucre yayimlanmaz', '0',
        (SELECT count(*)::text FROM public.price_benchmarks
          WHERE period_end = v_gun AND is_published AND top_provider_share > 0.50)),
    (8, 'kurgu: kurali saglayan en az bir hucre yayinda', 'true',
        (SELECT (count(*) > 0)::text FROM public.price_benchmarks WHERE period_end = v_gun AND is_published)),
    (9, 'yeni satirlar bench-v1', 'true',
        (SELECT bool_and(algorithm_version = 'bench-v1')::text FROM public.price_benchmarks WHERE period_end = v_gun)),
    (10, 'eski algoritmadan kalan yayinda hucre yok', '0',
        (SELECT count(*)::text FROM public.price_benchmarks WHERE is_published AND provider_count IS NULL)),
    (11, 'hesap: musteri calistiramaz', '42501',
        pg_temp.dene(v_musteri, 'SELECT public.price_benchmarks_compute(''2026-12-01''::date)')),
    (12, 'gozlemler: yonetici bile dogrudan okuyamaz', '42501',
        pg_temp.dene(v_admin, 'SELECT count(*) FROM public.fn_faz9b_gozlemler(''2026-09-01''::date, ''2026-12-01''::date)')),
    (13, 'ozet: musteri calistiramaz', '42501',
        pg_temp.dene(v_musteri, 'SELECT public.price_benchmarks_summary()')),
    (14, 'ozet: iki sinir donuyor', '5 / 0.50',
        (v_ozet->>'min_providers') || ' / ' || (v_ozet->>'max_top_share')),
    (15, 'ozet: anonimlik nedeniyle yayimlanmayan hucre sayisi tabloyla ayni',
        (SELECT count(*)::text FROM public.price_benchmarks
          WHERE period_end = v_son AND NOT is_published AND sample_size >= 15),
        v_ozet->>'cells_blocked_by_anonymity'),
    (16, 'ozet: anonimlik listesindeki her hucre kurali gercekten cigniyor', 'true',
        (SELECT COALESCE(bool_and((e->>'sample_size')::int >= 15
                                  AND ((e->>'provider_count')::int < 5 OR (e->>'top_provider_share')::numeric > 0.50)), true)::text
           FROM jsonb_array_elements(v_ozet->'blocked_by_anonymity') e)),
    (17, 'ozet: esige yakin listesinde yalniz gozlemi eksik hucre var', 'true',
        (SELECT COALESCE(bool_and((e->>'missing')::int > 0), true)::text
           FROM jsonb_array_elements(v_ozet->'near_threshold') e)),
    (18, 'ozet: anonimlik listesinde saglayici kimligi yok', 'true',
        (SELECT COALESCE(bool_and(NOT (e ? 'provider_id') AND NOT (e ? 'provider_name')), true)::text
           FROM jsonb_array_elements(v_ozet->'blocked_by_anonymity') e)),
    (19, 'gozlem: saglayici kaynak kayitla ayni (farkli satir sayisi)', '0',
        (SELECT count(*)::text
           FROM public.fn_faz9b_gozlemler(v_gun - 89, v_gun) o
           LEFT JOIN public.proposal_items pi ON o.source = 'proposal_item' AND pi.id = o.source_id
           LEFT JOIN public.proposal_versions pv ON pv.id = pi.proposal_version_id
           LEFT JOIN public.proposals p ON p.id = pv.proposal_id
           LEFT JOIN public.quotes q ON o.source = 'quote' AND q.id = o.source_id
          WHERE o.provider_id IS DISTINCT FROM COALESCE(p.seller_provider_id, q.sender_id))),
    (20, 'gozlem: saglayicisi bos satir yok', '0',
        (SELECT count(*)::text FROM public.fn_faz9b_gozlemler(v_gun - 89, v_gun) o WHERE o.provider_id IS NULL));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '20 GECTI / 20',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
