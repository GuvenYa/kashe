-- =============================================================================
-- Revizyon R8.3 - fiyat kiyasinda anonimlik kurali
--
-- NEDEN
--   Yayin esigi yalniz gozlem sayisina bakiyordu (15). 15 gozlemin tamami bir
--   iki saglayicidan gelirse yayimlanan aralik o saglayicinin fiyatini ele
--   verir. Bu goc iki kosul ekler:
--     (a) hucrede en az 5 FARKLI saglayici,
--     (b) en cok gozlemi olan saglayicinin payi en cok %50.
--   Hucre ancak uc kosul (gozlem, saglayici sayisi, pay) birlikte saglaninca
--   yayimlanir.
--
-- NE DEGISIR
--   - price_benchmarks: provider_count, top_provider_share sutunlari.
--   - fn_r83_en_az_saglayici() = 5, fn_r83_en_cok_pay() = 0.50.
--   - fn_faz9b_gozlemler: donuse provider_id eklenir. Donus tipi degistigi
--     icin DROP + CREATE; tek cagirani price_benchmarks_compute.
--   - price_benchmarks_compute: bench-v1; yayin kosulu uc parcali.
--   - price_benchmarks_summary: anonimlik nedeniyle yayimlanmayan hucreler
--     ayri listede; "esige yakin" yalniz gozlemi eksik hucreler.
--   - Eski algoritmayla hesaplanmis (provider_count bos) yayindaki hucreler
--     yayindan cikarilir; siradaki hesap, kosulu saglayanlari yeniden yayimlar.
--
-- Tekrar calistirilabilir.
-- =============================================================================

ALTER TABLE public.price_benchmarks
  ADD COLUMN IF NOT EXISTS provider_count integer,
  ADD COLUMN IF NOT EXISTS top_provider_share numeric(5,4);

COMMENT ON COLUMN public.price_benchmarks.provider_count IS
  'Hucredeki farkli saglayici sayisi (R8.3). Bos = eski algoritma (bench-v0).';
COMMENT ON COLUMN public.price_benchmarks.top_provider_share IS
  'En cok gozlemi olan saglayicinin hucredeki payi, 0-1 (R8.3).';

CREATE OR REPLACE FUNCTION public.fn_r83_en_az_saglayici()
RETURNS integer LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$ SELECT 5 $$;

CREATE OR REPLACE FUNCTION public.fn_r83_en_cok_pay()
RETURNS numeric LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$ SELECT 0.50::numeric $$;

-- ------------------------------------------------------------ gozlemler
DROP FUNCTION IF EXISTS public.fn_faz9b_gozlemler(date, date);

CREATE FUNCTION public.fn_faz9b_gozlemler(p_start date, p_end date)
RETURNS TABLE(source text, source_id uuid, role_id integer, city_id integer, event_type text,
              amount numeric, observed_at timestamp with time zone, provider_id uuid)
LANGUAGE sql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
  WITH son_surum AS (
    -- teklifin son gonderilmis surumu: revizyonlar ayni kalemi iki kez saymasin
    SELECT DISTINCT ON (pv.proposal_id) pv.id, pv.proposal_id, pv.sent_at, pv.currency
      FROM public.proposal_versions pv
     WHERE pv.sent_at IS NOT NULL
     ORDER BY pv.proposal_id, pv.version_no DESC
  ),
  saglayici_rol AS (
    -- birincil rol; birincil yoksa ve tek rol varsa o; aksi halde NULL (atlanir)
    SELECT vr.provider_id,
           CASE WHEN bool_or(vr.is_primary) THEN (array_agg(vr.role_id ORDER BY vr.is_primary DESC, vr.role_id))[1]
                WHEN count(*) = 1 THEN min(vr.role_id) END AS role_id
      FROM public.v_provider_roles vr
     WHERE vr.role_is_active
     GROUP BY vr.provider_id
  )
  SELECT 'proposal_item'::text, pi.id, pi.role_id, e.city_id,
         CASE WHEN EXISTS (SELECT 1 FROM public.event_types t WHERE t.key = e.event_type) THEN e.event_type END,
         pi.unit_client_price, s.sent_at, p.seller_provider_id
    FROM son_surum s
    JOIN public.proposals p ON p.id = s.proposal_id
    LEFT JOIN public.rfps r ON r.id = p.rfp_id
    JOIN public.events e ON e.id = COALESCE(p.event_id, r.event_id)
    JOIN public.proposal_items pi ON pi.proposal_version_id = s.id
   WHERE pi.role_id IS NOT NULL
     AND pi.is_visible_to_client
     AND pi.unit_client_price > 0
     AND s.currency = 'TRY'
     AND (s.sent_at AT TIME ZONE 'Europe/Istanbul')::date BETWEEN p_start AND p_end
  UNION ALL
  SELECT 'quote'::text, q.id, sr.role_id, pr.city_id,
         CASE WHEN EXISTS (SELECT 1 FROM public.event_types t WHERE t.key = COALESCE(e.event_type, c.event_type))
              THEN COALESCE(e.event_type, c.event_type) END,
         q.total_amount, COALESCE(q.responded_at, q.created_at), q.sender_id
    FROM public.quotes q
    JOIN public.conversations c ON c.id = q.conversation_id
    LEFT JOIN public.events e ON e.id = c.event_id
    JOIN public.providers pr ON pr.id = q.sender_id
    JOIN saglayici_rol sr ON sr.provider_id = q.sender_id AND sr.role_id IS NOT NULL
   WHERE q.status = 'accepted'
     AND q.currency = 'TRY'
     AND q.total_amount > 0
     AND (COALESCE(q.responded_at, q.created_at) AT TIME ZONE 'Europe/Istanbul')::date BETWEEN p_start AND p_end
$function$;

REVOKE ALL ON FUNCTION public.fn_faz9b_gozlemler(date, date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.fn_faz9b_gozlemler(date, date) TO service_role;

-- ------------------------------------------------------------ hesap
CREATE OR REPLACE FUNCTION public.price_benchmarks_compute(p_as_of date DEFAULT ((now() AT TIME ZONE 'Europe/Istanbul'::text))::date)
RETURNS integer
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_start date := p_as_of - 89;   -- 90 gun dahil
  v_esik integer := public.fn_faz9b_yayin_esigi();
  v_min_saglayici integer := public.fn_r83_en_az_saglayici();
  v_max_pay numeric := public.fn_r83_en_cok_pay();
  v_basladi timestamptz := clock_timestamp();   -- now() DEGIL: ayni islemde yazilan satirlar bundan SONRA damgalanmali
  v_n integer := 0;
BEGIN
  WITH g AS (
    -- saglayicisi bilinmeyen gozlemler TEK bir saglayici sayilir (temkinli yon)
    SELECT o.role_id, o.city_id, o.event_type, o.amount,
           COALESCE(o.provider_id, '00000000-0000-0000-0000-000000000000'::uuid) AS provider_id
      FROM public.fn_faz9b_gozlemler(v_start, p_as_of) o
  ),
  g3 AS (
    -- (rol, sehir, tur)
    SELECT g.role_id, g.city_id, g.event_type, g.amount, g.provider_id
      FROM g WHERE g.city_id IS NOT NULL AND g.event_type IS NOT NULL
    UNION ALL
    -- (rol, sehir, NULL)
    SELECT g.role_id, g.city_id, NULL::text, g.amount, g.provider_id
      FROM g WHERE g.city_id IS NOT NULL
    UNION ALL
    -- (rol, NULL, NULL)
    SELECT g.role_id, NULL::integer, NULL::text, g.amount, g.provider_id
      FROM g
  ),
  sp AS (
    -- hucre x saglayici: gozlem sayisi
    SELECT g3.role_id, g3.city_id, g3.event_type, g3.provider_id, count(*)::int AS c
      FROM g3
     GROUP BY g3.role_id, g3.city_id, g3.event_type, g3.provider_id
  ),
  pay AS (
    -- hucre: farkli saglayici sayisi ve en buyuk saglayicinin gozlem sayisi
    SELECT sp.role_id, sp.city_id, sp.event_type, count(*)::int AS ns, max(sp.c)::int AS enbuyuk
      FROM sp
     GROUP BY sp.role_id, sp.city_id, sp.event_type
  ),
  aile AS (
    SELECT g3.role_id, g3.city_id, g3.event_type, count(*)::int AS n,
           percentile_cont(0.25) WITHIN GROUP (ORDER BY g3.amount) AS p25,
           percentile_cont(0.5)  WITHIN GROUP (ORDER BY g3.amount) AS med,
           percentile_cont(0.75) WITHIN GROUP (ORDER BY g3.amount) AS p75,
           avg(g3.amount) AS ort
      FROM g3
     GROUP BY g3.role_id, g3.city_id, g3.event_type
  )
  INSERT INTO public.price_benchmarks
    (role_id, city_id, event_type, period_start, period_end, sample_size, p25, median, p75, average, currency,
     is_published, algorithm_version, computed_at, provider_count, top_provider_share)
  SELECT a.role_id, a.city_id, a.event_type, v_start, p_as_of, a.n,
         round(a.p25::numeric, 2), round(a.med::numeric, 2), round(a.p75::numeric, 2), round(a.ort::numeric, 2),
         'TRY',
         (a.n >= v_esik AND p.ns >= v_min_saglayici AND (p.enbuyuk::numeric / a.n) <= v_max_pay),
         'bench-v1', clock_timestamp(), p.ns, round(p.enbuyuk::numeric / a.n, 4)
    FROM aile a
    JOIN pay p ON p.role_id = a.role_id
              AND p.city_id IS NOT DISTINCT FROM a.city_id
              AND p.event_type IS NOT DISTINCT FROM a.event_type
  ON CONFLICT (role_id, city_id, event_type, period_end) DO UPDATE
    SET period_start = EXCLUDED.period_start,
        sample_size = EXCLUDED.sample_size,
        p25 = EXCLUDED.p25, median = EXCLUDED.median, p75 = EXCLUDED.p75, average = EXCLUDED.average,
        is_published = EXCLUDED.is_published,
        algorithm_version = EXCLUDED.algorithm_version,
        provider_count = EXCLUDED.provider_count,
        top_provider_share = EXCLUDED.top_provider_share,
        computed_at = clock_timestamp();
  GET DIAGNOSTICS v_n = ROW_COUNT;

  -- bu kosuda dokunulmayan (gozlemi kalmamis) ayni gun hucreleri: eskidi, silinir
  DELETE FROM public.price_benchmarks b
   WHERE b.period_end = p_as_of AND b.computed_at < v_basladi;

  RETURN v_n;
END;
$function$;

REVOKE ALL ON FUNCTION public.price_benchmarks_compute(date) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.price_benchmarks_compute(date) TO service_role;

-- ------------------------------------------------------------ yonetici ozeti
-- Eklenenler: min_providers, max_top_share, cells_blocked_by_anonymity,
-- blocked_by_anonymity (gozlemi yeten ama anonimlik kosulunu saglamayan
-- hucreler), yayindaki hucrelerde provider_count. "Esige yakin" listesi artik
-- yalniz gozlemi esigin ALTINDA kalan hucreleri gosterir.
CREATE OR REPLACE FUNCTION public.price_benchmarks_summary()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_end date;
  v_esik integer := public.fn_faz9b_yayin_esigi();
  v_min_saglayici integer := public.fn_r83_en_az_saglayici();
  v_max_pay numeric := public.fn_r83_en_cok_pay();
  v_aile jsonb; v_yayinli jsonb; v_yakin jsonb; v_engelli jsonb;
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetkisiz erisim: price_benchmarks_summary icin admin gerekir' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT max(period_end) INTO v_end FROM public.price_benchmarks;
  IF v_end IS NULL THEN
    RETURN jsonb_build_object('period_end', NULL, 'threshold', v_esik,
                              'min_providers', v_min_saglayici, 'max_top_share', v_max_pay,
                              'cells_total', 0, 'cells_published', 0, 'cells_blocked_by_anonymity', 0,
                              'by_granularity', '{}'::jsonb, 'published_cells', '[]'::jsonb,
                              'near_threshold', '[]'::jsonb, 'blocked_by_anonymity', '[]'::jsonb);
  END IF;

  WITH b AS (
    SELECT *, CASE WHEN city_id IS NOT NULL AND event_type IS NOT NULL THEN 'role_city_type'
                   WHEN city_id IS NOT NULL THEN 'role_city' ELSE 'role' END AS gran
      FROM public.price_benchmarks WHERE period_end = v_end
  )
  SELECT COALESCE(jsonb_object_agg(gran, jsonb_build_object('total', n, 'published', y)), '{}'::jsonb) INTO v_aile
    FROM (SELECT gran, count(*) AS n, count(*) FILTER (WHERE is_published) AS y FROM b GROUP BY gran) t;

  WITH b AS (
    SELECT *, CASE WHEN city_id IS NOT NULL AND event_type IS NOT NULL THEN 'role_city_type'
                   WHEN city_id IS NOT NULL THEN 'role_city' ELSE 'role' END AS gran
      FROM public.price_benchmarks WHERE period_end = v_end
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'role_id', b.role_id, 'role_name', sr.name_tr,
           'city_id', b.city_id, 'city_name', tc.name,
           'event_type', b.event_type, 'event_type_name', et.name_tr,
           'granularity', b.gran, 'sample_size', b.sample_size,
           'provider_count', b.provider_count,
           'p25', b.p25, 'median', b.median, 'p75', b.p75, 'average', b.average)
         ORDER BY b.sample_size DESC, sr.name_tr, tc.name NULLS FIRST, et.name_tr NULLS FIRST), '[]'::jsonb) INTO v_yayinli
    FROM (SELECT * FROM b WHERE is_published ORDER BY sample_size DESC LIMIT 50) b
    JOIN public.service_roles sr ON sr.id = b.role_id
    LEFT JOIN public.turkish_cities tc ON tc.id = b.city_id
    LEFT JOIN public.event_types et ON et.key = b.event_type;

  WITH b AS (
    SELECT *, CASE WHEN city_id IS NOT NULL AND event_type IS NOT NULL THEN 'role_city_type'
                   WHEN city_id IS NOT NULL THEN 'role_city' ELSE 'role' END AS gran
      FROM public.price_benchmarks WHERE period_end = v_end
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'role_id', b.role_id, 'role_name', sr.name_tr,
           'city_id', b.city_id, 'city_name', tc.name,
           'event_type', b.event_type, 'event_type_name', et.name_tr,
           'granularity', b.gran, 'sample_size', b.sample_size, 'missing', v_esik - b.sample_size)
         ORDER BY b.sample_size DESC, sr.name_tr), '[]'::jsonb) INTO v_yakin
    FROM (SELECT * FROM b
           WHERE NOT is_published AND sample_size < v_esik AND sample_size >= GREATEST(1, v_esik - 7)
           ORDER BY sample_size DESC LIMIT 20) b
    JOIN public.service_roles sr ON sr.id = b.role_id
    LEFT JOIN public.turkish_cities tc ON tc.id = b.city_id
    LEFT JOIN public.event_types et ON et.key = b.event_type;

  -- gozlemi yeten ama anonimlik kosulunu saglamayan hucreler (kimlik YOK: yalniz sayi ve pay)
  WITH b AS (
    SELECT *, CASE WHEN city_id IS NOT NULL AND event_type IS NOT NULL THEN 'role_city_type'
                   WHEN city_id IS NOT NULL THEN 'role_city' ELSE 'role' END AS gran
      FROM public.price_benchmarks WHERE period_end = v_end
  )
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'role_id', b.role_id, 'role_name', sr.name_tr,
           'city_id', b.city_id, 'city_name', tc.name,
           'event_type', b.event_type, 'event_type_name', et.name_tr,
           'granularity', b.gran, 'sample_size', b.sample_size,
           'provider_count', b.provider_count, 'top_provider_share', b.top_provider_share)
         ORDER BY b.sample_size DESC, sr.name_tr), '[]'::jsonb) INTO v_engelli
    FROM (SELECT * FROM b WHERE NOT is_published AND sample_size >= v_esik ORDER BY sample_size DESC LIMIT 20) b
    JOIN public.service_roles sr ON sr.id = b.role_id
    LEFT JOIN public.turkish_cities tc ON tc.id = b.city_id
    LEFT JOIN public.event_types et ON et.key = b.event_type;

  RETURN jsonb_build_object(
    'period_end', v_end,
    'period_start', (SELECT min(period_start) FROM public.price_benchmarks WHERE period_end = v_end),
    'threshold', v_esik,
    'min_providers', v_min_saglayici,
    'max_top_share', v_max_pay,
    'cells_total', (SELECT count(*) FROM public.price_benchmarks WHERE period_end = v_end),
    'cells_published', (SELECT count(*) FROM public.price_benchmarks WHERE period_end = v_end AND is_published),
    'cells_blocked_by_anonymity', (SELECT count(*) FROM public.price_benchmarks
                                    WHERE period_end = v_end AND NOT is_published AND sample_size >= v_esik),
    'observations_total', (SELECT COALESCE(sum(sample_size), 0) FROM public.price_benchmarks WHERE period_end = v_end AND city_id IS NULL AND event_type IS NULL),
    'by_granularity', v_aile,
    'published_cells', v_yayinli,
    'near_threshold', v_yakin,
    'blocked_by_anonymity', v_engelli);
END;
$function$;

REVOKE ALL ON FUNCTION public.price_benchmarks_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.price_benchmarks_summary() TO authenticated;

-- ------------------------------------------------- eski hucreler yayindan cikar
UPDATE public.price_benchmarks
   SET is_published = false
 WHERE is_published AND provider_count IS NULL;
