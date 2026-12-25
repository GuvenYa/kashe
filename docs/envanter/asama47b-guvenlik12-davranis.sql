-- =============================================================================
-- ASAMA 47b - Guvenlik 12 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu
--   Bakanlar: Kaan Erol (musteri), Lumen ajansi ve yonetici uyesi, Anadolu Ilac
--   (kurum) ve yonetici uyesi, yonetici.
--   "hedef": bakanlarin hicbiriyle iliskisi olmayan yayindaki bir profesyonel;
--   islem icinde yayindan cikarilir. "gizli_ajans": ayni sekilde secilip
--   yayindan cikarilan bir ajans. "yayindaki" / "yayin_ajans": yayinda kalan
--   saglayicilar (degismeyen davranis icin).
--   Dort yazma yolu (sohbet, teklif talebi alicisi, ekip uyesi, RFP daveti)
--   once yayindaki hedefle (serbest), sonra yayinda olmayan / saglayici olmayan
--   hedefle (engel) denenir; onceden iliski varsa yeniden serbest oldugu
--   kanitlanir. Ek hizmetlerin ve eski uyelik tablosunun okuma kurali olculur.
--
-- Sonuc tablosunda hepsi GECTI olmali (50 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_guv12_saglayici_ulasilir(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Guvenlik 12 gocu uygulanmamis';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid, metin text) ON COMMIT DROP;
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

-- Bakan (NULL = girissiz) verilen sayim sorgusunun sonucunu okur.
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
  RETURN v;
END $f$;

-- Bakan hedefin saglayici ve profil satirini okuyabiliyor mu? 'GG' / '--'
CREATE FUNCTION pg_temp.gorur(p_bakan uuid, p_hedef uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  a int; b int;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  SELECT count(*) INTO a FROM public.providers WHERE id = p_hedef;
  SELECT count(*) INTO b FROM public.profiles WHERE id = p_hedef;
  PERFORM pg_temp.kimlik(NULL);
  RETURN CASE WHEN a > 0 THEN 'G' ELSE '-' END || CASE WHEN b > 0 THEN 'G' ELSE '-' END;
END $f$;

-- Bakanlarin HICBIRI adayi iliski yoluyla gormuyor mu? (yayin kosulu disinda)
CREATE FUNCTION pg_temp.iliskisiz(p_aday uuid) RETURNS boolean LANGUAGE plpgsql AS $f$
DECLARE
  v_bakan uuid; v boolean; v_hepsi boolean := true;
BEGIN
  FOR v_bakan IN SELECT id FROM fx WHERE ad IN ('musteri', 'ajans', 'ajans_uyesi', 'kurum', 'kurum_uyesi') LOOP
    PERFORM pg_temp.kimlik(v_bakan);
    v := public.fn_guv10_saglayici_iliskili(p_aday) OR public.fn_guv04_profil_gorunur(p_aday);
    PERFORM pg_temp.kimlik(NULL);
    IF v THEN v_hepsi := false; END IF;
  END LOOP;
  RETURN v_hepsi;
END $f$;

-- Sohbet acma denemesi; basarili satir silinir (cift yeniden kullanilabilsin).
CREATE FUNCTION pg_temp.sohbet_ac(p_bakan uuid, p_musteri uuid, p_prof uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  v := pg_temp.dene(p_bakan, format(
    'INSERT INTO public.conversations (customer_id, professional_id) VALUES (%L, %L)', p_musteri, p_prof));
  DELETE FROM public.conversations WHERE customer_id = p_musteri AND professional_id = p_prof;
  RETURN v;
END $f$;

-- Talebe alici ekleme denemesi (tek istek, bir ya da cok satir); satirlar silinir.
CREATE FUNCTION pg_temp.alici_ekle(p_bakan uuid, p_talep uuid, p_kisiler uuid[]) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  v := pg_temp.dene(p_bakan, format(
    'INSERT INTO public.quote_request_recipients (request_id, professional_id) SELECT %L, x FROM unnest(%L::uuid[]) x',
    p_talep, p_kisiler));
  DELETE FROM public.quote_request_recipients WHERE request_id = p_talep AND professional_id = ANY (p_kisiler);
  RETURN v;
END $f$;

-- Ekibe uye ekleme denemesi; satir silinir.
CREATE FUNCTION pg_temp.ekip_ekle(p_bakan uuid, p_ekip uuid, p_kayit uuid, p_saglayici uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  v := pg_temp.dene(p_bakan, format(
    'INSERT INTO public.crew_members (crew_id, role_id, talent_record_id, provider_id) VALUES (%L, %s, %L, %L)',
    p_ekip, (SELECT metin FROM fx WHERE ad = 'rol'), p_kayit, p_saglayici));
  DELETE FROM public.crew_members WHERE crew_id = p_ekip;
  RETURN v;
END $f$;

-- ---------------------------------------------------------------- fikstur
DO $$
DECLARE
  r record;
BEGIN
  INSERT INTO fx VALUES ('musteri', '5a4e0000-0000-4000-8000-000000040002', NULL),
                        ('ajans', '5a4e0000-0000-4000-8000-000000020002', NULL),
                        ('ajans_uyesi', '5a4e0000-0000-4000-8000-000000010112', NULL),
                        ('kurum', '5a4e0000-0000-4000-8000-000000030003', NULL),
                        ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003', NULL),
                        ('admin', '5a4e0000-0000-4000-8000-000000090001', NULL),
                        ('olmayan', '00000000-0000-4000-8000-0000000000aa', NULL);
  INSERT INTO fx SELECT 'ajans_org', o.id, NULL FROM public.organizations o WHERE o.legacy_profile_id = pg_temp.fx('ajans');
  INSERT INTO fx SELECT 'kurum_org', o.id, NULL FROM public.organizations o WHERE o.legacy_profile_id = pg_temp.fx('kurum');
  IF (SELECT count(*) FROM fx WHERE ad IN ('ajans_org', 'kurum_org')) <> 2 THEN
    RAISE EXCEPTION 'Lumen / Anadolu Ilac kurulusu bulunamadi';
  END IF;

  INSERT INTO fx SELECT 'rol', NULL, (SELECT id::text FROM public.service_roles ORDER BY id LIMIT 1);
  INSERT INTO fx SELECT 'kategori', NULL, (SELECT id::text FROM public.service_categories ORDER BY id LIMIT 1);

  -- baska bir musteri (saglayici OLMAYAN hedef)
  INSERT INTO fx
  SELECT 'musteri2', p.id, NULL FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
     AND p.id <> pg_temp.fx('musteri')
   ORDER BY p.id LIMIT 1;

  -- hedef: yayindaki profesyonel; bakanlarin hicbiriyle iliskisi yok
  FOR r IN
    SELECT x.id FROM public.profiles x
      JOIN public.providers pr ON pr.id = x.id
      JOIN public.talents ta ON ta.id = pr.talent_id
     WHERE x.id::text LIKE '5a4e%' AND x.role = 'professional' AND x.is_admin IS NOT TRUE
       AND pr.is_published AND x.is_published
       AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = x.id)
     ORDER BY x.id
  LOOP
    IF pg_temp.iliskisiz(r.id) THEN
      INSERT INTO fx VALUES ('hedef', r.id, NULL);
      EXIT;
    END IF;
  END LOOP;

  -- yayindaki: yayinda kalan profesyonel; musteri / kurum ile sohbeti yok
  INSERT INTO fx
  SELECT 'yayindaki', x.id, NULL FROM public.profiles x
    JOIN public.providers pr ON pr.id = x.id
   WHERE x.id::text LIKE '5a4e%' AND x.role = 'professional' AND x.is_admin IS NOT TRUE
     AND pr.is_published AND x.is_published AND pr.provider_type = 'professional'
     AND x.id <> pg_temp.fx('hedef')
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.professional_id = x.id
                        AND c.customer_id IN (pg_temp.fx('musteri'), pg_temp.fx('kurum')))
   ORDER BY x.id LIMIT 1;

  -- yayin_ajans: yayinda kalan ajans (Lumen degil); musteri ile sohbeti yok
  INSERT INTO fx
  SELECT 'yayin_ajans', x.id, NULL FROM public.profiles x
    JOIN public.providers pr ON pr.id = x.id
   WHERE x.id::text LIKE '5a4e%' AND x.role = 'agency' AND x.is_admin IS NOT TRUE
     AND pr.is_published AND x.is_published
     AND pr.provider_type = 'organization' AND pr.organization_id IS NOT NULL
     AND pr.organization_id NOT IN (pg_temp.fx('ajans_org'), pg_temp.fx('kurum_org'))
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.professional_id = x.id AND c.customer_id = pg_temp.fx('musteri'))
   ORDER BY x.id LIMIT 1;

  -- gizli_ajans: baska bir yayindaki ajans; bakanlarla iliskisi yok (yayindan cikarilacak)
  FOR r IN
    SELECT x.id FROM public.profiles x
      JOIN public.providers pr ON pr.id = x.id
     WHERE x.id::text LIKE '5a4e%' AND x.role = 'agency' AND x.is_admin IS NOT TRUE
       AND pr.is_published AND x.is_published
       AND pr.provider_type = 'organization' AND pr.organization_id IS NOT NULL
       AND pr.organization_id NOT IN (pg_temp.fx('ajans_org'), pg_temp.fx('kurum_org'))
       AND x.id <> pg_temp.fx('yayin_ajans')
     ORDER BY x.id
  LOOP
    IF pg_temp.iliskisiz(r.id) THEN
      INSERT INTO fx VALUES ('gizli_ajans', r.id, NULL);
      EXIT;
    END IF;
  END LOOP;

  -- uye: Lumen'in ekip uyesi bir profesyonel (yayindan cikarilacak; kurulus iliskisi kalir)
  INSERT INTO fx
  SELECT 'uye', om.user_id, NULL
    FROM public.organization_memberships om
    JOIN public.providers pr ON pr.id = om.user_id
    JOIN public.profiles x ON x.id = om.user_id
   WHERE om.organization_id = pg_temp.fx('ajans_org') AND om.status = 'active'
     AND x.role = 'professional'
     AND om.user_id NOT IN (pg_temp.fx('ajans'), pg_temp.fx('ajans_uyesi'))
   ORDER BY om.user_id LIMIT 1;

  IF (SELECT count(*) FROM fx
       WHERE ad IN ('musteri2', 'hedef', 'yayindaki', 'yayin_ajans', 'gizli_ajans', 'uye') AND id IS NOT NULL) <> 6 THEN
    RAISE EXCEPTION 'fikstur eksik: %',
      (SELECT string_agg(a, ', ') FROM unnest(ARRAY['musteri2', 'hedef', 'yayindaki', 'yayin_ajans', 'gizli_ajans', 'uye']) a
        WHERE NOT EXISTS (SELECT 1 FROM fx WHERE ad = a AND id IS NOT NULL));
  END IF;
END $$;

-- Yayindan cikarma (sistem olarak; sahibi "yayindan kaldir" demis gibi)
UPDATE public.providers SET is_published = false
 WHERE id IN (pg_temp.fx('hedef'), pg_temp.fx('gizli_ajans'), pg_temp.fx('uye'));

-- Talepler, etkinlikler, ekipler, havuz kayitlari, hizmetler (sistem olarak)
DO $$
DECLARE
  v_id uuid; v_e uuid; v_tur text; v_h uuid;
BEGIN
  INSERT INTO public.quote_requests (customer_id, category_id)
  VALUES (pg_temp.fx('musteri'), (SELECT metin::int FROM fx WHERE ad = 'kategori')) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('talep', v_id, NULL);
  INSERT INTO public.quote_requests (customer_id, category_id)
  VALUES (pg_temp.fx('kurum'), (SELECT metin::int FROM fx WHERE ad = 'kategori')) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('kurum_talep', v_id, NULL);

  SELECT e.event_type INTO v_tur FROM public.events e ORDER BY e.created_at LIMIT 1;
  INSERT INTO public.events (owner_user_id, organization_id, event_type, title)
  VALUES (pg_temp.fx('ajans'), pg_temp.fx('ajans_org'), v_tur, 'Guvenlik 12 ajans etkinligi') RETURNING id INTO v_e;
  INSERT INTO public.crews (event_id, organization_id) VALUES (v_e, pg_temp.fx('ajans_org')) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('ajans_ekip', v_id, NULL);

  INSERT INTO public.events (owner_user_id, event_type, title)
  VALUES (pg_temp.fx('musteri'), v_tur, 'Guvenlik 12 bireysel etkinlik') RETURNING id INTO v_e;
  INSERT INTO public.crews (event_id) VALUES (v_e) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('musteri_ekip', v_id, NULL);

  INSERT INTO public.events (owner_user_id, organization_id, event_type, title)
  VALUES (pg_temp.fx('kurum'), pg_temp.fx('kurum_org'), v_tur, 'Guvenlik 12 kurum etkinligi') RETURNING id INTO v_e;
  INSERT INTO fx VALUES ('kurum_etkinlik', v_e, NULL);

  -- Lumen havuzunda iki kayit: hesapsiz; hedefin hesabina bagli
  INSERT INTO public.organization_talent_records (organization_id, name)
  VALUES (pg_temp.fx('ajans_org'), 'Guvenlik 12 hesapsiz kayit') RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('kayit_hesapsiz', v_id, NULL);

  -- Hizmet ve ek hizmetler: yayindaki (etkin + pasif), hedef (etkin)
  SELECT s.id INTO v_h FROM public.services s WHERE s.profile_id = pg_temp.fx('yayindaki') ORDER BY s.id LIMIT 1;
  IF v_h IS NULL THEN
    INSERT INTO public.services (profile_id, provider_id, category_id, title)
    VALUES (pg_temp.fx('yayindaki'), pg_temp.fx('yayindaki'), (SELECT metin::int FROM fx WHERE ad = 'kategori'), 'guv12 hizmet')
    RETURNING id INTO v_h;
  END IF;
  INSERT INTO public.service_addons (service_id, profile_id, title, is_active)
  VALUES (v_h, pg_temp.fx('yayindaki'), 'guv12 etkin', true),
         (v_h, pg_temp.fx('yayindaki'), 'guv12 pasif', false);

  SELECT s.id INTO v_h FROM public.services s WHERE s.profile_id = pg_temp.fx('hedef') ORDER BY s.id LIMIT 1;
  IF v_h IS NULL THEN
    INSERT INTO public.services (profile_id, provider_id, category_id, title)
    VALUES (pg_temp.fx('hedef'), pg_temp.fx('hedef'), (SELECT metin::int FROM fx WHERE ad = 'kategori'), 'guv12 hizmet')
    RETURNING id INTO v_h;
  END IF;
  INSERT INTO public.service_addons (service_id, profile_id, title, is_active)
  VALUES (v_h, pg_temp.fx('hedef'), 'guv12 etkin', true) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('hedef_ek', v_id, NULL);

  -- Eski uyelik tablosunda bir satir
  INSERT INTO public.agency_members (agency_id, professional_id)
  VALUES (pg_temp.fx('ajans'), pg_temp.fx('yayindaki'));
END $$;

-- ================================================================ KURGU
DO $$ BEGIN
  INSERT INTO sonuc VALUES (1, 'kurgu: hedef yayinda degil (profiles aynasi)', 'false',
    (SELECT p.is_published::text FROM public.profiles p WHERE p.id = pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (2, 'kurgu: hedef iliskisiz musteriye gorunmez', '--',
    pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
END $$;

-- ================================================================ SOHBET
DO $$ BEGIN
  INSERT INTO sonuc VALUES (3, 'sohbet: musteri -> yayindaki profesyonel', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('yayindaki')));
  INSERT INTO sonuc VALUES (4, 'sohbet: musteri -> yayindaki ajans', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('yayin_ajans')));
  INSERT INTO sonuc VALUES (5, 'sohbet: musteri -> yayinda olmayan, iliskisiz profesyonel', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (6, 'sohbet: musteri -> baska musteri', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('musteri2')));
  INSERT INTO sonuc VALUES (7, 'sohbet: musteri -> kurum profili', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('kurum')));
  INSERT INTO sonuc VALUES (8, 'sohbet: musteri -> olmayan kimlik', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('olmayan')));
  INSERT INTO sonuc VALUES (9, 'sohbet: kurum yoneticisi kurum adina -> yayindaki', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('kurum_uyesi'), pg_temp.fx('kurum'), pg_temp.fx('yayindaki')));
  INSERT INTO sonuc VALUES (10, 'sohbet: kurum yoneticisi kurum adina -> yayinda olmayan', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('kurum_uyesi'), pg_temp.fx('kurum'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (11, 'sohbet: girissiz', '42501',
    pg_temp.sohbet_ac(NULL, pg_temp.fx('musteri'), pg_temp.fx('yayindaki')));
  INSERT INTO sonuc VALUES (12, 'sohbet: baskasinin adina (ajans uyesi, musteri kimligiyle)', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('ajans_uyesi'), pg_temp.fx('musteri'), pg_temp.fx('yayindaki')));
END $$;

-- T13: basarisiz denemelerden sonra hedef hala gorunmez (satir KALICI denenir)
DO $$ DECLARE v text; BEGIN
  v := pg_temp.dene(pg_temp.fx('musteri'), format(
    'INSERT INTO public.conversations (customer_id, professional_id) VALUES (%L, %L)',
    pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (13, 'sohbet: denemeden sonra hedef musteriye gorunmez', '--',
    pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.conversations WHERE customer_id = pg_temp.fx('musteri') AND professional_id = pg_temp.fx('hedef');
END $$;

-- T14: onceden iliski varsa (hedef, musterinin talebinin alicisi - sistem yazdi) sohbet acilir
DO $$ BEGIN
  INSERT INTO public.quote_request_recipients (request_id, professional_id)
  VALUES (pg_temp.fx('talep'), pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (14, 'sohbet: iliskili (talebin alicisi) yayinda olmayan hedef', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep');
END $$;

-- T15 - T16: profesyonel tarafi (Guvenlik 11) degismedi
DO $$ BEGIN
  INSERT INTO public.quote_request_recipients (request_id, professional_id)
  VALUES (pg_temp.fx('talep'), pg_temp.fx('yayindaki'));
  INSERT INTO sonuc VALUES (15, 'sohbet: talebin alicisi profesyonel musteriyle acar (Guvenlik 11)', 'OK',
    pg_temp.sohbet_ac(pg_temp.fx('yayindaki'), pg_temp.fx('musteri'), pg_temp.fx('yayindaki')));
  DELETE FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep');
  INSERT INTO sonuc VALUES (16, 'sohbet: alici olmayan profesyonel acamaz (Guvenlik 11)', '42501',
    pg_temp.sohbet_ac(pg_temp.fx('yayindaki'), pg_temp.fx('musteri'), pg_temp.fx('yayindaki')));
END $$;

-- ================================================================ TEKLIF TALEBI ALICISI
DO $$ BEGIN
  INSERT INTO sonuc VALUES (17, 'alici: yayindaki profesyonel', 'OK',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('yayindaki')]));
  INSERT INTO sonuc VALUES (18, 'alici: yayindaki ajans', 'OK',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('yayin_ajans')]));
  INSERT INTO sonuc VALUES (19, 'alici: yayinda olmayan, iliskisiz profesyonel', '42501',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('hedef')]));
  INSERT INTO sonuc VALUES (20, 'alici: baska musteri', '42501',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('musteri2')]));
  INSERT INTO sonuc VALUES (21, 'alici: talep sahibinin kendisi (musteri)', '42501',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('musteri')]));
  INSERT INTO sonuc VALUES (22, 'alici: kurum yoneticisi kurum talebine yayindaki', 'OK',
    pg_temp.alici_ekle(pg_temp.fx('kurum_uyesi'), pg_temp.fx('kurum_talep'), ARRAY[pg_temp.fx('yayindaki')]));
  INSERT INTO sonuc VALUES (23, 'alici: kurum yoneticisi kurum talebine yayinda olmayan', '42501',
    pg_temp.alici_ekle(pg_temp.fx('kurum_uyesi'), pg_temp.fx('kurum_talep'), ARRAY[pg_temp.fx('hedef')]));
  INSERT INTO sonuc VALUES (24, 'alici: baskasinin talebine (ajans uyesi)', '42501',
    pg_temp.alici_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('yayindaki')]));
END $$;

-- T25: toplu eklemede tek uygunsuz alici istegin TAMAMINI dusurur
DO $$ DECLARE v text; n int; BEGIN
  v := pg_temp.dene(pg_temp.fx('musteri'), format(
    'INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (%L, %L), (%L, %L)',
    pg_temp.fx('talep'), pg_temp.fx('yayindaki'), pg_temp.fx('talep'), pg_temp.fx('hedef')));
  SELECT count(*) INTO n FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep');
  INSERT INTO sonuc VALUES (25, 'alici: toplu istekte biri uygunsuz -> hicbiri yazilmaz', '42501 / 0', v || ' / ' || n);
  DELETE FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep');
END $$;

-- T26 - T27: bildirim yalniz gercek aliciya gider
DO $$ DECLARE v text; n int; BEGIN
  v := pg_temp.dene(pg_temp.fx('musteri'), format(
    'INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (%L, %L)',
    pg_temp.fx('talep'), pg_temp.fx('hedef')));
  v := pg_temp.dene(pg_temp.fx('musteri'), format(
    'SELECT public.notify_quote_request_recipients(ARRAY[%L]::uuid[], %L)', pg_temp.fx('hedef'), '/teklif-talepleri'));
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = pg_temp.fx('hedef') AND link = '/teklif-talepleri' AND created_at >= now();
  INSERT INTO sonuc VALUES (26, 'alici: eklenemeyen hedefe bildirim yazilmaz', 'OK / 0', v || ' / ' || n);
  DELETE FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep');

  v := pg_temp.dene(pg_temp.fx('musteri'), format(
    'INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (%L, %L)',
    pg_temp.fx('talep'), pg_temp.fx('yayindaki')));
  v := pg_temp.dene(pg_temp.fx('musteri'), format(
    'SELECT public.notify_quote_request_recipients(ARRAY[%L]::uuid[], %L)', pg_temp.fx('yayindaki'), '/teklif-talepleri'));
  SELECT count(*) INTO n FROM public.notifications
   WHERE user_id = pg_temp.fx('yayindaki') AND link = '/teklif-talepleri' AND created_at >= now();
  INSERT INTO sonuc VALUES (27, 'alici: gercek aliciya bildirim yazilir', 'OK / 1', v || ' / ' || n);
  DELETE FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep');
END $$;

-- T28: onceden iliski varsa (musteri ile hedef arasinda sohbet - sistem yazdi) alici eklenir
DO $$ BEGIN
  INSERT INTO public.conversations (customer_id, professional_id) VALUES (pg_temp.fx('musteri'), pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (28, 'alici: iliskili (sohbeti olan) yayinda olmayan hedef', 'OK',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('hedef')]));
  DELETE FROM public.conversations WHERE customer_id = pg_temp.fx('musteri') AND professional_id = pg_temp.fx('hedef');
END $$;

-- ================================================================ EKIP UYESI
DO $$ BEGIN
  INSERT INTO sonuc VALUES (29, 'ekip: ajans yoneticisi -> yayindaki saglayici', 'OK',
    pg_temp.ekip_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ajans_ekip'), NULL, pg_temp.fx('yayindaki')));
  INSERT INTO sonuc VALUES (30, 'ekip: ajans yoneticisi -> yayinda olmayan, iliskisiz', '42501',
    pg_temp.ekip_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ajans_ekip'), NULL, pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (31, 'ekip: hesapsiz havuz kaydi', 'OK',
    pg_temp.ekip_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ajans_ekip'), pg_temp.fx('kayit_hesapsiz'), NULL));
  INSERT INTO sonuc VALUES (32, 'ekip: hesapsiz havuz kaydi + elle yayinda olmayan saglayici', '42501',
    pg_temp.ekip_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ajans_ekip'), pg_temp.fx('kayit_hesapsiz'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (33, 'ekip: ajansin yayinda olmayan kendi uyesi (kurulus iliskisi)', 'OK',
    pg_temp.ekip_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ajans_ekip'), NULL, pg_temp.fx('uye')));
  INSERT INTO sonuc VALUES (34, 'ekip: ekibi yonetmeyen (musteri) ekleyemez', '42501',
    pg_temp.ekip_ekle(pg_temp.fx('musteri'), pg_temp.fx('ajans_ekip'), NULL, pg_temp.fx('yayindaki')));
  INSERT INTO sonuc VALUES (35, 'ekip: bireysel etkinlik sahibi -> yayindaki', 'OK',
    pg_temp.ekip_ekle(pg_temp.fx('musteri'), pg_temp.fx('musteri_ekip'), NULL, pg_temp.fx('yayindaki')));
  INSERT INTO sonuc VALUES (36, 'ekip: bireysel etkinlik sahibi -> yayinda olmayan', '42501',
    pg_temp.ekip_ekle(pg_temp.fx('musteri'), pg_temp.fx('musteri_ekip'), NULL, pg_temp.fx('hedef')));
END $$;

-- T37: hedefin hesabina bagli havuz kaydi (sistem bagladi) -> saglayici kayittan turer
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.organization_talent_records (organization_id, name, talent_id)
  VALUES (pg_temp.fx('ajans_org'), 'Guvenlik 12 bagli kayit',
          (SELECT pr.talent_id FROM public.providers pr WHERE pr.id = pg_temp.fx('hedef')))
  RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (37, 'ekip: hesaba bagli havuz kaydi (saglayici turer)', 'OK',
    pg_temp.ekip_ekle(pg_temp.fx('ajans_uyesi'), pg_temp.fx('ajans_ekip'), v_id, NULL));
  DELETE FROM public.organization_talent_records WHERE id = v_id;
END $$;

-- ================================================================ RFP DAVETI
DO $$ DECLARE v text; v_rfp uuid; n int; BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('kurum_uyesi'));
  BEGIN
    v_rfp := public.rfp_create(pg_temp.fx('kurum_org'), pg_temp.fx('kurum_etkinlik'), 'Guvenlik 12 test talebi', NULL, NULL);
  EXCEPTION WHEN OTHERS THEN
    PERFORM pg_temp.kimlik(NULL);
    RAISE EXCEPTION 'RFP kurulamadi: %', SQLERRM;
  END;
  PERFORM pg_temp.kimlik(NULL);

  INSERT INTO sonuc VALUES (38, 'rfp: kurum -> yayindaki ajans', 'OK',
    pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_invite(%L, %L)', v_rfp, pg_temp.fx('yayin_ajans'))));
  INSERT INTO sonuc VALUES (39, 'rfp: kurum -> yayinda olmayan, iliskisiz ajans', 'P0002',
    pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_invite(%L, %L)', v_rfp, pg_temp.fx('gizli_ajans'))));
  SELECT count(*) INTO n FROM public.rfp_invites WHERE rfp_id = v_rfp AND provider_id = pg_temp.fx('gizli_ajans');
  INSERT INTO sonuc VALUES (40, 'rfp: yayinda olmayan ajansa davet satiri yok', '0', n::text);
  INSERT INTO sonuc VALUES (41, 'rfp: denemeden sonra ajans kuruma gorunmez', '--',
    pg_temp.gorur(pg_temp.fx('kurum_uyesi'), pg_temp.fx('gizli_ajans')));
  INSERT INTO sonuc VALUES (42, 'rfp: yayindaki profesyonel (ajans degil) - eski kural', '22023',
    pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_invite(%L, %L)', v_rfp, pg_temp.fx('yayindaki'))));
  INSERT INTO sonuc VALUES (43, 'rfp: yayinda olmayan profesyonel - turu sizmaz', 'P0002',
    pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_invite(%L, %L)', v_rfp, pg_temp.fx('hedef'))));
END $$;

-- ================================================================ EK HIZMETLER
DO $$ DECLARE v_sorgu text; BEGIN
  v_sorgu := 'SELECT count(*)::text FROM public.service_addons WHERE title LIKE ''guv12 %%'' AND profile_id = %L';
  INSERT INTO sonuc VALUES (44, 'ek hizmet: girissiz, yayindaki profil (yalniz etkin)', '1',
    pg_temp.sayi(NULL, format(v_sorgu, pg_temp.fx('yayindaki'))));
  INSERT INTO sonuc VALUES (45, 'ek hizmet: girissiz / iliskisiz musteri, yayinda olmayan profil', '0 / 0',
    pg_temp.sayi(NULL, format(v_sorgu, pg_temp.fx('hedef'))) || ' / ' ||
    pg_temp.sayi(pg_temp.fx('musteri'), format(v_sorgu, pg_temp.fx('hedef'))));
  INSERT INTO sonuc VALUES (46, 'ek hizmet: sahibi (pasif dahil) / yayinda olmayan sahibi / yonetici', '2 / 1 / 1',
    pg_temp.sayi(pg_temp.fx('yayindaki'), format(v_sorgu, pg_temp.fx('yayindaki'))) || ' / ' ||
    pg_temp.sayi(pg_temp.fx('hedef'), format(v_sorgu, pg_temp.fx('hedef'))) || ' / ' ||
    pg_temp.sayi(pg_temp.fx('admin'), format(v_sorgu, pg_temp.fx('hedef'))));
  INSERT INTO sonuc VALUES (47, 'ek hizmet: yayinda olmayan sahibi kendi satirini gunceller', '1',
    pg_temp.sayi(pg_temp.fx('hedef'), format(
      'WITH g AS (UPDATE public.service_addons SET title = ''guv12 etkin (yeni)'' WHERE id = %L RETURNING 1) SELECT count(*)::text FROM g',
      pg_temp.fx('hedef_ek'))));
END $$;

-- ================================================================ ESKI UYELIK TABLOSU
DO $$ BEGIN
  INSERT INTO sonuc VALUES (48, 'eski uyelik tablosu: girissiz / uye / yonetici', '0 / 0 / 1',
    pg_temp.sayi(NULL, 'SELECT count(*)::text FROM public.agency_members') || ' / ' ||
    pg_temp.sayi(pg_temp.fx('musteri'), 'SELECT count(*)::text FROM public.agency_members') || ' / ' ||
    pg_temp.sayi(pg_temp.fx('admin'), format(
      'SELECT count(*)::text FROM public.agency_members WHERE agency_id = %L', pg_temp.fx('ajans'))));
END $$;

-- ================================================================ ROL
-- Yayinda ISARETLI ama saglayici olmayan profil (veri tutarsizligi senaryosu):
-- yayin isareti tek basina yetmez, hedef profesyonel / ajans olmali.
DO $$ BEGIN
  UPDATE public.profiles SET is_published = true WHERE id = pg_temp.fx('musteri2');
  INSERT INTO sonuc VALUES (49, 'rol: yayinda isaretli musteri profiliyle sohbet',
    'true / 42501',
    (SELECT p.is_published::text FROM public.profiles p WHERE p.id = pg_temp.fx('musteri2')) || ' / ' ||
    pg_temp.sohbet_ac(pg_temp.fx('musteri'), pg_temp.fx('musteri'), pg_temp.fx('musteri2')));
  INSERT INTO sonuc VALUES (50, 'rol: yayinda isaretli musteri profili alici', '42501',
    pg_temp.alici_ekle(pg_temp.fx('musteri'), pg_temp.fx('talep'), ARRAY[pg_temp.fx('musteri2')]));
  UPDATE public.profiles SET is_published = false WHERE id = pg_temp.fx('musteri2');
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '50 GECTI / 50',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
