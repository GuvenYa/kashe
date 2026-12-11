-- =============================================================================
-- ASAMA 44b - Guvenlik 11 + Duzeltme 42 DAVRANIS testi - YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu
--   Guvenlik 11: profesyonel "p", ajans "a", baska profesyonel "y", musteriler
--   "m1" / "m2" (hicbirinin digeriyle sohbeti yok). Profesyonelin ancak ACIK bir
--   teklif topla talebinin yanitlamamis alicisiyken o musteriyle sohbet
--   acabildigi; musteri tarafinin degismedigi kanitlanir.
--   Duzeltme 42: mekan durumu yazilmamis surumden dogan etkinlikte alanin bos
--   kaldigi ("belirtilmedi"), secilen degerin korundugu kanitlanir.
--
-- Sonuc tablosunda hepsi GECTI olmali (23 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_guv11_teklif_topla_alicisi(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Guvenlik 11 gocu uygulanmamis';
  END IF;
  IF EXISTS (SELECT 1 FROM information_schema.columns
              WHERE table_schema = 'public' AND table_name = 'events'
                AND column_name = 'venue_status' AND is_nullable = 'NO') THEN
    RAISE EXCEPTION 'Duzeltme 42 gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid) ON COMMIT DROP;
GRANT ALL ON fx TO anon, authenticated;

CREATE FUNCTION pg_temp.kimlik(p uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p IS NULL THEN
    EXECUTE 'RESET ROLE';
    PERFORM set_config('request.jwt.claims', '', true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
  ELSE
    PERFORM set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', p::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
  END IF;
END $f$;

CREATE FUNCTION pg_temp.anonim() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  EXECUTE 'SET LOCAL ROLE anon';
END $f$;

CREATE FUNCTION pg_temp.fx(p text) RETURNS uuid LANGUAGE sql AS $f$ SELECT id FROM fx WHERE ad = p $f$;

-- Bakan (NULL = girissiz) sohbet satiri acmayi dener: 'OK' ya da SQLSTATE.
-- Basarili satir test sonunda silinir (cift yeniden kullanilabilsin).
CREATE FUNCTION pg_temp.sohbet_ac(p_bakan uuid, p_musteri uuid, p_prof uuid)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    INSERT INTO public.conversations (customer_id, professional_id) VALUES (p_musteri, p_prof);
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  DELETE FROM public.conversations WHERE customer_id = p_musteri AND professional_id = p_prof;
  RETURN v;
END $f$;

-- Talep ve alici durumunu ayarlar (ustun kullanici; test kurgusu).
CREATE FUNCTION pg_temp.durum(p_talep text, p_alici text) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  UPDATE public.quote_requests SET status = p_talep::public.quote_request_status
   WHERE id = pg_temp.fx('talep');
  UPDATE public.quote_request_recipients SET status = p_alici::public.quote_recipient_status
   WHERE id = pg_temp.fx('alici');
END $f$;

-- Musteri bir surumden etkinlik dogurur; etkinligin mekan durumunu dondurur
-- ('(NULL)' = belirtilmedi) ya da SQLSTATE.
CREATE FUNCTION pg_temp.etkinlik_mekani(p_musteri uuid, p_spec jsonb) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_brief uuid; v_surum uuid; v_etkinlik uuid; v text;
BEGIN
  PERFORM pg_temp.kimlik(p_musteri);
  BEGIN
    INSERT INTO public.event_briefs (created_by_user_id, source, raw_text)
    VALUES (p_musteri, 'client_web', 'asama44b') RETURNING id INTO v_brief;
    INSERT INTO public.event_spec_versions (brief_id, spec_jsonb, schema_version, parser_version, validation_status)
    VALUES (v_brief, p_spec, '1.0', 'test', 'valid') RETURNING id INTO v_surum;
    v_etkinlik := public.create_event_from_spec(v_surum);
    PERFORM pg_temp.kimlik(NULL);
    SELECT COALESCE(e.venue_status::text, '(NULL)') INTO v FROM public.events e WHERE e.id = v_etkinlik;
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- ---------------------------------------------------------------- fikstur
DO $$
DECLARE
  v_talep uuid; v_alici uuid;
BEGIN
  INSERT INTO fx
  SELECT 'p', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'y', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_admin IS NOT TRUE
     AND p.id <> pg_temp.fx('p')
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'a', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'agency' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  -- Musteriler: p, y ve a ile sohbeti OLMAYAN iki musteri.
  INSERT INTO fx
  SELECT 'm' || row_number() OVER (ORDER BY c.id), c.id
    FROM (SELECT p.id FROM public.profiles p
           WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
             AND NOT EXISTS (SELECT 1 FROM public.conversations s
                              WHERE s.customer_id = p.id
                                AND s.professional_id IN (pg_temp.fx('p'), pg_temp.fx('y'), pg_temp.fx('a')))
           ORDER BY p.id LIMIT 2) c;
  IF (SELECT count(*) FROM fx) <> 5 THEN
    RAISE EXCEPTION 'fikstur eksik: % / 5', (SELECT count(*) FROM fx);
  END IF;

  -- m1'in acik teklif topla talebi; alicisi p.
  INSERT INTO public.quote_requests (customer_id, category_id, status)
  VALUES (pg_temp.fx('m1'), (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'active')
  RETURNING id INTO v_talep;
  INSERT INTO public.quote_request_recipients (request_id, professional_id, status)
  VALUES (v_talep, pg_temp.fx('p'), 'sent') RETURNING id INTO v_alici;
  INSERT INTO fx VALUES ('talep', v_talep), ('alici', v_alici);
END $$;

-- ---------------------------------------------------------------- Guvenlik 11
DO $$
DECLARE
  v text;
BEGIN
  INSERT INTO sonuc VALUES (1, 'girissiz sohbet acamaz', '42501',
    pg_temp.sohbet_ac(NULL, pg_temp.fx('m1'), pg_temp.fx('p')));
  INSERT INTO sonuc VALUES (2, 'profesyonel, talebi olmayan musteriyle sohbet acamaz', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m2'), pg_temp.fx('p')));
  INSERT INTO sonuc VALUES (3, 'acik talebin alicisi (gonderildi) sohbet acar', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p')));

  PERFORM pg_temp.durum('active', 'viewed');
  INSERT INTO sonuc VALUES (4, 'acik talebin alicisi (goruldu) sohbet acar', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p')));

  PERFORM pg_temp.durum('active', 'quoted');
  v := pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p'));
  PERFORM pg_temp.durum('active', 'declined');
  INSERT INTO sonuc VALUES (5, 'teklif vermis ya da reddetmis alici yeni sohbet acamaz', '42501|42501',
    v || '|' || pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p')));

  PERFORM pg_temp.durum('closed', 'sent');
  v := pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p'));
  PERFORM pg_temp.durum('expired', 'sent');
  v := v || '|' || pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p'));
  PERFORM pg_temp.durum('fulfilled', 'sent');
  INSERT INTO sonuc VALUES (6, 'kapanmis / suresi dolmus / sonuclanmis talep sohbet actirmaz', '42501|42501|42501',
    v || '|' || pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p')));

  PERFORM pg_temp.durum('active', 'sent');
  INSERT INTO sonuc VALUES (7, 'alici olmayan profesyonel ayni musteriyle acamaz', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('y'), pg_temp.fx('m1'), pg_temp.fx('y')));
  INSERT INTO sonuc VALUES (8, 'bir musterinin talebi baska musteriyle sohbet actirmaz', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m2'), pg_temp.fx('p')));
  INSERT INTO sonuc VALUES (9, 'alici, sohbeti baska profesyonel adina acamaz', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('y')));

  -- Ajans alici olunca (teklifi ajans verir) acar.
  UPDATE public.quote_request_recipients SET professional_id = pg_temp.fx('a') WHERE id = pg_temp.fx('alici');
  INSERT INTO sonuc VALUES (10, 'alici ajans ise ajans sohbet acar; eski alici acamaz', 'OK|42501',
    pg_temp.sohbet_ac(pg_temp.fx('a'), pg_temp.fx('m1'), pg_temp.fx('a')) || '|' ||
    pg_temp.sohbet_ac(pg_temp.fx('p'), pg_temp.fx('m1'), pg_temp.fx('p')));

  -- Alici satiri bir MUSTERI hesabina aitse (rol kosulu): acamaz.
  UPDATE public.quote_request_recipients SET professional_id = pg_temp.fx('m2') WHERE id = pg_temp.fx('alici');
  INSERT INTO sonuc VALUES (11, 'musteri rolundeki hesap profesyonel tarafinda sohbet acamaz', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('m2'), pg_temp.fx('m1'), pg_temp.fx('m2')));
  UPDATE public.quote_request_recipients SET professional_id = pg_temp.fx('p') WHERE id = pg_temp.fx('alici');

  -- Musteri tarafi degismedi.
  INSERT INTO sonuc VALUES (12, 'musteri, profesyonelle sohbet acar (degismedi)', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('m2'), pg_temp.fx('m2'), pg_temp.fx('p')));
  INSERT INTO sonuc VALUES (13, 'musteri, baska musteri adina sohbet acamaz', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('m2'), pg_temp.fx('m1'), pg_temp.fx('p')));
END $$;

-- Alici fonksiyonu dogrudan.
DO $$
DECLARE
  v text; v2 text;
BEGIN
  PERFORM pg_temp.anonim();
  BEGIN
    PERFORM public.fn_guv11_teklif_topla_alicisi(pg_temp.fx('m1'));
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (14, 'alici fonksiyonu: girissiz cagiramaz', '42501', v);

  PERFORM pg_temp.kimlik(pg_temp.fx('p'));
  v := public.fn_guv11_teklif_topla_alicisi(pg_temp.fx('m1'))::text;
  v2 := public.fn_guv11_teklif_topla_alicisi(pg_temp.fx('m2'))::text;
  PERFORM pg_temp.kimlik(pg_temp.fx('y'));
  v2 := v2 || '|' || public.fn_guv11_teklif_topla_alicisi(pg_temp.fx('m1'))::text;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (15, 'alici fonksiyonu: alici / baska musteri / baska profesyonel', 'true|false|false',
    v || '|' || v2);

  -- Uygulamanin yolu (submitOffer): alici kendi satirini ve talebi okur, sonra
  -- sohbeti acar ve satirini "teklif verildi" yapar.
  PERFORM pg_temp.kimlik(pg_temp.fx('p'));
  BEGIN
    PERFORM 1 FROM public.quote_request_recipients r WHERE r.id = pg_temp.fx('alici') AND r.professional_id = pg_temp.fx('p');
    IF NOT FOUND THEN RAISE EXCEPTION 'alici satiri okunamadi'; END IF;
    INSERT INTO public.conversations (customer_id, professional_id, event_type, request_type)
    VALUES (pg_temp.fx('m1'), pg_temp.fx('p'), NULL, 'quote');
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE || ' ' || SQLERRM;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (16, 'uygulama yolu: alici okur ve sohbeti acar', 'OK', v);
  INSERT INTO sonuc VALUES (17, 'acilan sohbet tek satir, talep sayaci 1', '1|1',
    (SELECT count(*)::text || '|' || max(request_count)::text FROM public.conversations
      WHERE customer_id = pg_temp.fx('m1') AND professional_id = pg_temp.fx('p')));
END $$;

-- ---------------------------------------------------------------- Duzeltme 42
DO $$
DECLARE
  v text; v_id uuid; v_once timestamptz;
BEGIN
  INSERT INTO sonuc VALUES (18, 'surumde mekan durumu yoksa etkinlikte bos (belirtilmedi)', '(NULL)',
    pg_temp.etkinlik_mekani(pg_temp.fx('m1'), '{"event_type":"wedding","title":"asama44b a"}'::jsonb));
  INSERT INTO sonuc VALUES (19, 'surumde bos metin de belirtilmedi sayilir', '(NULL)',
    pg_temp.etkinlik_mekani(pg_temp.fx('m1'), '{"event_type":"wedding","venue_status":""}'::jsonb));
  INSERT INTO sonuc VALUES (20, 'secilen degerler korunur: belli / araniyor / gerekmiyor', 'confirmed|searching|not_needed',
    pg_temp.etkinlik_mekani(pg_temp.fx('m1'), '{"event_type":"wedding","venue_status":"confirmed"}'::jsonb) || '|' ||
    pg_temp.etkinlik_mekani(pg_temp.fx('m1'), '{"event_type":"wedding","venue_status":"searching"}'::jsonb) || '|' ||
    pg_temp.etkinlik_mekani(pg_temp.fx('m1'), '{"event_type":"wedding","venue_status":"not_needed"}'::jsonb));
  INSERT INTO sonuc VALUES (21, 'gecersiz mekan degeri reddedilir', '22P02',
    pg_temp.etkinlik_mekani(pg_temp.fx('m1'), '{"event_type":"wedding","venue_status":"bilinmiyor"}'::jsonb));

  -- Varsayilan kalkti: mekan yazilmadan eklenen etkinlikte alan bos.
  INSERT INTO public.events (owner_user_id, title, event_type, status)
  VALUES (pg_temp.fx('m1'), 'asama44b dogrudan', 'wedding', 'draft') RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (22, 'mekan yazilmadan eklenen etkinlikte alan bos (varsayilan yok)', '(NULL)',
    (SELECT COALESCE(venue_status::text, '(NULL)') FROM public.events WHERE id = v_id));

  -- updated_at tetikleyicisi geri doldurmadan sonra acik.
  UPDATE public.events SET updated_at = '2026-01-01 00:00:00+00' WHERE id = v_id;
  SELECT updated_at INTO v_once FROM public.events WHERE id = v_id;
  UPDATE public.events SET title = 'asama44b dogrudan 2' WHERE id = v_id;
  INSERT INTO sonuc VALUES (23, 'etkinlik guncellenince updated_at yenilenir (tetikleyici acik)', 'yenilendi',
    CASE WHEN (SELECT updated_at FROM public.events WHERE id = v_id) >= v_once
              AND (SELECT updated_at FROM public.events WHERE id = v_id) > '2026-06-01 00:00:00+00'
         THEN 'yenilendi' ELSE 'ayni' END);
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '23 GECTI / 23',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
