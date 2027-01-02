-- =============================================================================
-- ASAMA 55b - Teklif ucreti: TEKLIFSIZ YAZISMA KAPISI - DAVRANIS testi
-- YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu (hepsi islem icinde kurulur)
--   Musteriler: m (...040001), m2 (...040002), kurum (...030003) ve yonetici
--   uyesi. Saglayicilar: bu musterilerle sohbeti ve talebi olmayan, yayindaki
--   18 profesyonel (sag 1 - 18) ve ekip uyesi olan bir ajans. Kategori: islem
--   icinde acilan bos kategori. Tahsilat kapali (ucret bu testin konusu degil).
--
--   "Sohbeti saglayici acar" = saglayici kimligiyle conversations INSERT
--   (uygulamadaki submitOffer'in yazdigi satir). "Kapali" = saglayici acti,
--   musteri tarafi yazmadi ve saglayicinin hicbir teklifini gormedi / kabul
--   ya da reddetmedi (20270104100000 gocuyle: teklif vermek sohbeti acmaz).
--   Gizleme, teklif notu ve politika testleri asama56b'dedir.
--
-- Sonuc tablosunda hepsi GECTI olmali (103 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_tu_sohbet_kapali(uuid)') IS NULL
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns
                     WHERE table_schema = 'public' AND table_name = 'conversations'
                       AND column_name = 'opened_by_provider') THEN
    RAISE EXCEPTION 'Teklifsiz yazisma kapisi gocu uygulanmamis';
  END IF;
  IF to_regprocedure('public.sohbet_kapali(uuid)') IS NULL THEN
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
    v_id, p_sohbet, p_pro, p_tutar, 'Asama 55b test teklifi', p_talep));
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

-- p_kim kimligiyle sohbet satiri ekler (PostgREST'in yaptigi INSERT).
-- p_sutun: ', sutun, sutun'; p_deger: ', deger, deger' (SQL metni).
-- Sonuc: 'OK|<opened_by_provider>' ya da SQLSTATE. Basariliysa kimlik fx'e yazilir.
CREATE FUNCTION pg_temp.ac(p_ad text, p_kim uuid, p_musteri uuid, p_pro uuid,
                           p_sutun text DEFAULT '', p_deger text DEFAULT '') RETURNS text
LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid := gen_random_uuid();
  v text;
BEGIN
  v := pg_temp.dene(p_kim,
         'INSERT INTO public.conversations (id, customer_id, professional_id' || p_sutun || ') VALUES ('
         || quote_literal(v_id) || ', ' || quote_literal(p_musteri) || ', ' || quote_literal(p_pro) || p_deger || ')');
  IF v = 'OK' THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL) ON CONFLICT (ad) DO UPDATE SET id = EXCLUDED.id;
    v := v || '|' || (SELECT c.opened_by_provider::text FROM public.conversations c WHERE c.id = v_id);
  END IF;
  RETURN v;
END $f$;

-- p_kim kimligiyle sohbete duz mesaj ('text') ya da dosya ('file') yazar.
CREATE FUNCTION pg_temp.yaz(p_kim uuid, p_sohbet uuid, p_tur text DEFAULT 'text') RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  IF p_tur = 'file' THEN
    RETURN pg_temp.dene(p_kim, format(
      'INSERT INTO public.messages (conversation_id, sender_id, body, message_type,
                                    attachment_path, attachment_type, attachment_name)
       VALUES (%L, %L, %L, ''file'', %L, ''application/pdf'', ''asama55b.pdf'')',
      p_sohbet, p_kim, 'Dosya gonderildi', p_kim::text || '/asama55b.pdf'));
  END IF;
  RETURN pg_temp.dene(p_kim, format(
    'INSERT INTO public.messages (conversation_id, sender_id, body) VALUES (%L, %L, %L)',
    p_sohbet, p_kim, 'Asama 55b mesaji'));
END $f$;

-- p_kim kimligiyle sohbeti gunceller: etkilenen satir sayisi ya da SQLSTATE.
CREATE FUNCTION pg_temp.guncelle(p_kim uuid, p_sohbet uuid, p_set text) RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  RETURN pg_temp.sayi(p_kim,
    'WITH g AS (UPDATE public.conversations SET ' || p_set || ' WHERE id = ' || quote_literal(p_sohbet)
    || ' RETURNING 1) SELECT count(*)::text FROM g');
END $f$;

CREATE FUNCTION pg_temp.mesaj_sayisi(p_sohbet uuid) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.kimlik(NULL);
  RETURN (SELECT count(*)::text FROM public.messages m WHERE m.conversation_id = p_sohbet);
END $f$;

-- Sohbetin tanitici alanlari:
-- yer|kisi|baslangic|bitis|talep turu|butce|tarih = bugun + p_gun|etkinlik = p_etkinlik|brief = p_brief
CREATE FUNCTION pg_temp.alanlar(p_sohbet uuid, p_gun int, p_etkinlik uuid, p_brief jsonb) RETURNS text
LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM pg_temp.kimlik(NULL);
  RETURN (SELECT concat_ws('|', COALESCE(c.location, 'BOS'), COALESCE(c.guest_count::text, 'BOS'),
                           COALESCE(c.start_time::text, 'BOS'), COALESCE(c.end_time::text, 'BOS'),
                           c.request_type, COALESCE(c.budget_range, 'BOS'),
                           (c.event_date IS NOT DISTINCT FROM current_date + p_gun)::text,
                           (c.event_id IS NOT DISTINCT FROM p_etkinlik)::text,
                           (c.brief_data IS NOT DISTINCT FROM p_brief)::text)
            FROM public.conversations c WHERE c.id = p_sohbet);
END $f$;

-- Ajans kimligiyle teklif dosyasi acar (uygulamadaki proposal_create).
CREATE FUNCTION pg_temp.dosya_ac(p_ad text, p_kim uuid, p_org uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v_id uuid;
  v text := 'OK';
BEGIN
  PERFORM pg_temp.kimlik(p_kim);
  BEGIN
    v_id := public.proposal_create(p_org, 'Asama 55b dosyasi', NULL, NULL, NULL, NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  IF v = 'OK' THEN
    INSERT INTO fx VALUES (p_ad, v_id, NULL);
  END IF;
  RETURN v;
END $f$;

CREATE FUNCTION pg_temp.gun(p int) RETURNS text LANGUAGE sql AS $f$ SELECT (current_date + p)::text $f$;

-- ================================================================ KURGU
DO $$
DECLARE
  v_kat int;
  v_ajans uuid;
  v_org uuid;
  v_uye uuid;
  v_e1 uuid;
  v_e2 uuid;
  v uuid;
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
   LIMIT 18;
  IF (SELECT count(*) FROM sag) <> 18 THEN
    RAISE EXCEPTION 'kurgu: 18 uygun saglayici bulunamadi (% bulundu)', (SELECT count(*) FROM sag);
  END IF;

  -- Ajans: yayinda, sahibi disinda etkin ekip uyesi olan, m ve m2 ile sohbeti
  -- ve talebi olmayan bir ajans hesabi.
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
  VALUES ('asama55b-test', 'Asama 55b test') RETURNING id INTO v_kat;
  INSERT INTO fx VALUES ('kat0', NULL, v_kat::text);

  -- Ucret bu testin konusu degil: tahsilat kapali.
  UPDATE public.offer_fee_settings SET charging_enabled = false;

  -- m2'nin iki etkinligi (talebin etkinlik bagi icin).
  INSERT INTO public.events (owner_user_id, event_type, title)
  VALUES (pg_temp.fx('m2'), 'corporate', 'Asama 55b etkinligi 1') RETURNING id INTO v_e1;
  INSERT INTO public.events (owner_user_id, event_type, title)
  VALUES (pg_temp.fx('m2'), 'corporate', 'Asama 55b etkinligi 2') RETURNING id INTO v_e2;
  INSERT INTO fx VALUES ('E1', v_e1, NULL), ('E2', v_e2, NULL);

  -- Talepler (sistem). Brief'teki yer basta ve sonda boslukludur; sayi 150.0
  -- yazilmistir (uygulama 150 olarak geri yazar).
  PERFORM pg_temp.talep('R1', pg_temp.fx('m'), 20000, 30000, true, ARRAY[1, 2, 3, 4, 17, 18]);
  UPDATE public.quote_requests
     SET brief_data = '{"location": "  Test Mekan, Kadikoy, Istanbul  ", "kisi": 150.0, "not": "Asama 55b"}'::jsonb,
         event_date = current_date + 40, event_type = 'corporate'
   WHERE id = pg_temp.fx('R1');

  PERFORM pg_temp.talep('RK', pg_temp.fx('kurum'), NULL, NULL, true, ARRAY[5]);

  PERFORM pg_temp.talep('R3', pg_temp.fx('m2'), 20000, 30000, true, ARRAY[8, 9, 10, 11]);
  UPDATE public.quote_requests
     SET brief_data = '{"location": "  Test Mekan, Kadikoy, Istanbul  ", "kisi": 150.0, "not": "Asama 55b"}'::jsonb,
         event_date = current_date + 40, event_type = 'corporate', event_id = v_e1
   WHERE id = pg_temp.fx('R3');

  PERFORM pg_temp.talep('R4', pg_temp.fx('m2'), 1000, 2000, false, ARRAY[13]);

  PERFORM pg_temp.talep('R5', pg_temp.fx('m2'), NULL, NULL, false, ARRAY[14]);
  UPDATE public.quote_requests SET brief_data = '{"a": 5}'::jsonb, event_date = current_date + 10
   WHERE id = pg_temp.fx('R5');
  PERFORM pg_temp.talep('R6', pg_temp.fx('m2'), NULL, NULL, false, ARRAY[14]);
  UPDATE public.quote_requests SET brief_data = '{"a": 6}'::jsonb, event_date = current_date + 20
   WHERE id = pg_temp.fx('R6');

  PERFORM pg_temp.talep('R7', pg_temp.fx('m2'), NULL, 4000, true, ARRAY[15]);
  UPDATE public.quote_requests
     SET brief_data = '{"location": "Yeni Mekan, Besiktas, Istanbul", "x": 2}'::jsonb,
         event_date = current_date + 50, event_type = 'birthday', event_id = v_e1
   WHERE id = pg_temp.fx('R7');

  -- R9: sag 14 baska bir musterinin (m) talebinin de alicisi.
  PERFORM pg_temp.talep('R9', pg_temp.fx('m'), NULL, NULL, false, ARRAY[14]);
  UPDATE public.quote_requests SET brief_data = '{"a": 9}'::jsonb, event_date = current_date + 30
   WHERE id = pg_temp.fx('R9');

  -- Ajansa giden talep (alici = ajans hesabi).
  INSERT INTO public.quote_requests (customer_id, category_id, share_budget, recipient_count, created_at)
  VALUES (pg_temp.fx('m'), v_kat, false, 1, now() - interval '2 hours') RETURNING id INTO v;
  INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (v, v_ajans);
  INSERT INTO fx VALUES ('R8', v, NULL);

  -- Sistemin actigi (isaretsiz) sohbetler.
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('m2'), pg_temp.s(6)) RETURNING id INTO v;
  INSERT INTO fx VALUES ('L6', v, NULL);

  -- K1: musterinin onceki isi (yer, kisi sayisi, saat, rezervasyon talebi turu).
  INSERT INTO public.conversations (customer_id, professional_id, location, guest_count, start_time, end_time,
                                    request_type, brief_data, event_date, event_type, budget_range, event_id)
  VALUES (pg_temp.fx('m2'), pg_temp.s(15), 'Eski Mekan, Kadikoy, Istanbul', 120, '18:00', '23:00',
          'booking_request', '{"eski": 1}'::jsonb, current_date + 5, 'corporate', 'over_50k', v_e2)
  RETURNING id INTO v;
  INSERT INTO fx VALUES ('K1', v, NULL);

  -- K2: m ile sag 16 arasinda talep YOK; sohbet sistemce acilmis.
  INSERT INTO public.conversations (customer_id, professional_id, location, guest_count, start_time)
  VALUES (pg_temp.fx('m'), pg_temp.s(16), 'Eski Mekan', 10, '18:00') RETURNING id INTO v;
  INSERT INTO fx VALUES ('K2', v, NULL);

  -- LA: m2 ile ajans arasinda sistemin actigi bos sohbet.
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('m2'), v_ajans) RETURNING id INTO v;
  INSERT INTO fx VALUES ('LA', v, NULL);

  INSERT INTO fx VALUES
    ('brief13', NULL, '{"not": "Asama 55b", "kisi": 150, "location": "  Test Mekan, Kadikoy, Istanbul  "}'),
    ('brief7',  NULL, '{"x": 2, "location": "Yeni Mekan, Besiktas, Istanbul"}');
END $$;

-- ============================================== A. KAPI: MESAJ VE DOSYA
-- Uygulamadaki sira: sohbet -> (kart) -> teklif (notu icinde) -> teklif mesaji.
INSERT INTO sonuc VALUES
  (1, 'saglayici talebin degerleriyle sohbet acar; satir isaretlenir', 'OK|true',
   pg_temp.ac('s1', pg_temp.s(1), pg_temp.fx('m'), pg_temp.s(1),
     ', event_date, event_type, location, guest_count, budget_range, brief_data, event_id',
     format(', %L, %L, %L, NULL, %L, %L::jsonb, NULL', pg_temp.gun(40), 'corporate',
            'Test Mekan, Kadikoy, Istanbul', '15k_30k', pg_temp.fxm('brief13'))));
INSERT INTO sonuc VALUES
  (2, 'kapali sohbete saglayici duz mesaj yazamaz', 'TU003', pg_temp.yaz(pg_temp.s(1), pg_temp.fx('s1')));
INSERT INTO sonuc VALUES
  (3, 'kapali sohbete saglayici dosya gonderemez', 'TU003', pg_temp.yaz(pg_temp.s(1), pg_temp.fx('s1'), 'file'));
INSERT INTO sonuc VALUES
  (4, 'teklif mesaji gercek teklif ister (degismedi)', '42501',
   pg_temp.dene(pg_temp.s(1), format(
     'INSERT INTO public.messages (conversation_id, sender_id, body, message_type, quote_id)
      VALUES (%L, %L, ''Teklif gonderildi'', ''quote'', %L)', pg_temp.fx('s1'), pg_temp.s(1), gen_random_uuid())));
INSERT INTO sonuc VALUES
  (5, 'sistem mesajini istemci yazamaz (degismedi)', '42501',
   pg_temp.dene(pg_temp.s(1), format(
     'INSERT INTO public.messages (conversation_id, sender_id, body, message_type)
      VALUES (%L, %L, ''Fiyat 5000 TL'', ''system'')', pg_temp.fx('s1'), pg_temp.s(1))));
INSERT INTO sonuc VALUES
  (6, 'kapali sohbette teklif topla karti yazilmaz', 'yok',
   pg_temp.sayi(pg_temp.s(1), format(
     'SELECT COALESCE(public.sistem_mesaji_ekle(%L, %L, %L)::text, ''yok'')',
     pg_temp.fx('s1'), 'teklif_topla', pg_temp.fx('R1'))));
INSERT INTO sonuc VALUES
  (7, 'kapali sohbette hic mesaj yok', '0', pg_temp.mesaj_sayisi(pg_temp.fx('s1')));
INSERT INTO sonuc VALUES
  (8, 'saglayici teklif verir', 'OK',
   pg_temp.teklif('t1', pg_temp.s(1), pg_temp.fx('s1'), pg_temp.fx('R1'), 25000));
INSERT INTO sonuc VALUES
  (9, 'teklif verildi ama gorulmedi: saglayici duz mesaj yazamaz', 'TU003', pg_temp.yaz(pg_temp.s(1), pg_temp.fx('s1')));
INSERT INTO sonuc VALUES
  (10, 'teklif mesaji yazilir', 'OK',
   pg_temp.dene(pg_temp.s(1), format(
     'INSERT INTO public.messages (conversation_id, sender_id, body, message_type, quote_id)
      VALUES (%L, %L, ''Teklif gonderildi'', ''quote'', %L)', pg_temp.fx('s1'), pg_temp.s(1), pg_temp.fx('t1'))));
INSERT INTO sonuc VALUES
  (11, 'gorulmemis teklifle dosya da gonderilemez', 'TU003', pg_temp.yaz(pg_temp.s(1), pg_temp.fx('s1'), 'file'));
INSERT INTO sonuc VALUES
  (12, 'musteri teklifi gorur', '1',
   pg_temp.sayi(pg_temp.fx('m'), format('SELECT public.teklif_goruldu(ARRAY[%L]::uuid[])::text', pg_temp.fx('t1'))));
INSERT INTO sonuc VALUES
  (13, 'musteri teklifi gorunce saglayici yazabilir', 'OK', pg_temp.yaz(pg_temp.s(1), pg_temp.fx('s1')));
INSERT INTO sonuc VALUES
  (14, 'musteri teklifi gorunce dosya gonderilir', 'OK', pg_temp.yaz(pg_temp.s(1), pg_temp.fx('s1'), 'file'));

-- Musteri tarafi yazarsa sohbet acilir.
INSERT INTO sonuc VALUES
  (15, 'ikinci saglayici yalniz kimliklerle sohbet acar', 'OK|true',
   pg_temp.ac('s2', pg_temp.s(2), pg_temp.fx('m'), pg_temp.s(2)));
INSERT INTO sonuc VALUES
  (16, 'musteri kapali sohbete yazabilir', 'OK', pg_temp.yaz(pg_temp.fx('m'), pg_temp.fx('s2')));
INSERT INTO sonuc VALUES
  (17, 'musteri yazinca saglayici da yazabilir', 'OK', pg_temp.yaz(pg_temp.s(2), pg_temp.fx('s2')));

INSERT INTO sonuc VALUES
  (18, 'kurum talebinin alicisi sohbet acar', 'OK|true',
   pg_temp.ac('s5', pg_temp.s(5), pg_temp.fx('kurum'), pg_temp.s(5)));
INSERT INTO sonuc VALUES
  (19, 'kurum sohbeti kapaliyken saglayici yazamaz', 'TU003', pg_temp.yaz(pg_temp.s(5), pg_temp.fx('s5')));
INSERT INTO sonuc VALUES
  (20, 'kurumun yonetici uyesi yazar', 'OK', pg_temp.yaz(pg_temp.fx('kurum_uyesi'), pg_temp.fx('s5')));
INSERT INTO sonuc VALUES
  (21, 'yonetici yazinca saglayici da yazabilir', 'OK', pg_temp.yaz(pg_temp.s(5), pg_temp.fx('s5')));

INSERT INTO sonuc VALUES
  (22, 'ucuncu saglayici sohbet acar', 'OK|true',
   pg_temp.ac('s3', pg_temp.s(3), pg_temp.fx('m'), pg_temp.s(3)));
INSERT INTO sonuc VALUES
  (23, 'musterinin rezervasyon talebi (sistem mesaji) yazilir', 'OK',
   pg_temp.dene(pg_temp.fx('m'), format(
     'SELECT public.sistem_mesaji_ekle(%L, %L, NULL, %L)', pg_temp.fx('s3'), 'rezervasyon_talebi',
     U&'\+01F4C5 Rezervasyon talebi \2014 Tarih: 01.06.2027')));
INSERT INTO sonuc VALUES
  (24, 'musterinin sistem mesajindan sonra saglayici yazabilir', 'OK', pg_temp.yaz(pg_temp.s(3), pg_temp.fx('s3')));

-- Gorulmeden geri cekilen teklif sohbeti acmaz; musterinin yanitladigi teklif acar.
INSERT INTO sonuc VALUES
  (25, 'dorduncu saglayici sohbet acar', 'OK|true',
   pg_temp.ac('s4', pg_temp.s(4), pg_temp.fx('m'), pg_temp.s(4)));
INSERT INTO sonuc VALUES
  (26, 'dorduncu saglayici teklif verir', 'OK',
   pg_temp.teklif('t4', pg_temp.s(4), pg_temp.fx('s4'), pg_temp.fx('R1'), 26000));
INSERT INTO sonuc VALUES
  (27, 'saglayici teklifini geri ceker', 'OK',
   pg_temp.dene(pg_temp.s(4), format('UPDATE public.quotes SET status = ''withdrawn'' WHERE id = %L', pg_temp.fx('t4'))));
INSERT INTO sonuc VALUES
  (28, 'gorulmeden geri cekilen teklif sohbeti acmaz', 'TU003', pg_temp.yaz(pg_temp.s(4), pg_temp.fx('s4')));
INSERT INTO sonuc VALUES
  (29, 'besinci saglayici sohbet acar', 'OK|true',
   pg_temp.ac('s18', pg_temp.s(18), pg_temp.fx('m'), pg_temp.s(18)));
INSERT INTO sonuc VALUES
  (30, 'besinci saglayici teklif verir', 'OK',
   pg_temp.teklif('t18', pg_temp.s(18), pg_temp.fx('s18'), pg_temp.fx('R1'), 27000));
INSERT INTO sonuc VALUES
  (31, 'musteri teklifi gormeden reddeder', 'OK',
   pg_temp.dene(pg_temp.fx('m'), format('UPDATE public.quotes SET status = ''declined'' WHERE id = %L', pg_temp.fx('t18'))));
INSERT INTO sonuc VALUES
  (32, 'musterinin reddettigi teklif sohbeti acar', 'OK', pg_temp.yaz(pg_temp.s(18), pg_temp.fx('s18')));

-- Kapsam disi: sistemin ve musterinin actigi sohbetler.
INSERT INTO sonuc VALUES
  (33, 'sistemin actigi sohbet isaretsiz', 'false',
   pg_temp.sistem_deger(format('SELECT c.opened_by_provider::text FROM public.conversations c WHERE c.id = %L', pg_temp.fx('L6'))));
INSERT INTO sonuc VALUES
  (34, 'isaretsiz bos sohbette saglayici yazabilir (eski davranis)', 'OK', pg_temp.yaz(pg_temp.s(6), pg_temp.fx('L6')));
INSERT INTO sonuc VALUES
  (35, 'musteri sohbet acarken isareti secemez; alanlari serbest yazar', 'OK|false',
   pg_temp.ac('c7', pg_temp.fx('m2'), pg_temp.fx('m2'), pg_temp.s(7),
     ', opened_by_provider, location, guest_count', ', true, ''Musterinin yazdigi yer'', 80'));
INSERT INTO sonuc VALUES
  (36, 'musterinin actigi bos sohbette saglayici yazabilir', 'OK', pg_temp.yaz(pg_temp.s(7), pg_temp.fx('c7')));
INSERT INTO sonuc VALUES
  (37, 'saglayici sohbet acarken isareti kapatamaz', 'OK|true',
   pg_temp.ac('s17', pg_temp.s(17), pg_temp.fx('m'), pg_temp.s(17), ', opened_by_provider', ', false'));
INSERT INTO sonuc VALUES
  (38, 'isareti kapatamayan saglayici yazamaz', 'TU003', pg_temp.yaz(pg_temp.s(17), pg_temp.fx('s17')));
INSERT INTO sonuc VALUES
  (39, 'saglayici isareti sonradan degistiremez', '42501',
   pg_temp.guncelle(pg_temp.s(17), pg_temp.fx('s17'), 'opened_by_provider = false'));
INSERT INTO sonuc VALUES
  (40, 'sistem (kimliksiz) kapali sohbete saglayici adina yazabilir', 'OK',
   pg_temp.sistem(format('INSERT INTO public.messages (conversation_id, sender_id, body) VALUES (%L, %L, ''sistem'')',
                         pg_temp.fx('s17'), pg_temp.s(17))));
INSERT INTO sonuc VALUES
  (41, 'saglayicinin kendi mesaji sohbeti acmaz', 'TU003', pg_temp.yaz(pg_temp.s(17), pg_temp.fx('s17')));
INSERT INTO sonuc VALUES
  (42, 'sistem sohbet eklerken isareti secebilir (yedekten donus)', 'OK|true',
   pg_temp.sistem(format('INSERT INTO public.conversations (customer_id, professional_id, opened_by_provider)
                          VALUES (%L, %L, true)', pg_temp.fx('m2'), pg_temp.s(12)))
   || '|' || pg_temp.sistem_deger(format('SELECT c.opened_by_provider::text FROM public.conversations c
                                           WHERE c.customer_id = %L AND c.professional_id = %L',
                                         pg_temp.fx('m2'), pg_temp.s(12))));

-- =========================================== B. ALANLAR: SOHBET ACARKEN
-- Talep R3 (m2): yer "  Test Mekan, Kadikoy, Istanbul  ", tarih bugun + 40,
-- tur corporate, butce 20 - 30 bin (paylasiliyor), etkinlik E1.
INSERT INTO sonuc VALUES
  (43, 'yer serbest metin olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', location', ', ''Fiyat 5000 TL, ara 0532 000 00 00'''));
INSERT INTO sonuc VALUES
  (44, 'brief talepten farkli olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', brief_data', ', ''{"not": "5000 TL"}''::jsonb'));
INSERT INTO sonuc VALUES
  (45, 'kisi sayisi yazilamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', guest_count', ', 5000'));
INSERT INTO sonuc VALUES
  (46, 'baslangic saati yazilamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', start_time', ', ''05:32'''));
INSERT INTO sonuc VALUES
  (47, 'bitis saati yazilamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', end_time', ', ''05:32'''));
INSERT INTO sonuc VALUES
  (48, 'talep turu degistirilemez', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', request_type', ', ''booking_request'''));
INSERT INTO sonuc VALUES
  (49, 'tarih talepten farkli olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', event_date', format(', %L', pg_temp.gun(41))));
INSERT INTO sonuc VALUES
  (50, 'etkinlik turu talepten farkli olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', event_type', ', ''birthday'''));
INSERT INTO sonuc VALUES
  (51, 'etkinlik bagi talepten farkli olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', event_id', format(', %L', pg_temp.fx('E2'))));
INSERT INTO sonuc VALUES
  (52, 'butce araligi talepten farkli olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8), ', budget_range', ', ''under_5k'''));
INSERT INTO sonuc VALUES
  (53, 'reddedilen denemeler sohbet acmadi', '0',
   pg_temp.sistem_deger(format('SELECT count(*)::text FROM public.conversations c
                                 WHERE c.customer_id = %L AND c.professional_id = %L', pg_temp.fx('m2'), pg_temp.s(8))));
INSERT INTO sonuc VALUES
  (54, 'uygulamanin yazdigi satir kabul edilir (yer kirpilmis, sayi bicimi farkli)', 'OK|true',
   pg_temp.ac('s8', pg_temp.s(8), pg_temp.fx('m2'), pg_temp.s(8),
     ', event_date, event_type, location, guest_count, budget_range, brief_data, event_id',
     format(', %L, %L, %L, NULL, %L, %L::jsonb, %L', pg_temp.gun(40), 'corporate',
            'Test Mekan, Kadikoy, Istanbul', '15k_30k', pg_temp.fxm('brief13'), pg_temp.fx('E1'))));
INSERT INTO sonuc VALUES
  (55, 'yazilan alanlar talebin degerleri', 'Test Mekan, Kadikoy, Istanbul|BOS|BOS|BOS|quote|15k_30k|true|true|true',
   pg_temp.alanlar(pg_temp.fx('s8'), 40, pg_temp.fx('E1'),
     (SELECT r.brief_data FROM public.quote_requests r WHERE r.id = pg_temp.fx('R3'))));
INSERT INTO sonuc VALUES
  (56, 'butce paylasiliyorsa open da yazilabilir; digerleri bos kalabilir', 'OK|true',
   pg_temp.ac('s9', pg_temp.s(9), pg_temp.fx('m2'), pg_temp.s(9), ', budget_range', ', ''open'''));
INSERT INTO sonuc VALUES
  (57, 'yer, talebin konum metninin parcasi olabilir', 'OK|true',
   pg_temp.ac('s11', pg_temp.s(11), pg_temp.fx('m2'), pg_temp.s(11), ', location', ', ''Kadikoy'''));
INSERT INTO sonuc VALUES
  (58, 'bos metin yer olamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(10), pg_temp.fx('m2'), pg_temp.s(10), ', location', ', '''''));
INSERT INTO sonuc VALUES
  (59, 'saglayici ileri tarihli sohbet acmak ister', 'OK|true',
   pg_temp.ac('s10', pg_temp.s(10), pg_temp.fx('m2'), pg_temp.s(10), ', last_message_at, created_at',
     ', now() + interval ''10 years'', now() + interval ''10 years'''));
INSERT INTO sonuc VALUES
  (60, 'sohbetin zamanlari sunucu saatine cekildi', 'true',
   pg_temp.sistem_deger(format('SELECT (c.last_message_at <= now() AND c.created_at <= now())::text
                                  FROM public.conversations c WHERE c.id = %L', pg_temp.fx('s10'))));
INSERT INTO sonuc VALUES
  (61, 'butce paylasilmiyorsa aralik yazilamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(13), pg_temp.fx('m2'), pg_temp.s(13), ', budget_range', ', ''open'''));
INSERT INTO sonuc VALUES
  (62, 'butce paylasilmayan talepte bos aralikla acilir', 'OK|true',
   pg_temp.ac('s13', pg_temp.s(13), pg_temp.fx('m2'), pg_temp.s(13), ', budget_range, brief_data', ', NULL, NULL'));
INSERT INTO sonuc VALUES
  (63, 'alanlar iki ayri talepten karistirilamaz', 'TU004',
   pg_temp.ac('x', pg_temp.s(14), pg_temp.fx('m2'), pg_temp.s(14), ', event_date, brief_data',
     format(', %L, ''{"a": 6}''::jsonb', pg_temp.gun(10))));
INSERT INTO sonuc VALUES
  (64, 'alanlar tek talepten gelirse kabul edilir', 'OK|true',
   pg_temp.ac('s14', pg_temp.s(14), pg_temp.fx('m2'), pg_temp.s(14), ', event_date, brief_data',
     format(', %L, ''{"a": 6}''::jsonb', pg_temp.gun(20))));
INSERT INTO sonuc VALUES
  (65, 'alanlar baska musterinin talebinden alinamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(14), pg_temp.fx('s14'), 'brief_data = ''{"a": 9}''::jsonb'));
INSERT INTO sonuc VALUES
  (66, 'alanlar saglayicinin alicisi olmadigi talepten alinamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(13), pg_temp.fx('s13'), format('event_date = %L', pg_temp.gun(40))));
INSERT INTO sonuc VALUES
  (67, 'bos brief JSON null olarak da yazilabilir', '1',
   pg_temp.guncelle(pg_temp.s(13), pg_temp.fx('s13'), 'brief_data = ''null''::jsonb'));

-- ======================================= C. ALANLAR: VAR OLAN SOHBETTE
-- K1: musterinin onceki isi. Talep R7 (m2 -> sag 15): yer "Yeni Mekan, ...",
-- tarih bugun + 50, tur birthday, butce ust siniri 4.000 (under_5k), etkinlik E1.
INSERT INTO sonuc VALUES
  (68, 'saglayici yeni is icin on alani talepten yazar (uygulamadaki guncelleme)', '1',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), format(
     'event_date = %L, event_type = %L, budget_range = %L, brief_data = %L::jsonb, request_type = ''quote'',
      location = %L, guest_count = NULL, start_time = NULL, end_time = NULL, event_id = %L',
     pg_temp.gun(50), 'birthday', 'under_5k', pg_temp.fxm('brief7'), 'Yeni Mekan, Besiktas, Istanbul', pg_temp.fx('E1'))));
INSERT INTO sonuc VALUES
  (69, 'sohbet talebin degerlerini tasir', 'Yeni Mekan, Besiktas, Istanbul|BOS|BOS|BOS|quote|under_5k|true|true|true',
   pg_temp.alanlar(pg_temp.fx('K1'), 50, pg_temp.fx('E1'), pg_temp.fxm('brief7')::jsonb));
INSERT INTO sonuc VALUES
  (70, 'guncellemede yer serbest metin olamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'location = ''Fiyat 5000 TL'''));
INSERT INTO sonuc VALUES
  (71, 'guncellemede brief degistirilemez', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'brief_data = ''{"not": "ara 0532"}''::jsonb'));
INSERT INTO sonuc VALUES
  (72, 'guncellemede kisi sayisi yazilamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'guest_count = 5000'));
INSERT INTO sonuc VALUES
  (73, 'guncellemede saat yazilamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'start_time = ''05:32'''));
INSERT INTO sonuc VALUES
  (74, 'guncellemede talep turu degistirilemez', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'request_type = ''booking_request'''));
INSERT INTO sonuc VALUES
  (75, 'guncellemede etkinlik bagi baska etkinlige cevrilemez', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), format('event_id = %L', pg_temp.fx('E2'))));
INSERT INTO sonuc VALUES
  (76, 'guncellemede tarih ve tur talepten farkli olamaz', 'TU004|TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), format('event_date = %L', pg_temp.gun(51)))
   || '|' || pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'event_type = ''corporate'''));
INSERT INTO sonuc VALUES
  (77, 'guncellemede butce araligi talepten farkli olamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'budget_range = ''over_50k'''));
INSERT INTO sonuc VALUES
  (78, 'reddedilen guncellemeler satiri degistirmedi', 'Yeni Mekan, Besiktas, Istanbul|BOS|BOS|BOS|quote|under_5k|true|true|true',
   pg_temp.alanlar(pg_temp.fx('K1'), 50, pg_temp.fx('E1'), pg_temp.fxm('brief7')::jsonb));
INSERT INTO sonuc VALUES
  (79, 'ayni degerlerle guncelleme kabul edilir', '1',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'location = ''Yeni Mekan, Besiktas, Istanbul'', guest_count = NULL'));

DO $$ BEGIN
  PERFORM pg_temp.sistem(format('UPDATE public.conversations SET event_id = NULL WHERE id = %L', pg_temp.fx('K1')));
END $$;
INSERT INTO sonuc VALUES
  (80, 'yalniz etkinlik bagi yazilabilir (uygulamanin yedek denemesi)', '1',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), format('event_id = %L', pg_temp.fx('E1'))));
INSERT INTO sonuc VALUES
  (81, 'musteri kendi sohbetinin alanlarini serbestce yazar', '1',
   pg_temp.guncelle(pg_temp.fx('m2'), pg_temp.fx('K1'),
     'location = ''Musterinin yeni yeri'', guest_count = 40, start_time = ''19:00'', brief_data = ''{"m": 1}''::jsonb'));

DO $$ BEGIN
  PERFORM pg_temp.sistem(format(
    'UPDATE public.conversations SET event_date = current_date + 1, event_type = ''corporate'', budget_range = NULL
      WHERE id = %L', pg_temp.fx('K1')));
END $$;
INSERT INTO sonuc VALUES
  (82, 'ayni talebin yaniti: tarih, tur, butce, brief ve yer talepten yazilir', '1',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), format(
     'event_date = %L, event_type = %L, budget_range = %L, brief_data = %L::jsonb, location = %L',
     pg_temp.gun(50), 'birthday', 'under_5k', pg_temp.fxm('brief7'), 'Yeni Mekan, Besiktas, Istanbul')));
INSERT INTO sonuc VALUES
  (83, 'musterinin yazdigi kisi sayisi ve saat yerinde kalir', 'Yeni Mekan, Besiktas, Istanbul|40|19:00:00|BOS|quote|under_5k|true|true|true',
   pg_temp.alanlar(pg_temp.fx('K1'), 50, pg_temp.fx('E1'), pg_temp.fxm('brief7')::jsonb));
INSERT INTO sonuc VALUES
  (84, 'saglayici yeri ve butce araligini bosaltabilir', '1',
   pg_temp.guncelle(pg_temp.s(15), pg_temp.fx('K1'), 'location = NULL, budget_range = NULL'));

-- K2: m ile sag 16 arasinda talep yok.
INSERT INTO sonuc VALUES
  (85, 'talebi olmayan sohbette saglayici yer yazamaz', 'TU004',
   pg_temp.guncelle(pg_temp.s(16), pg_temp.fx('K2'), 'location = ''Fiyat 5000 TL'''));
INSERT INTO sonuc VALUES
  (86, 'talebi olmayan sohbette yeri bosaltmak da talep ister', 'TU004',
   pg_temp.guncelle(pg_temp.s(16), pg_temp.fx('K2'), 'location = NULL'));
INSERT INTO sonuc VALUES
  (87, 'saglayici kisi sayisini ve saati bosaltabilir', '1',
   pg_temp.guncelle(pg_temp.s(16), pg_temp.fx('K2'), 'guest_count = NULL, start_time = NULL'));

-- ================================ D. AJANS: TEKLIF DOSYASI VE EKIP ATAMASI
INSERT INTO sonuc VALUES
  (88, 'ajans talebin alicisi olarak sohbet acar', 'OK|true',
   pg_temp.ac('sa', pg_temp.fx('ajans'), pg_temp.fx('m'), pg_temp.fx('ajans')));
INSERT INTO sonuc VALUES
  (89, 'ajans teklif dosyasi acar', 'OK', pg_temp.dosya_ac('td1', pg_temp.fx('ajans'), pg_temp.fx('ajans_org')));
INSERT INTO sonuc VALUES
  (90, 'kapali sohbete teklif dosyasi baglanamaz', 'TU003',
   pg_temp.dene(pg_temp.fx('ajans'), format('SELECT public.proposal_link_conversation(%L, %L)',
                                            pg_temp.fx('td1'), pg_temp.fx('sa'))));
INSERT INTO sonuc VALUES
  (91, 'kapali sohbete ekip uyesi atanamaz', 'TU003',
   pg_temp.dene(pg_temp.fx('ajans'), format(
     'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
     pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi'))));
INSERT INTO sonuc VALUES
  (92, 'kapali sohbette mesaj da dosya bagi da yok', '0|BOS',
   pg_temp.mesaj_sayisi(pg_temp.fx('sa')) || '|'
   || pg_temp.sistem_deger(format('SELECT COALESCE(p.source_conversation_id::text, ''BOS'') FROM public.proposals p WHERE p.id = %L',
                                  pg_temp.fx('td1'))));
INSERT INTO sonuc VALUES
  (93, 'sistem (kimliksiz) kapali sohbete dosya baglayabilir ve uye atayabilir', 'OK|OK',
   pg_temp.sistem(format('UPDATE public.proposals SET source_conversation_id = %L WHERE id = %L',
                         pg_temp.fx('sa'), pg_temp.fx('td1')))
   || '|' || pg_temp.sistem(format(
     'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
     pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi'))));
DO $$ BEGIN
  PERFORM pg_temp.sistem(format('UPDATE public.proposals SET source_conversation_id = NULL WHERE id = %L', pg_temp.fx('td1')));
  PERFORM pg_temp.sistem(format('DELETE FROM public.conversation_assignees WHERE conversation_id = %L', pg_temp.fx('sa')));
END $$;
INSERT INTO sonuc VALUES
  (94, 'sistemin yazdigi atama mesajlari sohbeti acmaz', 'true',
   pg_temp.sistem_deger(format('SELECT public.fn_tu_sohbet_kapali(%L)::text', pg_temp.fx('sa'))));
INSERT INTO sonuc VALUES
  (95, 'musteri ajansin actigi sohbete yazar', 'OK', pg_temp.yaz(pg_temp.fx('m'), pg_temp.fx('sa')));
INSERT INTO sonuc VALUES
  (96, 'musteri yazinca teklif dosyasi baglanir', 'OK',
   pg_temp.dene(pg_temp.fx('ajans'), format('SELECT public.proposal_link_conversation(%L, %L)',
                                            pg_temp.fx('td1'), pg_temp.fx('sa'))));
INSERT INTO sonuc VALUES
  (97, 'musteri yazinca ekip uyesi atanir', 'OK',
   pg_temp.dene(pg_temp.fx('ajans'), format(
     'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
     pg_temp.fx('sa'), pg_temp.fx('ajans_uyesi'))));
INSERT INTO sonuc VALUES
  (98, 'ikinci teklif dosyasi acilir', 'OK', pg_temp.dosya_ac('td2', pg_temp.fx('ajans'), pg_temp.fx('ajans_org')));
INSERT INTO sonuc VALUES
  (99, 'isaretsiz bos sohbete teklif dosyasi baglanir (eski davranis)', 'OK',
   pg_temp.dene(pg_temp.fx('ajans'), format('SELECT public.proposal_link_conversation(%L, %L)',
                                            pg_temp.fx('td2'), pg_temp.fx('LA'))));
INSERT INTO sonuc VALUES
  (100, 'isaretsiz bos sohbete ekip uyesi atanir (eski davranis)', 'OK',
   pg_temp.dene(pg_temp.fx('ajans'), format(
     'INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (%L, %L)',
     pg_temp.fx('LA'), pg_temp.fx('ajans_uyesi'))));

-- ========================================================= E. YARDIMCILAR
INSERT INTO sonuc VALUES
  (101, 'butce araligi esikleri uygulamayla ayni',
   'under_5k,5k_15k,5k_15k,15k_30k,15k_30k,30k_50k,30k_50k,over_50k,under_5k,30k_50k,open,BOS,BOS',
   pg_temp.sistem_deger($q$
     SELECT concat_ws(',',
       public.fn_tu_butce_araligi(true, NULL, 5000), public.fn_tu_butce_araligi(true, NULL, 5000.01),
       public.fn_tu_butce_araligi(true, NULL, 15000), public.fn_tu_butce_araligi(true, NULL, 15000.01),
       public.fn_tu_butce_araligi(true, NULL, 30000), public.fn_tu_butce_araligi(true, NULL, 30000.01),
       public.fn_tu_butce_araligi(true, NULL, 50000), public.fn_tu_butce_araligi(true, NULL, 50000.01),
       public.fn_tu_butce_araligi(true, 4000, NULL), public.fn_tu_butce_araligi(true, 100, 40000),
       public.fn_tu_butce_araligi(true, NULL, NULL),
       COALESCE(public.fn_tu_butce_araligi(false, 1, 2), 'BOS'),
       COALESCE(public.fn_tu_butce_araligi(NULL, 1, 2), 'BOS')) $q$));
INSERT INTO sonuc VALUES
  (102, 'uye ic fonksiyonlari calistiramaz', '42501|42501',
   pg_temp.sayi(pg_temp.s(1), format('SELECT public.fn_tu_sohbet_kapali(%L)::text', pg_temp.fx('s1')))
   || '|' || pg_temp.sayi(pg_temp.s(1), 'SELECT public.fn_tu_butce_araligi(true, 1, 2)'));
INSERT INTO sonuc VALUES
  (103, 'kapali mi: saglayicinin kendi mesaji olan | teklifi gorulmus | musteri yazmis | isaretsiz | olmayan | gorulmeden geri cekilmis',
   'true|false|false|false|false|true',
   pg_temp.sistem_deger(format(
     'SELECT concat_ws(''|'', public.fn_tu_sohbet_kapali(%L)::text, public.fn_tu_sohbet_kapali(%L)::text,
                       public.fn_tu_sohbet_kapali(%L)::text, public.fn_tu_sohbet_kapali(%L)::text,
                       public.fn_tu_sohbet_kapali(%L)::text, public.fn_tu_sohbet_kapali(%L)::text)',
     pg_temp.fx('s17'), pg_temp.fx('s1'), pg_temp.fx('s2'), pg_temp.fx('L6'), gen_random_uuid(), pg_temp.fx('s4'))));

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 999, 'OZET', '103 GECTI / 103',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
