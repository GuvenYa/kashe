-- =============================================================================
-- Revizyon R6.4 - isletim verisi dongusu: etiket sorgulari
--
-- NEDEN
--   Platformun urettigi iki tur sinyal, ileride egitim ve olcum icin etiket
--   olarak kullanilabilir. Bu goc sinyali DEGISTIRMEZ ve yeni veri TOPLAMAZ;
--   var olan kayitlari etiket biciminde okuyan uc fonksiyon ekler.
--
--   (1) SIRALAMA ETIKETI (cekirdek 3): eslestirmede gosterilen her aday icin
--       sonuc. Kaynak: analytics_events. Bag: ayni etkinlik + ayni saglayici.
--         0 yalniz gosterildi
--         1 tiklandi
--         2 teklif verdi            (quote_created, proposal_sent)
--         3 kabul edildi            (quote_accepted, proposal_approved, booking_created)
--         4 tamamlandi              (booking_completed)
--       Ayri isaretler: reddedildi, iptal edildi.
--
--   (2) DUZELTME ETIKETI (cekirdek 2): modelin cikardigi alanlarin kullanici
--       onayindan sonraki durumu. Kaynak: event_spec_versions. Bir talepteki
--       SON model surumu ile GECERLI kullanici surumu alan alan karsilastirilir:
--         onaylandi  alan ikisinde de var ve ayni
--         duzeltildi alan ikisinde de var ve farkli
--         eklendi    model cikarmamis, kullanici eklemis
--         silindi    model cikarmis, kullanici cikarmis
--
-- ANONIMLIK
--   Ciktilarda kullanici, saglayici, etkinlik ya da talep kimligi YOKTUR;
--   yerlerine o sorguya ozgu sira numaralari gelir (bir sonraki sorguda ayni
--   numara ayni kisiyi gostermez). Ham talep metni ve alan DEGERLERI donmez.
--   Test hesaplari ve yoneticilerin baslattigi kayitlar disarida tutulur.
--
-- EGITIM / TEST AYRIMI
--   Ayrim satira gore degil ETKINLIGE (duzeltmede TALEBE) gore yapilir: bir
--   etkinligin butun adaylari ayni bolume duser. Kural degismez: kimligin md5
--   ozetinin ilk 32 biti 5'e tam bolunuyorsa test (yaklasik %20), degilse
--   egitim. Yeni veri geldikce eski kayitlarin bolumu DEGISMEZ.
--
-- ERISIM
--   Uygulama uzerinden yalniz yonetici. Ayrica dogrudan veritabani baglantisi
--   (SQL Editor, goc) ve servis anahtari cagirabilir: bu iki yol zaten alttaki
--   tablolarin tamamini okuyabildigi icin erisimi genisletmez; etiketleri
--   disari aktaran betik bu yolu kullanir.
--
-- Tekrar calistirilabilir.
-- =============================================================================

-- Kimlikten degismez bolum: 'test' (yaklasik %20) ya da 'egitim'.
CREATE OR REPLACE FUNCTION public.fn_r64_bolum(p_kimlik uuid)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$
  SELECT CASE WHEN p_kimlik IS NULL THEN NULL
              WHEN (('x' || substr(md5(p_kimlik::text), 1, 8))::bit(32)::bigint % 5) = 0 THEN 'test'
              ELSE 'egitim' END
$$;

-- Yetki: yonetici uye, dogrudan veritabani baglantisi ya da servis anahtari.
-- API uzerinden gelen her istekte rol anon / authenticated / service_role olur;
-- 'none' yalniz dogrudan baglantida gorulur.
CREATE OR REPLACE FUNCTION public.fn_r64_yetkili()
RETURNS boolean LANGUAGE sql STABLE
SET search_path TO 'public'
AS $$
  SELECT COALESCE(public.is_admin(auth.uid()), false)
      OR COALESCE(NULLIF(current_setting('role', true), ''), 'none') IN ('none', 'postgres', 'supabase_admin', 'service_role')
$$;

-- ------------------------------------------------------------ siralama etiketleri
CREATE OR REPLACE FUNCTION public.isletim_siralama_etiketleri(p_gun integer DEFAULT 180)
RETURNS TABLE(
  kosu_no bigint, etkinlik_no bigint, saglayici_no bigint, rol_id integer,
  algoritma text, sira integer, puan numeric, yeni_yetenek boolean, saglayici_turu text,
  gosterim_gunu date,
  tiklandi boolean, teklif_verdi boolean, kabul_edildi boolean, tamamlandi boolean,
  reddedildi boolean, iptal_edildi boolean,
  etiket smallint, bolum text)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_gun integer := LEAST(GREATEST(COALESCE(p_gun, 180), 1), 3650);
BEGIN
  IF NOT public.fn_r64_yetkili() THEN
    RAISE EXCEPTION 'yetkisiz erisim: isletim_siralama_etiketleri icin admin gerekir' USING ERRCODE = 'insufficient_privilege';
  END IF;

  RETURN QUERY
  WITH d AS (            -- disarida tutulanlar: test hesaplari + yoneticiler
    SELECT t.profile_id AS id FROM public.test_accounts t
    UNION
    SELECT p.id FROM public.profiles p WHERE COALESCE(p.is_admin, false)
  ),
  g AS (                 -- gosterilen adaylar
    SELECT a.entity_id AS aday_id, a.provider_id, a.algorithm_version, a.occurred_at,
           NULLIF(a.payload->>'match_run_id', '')::uuid AS kosu_id,
           NULLIF(a.payload->>'event_id', '')::uuid AS etkinlik_id,
           NULLIF(a.payload->>'role_id', '')::integer AS rol_id,
           NULLIF(a.payload->>'final_rank', '')::integer AS sira,
           NULLIF(a.payload->>'match_score', '')::numeric AS puan,
           (a.payload->>'is_new_talent')::boolean AS yeni_yetenek,
           a.payload->>'provider_type' AS saglayici_turu
      FROM public.analytics_events a
     WHERE a.event_name = 'match_shown'
       AND a.occurred_at >= now() - make_interval(days => v_gun)
       AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM d))
  ),
  s AS (                 -- ayni etkinlik + ayni saglayici icin sonuc olaylari
    SELECT NULLIF(a.payload->>'event_id', '')::uuid AS etkinlik_id, a.provider_id,
           bool_or(a.event_name IN ('quote_created', 'proposal_sent')) AS teklif,
           bool_or(a.event_name IN ('quote_accepted', 'proposal_approved', 'booking_created')) AS kabul,
           bool_or(a.event_name = 'booking_completed') AS tamam,
           bool_or(a.event_name IN ('quote_declined', 'proposal_declined')) AS ret,
           bool_or(a.event_name = 'booking_cancelled') AS iptal
      FROM public.analytics_events a
     WHERE a.event_name IN ('quote_created', 'proposal_sent', 'quote_accepted', 'proposal_approved',
                            'booking_created', 'booking_completed', 'quote_declined', 'proposal_declined',
                            'booking_cancelled')
       AND a.provider_id IS NOT NULL
       AND NULLIF(a.payload->>'event_id', '') IS NOT NULL
     GROUP BY 1, 2
  ),
  b AS (
    SELECT g.*,
           EXISTS (SELECT 1 FROM public.analytics_events c
                    WHERE c.event_name = 'match_clicked' AND c.entity_id = g.aday_id) AS tik,
           COALESCE(s.teklif, false) AS teklif, COALESCE(s.kabul, false) AS kabul,
           COALESCE(s.tamam, false) AS tamam, COALESCE(s.ret, false) AS ret, COALESCE(s.iptal, false) AS iptal
      FROM g
      LEFT JOIN s ON s.etkinlik_id = g.etkinlik_id AND s.provider_id = g.provider_id
  )
  SELECT dense_rank() OVER (ORDER BY b.kosu_id),
         dense_rank() OVER (ORDER BY b.etkinlik_id),
         dense_rank() OVER (ORDER BY b.provider_id),
         b.rol_id, b.algorithm_version, b.sira, b.puan, b.yeni_yetenek, b.saglayici_turu,
         (b.occurred_at AT TIME ZONE 'Europe/Istanbul')::date,
         b.tik, b.teklif, b.kabul, b.tamam, b.ret, b.iptal,
         (CASE WHEN b.tamam THEN 4 WHEN b.kabul THEN 3 WHEN b.teklif THEN 2 WHEN b.tik THEN 1 ELSE 0 END)::smallint,
         public.fn_r64_bolum(b.etkinlik_id)
    FROM b
   ORDER BY 2, 1, b.sira NULLS LAST, 3;
END;
$function$;

-- ------------------------------------------------------------ duzeltme etiketleri
CREATE OR REPLACE FUNCTION public.isletim_duzeltme_etiketleri(p_gun integer DEFAULT 180)
RETURNS TABLE(
  talep_no bigint, alan text, sonuc text,
  model_guveni numeric, son_kaynak text,
  model_kimligi text, istem_surumu text, ayristirici_surumu text,
  onay_gunu date, bolum text)
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_gun integer := LEAST(GREATEST(COALESCE(p_gun, 180), 1), 3650);
BEGIN
  IF NOT public.fn_r64_yetkili() THEN
    RAISE EXCEPTION 'yetkisiz erisim: isletim_duzeltme_etiketleri icin admin gerekir' USING ERRCODE = 'insufficient_privilege';
  END IF;

  RETURN QUERY
  WITH d AS (
    SELECT t.profile_id AS id FROM public.test_accounts t
    UNION
    SELECT p.id FROM public.profiles p WHERE COALESCE(p.is_admin, false)
  ),
  son AS (               -- gecerli surum kullanici onayiysa (model surumu degilse)
    SELECT v.brief_id, v.version_no, v.spec_jsonb, v.provenance, v.created_at
      FROM public.event_spec_versions v
      JOIN public.event_briefs br ON br.id = v.brief_id
     WHERE v.is_current AND v.model_id IS NULL
       AND v.created_at >= now() - make_interval(days => v_gun)
       AND (br.created_by_user_id IS NULL OR br.created_by_user_id NOT IN (SELECT id FROM d))
  ),
  cift AS (              -- ondan onceki SON model surumu
    SELECT son.brief_id, son.spec_jsonb AS son_spec, son.provenance AS son_kaynak, son.created_at,
           m.spec_jsonb AS model_spec, m.provenance AS model_kaynak,
           m.model_id, m.prompt_version, m.parser_version
      FROM son
      JOIN LATERAL (
        SELECT x.spec_jsonb, x.provenance, x.model_id, x.prompt_version, x.parser_version
          FROM public.event_spec_versions x
         WHERE x.brief_id = son.brief_id AND x.model_id IS NOT NULL AND x.version_no < son.version_no
         ORDER BY x.version_no DESC
         LIMIT 1
      ) m ON true
  ),
  alanlar AS (
    SELECT c.*, k.alan
      FROM cift c
      CROSS JOIN LATERAL (
        SELECT jsonb_object_keys(c.model_spec) AS alan
        UNION
        SELECT jsonb_object_keys(c.son_spec)
      ) k
  )
  SELECT dense_rank() OVER (ORDER BY a.brief_id),
         a.alan,
         CASE WHEN NOT (a.model_spec ? a.alan) THEN 'eklendi'
              WHEN NOT (a.son_spec ? a.alan) THEN 'silindi'
              WHEN a.model_spec->a.alan = a.son_spec->a.alan THEN 'onaylandi'
              ELSE 'duzeltildi' END,
         CASE WHEN jsonb_typeof(a.model_kaynak->a.alan->'confidence') = 'number'
              THEN (a.model_kaynak->a.alan->>'confidence')::numeric END,
         a.son_kaynak->a.alan->>'source',
         a.model_id, a.prompt_version, a.parser_version,
         (a.created_at AT TIME ZONE 'Europe/Istanbul')::date,
         public.fn_r64_bolum(a.brief_id)
    FROM alanlar a
   ORDER BY 1, 2;
END;
$function$;

-- ------------------------------------------------------------ ozet
-- "Etiketli sonuc" = en az teklif asamasina ulasmis gosterim (etiket >= 2).
CREATE OR REPLACE FUNCTION public.isletim_etiket_ozeti(p_gun integer DEFAULT 180)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_gun integer := LEAST(GREATEST(COALESCE(p_gun, 180), 1), 3650);
  v_s jsonb;
  v_d jsonb;
  v_alan jsonb;
BEGIN
  IF NOT public.fn_r64_yetkili() THEN
    RAISE EXCEPTION 'yetkisiz erisim: isletim_etiket_ozeti icin admin gerekir' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT jsonb_build_object(
           'gosterim', count(*),
           'etkinlik', count(DISTINCT e.etkinlik_no),
           'tiklanan', count(*) FILTER (WHERE e.tiklandi),
           'teklif_veren', count(*) FILTER (WHERE e.teklif_verdi),
           'kabul_edilen', count(*) FILTER (WHERE e.kabul_edildi),
           'tamamlanan', count(*) FILTER (WHERE e.tamamlandi),
           'reddedilen', count(*) FILTER (WHERE e.reddedildi),
           'iptal_edilen', count(*) FILTER (WHERE e.iptal_edildi),
           'etiketli_sonuc', count(*) FILTER (WHERE e.etiket >= 2),
           'egitim', count(*) FILTER (WHERE e.bolum = 'egitim'),
           'test', count(*) FILTER (WHERE e.bolum = 'test'))
    INTO v_s
    FROM public.isletim_siralama_etiketleri(v_gun) e;

  SELECT jsonb_build_object(
           'talep', count(DISTINCT e.talep_no),
           'alan_satiri', count(*),
           'onaylandi', count(*) FILTER (WHERE e.sonuc = 'onaylandi'),
           'duzeltildi', count(*) FILTER (WHERE e.sonuc = 'duzeltildi'),
           'eklendi', count(*) FILTER (WHERE e.sonuc = 'eklendi'),
           'silindi', count(*) FILTER (WHERE e.sonuc = 'silindi'),
           'egitim', count(*) FILTER (WHERE e.bolum = 'egitim'),
           'test', count(*) FILTER (WHERE e.bolum = 'test'))
    INTO v_d
    FROM public.isletim_duzeltme_etiketleri(v_gun) e;

  SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.alan), '[]'::jsonb)
    INTO v_alan
    FROM (SELECT e.alan,
                 count(*) AS satir,
                 count(*) FILTER (WHERE e.sonuc = 'onaylandi') AS onaylandi,
                 count(*) FILTER (WHERE e.sonuc = 'duzeltildi') AS duzeltildi,
                 count(*) FILTER (WHERE e.sonuc = 'eklendi') AS eklendi,
                 count(*) FILTER (WHERE e.sonuc = 'silindi') AS silindi
            FROM public.isletim_duzeltme_etiketleri(v_gun) e
           GROUP BY e.alan) x;

  RETURN jsonb_build_object(
    'uretildi', now(),
    'gun', v_gun,
    'etiketli_sonuc_esigi', 500,
    'siralama', v_s,
    'duzeltme', v_d,
    'duzeltme_alanlari', v_alan);
END;
$function$;

REVOKE ALL ON FUNCTION public.isletim_siralama_etiketleri(integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.isletim_duzeltme_etiketleri(integer) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.isletim_etiket_ozeti(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.isletim_siralama_etiketleri(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.isletim_duzeltme_etiketleri(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.isletim_etiket_ozeti(integer) TO authenticated;
