-- =============================================================================
-- ASAMA 56b - Teklif ucreti: GORULMEDEN ICERIK ULASMAZ - DAVRANIS testi
-- YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu (hepsi islem icinde kurulur)
--   Musteriler: m (...040001), m2 (...040002), kurum (...030003) ve yonetici
--   uyesi. Saglayicilar: bu musterilerle sohbeti ve talebi olmayan, yayindaki
--   10 profesyonel (sag 1 - 10) ve ekip uyesi olan bir ajans. Tahsilat kapali.
--   Gizleme baslangici islem icinde 5 gun oncesine cekilir: islemde olusan
--   teklifler "yeni", 10 gun once olusturulmus sayilan teklif "eski"dir.
--
--   "Gizli" = hic gorulmeden sona ermis teklif (geri cekildi, suresi doldu ya
--   da suresi gecti). Musteri tarafi okuyamaz; saglayici tarafi okur.
--
-- Sonuc tablosunda hepsi GECTI olmali (60 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.sohbet_kapali(uuid)') IS NULL
     OR to_regprocedure('public.fn_tu_teklif_gizli(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Gorulmeden icerik ulasmaz gocu (20270104100000) uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid, metin text) ON COMMIT DROP;
GRANT ALL ON fx TO anon, authenticated;
CREATE TEMP TABLE sag (n int PRIMARY KEY, id uuid) ON COMMIT DROP;
GRANT ALL ON sag TO anon, authenticated;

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
CREATE FUNCTION pg_temp.fxm(p text) RETURNS text LANGUAGE sql AS $f$ SELECT metin FROM fx WHERE ad = p $f$;
CREATE FUNCTION pg_temp.s(p int) RETURNS uuid LANGUAGE sql AS $f$ SELECT id FROM sag WHERE n = p $f$;

-- Bakan (NULL = girissiz) verilen komutu calistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql;
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakan (NULL = girissiz) verilen tek degerli sorgunun sonucunu okur.
CREATE FUNCTION pg_temp.sayi(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN COALESCE(v, '-');
END $f$;

-- Sistem: musteri x saglayici sohbeti (yoksa acar).
CREATE FUNCTION pg_temp.sohbet(p_musteri uuid, p_pro uuid, p_aralik text DEFAULT NULL) RETURNS uuid
LANGUAGE plpgsql AS $f$
DECLARE
  v uuid;
BEGIN
  SELECT c.id INTO v FROM public.conversations c
   WHERE c.customer_id = p_musteri AND c.professional_id = p_pro;
  IF v IS NULL THEN
    INSERT INTO public.conversations (customer_id, professional_id, budget_range)
    VALUES (p_musteri, p_pro, p_aralik) RETURNING id INTO v;
  END IF;
  RETURN v;
END $f$;

-- Sistem: m'den talep; alicilar sag numaralariyla. Talep p_saat saat once acilmis sayilir.
CREATE FUNCTION pg_temp.talep(p_ad text, p_musteri uuid, p_min numeric, p_max numeric,
                              p_paylas boolean, p_alicilar int[], p_saat int DEFAULT 2) RETURNS uuid
LANGUAGE plpgsql AS $f$
DECLARE
  v uuid;
BEGIN
  INSERT INTO public.quote_requests (customer_id, category_id, budget_min, budget_max, share_budget,
                                     recipient_count, created_at)
  VALUES (p_musteri, pg_temp.fxm('kat0')::int, p_min, p_max, p_paylas,
          cardinality(p_alicilar), now() - make_interval(hours => p_saat))
  RETURNING id INTO v;
  INSERT INTO public.quote_request_recipients (request_id, professional_id)
  SELECT v, g.id FROM sag g WHERE g.n = ANY (p_alicilar);
  INSERT INTO fx VALUES (p_ad, v, NULL);
  RETURN v;
END $f$;

-- Saglayici kimligiyle teklif ekler (p_talep bos = talep bagi yazilmaz).
-- Basariliysa teklifin kimligi fx'e p_ad ile yazilir.
CREATE FUNCTION pg_temp.teklif(p_ad text, p_pro uuid, p_sohbet uuid, p_talep uuid, p_tutar numeric) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid := gen_random_uuid();
  v text;
BEGIN
  v := pg_temp.dene(p_pro, format(
    'INSERT INTO public.quotes (id, conversation_id, sender_id, total_amount, services_description, expires_at, quote_request_id)
     VALUES (%L, %L, %L, %s, %L, now() + interval ''3 days'', %L)',
    v_id, p_sohbet, p_pro, p_tutar, 'Asama 56b test teklifi', p_talep));
  IF v = 'OK' AND p_ad IS NOT NULL THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL)
    ON CONFLICT (ad) DO UPDATE SET id = EXCLUDED.id;
  END IF;
  RETURN v;
END $f$;

-- Saglayici kimligiyle alici satirini 'quoted' yapar; sonuc satirin son durumudur.
CREATE FUNCTION pg_temp.yanitla(p_pro uuid, p_talep uuid, p_sohbet uuid) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  v := pg_temp.dene(p_pro, format(
    'UPDATE public.quote_request_recipients SET status = ''quoted'', conversation_id = %L, responded_at = now()
      WHERE request_id = %L AND professional_id = %L', p_sohbet, p_talep, p_pro));
  RETURN v || ' ' || (SELECT r.status::text FROM public.quote_request_recipients r
                       WHERE r.request_id = p_talep AND r.professional_id = p_pro);
END $f$;

CREATE FUNCTION pg_temp.alici(p_talep uuid, p_pro uuid) RETURNS uuid LANGUAGE sql AS $f$
  SELECT r.id FROM public.quote_request_recipients r WHERE r.request_id = p_talep AND r.professional_id = p_pro
$f$;

-- Sistem (kimliksiz, tablo sahibi) komut calistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.sistem(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.kimlik(NULL);
  BEGIN
    EXECUTE p_sql;
    RETURN 'OK';
  EXCEPTION WHEN OTHERS THEN
    RETURN SQLSTATE;
  END;
END $f$;

-- Sistem tek deger okur.
CREATE FUNCTION pg_temp.sistem_deger(p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  PERFORM pg_temp.kimlik(NULL);
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  RETURN COALESCE(v, '-');
END $f$;

-- Saglayici kimligiyle (yalniz kimliklerle) sohbet acar: 'OK|<isaret>' ya da SQLSTATE.
CREATE FUNCTION pg_temp.ac(p_ad text, p_pro uuid, p_musteri uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid := gen_random_uuid();
  v text;
BEGIN
  v := pg_temp.dene(p_pro, format(
    'INSERT INTO public.conversations (id, customer_id, professional_id) VALUES (%L, %L, %L)', v_id, p_musteri, p_pro));
  IF v = 'OK' THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL);
    v := v || '|' || (SELECT c.opened_by_provider::text FROM public.conversations c WHERE c.id = v_id);
  END IF;
  RETURN v;
END $f$;

-- p_kim kimligiyle sohbete duz mesaj yazar.
CREATE FUNCTION pg_temp.yaz(p_kim uuid, p_sohbet uuid) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  RETURN pg_temp.dene(p_kim, format(
    'INSERT INTO public.messages (conversation_id, sender_id, body) VALUES (%L, %L, %L)',
    p_sohbet, p_kim, 'Asama 56b mesaji'));
END $f$;

-- Saglayici kimligiyle NOTLU teklif ekler (uygulamadaki submitOffer).
CREATE FUNCTION pg_temp.teklif_notlu(p_ad text, p_pro uuid, p_sohbet uuid, p_talep uuid, p_not text) RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid := gen_random_uuid();
  v text;
BEGIN
  v := pg_temp.dene(p_pro, format(
    'INSERT INTO public.quotes (id, conversation_id, sender_id, total_amount, services_description, expires_at,
                                quote_request_id, note)
     VALUES (%L, %L, %L, 25000, %L, now() + interval ''3 days'', %L, %L)',
    v_id, p_sohbet, p_pro, 'Asama 56b test teklifi', p_talep, p_not));
  IF v = 'OK' AND p_ad IS NOT NULL THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL);
  END IF;
  RETURN v;
END $f$;

-- Saglayici kimligiyle teklifin sohbetteki mesaj satirini yazar (istenirse ekli).
CREATE FUNCTION pg_temp.teklif_mesaji(p_pro uuid, p_sohbet uuid, p_teklif uuid, p_govde text, p_ekli boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  IF p_ekli THEN
    RETURN pg_temp.dene(p_pro, format(
      'INSERT INTO public.messages (conversation_id, sender_id, body, message_type, quote_id,
                                    attachment_path, attachment_type, attachment_name)
       VALUES (%L, %L, %L, ''quote'', %L, %L, ''pdf'', ''Sozlesme.pdf'')',
      p_sohbet, p_pro, p_govde, p_teklif, p_pro::text || '/asama56b-sozlesme.pdf'));
  END IF;
  RETURN pg_temp.dene(p_pro, format(
    'INSERT INTO public.messages (conversation_id, sender_id, body, message_type, quote_id)
     VALUES (%L, %L, %L, ''quote'', %L)', p_sohbet, p_pro, p_govde, p_teklif));
END $f$;

-- p_kim teklif satirini kac kez gorur (0 ya da 1).
CREATE FUNCTION pg_temp.gorur(p_kim uuid, p_teklif uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_kim, format('SELECT count(*)::text FROM public.quotes q WHERE q.id = %L', p_teklif))
$f$;

-- p_kim sohbette verilen turden kac mesaj gorur.
CREATE FUNCTION pg_temp.mesaj_gorur(p_kim uuid, p_sohbet uuid, p_tur text) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_kim, format(
    'SELECT count(*)::text FROM public.messages m WHERE m.conversation_id = %L AND m.message_type::text = %L',
    p_sohbet, p_tur))
$f$;

-- Musteri tarafi teklifi goruldu diye isaretler: sayi ya da SQLSTATE.
CREATE FUNCTION pg_temp.goruldu(p_kim uuid, p_teklif uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_kim, format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])::text', p_teklif))
$f$;

-- p_kim teklifin durumunu degistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.durum(p_kim uuid, p_teklif uuid, p_durum text) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.dene(p_kim, format('UPDATE public.quotes SET status = %L WHERE id = %L', p_durum, p_teklif))
$f$;

-- p_kim icin sohbet_kapali sonucu ('true' / 'false' / SQLSTATE).
CREATE FUNCTION pg_temp.kapali(p_kim uuid, p_sohbet uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_kim, format('SELECT public.sohbet_kapali(%L)::text', p_sohbet))
$f$;

-- Ajans kimligiyle teklif dosyasi acar (uygulamadaki proposal_create).
CREATE FUNCTION pg_temp.dosya_ac(p_ad text, p_kim uuid, p_org uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid;
  v text := 'OK';
BEGIN
  PERFORM pg_temp.kimlik(p_kim);
  BEGIN
    v_id := public.proposal_create(p_org, 'Asama 56b dosyasi', NULL, NULL, NULL, NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  IF v = 'OK' THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL);
  END IF;
  RETURN v;
END $f$;

-- ================================================================ KURGU
DO $$
DECLARE
  v_kat int;
  v_ajans uuid;
  v_org uuid;
  v_uye uuid;
  v uuid;
  v_t uuid;
BEGIN
  INSERT INTO fx VALUES
    ('admin',       '5a4e0000-0000-4000-8000-000000090001', NULL),
    ('m',           '5a4e0000-0000-4000-8000-000000040001', NULL),
    ('m2',          '5a4e0000-0000-4000-8000-000000040002', NULL),
    ('kurum',       '5a4e0000-0000-4000-8000-000000030003', NULL),
    ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003', NULL);

  INSERT INTO sag
  SELECT row_number() OVER (ORDER BY p.id), p.id
    FROM public.profiles p
    JOIN public.providers v ON v.id = p.id
   WHERE p.role = 'professional' AND p.is_published AND v.approval_status = 'approved'
     AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.professional_id = p.id
                        AND c.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('kurum')))
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                      JOIN public.quote_requests q ON q.id = r.request_id
                     WHERE r.professional_id = p.id
                       AND q.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('kurum')))
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om
                      WHERE om.user_id = p.id AND om.status = 'active')
   ORDER BY p.id
   LIMIT 10;
  IF (SELECT count(*) FROM sag) <> 10 THEN
    RAISE EXCEPTION 'kurgu: 10 uygun saglayici bulunamadi (% bulundu)', (SELECT count(*) FROM sag);
  END IF;

  SELECT o.legacy_profile_id, o.id,
         (SELECT om.user_id FROM public.organization_memberships om
           WHERE om.organization_id = o.id AND om.status = 'active'
             AND om.user_id <> o.legacy_profile_id
             AND COALESCE(om.legacy_source, '') <> 'owner_seed'
           ORDER BY om.user_id LIMIT 1)
    INTO v_ajans, v_org, v_uye
    FROM public.organizations o
    JOIN public.profiles pf ON pf.id = o.legacy_profile_id
   WHERE o.account_type = 'agency' AND pf.role = 'agency' AND pf.is_published
     AND EXISTS (SELECT 1 FROM public.providers pv
                  WHERE pv.organization_id = o.id AND pv.provider_type = 'organization')
     AND EXISTS (SELECT 1 FROM public.organization_memberships om
                  WHERE om.organization_id = o.id AND om.status = 'active'
                    AND om.user_id <> o.legacy_profile_id
                    AND COALESCE(om.legacy_source, '') <> 'owner_seed')
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.professional_id = o.legacy_profile_id
                        AND c.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2')))
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                      JOIN public.quote_requests q ON q.id = r.request_id
                     WHERE r.professional_id = o.legacy_profile_id
                       AND q.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2')))
   ORDER BY o.id
   LIMIT 1;
  IF v_ajans IS NULL OR v_uye IS NULL THEN
    RAISE EXCEPTION 'kurgu: uygun ajans bulunamadi';
  END IF;
  INSERT INTO fx VALUES ('ajans', v_ajans, NULL), ('ajans_org', v_org, NULL), ('ajans_uyesi', v_uye, NULL);

  INSERT INTO public.service_categories (slug, name_tr)
  VALUES ('asama56b-test', 'Asama 56b test') RETURNING id INTO v_kat;
  INSERT INTO fx VALUES ('kat0', NULL, v_kat::text);

  -- Ucret bu testin konusu degil; gizleme baslangici 5 gun once.
  UPDATE public.offer_fee_settings
     SET charging_enabled = false, unseen_hidden_from = now() - interval '5 days';

  PERFORM pg_temp.talep('R1', pg_temp.fx('m'), 20000, 30000, true, ARRAY[1, 2, 3, 4, 5]);
  PERFORM pg_temp.talep('RK', pg_temp.fx('kurum'), NULL, NULL, true, ARRAY[7]);

  -- Ajansa giden iki talep (m ve m2).
  INSERT INTO public.quote_requests (customer_id, category_id, share_budget, recipient_count, created_at)
  VALUES (pg_temp.fx('m'), v_kat, false, 1, now() - interval '2 hours') RETURNING id INTO v;
  INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (v, v_ajans);
  INSERT INTO fx VALUES ('RA', v, NULL);
  INSERT INTO public.quote_requests (customer_id, category_id, share_budget, recipient_count, created_at)
  VALUES (pg_temp.fx('m2'), v_kat, false, 1, now() - interval '2 hours') RETURNING id INTO v;
  INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (v, v_ajans);
  INSERT INTO fx VALUES ('RA2', v, NULL);

  -- Eski teklif: gizleme baslangicindan ONCE olusturulmus, gorulmeden suresi dolmus.
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('m2'), pg_temp.s(8)) RETURNING id INTO v;
  INSERT INTO fx VALUES ('eski_s', v, NULL);
  INSERT INTO public.quotes (conversation_id, sender_id, total_amount, services_description,
                             created_at, expires_at, status)
  VALUES (v, pg_temp.s(8), 9000, 'Asama 56b eski teklif', now() - interval '10 days',
          now() - interval '3 days', 'expired')
  RETURNING id INTO v_t;
  INSERT INTO fx VALUES ('eski_t', v_t, NULL);
  INSERT INTO public.messages (conversation_id, sender_id, body, message_type, quote_id)
  VALUES (v, pg_temp.s(8), 'Teklif gonderildi', 'quote', v_t);
END $$;

-- =========================================== A. NOT VE TEKLIF MESAJI
INSERT INTO sonuc VALUES
  (1, 'saglayici sohbet acar', 'OK|true', pg_temp.ac('s1', pg_temp.s(1), pg_temp.fx('m')));
INSERT INTO sonuc VALUES
  (2, 'saglayici notlu teklif verir', 'OK',
   pg_temp.teklif_notlu('t1', pg_temp.s(1), pg_temp.fx('s1'), pg_temp.fx('R1'), 'Asama 56b notu: ayrintilar teklifte'));
INSERT INTO sonuc VALUES
  (3, 'musteri notu teklifin icinde okur', 'Asama 56b notu: ayrintilar teklifte',
   pg_temp.sayi(pg_temp.fx('m'), format('SELECT q.note FROM public.quotes q WHERE q.id = %L', pg_temp.fx('t1'))));
INSERT INTO sonuc VALUES
  (4, '2000 karakteri asan not reddedilir', '23514',
   pg_temp.teklif_notlu(NULL, pg_temp.s(1), pg_temp.fx('s1'), pg_temp.fx('R1'), repeat('n', 2001)));
INSERT INTO sonuc VALUES
  (5, 'saglayici notu sonradan degistiremez', '42501',
   pg_temp.dene(pg_temp.s(1), format('UPDATE public.quotes SET note = ''Ara: 0532'' WHERE id = %L', pg_temp.fx('t1'))));
INSERT INTO sonuc VALUES
  (6, 'saglayici teklif mesajini serbest govdeyle yazmak ister', 'OK',
   pg_temp.teklif_mesaji(pg_temp.s(1), pg_temp.fx('s1'), pg_temp.fx('t1'), 'Fiyat 5000 TL, ara 0532 000 00 00'));
INSERT INTO sonuc VALUES
  (7, 'teklif mesajinin govdesi sabit yazildi', 'true',
   pg_temp.sistem_deger(format(
     'SELECT (m.body = U&''Teklif g\00F6nderildi'')::text FROM public.messages m
       WHERE m.quote_id = %L AND m.message_type = ''quote''', pg_temp.fx('t1'))));

-- ================================================= B. GIZLEME
-- Geri cekilen, gorulmemis teklif.
INSERT INTO sonuc VALUES
  (8, 'ikinci saglayici sohbet acar', 'OK|true', pg_temp.ac('s2', pg_temp.s(2), pg_temp.fx('m')));
INSERT INTO sonuc VALUES
  (9, 'ikinci saglayici teklif verir', 'OK',
   pg_temp.teklif_notlu('t2', pg_temp.s(2), pg_temp.fx('s2'), pg_temp.fx('R1'), 'Ara: 0532 000 00 00'));
INSERT INTO sonuc VALUES
  (10, 'teklif mesaji sozlesme ekiyle yazilir', 'OK',
   pg_temp.teklif_mesaji(pg_temp.s(2), pg_temp.fx('s2'), pg_temp.fx('t2'), 'Teklif gonderildi', true));
INSERT INTO sonuc VALUES
  (11, 'teklif suredeyken musteri teklifi ve mesajini gorur', '1|1',
   pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t2')) || '|' || pg_temp.mesaj_gorur(pg_temp.fx('m'), pg_temp.fx('s2'), 'quote'));
INSERT INTO sonuc VALUES
  (12, 'saglayici teklifini gorulmeden geri ceker', 'OK',
   pg_temp.durum(pg_temp.s(2), pg_temp.fx('t2'), 'withdrawn'));
INSERT INTO sonuc VALUES
  (13, 'gorulmeden geri cekilen teklifi musteri okuyamaz; mesajini ve ekini de', '0|0',
   pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t2')) || '|' || pg_temp.mesaj_gorur(pg_temp.fx('m'), pg_temp.fx('s2'), 'quote'));
INSERT INTO sonuc VALUES
  (14, 'durum satiri musteriye gorunur', '1', pg_temp.mesaj_gorur(pg_temp.fx('m'), pg_temp.fx('s2'), 'system'));
INSERT INTO sonuc VALUES
  (15, 'saglayici kendi teklifini ve mesajini gormeye devam eder', '1|1',
   pg_temp.gorur(pg_temp.s(2), pg_temp.fx('t2')) || '|' || pg_temp.mesaj_gorur(pg_temp.s(2), pg_temp.fx('s2'), 'quote'));
INSERT INTO sonuc VALUES
  (16, 'musteri gizli teklifin durumunu degistiremez', '0',
   pg_temp.sayi(pg_temp.fx('m'), format(
     'WITH g AS (UPDATE public.quotes SET status = ''declined'' WHERE id = %L RETURNING 1) SELECT count(*)::text FROM g',
     pg_temp.fx('t2'))));
INSERT INTO sonuc VALUES
  (17, 'geri cekilen gorulmemis teklif sohbeti acmaz', 'TU003', pg_temp.yaz(pg_temp.s(2), pg_temp.fx('s2')));

-- Suresi gecen, gorulmemis teklif.
INSERT INTO sonuc VALUES
  (18, 'ucuncu saglayici sohbet acar', 'OK|true', pg_temp.ac('s3', pg_temp.s(3), pg_temp.fx('m')));
INSERT INTO sonuc VALUES
  (19, 'ucuncu saglayici teklif verir', 'OK',
   pg_temp.teklif_notlu('t3', pg_temp.s(3), pg_temp.fx('s3'), pg_temp.fx('R1'), NULL));
INSERT INTO sonuc VALUES
  (20, 'ucuncu teklifin mesaji yazilir', 'OK',
   pg_temp.teklif_mesaji(pg_temp.s(3), pg_temp.fx('s3'), pg_temp.fx('t3'), 'Teklif gonderildi'));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format(
    'UPDATE public.quotes SET created_at = now() - interval ''2 days'', expires_at = now() - interval ''1 hour''
      WHERE id = %L', pg_temp.fx('t3')));
END $$;
INSERT INTO sonuc VALUES
  (21, 'suresi gecmis gorulmemis teklif ve mesaji gizli (durumu henuz pending)', '0|0|pending',
   pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t3')) || '|' || pg_temp.mesaj_gorur(pg_temp.fx('m'), pg_temp.fx('s3'), 'quote')
   || '|' || pg_temp.sistem_deger(format('SELECT q.status::text FROM public.quotes q WHERE q.id = %L', pg_temp.fx('t3'))));
INSERT INTO sonuc VALUES
  (22, 'suresi gecmis teklifi saglayici gorur', '1', pg_temp.gorur(pg_temp.s(3), pg_temp.fx('t3')));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format('UPDATE public.quotes SET status = ''expired'' WHERE id = %L', pg_temp.fx('t3')));
END $$;
INSERT INTO sonuc VALUES
  (23, 'suresi doldu diye isaretlenince de gizli', '0|expired',
   pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t3')) || '|'
   || pg_temp.sistem_deger(format('SELECT q.status::text FROM public.quotes q WHERE q.id = %L', pg_temp.fx('t3'))));

-- Gorulen teklif sonradan geri cekilirse gorunur kalir.
INSERT INTO sonuc VALUES
  (24, 'dorduncu saglayici sohbet acar', 'OK|true', pg_temp.ac('s4', pg_temp.s(4), pg_temp.fx('m')));
INSERT INTO sonuc VALUES
  (25, 'dorduncu saglayici teklif verir', 'OK',
   pg_temp.teklif_notlu('t4', pg_temp.s(4), pg_temp.fx('s4'), pg_temp.fx('R1'), NULL));
INSERT INTO sonuc VALUES
  (26, 'musteri teklifi gorur', '1', pg_temp.goruldu(pg_temp.fx('m'), pg_temp.fx('t4')));
INSERT INTO sonuc VALUES
  (27, 'saglayici gorulmus teklifi geri ceker', 'OK', pg_temp.durum(pg_temp.s(4), pg_temp.fx('t4'), 'withdrawn'));
INSERT INTO sonuc VALUES
  (28, 'gorulmus teklif geri cekilse de musteriye gorunur', '1', pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t4')));

-- Musterinin gormeden yanitladigi teklif gorunur.
INSERT INTO sonuc VALUES
  (29, 'besinci saglayici sohbet acar', 'OK|true', pg_temp.ac('s5', pg_temp.s(5), pg_temp.fx('m')));
INSERT INTO sonuc VALUES
  (30, 'besinci saglayici teklif verir', 'OK',
   pg_temp.teklif_notlu('t5', pg_temp.s(5), pg_temp.fx('s5'), pg_temp.fx('R1'), NULL));
INSERT INTO sonuc VALUES
  (31, 'musteri teklifi gormeden reddeder', 'OK', pg_temp.durum(pg_temp.fx('m'), pg_temp.fx('t5'), 'declined'));
INSERT INTO sonuc VALUES
  (32, 'reddedilen teklif musteriye gorunur', '1', pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t5')));

-- Gocten once olusturulmus teklif gizlenmez.
INSERT INTO sonuc VALUES
  (33, 'baslangictan once olusturulmus, gorulmeden biten teklif ve mesaji gorunur kalir', '1|1',
   pg_temp.gorur(pg_temp.fx('m2'), pg_temp.fx('eski_t')) || '|'
   || pg_temp.mesaj_gorur(pg_temp.fx('m2'), pg_temp.fx('eski_s'), 'quote'));

-- Kurum: sahibi ve uyesi de musteri tarafidir.
INSERT INTO sonuc VALUES
  (34, 'kurum talebinin alicisi sohbet acar', 'OK|true', pg_temp.ac('s7', pg_temp.s(7), pg_temp.fx('kurum')));
INSERT INTO sonuc VALUES
  (35, 'kurum talebine teklif verilir', 'OK',
   pg_temp.teklif_notlu('t7', pg_temp.s(7), pg_temp.fx('s7'), pg_temp.fx('RK'), NULL));
INSERT INTO sonuc VALUES
  (36, 'teklif suredeyken kurum sahibi ve uyesi gorur', '1|1',
   pg_temp.gorur(pg_temp.fx('kurum'), pg_temp.fx('t7')) || '|' || pg_temp.gorur(pg_temp.fx('kurum_uyesi'), pg_temp.fx('t7')));
INSERT INTO sonuc VALUES
  (37, 'saglayici kurum teklifini gorulmeden geri ceker', 'OK', pg_temp.durum(pg_temp.s(7), pg_temp.fx('t7'), 'withdrawn'));
INSERT INTO sonuc VALUES
  (38, 'kurum sahibi ve uyesi gizli teklifi okuyamaz; saglayici okur', '0|0|1',
   pg_temp.gorur(pg_temp.fx('kurum'), pg_temp.fx('t7')) || '|' || pg_temp.gorur(pg_temp.fx('kurum_uyesi'), pg_temp.fx('t7'))
   || '|' || pg_temp.gorur(pg_temp.s(7), pg_temp.fx('t7')));
INSERT INTO sonuc VALUES
  (39, 'ilgisiz uye hicbir teklifi goremez (degismedi)', '0|0',
   pg_temp.gorur(pg_temp.s(9), pg_temp.fx('t1')) || '|' || pg_temp.gorur(pg_temp.s(9), pg_temp.fx('t2')));

INSERT INTO sonuc VALUES
  (40, 'gizli mi: suredeki | geri cekilmis | suresi dolmus | gorulup geri cekilmis | reddedilmis | eski | olmayan',
   'false|true|true|false|false|false|false',
   pg_temp.sistem_deger(format(
     'SELECT concat_ws(''|'', public.fn_tu_teklif_gizli(%L)::text, public.fn_tu_teklif_gizli(%L)::text,
                       public.fn_tu_teklif_gizli(%L)::text, public.fn_tu_teklif_gizli(%L)::text,
                       public.fn_tu_teklif_gizli(%L)::text, public.fn_tu_teklif_gizli(%L)::text,
                       public.fn_tu_teklif_gizli(%L)::text)',
     pg_temp.fx('t1'), pg_temp.fx('t2'), pg_temp.fx('t3'), pg_temp.fx('t4'), pg_temp.fx('t5'),
     pg_temp.fx('eski_t'), gen_random_uuid())));

-- Baslangic ileri alinirsa (gizleme yok) herkes gorur; geri alininca yine gizli.
DO $$ BEGIN
  PERFORM pg_temp.sistem('UPDATE public.offer_fee_settings SET unseen_hidden_from = now() + interval ''1 day''');
END $$;
INSERT INTO sonuc VALUES
  (41, 'baslangic ileri alininca teklif ve mesaji gizlenmez', '1|1',
   pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t2')) || '|' || pg_temp.mesaj_gorur(pg_temp.fx('m'), pg_temp.fx('s2'), 'quote'));
DO $$ BEGIN
  PERFORM pg_temp.sistem('UPDATE public.offer_fee_settings SET unseen_hidden_from = now() - interval ''5 days''');
END $$;
INSERT INTO sonuc VALUES
  (42, 'baslangic geri alininca yine gizli', '0|0',
   pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t2')) || '|' || pg_temp.mesaj_gorur(pg_temp.fx('m'), pg_temp.fx('s2'), 'quote'));

-- ===================================== C. KAPALI SOHBET VE SAGLAYICI TARAFI
INSERT INTO sonuc VALUES
  (43, 'sohbet_kapali (gorulmemis teklif): saglayici | musteri | ilgisiz', 'true|false|false',
   pg_temp.kapali(pg_temp.s(3), pg_temp.fx('s3')) || '|' || pg_temp.kapali(pg_temp.fx('m'), pg_temp.fx('s3'))
   || '|' || pg_temp.kapali(pg_temp.s(9), pg_temp.fx('s3')));
INSERT INTO sonuc VALUES
  (44, 'sohbet_kapali (gorulmus teklif): saglayici', 'false', pg_temp.kapali(pg_temp.s(4), pg_temp.fx('s4')));
INSERT INTO sonuc VALUES
  (45, 'girissiz kullanici sohbet_kapali calistiramaz', '42501', pg_temp.kapali(NULL, pg_temp.fx('s3')));

-- Ajans: teklif dosyasi, ekip atamasi, atanmis uye.
INSERT INTO sonuc VALUES
  (46, 'ajans sohbet acar', 'OK|true', pg_temp.ac('sa', pg_temp.fx('ajans'), pg_temp.fx('m')));
INSERT INTO sonuc VALUES
  (47, 'ajans teklif verir', 'OK',
   pg_temp.teklif_notlu('ta', pg_temp.fx('ajans'), pg_temp.fx('sa'), pg_temp.fx('RA'), NULL));
INSERT INTO sonuc VALUES
  (48, 'ajans teklif dosyasi acar', 'OK', pg_temp.dosya_ac('td1', pg_temp.fx('ajans'), pg_temp.fx('ajans_org')));
INSERT INTO sonuc VALUES
  (49, 'gorulmemis teklifle teklif dosyasi baglanamaz', 'TU003',
   pg_temp.dene(pg_temp.fx('ajans'), format('SELECT public.proposal_link_conversation(%L, %L)',
                                            pg_temp.fx('td1'), pg_temp.fx('sa'))));
INSERT INTO sonuc VALUES
  (50, 'gorulmemis teklifle ekip uyesi atanamaz', 'TU003',
   pg_temp.dene(pg_temp.fx('ajans'), format(
     'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
     pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi'))));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format(
    'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
    pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi')));
END $$;
INSERT INTO sonuc VALUES
  (51, 'atanmis uye saglayici tarafidir: kapali sohbete yazamaz', 'TU003',
   pg_temp.yaz(pg_temp.fx('ajans_uyesi'), pg_temp.fx('sa')));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format(
    'INSERT INTO public.messages (conversation_id, sender_id, body) VALUES (%L, %L, ''uye mesaji'')',
    pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi')));
END $$;
INSERT INTO sonuc VALUES
  (52, 'atanmis uyenin mesaji sohbeti acmaz', 'true',
   pg_temp.sistem_deger(format('SELECT public.fn_tu_sohbet_kapali(%L)::text', pg_temp.fx('sa'))));
INSERT INTO sonuc VALUES
  (53, 'sohbet_kapali: atanmis uyeye de true', 'true', pg_temp.kapali(pg_temp.fx('ajans_uyesi'), pg_temp.fx('sa')));
INSERT INTO sonuc VALUES
  (54, 'musteri ajansin teklifini gorur', '1', pg_temp.goruldu(pg_temp.fx('m'), pg_temp.fx('ta')));
INSERT INTO sonuc VALUES
  (55, 'gorunce teklif dosyasi baglanir', 'OK',
   pg_temp.dene(pg_temp.fx('ajans'), format('SELECT public.proposal_link_conversation(%L, %L)',
                                            pg_temp.fx('td1'), pg_temp.fx('sa'))));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format('DELETE FROM public.conversation_assignees WHERE conversation_id = %L', pg_temp.fx('sa')));
END $$;
INSERT INTO sonuc VALUES
  (56, 'gorunce ekip uyesi atanir', 'OK',
   pg_temp.dene(pg_temp.fx('ajans'), format(
     'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
     pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi'))));

-- Atanmis uye gizli teklifi gorur; musteri gormez.
INSERT INTO sonuc VALUES
  (57, 'ajans ikinci musteriyle sohbet acar', 'OK|true', pg_temp.ac('sa2', pg_temp.fx('ajans'), pg_temp.fx('m2')));
INSERT INTO sonuc VALUES
  (58, 'ajans ikinci teklifi verir', 'OK',
   pg_temp.teklif_notlu('ta2', pg_temp.fx('ajans'), pg_temp.fx('sa2'), pg_temp.fx('RA2'), NULL));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format(
    'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
    pg_temp.fx('sa2'), pg_temp.fx('ajans_uyesi')));
END $$;
INSERT INTO sonuc VALUES
  (59, 'ajans teklifi gorulmeden geri ceker', 'OK', pg_temp.durum(pg_temp.fx('ajans'), pg_temp.fx('ta2'), 'withdrawn'));
INSERT INTO sonuc VALUES
  (60, 'gizli teklif: atanmis uye | ajans | musteri', '1|1|0',
   pg_temp.gorur(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ta2')) || '|' || pg_temp.gorur(pg_temp.fx('ajans'), pg_temp.fx('ta2'))
   || '|' || pg_temp.gorur(pg_temp.fx('m2'), pg_temp.fx('ta2')));

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 999, 'OZET', '60 GECTI / 60',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
