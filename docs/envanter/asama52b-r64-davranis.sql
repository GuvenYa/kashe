-- =============================================================================
-- ASAMA 52b - Revizyon R6.4 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
--
-- Kurgu
--   Siralama: Sahne'deki gosterim kayitlarindan uc (etkinlik, saglayici) cifti
--   secilir; birine tamamlanan, birine reddedilen, birine iptal edilen sonuc
--   olaylari eklenir. Etiketlerdeki ARTIS, bu ciftlerin gosterim sayisiyla
--   karsilastirilir.
--   Duzeltme: bes deneme talebi eklenir (model surumu + kullanici surumu; yalniz
--   model surumu; iki model surumu + kullanici surumu; iki model surumu,
--   kullanici onayi yok; model surumu + iki kullanici surumu).
--
-- Sonuc tablosunda hepsi GECTI olmali (26 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.isletim_etiket_ozeti(integer)') IS NULL THEN
    RAISE EXCEPTION 'Revizyon R6.4 gocu uygulanmamis';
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

-- Yonetici olarak bir sorgunun sonucunu jsonb olarak alir.
CREATE FUNCTION pg_temp.al(p_bakan uuid, p_sql text) RETURNS jsonb LANGUAGE plpgsql AS $f$
DECLARE
  v jsonb;
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('sub', p_bakan, 'role', 'authenticated')::text, true);
  EXECUTE 'SET LOCAL ROLE authenticated';
  EXECUTE p_sql INTO v;
  EXECUTE 'RESET ROLE';
  PERFORM set_config('request.jwt.claims', '', true);
  RETURN COALESCE(v, '[]'::jsonb);
END $f$;

DO $$
DECLARE
  v_admin   uuid := '5a4e0000-0000-4000-8000-000000090001';
  v_musteri uuid := '5a4e0000-0000-4000-8000-000000040001';
  SQ_S constant text := 'SELECT jsonb_agg(to_jsonb(e)) FROM public.isletim_siralama_etiketleri(3650) e';
  SQ_D constant text := 'SELECT jsonb_agg(to_jsonb(e)) FROM public.isletim_duzeltme_etiketleri(3650) e';
  SQ_O constant text := 'SELECT public.isletim_etiket_ozeti(3650)';
  s0 jsonb; s1 jsonb; s2 jsonb; d1 jsonb; d2 jsonb; o1 jsonb;
  c record; i integer := 0;
  n_tamam integer := 0; n_ret integer := 0; n_iptal integer := 0; n_aktor integer;
  v_aktor uuid;
  b1 uuid := '7e640000-0000-4000-8000-000000000001';
  b2 uuid := '7e640000-0000-4000-8000-000000000002';
  b3 uuid := '7e640000-0000-4000-8000-000000000003';
  b4 uuid := '7e640000-0000-4000-8000-000000000004';
  b5 uuid := '7e640000-0000-4000-8000-000000000005';
BEGIN
  CREATE TEMP TABLE dis ON COMMIT DROP AS
    SELECT t.profile_id AS id FROM public.test_accounts t
    UNION
    SELECT p.id FROM public.profiles p WHERE COALESCE(p.is_admin, false);

  s0 := pg_temp.al(v_admin, SQ_S);

  -- sonucu olmayan uc (etkinlik, saglayici) cifti
  FOR c IN
    SELECT DISTINCT ON (a.payload->>'event_id') (a.payload->>'event_id')::uuid AS etkinlik, a.provider_id AS saglayici, a.actor_user_id AS aktor
      FROM public.analytics_events a
     WHERE a.event_name = 'match_shown' AND a.provider_id IS NOT NULL AND NULLIF(a.payload->>'event_id', '') IS NOT NULL
       AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis))
       AND NOT EXISTS (SELECT 1 FROM public.analytics_events x
                        WHERE x.provider_id = a.provider_id AND x.payload->>'event_id' = a.payload->>'event_id'
                          AND x.event_name NOT IN ('match_shown', 'match_clicked'))
     ORDER BY a.payload->>'event_id', a.provider_id
     LIMIT 3
  LOOP
    i := i + 1;
    IF i = 1 THEN
      v_aktor := c.aktor;
      INSERT INTO public.analytics_events (event_name, occurred_at, provider_id, entity_type, entity_id, payload)
      SELECT x, now(), c.saglayici, 'quote', gen_random_uuid(), jsonb_build_object('event_id', c.etkinlik)
        FROM unnest(ARRAY['quote_created', 'quote_accepted', 'booking_created', 'booking_completed']) x;
      SELECT count(*) INTO n_tamam FROM public.analytics_events a
       WHERE a.event_name = 'match_shown' AND a.provider_id = c.saglayici AND a.payload->>'event_id' = c.etkinlik::text
         AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis));
    ELSIF i = 2 THEN
      INSERT INTO public.analytics_events (event_name, occurred_at, provider_id, entity_type, entity_id, payload)
      SELECT x, now(), c.saglayici, 'quote', gen_random_uuid(), jsonb_build_object('event_id', c.etkinlik)
        FROM unnest(ARRAY['quote_created', 'quote_declined']) x;
      SELECT count(*) INTO n_ret FROM public.analytics_events a
       WHERE a.event_name = 'match_shown' AND a.provider_id = c.saglayici AND a.payload->>'event_id' = c.etkinlik::text
         AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis));
    ELSE
      INSERT INTO public.analytics_events (event_name, occurred_at, provider_id, entity_type, entity_id, payload)
      SELECT x, now(), c.saglayici, 'booking', gen_random_uuid(), jsonb_build_object('event_id', c.etkinlik)
        FROM unnest(ARRAY['booking_created', 'booking_cancelled']) x;
      SELECT count(*) INTO n_iptal FROM public.analytics_events a
       WHERE a.event_name = 'match_shown' AND a.provider_id = c.saglayici AND a.payload->>'event_id' = c.etkinlik::text
         AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis));
    END IF;
  END LOOP;
  IF i < 3 THEN RAISE EXCEPTION 'kurgu: sonucu olmayan uc gosterim cifti bulunamadi (%)', i; END IF;

  -- duzeltme kurgusu: uc deneme talebi
  INSERT INTO public.event_briefs (id, created_by_user_id, source, raw_text) VALUES
    (b1, v_musteri, 'client_web', 'R64 deneme talebi bir'),
    (b2, v_musteri, 'client_web', 'R64 deneme talebi iki'),
    (b3, v_musteri, 'client_web', 'R64 deneme talebi uc'),
    (b4, v_musteri, 'client_web', 'R64 deneme talebi dort'),
    (b5, v_musteri, 'client_web', 'R64 deneme talebi bes');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b1, '{"event_type":"corporate","city":"İstanbul","participant_count":100,"date":"2027-03-01"}',
              '{"event_type":{"source":"extracted","confidence":0.9},"city":{"source":"extracted","confidence":0.6},"participant_count":{"source":"extracted","confidence":0.8},"date":{"source":"extracted","confidence":0.4}}',
              '1.0', 'r64-test', 'r64-test-model-1', 'r64', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, validation_status)
  VALUES (b1, '{"event_type":"corporate","city":"İzmir","participant_count":100,"budget_max":50000}',
              '{"event_type":{"source":"extracted"},"city":{"source":"user_input"},"participant_count":{"source":"extracted"},"budget_max":{"source":"user_input"}}',
              '1.0', 'r64-test', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b2, '{"event_type":"wedding","city":"Ankara"}', '{}', '1.0', 'r64-test', 'r64-test-model-2', 'r64', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b3, '{"city":"Ankara"}', '{}', '1.0', 'r64-test', 'r64-test-model-3', 'r64', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b3, '{"city":"İzmir"}', '{}', '1.0', 'r64-test', 'r64-test-model-3', 'r64', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, validation_status)
  VALUES (b3, '{"city":"İzmir"}', '{"city":{"source":"extracted"}}', '1.0', 'r64-test', 'valid');

  -- dorduncu talep: iki model surumu, kullanici onayi yok (gecerli surum model surumu)
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b4, '{"city":"Ankara"}', '{}', '1.0', 'r64-test', 'r64-test-model-4', 'r64', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b4, '{"city":"İzmir"}', '{}', '1.0', 'r64-test', 'r64-test-model-4', 'r64', 'valid');
  -- besinci talep: model surumu, sonra iki kullanici surumu (karsilastirma yine MODEL surumuyle yapilir)
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, model_id, prompt_version, validation_status)
  VALUES (b5, '{"city":"Ankara"}', '{}', '1.0', 'r64-test', 'r64-test-model-5', 'r64', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, validation_status)
  VALUES (b5, '{"city":"İzmir"}', '{"city":{"source":"user_input"}}', '1.0', 'r64-test', 'valid');
  INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, provenance, schema_version, parser_version, validation_status)
  VALUES (b5, '{"city":"İzmir"}', '{"city":{"source":"user_input"}}', '1.0', 'r64-test', 'valid');

  s1 := pg_temp.al(v_admin, SQ_S);
  d1 := pg_temp.al(v_admin, SQ_D);
  o1 := pg_temp.al(v_admin, SQ_O);

  INSERT INTO sonuc VALUES
    (1, 'siralama: girissiz calistiramaz', '42501', pg_temp.dene(NULL, 'SELECT count(*) FROM public.isletim_siralama_etiketleri(30)')),
    (2, 'siralama: musteri calistiramaz', '42501', pg_temp.dene(v_musteri, 'SELECT count(*) FROM public.isletim_siralama_etiketleri(30)')),
    (3, 'duzeltme: musteri calistiramaz', '42501', pg_temp.dene(v_musteri, 'SELECT count(*) FROM public.isletim_duzeltme_etiketleri(30)')),
    (4, 'ozet: musteri calistiramaz', '42501', pg_temp.dene(v_musteri, 'SELECT public.isletim_etiket_ozeti(30)')),
    (5, 'gosterim satiri sayisi bagimsiz sayimla ayni',
        (SELECT count(*)::text FROM public.analytics_events a
          WHERE a.event_name = 'match_shown' AND a.occurred_at >= now() - interval '3650 days'
            AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis))),
        jsonb_array_length(s1)::text),
    (6, 'tiklanan sayisi bagimsiz sayimla ayni',
        (SELECT count(*)::text FROM public.analytics_events a
          WHERE a.event_name = 'match_shown' AND a.occurred_at >= now() - interval '3650 days'
            AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis))
            AND EXISTS (SELECT 1 FROM public.analytics_events c2 WHERE c2.event_name = 'match_clicked' AND c2.entity_id = a.entity_id)),
        (SELECT count(*)::text FROM jsonb_array_elements(s1) e WHERE (e->>'tiklandi')::boolean)),
    (7, 'tamamlanan sonuc: etiket 4 artisi ciftin gosterim sayisi kadar', n_tamam::text,
        ((SELECT count(*) FROM jsonb_array_elements(s1) e WHERE (e->>'etiket')::int = 4 AND (e->>'tamamlandi')::boolean)
         - (SELECT count(*) FROM jsonb_array_elements(s0) e WHERE (e->>'etiket')::int = 4 AND (e->>'tamamlandi')::boolean))::text),
    (8, 'reddedilen sonuc: etiket 2 ve reddedildi artisi', n_ret::text,
        ((SELECT count(*) FROM jsonb_array_elements(s1) e WHERE (e->>'etiket')::int = 2 AND (e->>'reddedildi')::boolean)
         - (SELECT count(*) FROM jsonb_array_elements(s0) e WHERE (e->>'etiket')::int = 2 AND (e->>'reddedildi')::boolean))::text),
    (9, 'iptal edilen sonuc: etiket 3 ve iptal artisi', n_iptal::text,
        ((SELECT count(*) FROM jsonb_array_elements(s1) e WHERE (e->>'etiket')::int = 3 AND (e->>'iptal_edildi')::boolean)
         - (SELECT count(*) FROM jsonb_array_elements(s0) e WHERE (e->>'etiket')::int = 3 AND (e->>'iptal_edildi')::boolean))::text),
    (10, 'etiket duzeyi isaretlerle tutarli (aykiri satir)', '0',
        (SELECT count(*)::text FROM jsonb_array_elements(s1) e
          WHERE (e->>'etiket')::int IS DISTINCT FROM
                (CASE WHEN (e->>'tamamlandi')::boolean THEN 4 WHEN (e->>'kabul_edildi')::boolean THEN 3
                      WHEN (e->>'teklif_verdi')::boolean THEN 2 WHEN (e->>'tiklandi')::boolean THEN 1 ELSE 0 END))),
    (11, 'bir etkinlik iki bolume dusmez', '0',
        (SELECT count(*)::text FROM (SELECT e->>'etkinlik_no' FROM jsonb_array_elements(s1) e
                                      GROUP BY 1 HAVING count(DISTINCT e->>'bolum') > 1) x)),
    (12, 'test bolumundeki satir sayisi kuralin bagimsiz hesabiyla ayni',
        (SELECT count(*)::text FROM public.analytics_events a
          WHERE a.event_name = 'match_shown'
            AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis))
            AND (('x' || substr(md5(a.payload->>'event_id'), 1, 8))::bit(32)::bigint % 5) = 0),
        (SELECT count(*)::text FROM jsonb_array_elements(s1) e WHERE e->>'bolum' = 'test')),
    (13, 'ciktilarda kimlik (uuid) yok', 'true',
        ((s1::text || d1::text) !~* '[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}')::text),
    (14, 'gun siniri: son 1 gunun gosterimleri bagimsiz sayimla ayni',
        (SELECT count(*)::text FROM public.analytics_events a
          WHERE a.event_name = 'match_shown' AND a.occurred_at >= now() - interval '1 day'
            AND (a.actor_user_id IS NULL OR a.actor_user_id NOT IN (SELECT id FROM dis))),
        jsonb_array_length(pg_temp.al(v_admin, 'SELECT jsonb_agg(to_jsonb(e)) FROM public.isletim_siralama_etiketleri(1) e'))::text),
    (15, 'duzeltme: bes alanin sonucu dogru',
        'budget_max:eklendi city:duzeltildi date:silindi event_type:onaylandi participant_count:onaylandi',
        COALESCE((SELECT string_agg((e->>'alan') || ':' || (e->>'sonuc'), ' ' ORDER BY e->>'alan')
                    FROM jsonb_array_elements(d1) e WHERE e->>'model_kimligi' = 'r64-test-model-1'), 'YOK')),
    (16, 'duzeltme: model guveni ve son kaynak tasinir (city)', '0.6|user_input',
        COALESCE((SELECT (e->>'model_guveni') || '|' || (e->>'son_kaynak')
                    FROM jsonb_array_elements(d1) e WHERE e->>'model_kimligi' = 'r64-test-model-1' AND e->>'alan' = 'city'), 'YOK')),
    (17, 'duzeltme: yalniz model surumu olan talep etiket uretmez', '0',
        (SELECT count(*)::text FROM jsonb_array_elements(d1) e WHERE e->>'model_kimligi' = 'r64-test-model-2')),
    (18, 'duzeltme: iki model surumunden SONUNCUSU kullanilir', 'city:onaylandi',
        COALESCE((SELECT string_agg((e->>'alan') || ':' || (e->>'sonuc'), ' ' ORDER BY e->>'alan')
                    FROM jsonb_array_elements(d1) e WHERE e->>'model_kimligi' = 'r64-test-model-3'), 'YOK')),
    (19, 'duzeltme: ciktida alan degeri ve ham metin yok', 'true',
        (d1::text !~ '(İzmir|İstanbul|Ankara|R64 deneme)')::text),
    (20, 'ozet satir fonksiyonlariyla ayni (gosterim|etiketli sonuc|alan satiri)',
        jsonb_array_length(s1) || '|' || (SELECT count(*) FROM jsonb_array_elements(s1) e WHERE (e->>'etiket')::int >= 2) || '|' || jsonb_array_length(d1),
        (o1->'siralama'->>'gosterim') || '|' || (o1->'siralama'->>'etiketli_sonuc') || '|' || (o1->'duzeltme'->>'alan_satiri')),
    (23, 'duzeltme: kullanici onayi olmayan talep (yalniz model surumleri) etiket uretmez', '0',
        (SELECT count(*)::text FROM jsonb_array_elements(d1) e WHERE e->>'model_kimligi' = 'r64-test-model-4')),
    (24, 'duzeltme: arada kullanici surumu olsa da karsilastirma model surumuyle yapilir', 'city:duzeltildi',
        COALESCE((SELECT string_agg((e->>'alan') || ':' || (e->>'sonuc'), ' ' ORDER BY e->>'alan')
                    FROM jsonb_array_elements(d1) e WHERE e->>'model_kimligi' = 'r64-test-model-5'), 'YOK')),
    (25, 'yonetici olmayan uye yetkili sayilmaz, yonetici sayilir (uye|yonetici)', 'false|true',
        (pg_temp.al(v_musteri, 'SELECT to_jsonb(public.fn_r64_yetkili())') #>> '{}') || '|' ||
        (pg_temp.al(v_admin, 'SELECT to_jsonb(public.fn_r64_yetkili())') #>> '{}'));

  -- test hesabi isaretlenen uyenin gosterimleri ve talepleri etikete girmez
  SELECT count(*) INTO n_aktor FROM public.analytics_events a
   WHERE a.event_name = 'match_shown' AND a.actor_user_id = v_aktor;
  INSERT INTO public.test_accounts (profile_id, note, created_by) VALUES (v_aktor, 'asama52b', v_admin) ON CONFLICT DO NOTHING;
  INSERT INTO public.test_accounts (profile_id, note, created_by) VALUES (v_musteri, 'asama52b', v_admin) ON CONFLICT DO NOTHING;
  s2 := pg_temp.al(v_admin, SQ_S);
  d2 := pg_temp.al(v_admin, SQ_D);
  INSERT INTO sonuc VALUES
    (21, 'test hesabinin gosterimleri siralama etiketine girmez',
        (jsonb_array_length(s1) - n_aktor - CASE WHEN v_aktor = v_musteri THEN 0 ELSE
           (SELECT count(*) FROM public.analytics_events a WHERE a.event_name = 'match_shown' AND a.actor_user_id = v_musteri)::int END)::text,
        jsonb_array_length(s2)::text),
    (22, 'test hesabinin talepleri duzeltme etiketine girmez', '0',
        (SELECT count(*)::text FROM jsonb_array_elements(d2) e WHERE e->>'model_kimligi' LIKE 'r64-test-model-%'));
END $$;

-- dogrudan baglanti (rol degistirilmeden) ozeti alabilir: SQL Editor ve disari aktarma betigi bu yolu kullanir
DO $$
DECLARE
  v text;
BEGIN
  BEGIN
    PERFORM public.isletim_etiket_ozeti(30);
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  INSERT INTO sonuc VALUES (26, 'dogrudan veritabani baglantisi ozeti alabilir', 'OK', v);
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '26 GECTI / 26',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
