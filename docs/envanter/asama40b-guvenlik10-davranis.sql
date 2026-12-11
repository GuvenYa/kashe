-- =============================================================================
-- ASAMA 40b - Guvenlik 10 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu: yayindaki, testteki bakanlarla (Kaan Erol, Lumen, Anadolu Ilac) hicbir
-- iliskisi olmayan bir profesyonel ("hedef") secilir, islem icinde yayindan cikarilir. Once kimseye gorunmedigi kanitlanir; sonra
-- iliskiler (sistem olarak) birer birer eklenir, ilgili kisiye gorundugu
-- kanitlanir, iliski geri alinir.
--
-- Gorunurluk dort yerde birden olculur; sonuc dort harflik koddur:
--   1. providers  2. profiles  3. professional_profiles  4. v_providers_public
--   G = satir okunuyor, - = okunmuyor.  "GGGG" hepsi acik, "----" hepsi kapali.
-- Sonuc tablosunda hepsi GECTI olmali (34 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_guv10_saglayici_iliskili(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Guvenlik 10 gocu uygulanmamis';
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

-- Bakan (NULL = girissiz) hedefi dort yerde okuyabiliyor mu? Ornek: 'GGGG', '----'
CREATE FUNCTION pg_temp.gorur(p_bakan uuid, p_hedef uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  a int; b int; c int; d int;
BEGIN
  IF p_bakan IS NULL THEN
    PERFORM pg_temp.anonim();
  ELSE
    PERFORM pg_temp.kimlik(p_bakan);
  END IF;
  SELECT count(*) INTO a FROM public.providers WHERE id = p_hedef;
  SELECT count(*) INTO b FROM public.profiles WHERE id = p_hedef;
  SELECT count(*) INTO c FROM public.professional_profiles WHERE provider_id = p_hedef;
  SELECT count(*) INTO d FROM public.v_providers_public WHERE id = p_hedef;
  PERFORM pg_temp.kimlik(NULL);
  RETURN CASE WHEN a > 0 THEN 'G' ELSE '-' END || CASE WHEN b > 0 THEN 'G' ELSE '-' END
      || CASE WHEN c > 0 THEN 'G' ELSE '-' END || CASE WHEN d > 0 THEN 'G' ELSE '-' END;
END $f$;

-- ---------------------------------------------------------------- fikstur
-- Kaan Erol (40002, musteri), Lumen ajansi (20002) ve yonetici uyesi 10112,
-- Anadolu Ilac (30003) ve uyesi Deniz Erol (31003), yonetici 090001.
DO $$
DECLARE
  v_kisi uuid[];  -- testteki bakanlar + uyesi olduklari kuruluslarin profil / sahip kimlikleri
  v_org  uuid[];  -- bakanlarin (herhangi bir durumda) uyesi oldugu kuruluslar
BEGIN
  INSERT INTO fx VALUES ('musteri', '5a4e0000-0000-4000-8000-000000040002', NULL),
                        ('ajans', '5a4e0000-0000-4000-8000-000000020002', NULL),
                        ('ajans_uyesi', '5a4e0000-0000-4000-8000-000000010112', NULL),
                        ('kurum', '5a4e0000-0000-4000-8000-000000030003', NULL),
                        ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003', NULL),
                        ('admin', '5a4e0000-0000-4000-8000-000000090001', NULL);
  INSERT INTO fx SELECT 'ajans_org', o.id, NULL FROM public.organizations o WHERE o.legacy_profile_id = pg_temp.fx('ajans');
  INSERT INTO fx SELECT 'kurum_org', o.id, NULL FROM public.organizations o WHERE o.legacy_profile_id = pg_temp.fx('kurum');
  IF (SELECT count(*) FROM fx WHERE ad IN ('ajans_org', 'kurum_org')) <> 2 THEN
    RAISE EXCEPTION 'Lumen / Anadolu Ilac kurulusu bulunamadi';
  END IF;

  -- Bakanlarin kurulus ve kimlik kumesi (hedef bunlarin hicbiriyle iliskili olmamali)
  SELECT COALESCE(array_agg(DISTINCT om.organization_id), '{}') INTO v_org
    FROM public.organization_memberships om
   WHERE om.user_id IN (pg_temp.fx('musteri'), pg_temp.fx('ajans'), pg_temp.fx('ajans_uyesi'),
                        pg_temp.fx('kurum'), pg_temp.fx('kurum_uyesi'));
  v_org := v_org || ARRAY[pg_temp.fx('ajans_org'), pg_temp.fx('kurum_org')];
  SELECT array_agg(DISTINCT k.x) INTO v_kisi
    FROM (
      SELECT unnest(ARRAY[pg_temp.fx('musteri'), pg_temp.fx('ajans'), pg_temp.fx('ajans_uyesi'),
                          pg_temp.fx('kurum'), pg_temp.fx('kurum_uyesi')]) AS x
      UNION ALL
      SELECT o.legacy_profile_id FROM public.organizations o WHERE o.id = ANY (v_org) AND o.legacy_profile_id IS NOT NULL
      UNION ALL
      SELECT o.owner_user_id FROM public.organizations o WHERE o.id = ANY (v_org) AND o.owner_user_id IS NOT NULL
    ) k;

  -- hedef: yayinda bir profesyonel; kamu iliskisi (ilan, yazdigi yorum), kurulusu / daveti, teklif dosyasi yok ve
  -- testteki bakanlarla hicbir iliskisi yok (baskalariyla olan gecmisi engel degil)
  INSERT INTO fx
  SELECT 'hedef', x.id, NULL
    FROM public.profiles x
    JOIN public.providers pr ON pr.id = x.id
    JOIN public.professional_profiles pp ON pp.provider_id = x.id
   WHERE x.id::text LIKE '5a4e%' AND x.role = 'professional' AND pr.is_published AND NOT x.is_admin
     AND x.id <> ALL (v_kisi)
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = x.id)
     AND NOT EXISTS (SELECT 1 FROM public.organization_invitations oi WHERE oi.invited_user_id = x.id)
     AND NOT EXISTS (SELECT 1 FROM public.listings l WHERE l.creator_id = x.id OR l.created_by = x.id)
     AND NOT EXISTS (SELECT 1 FROM public.reviews rv WHERE rv.customer_id = x.id OR rv.created_by = x.id)
     AND NOT EXISTS (SELECT 1 FROM public.proposals p WHERE p.seller_provider_id = x.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversations c WHERE c.customer_id = x.id)
     AND NOT EXISTS (SELECT 1 FROM public.favorites f WHERE f.provider_id = x.id AND f.user_id = ANY (v_kisi))
     AND NOT EXISTS (SELECT 1 FROM public.conversations c WHERE c.professional_id = x.id AND c.customer_id = ANY (v_kisi))
     AND NOT EXISTS (SELECT 1 FROM public.conversation_assignees ca JOIN public.conversations c ON c.id = ca.conversation_id
                      WHERE ca.professional_id = x.id AND (c.customer_id = ANY (v_kisi) OR c.professional_id = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.messages m JOIN public.conversations c ON c.id = m.conversation_id
                      WHERE m.sender_id = x.id AND (c.customer_id = ANY (v_kisi) OR c.professional_id = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.bookings b
                      WHERE (b.professional_id = x.id OR b.seller_provider_id = x.id)
                        AND (b.customer_id = ANY (v_kisi) OR b.buyer_organization_id = ANY (v_org)))
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r JOIN public.quote_requests q ON q.id = r.request_id
                      WHERE r.professional_id = x.id AND (q.customer_id = ANY (v_kisi) OR q.created_by = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.applications a JOIN public.listings l ON l.id = a.listing_id
                      WHERE a.applicant_id = x.id AND (l.creator_id = ANY (v_kisi) OR l.created_by = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.listing_invitations i JOIN public.listings l ON l.id = i.listing_id
                      WHERE i.professional_id = x.id
                        AND (i.inviter_id = ANY (v_kisi) OR l.creator_id = ANY (v_kisi) OR l.created_by = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.crew_members cm JOIN public.crews c ON c.id = cm.crew_id
                       LEFT JOIN public.events e ON e.id = c.event_id
                      WHERE cm.provider_id = x.id
                        AND (c.organization_id = ANY (v_org) OR e.organization_id = ANY (v_org) OR e.owner_user_id = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.match_candidates mc JOIN public.match_runs r ON r.id = mc.match_run_id
                       JOIN public.events e ON e.id = r.event_id
                      WHERE mc.provider_id = x.id AND (e.organization_id = ANY (v_org) OR e.owner_user_id = ANY (v_kisi)))
     AND NOT EXISTS (SELECT 1 FROM public.rfp_invites ri JOIN public.rfps r ON r.id = ri.rfp_id
                      WHERE ri.provider_id = x.id AND r.organization_id = ANY (v_org))
     AND NOT EXISTS (SELECT 1 FROM public.talents ta JOIN public.organization_talent_records t ON t.talent_id = ta.id
                      WHERE ta.user_id = x.id AND t.organization_id = ANY (v_org))
     AND NOT EXISTS (SELECT 1 FROM public.reviews rv
                      WHERE (rv.professional_id = x.id OR rv.provider_id = x.id)
                        AND (rv.customer_id = ANY (v_kisi) OR rv.created_by = ANY (v_kisi)))
   ORDER BY x.id LIMIT 1;
  IF pg_temp.fx('hedef') IS NULL THEN
    RAISE EXCEPTION 'hedef bulunamadi: bakanlarla iliskisi olmayan yayindaki profesyonel yok';
  END IF;

  -- yabanci: kurulusu olmayan, hicbir yerde alici / talep sahibi / etkinlik sahibi olmamis baska bir profesyonel
  -- (kimlik kumesi yalniz kendisi; hedefle alici tarafindan bir iliskisi olamaz)
  INSERT INTO fx
  SELECT 'yabanci', y.id, NULL
    FROM public.profiles y
   WHERE y.id::text LIKE '5a4e%' AND y.role = 'professional' AND NOT y.is_admin
     AND y.id <> pg_temp.fx('hedef') AND y.id <> ALL (v_kisi)
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.organization_invitations oi WHERE oi.invited_user_id = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.organizations o WHERE o.owner_user_id = y.id OR o.legacy_profile_id = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.listings l WHERE l.creator_id = y.id OR l.created_by = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.events e WHERE e.owner_user_id = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversations c WHERE c.customer_id = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.customer_id = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.quote_requests q WHERE q.customer_id = y.id OR q.created_by = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.reviews rv WHERE rv.customer_id = y.id OR rv.created_by = y.id)
     AND NOT EXISTS (SELECT 1 FROM public.proposals p WHERE p.buyer_user_id = y.id)
   ORDER BY y.id LIMIT 1;
  IF pg_temp.fx('yabanci') IS NULL THEN
    RAISE EXCEPTION 'yabanci bulunamadi: kurulussuz, alici tarafinda hic yer almamis profesyonel yok';
  END IF;

  -- baska bir yayindaki profesyonel (degismeyen davranis icin)
  INSERT INTO fx
  SELECT 'yayindaki', pr.id, NULL FROM public.providers pr JOIN public.professional_profiles pp ON pp.provider_id = pr.id
   WHERE pr.is_published AND pr.id NOT IN (pg_temp.fx('hedef'), pg_temp.fx('yabanci')) ORDER BY pr.id LIMIT 1;

  INSERT INTO fx SELECT 'kategori', NULL, (SELECT id::text FROM public.service_categories ORDER BY id LIMIT 1);
  INSERT INTO fx SELECT 'rol', NULL, (SELECT id::text FROM public.service_roles ORDER BY id LIMIT 1);
END $$;

-- T1 yayindayken: girissiz herkes gorur (degismeyen davranis)
DO $$ BEGIN
  INSERT INTO sonuc VALUES (1, 'yayindaki hedef, girissiz', 'GGGG', pg_temp.gorur(NULL, pg_temp.fx('hedef')));
END $$;

-- hedef yayindan cikar (sistem olarak; sahibi "yayindan kaldir" demis gibi)
UPDATE public.providers SET is_published = false WHERE id = pg_temp.fx('hedef');

-- T2 ayna: profiles.is_published da kapandi
DO $$ BEGIN
  INSERT INTO sonuc VALUES (2, 'ayna: profiles.is_published', 'false',
    (SELECT p.is_published::text FROM public.profiles p WHERE p.id = pg_temp.fx('hedef')));
END $$;

-- T3 - T6 yabancilar gormez
DO $$ BEGIN
  INSERT INTO sonuc VALUES (3, 'yayinda degil, girissiz', '----', pg_temp.gorur(NULL, pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (4, 'yayinda degil, yabanci profesyonel', '----', pg_temp.gorur(pg_temp.fx('yabanci'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (5, 'yayinda degil, iliskisiz musteri', '----', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (6, 'yayinda degil, iliskisiz ajans uyesi', '----', pg_temp.gorur(pg_temp.fx('ajans_uyesi'), pg_temp.fx('hedef')));
END $$;

-- T7 - T8 sahibi ve yonetici gorur
DO $$ BEGIN
  INSERT INTO sonuc VALUES (7, 'yayinda degil, sahibi', 'GGGG', pg_temp.gorur(pg_temp.fx('hedef'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (8, 'yayinda degil, yonetici', 'GGGG', pg_temp.gorur(pg_temp.fx('admin'), pg_temp.fx('hedef')));
END $$;

-- T9 baska yayindaki profil girissize acik kalir
DO $$ BEGIN
  INSERT INTO sonuc VALUES (9, 'baska yayindaki profil, girissiz', 'GGGG', pg_temp.gorur(NULL, pg_temp.fx('yayindaki')));
END $$;

-- T10 girissiz: providers'ta yayinda olmayan HICBIR satir okunmaz
DO $$ DECLARE n int; BEGIN
  PERFORM pg_temp.anonim();
  SELECT count(*) INTO n FROM public.providers WHERE NOT is_published;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (10, 'girissiz: yayinda olmayan providers satiri', '0', n::text);
END $$;

-- T11 girissiz: professional_profiles / organization_profiles yalniz yayindakiler
DO $$ DECLARE n1 int; n2 int; b1 int; b2 int; BEGIN
  SELECT count(*) INTO b1 FROM public.professional_profiles pp JOIN public.providers pr ON pr.id = pp.provider_id WHERE pr.is_published;
  SELECT count(*) INTO b2 FROM public.organization_profiles op JOIN public.providers pr ON pr.id = op.provider_id WHERE pr.is_published;
  PERFORM pg_temp.anonim();
  SELECT count(*) INTO n1 FROM public.professional_profiles;
  SELECT count(*) INTO n2 FROM public.organization_profiles;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (11, 'girissiz: alt tablolar yalniz yayindakiler', b1 || '/' || b2, n1 || '/' || n2);
END $$;

-- T12 girissiz: profiles'ta yayinda olmayan profesyonel / ajans satiri yalniz
-- kamu iliskisi (yayindaki ilanin sahibi, yorum yazari) varsa okunur
DO $$ DECLARE n int; b int; BEGIN
  SELECT count(*) INTO b FROM public.profiles x
   WHERE x.role IN ('professional', 'agency') AND NOT x.is_published
     AND (EXISTS (SELECT 1 FROM public.listings l WHERE l.creator_id = x.id AND l.status IN ('published', 'filled', 'closed'))
          OR EXISTS (SELECT 1 FROM public.reviews r WHERE r.customer_id = x.id OR r.created_by = x.id));
  PERFORM pg_temp.anonim();
  SELECT count(*) INTO n FROM public.profiles x WHERE x.role IN ('professional', 'agency') AND NOT x.is_published;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (12, 'girissiz: yayinda olmayan profiles satirlari', b::text, n::text);
END $$;

-- T13 - T14 sohbet: musteri karsi tarafi gorur, yabanci gormez
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.conversations (customer_id, professional_id, request_type)
  VALUES (pg_temp.fx('musteri'), pg_temp.fx('hedef'), 'quote') RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (13, 'sohbet: musteri saticiyi gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (14, 'sohbet varken yabanci', '----', pg_temp.gorur(pg_temp.fx('yabanci'), pg_temp.fx('hedef')));
  DELETE FROM public.conversations WHERE id = v_id;
  INSERT INTO sonuc VALUES (15, 'sohbet silinince musteri', '----', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (13, 'sohbet', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T16 atanan uye: musterinin ajansla sohbetine hedef atanmis
DO $$ DECLARE v_cv uuid; v_yeni boolean := false; BEGIN
  SELECT id INTO v_cv FROM public.conversations WHERE customer_id = pg_temp.fx('musteri') AND professional_id = pg_temp.fx('ajans');
  IF v_cv IS NULL THEN
    INSERT INTO public.conversations (customer_id, professional_id, request_type)
    VALUES (pg_temp.fx('musteri'), pg_temp.fx('ajans'), 'quote') RETURNING id INTO v_cv;
    v_yeni := true;
  END IF;
  INSERT INTO public.conversation_assignees (conversation_id, professional_id) VALUES (v_cv, pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (16, 'sohbete atanan uye', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.conversation_assignees WHERE conversation_id = v_cv AND professional_id = pg_temp.fx('hedef');
  IF v_yeni THEN DELETE FROM public.conversations WHERE id = v_cv; END IF;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (16, 'sohbete atanan uye', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T17 mesaj yazari: musterinin ajansla sohbetinde hedef yazmis
DO $$ DECLARE v_cv uuid; v_id uuid; v_yeni boolean := false; BEGIN
  SELECT id INTO v_cv FROM public.conversations WHERE customer_id = pg_temp.fx('musteri') AND professional_id = pg_temp.fx('ajans');
  IF v_cv IS NULL THEN
    INSERT INTO public.conversations (customer_id, professional_id, request_type)
    VALUES (pg_temp.fx('musteri'), pg_temp.fx('ajans'), 'quote') RETURNING id INTO v_cv;
    v_yeni := true;
  END IF;
  INSERT INTO public.messages (conversation_id, sender_id, body) VALUES (v_cv, pg_temp.fx('hedef'), 'Test') RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (17, 'mesaj yazari', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.messages WHERE id = v_id;
  IF v_yeni THEN DELETE FROM public.conversations WHERE id = v_cv; END IF;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (17, 'mesaj yazari', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T18 rezervasyon: musteri saticiyi gorur
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.bookings (customer_id, seller_provider_id, proposal_version_id, total_amount, status, event_date)
  SELECT pg_temp.fx('musteri'), pg_temp.fx('hedef'), pv.id, 1000, 'confirmed', current_date + 90
    FROM public.proposal_versions pv
   WHERE NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.proposal_version_id = pv.id)
   ORDER BY pv.id LIMIT 1
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RAISE EXCEPTION 'bos teklif surumu yok'; END IF;
  INSERT INTO sonuc VALUES (18, 'rezervasyon: musteri saticiyi gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.bookings WHERE id = v_id;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (18, 'rezervasyon: musteri saticiyi gorur', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T19 rezervasyon: alici kurum, kurum uyesi saticiyi gorur
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.bookings (customer_id, seller_provider_id, buyer_organization_id, proposal_version_id, total_amount, status, event_date)
  SELECT pg_temp.fx('kurum'), pg_temp.fx('hedef'), pg_temp.fx('kurum_org'), pv.id, 1000, 'confirmed', current_date + 91
    FROM public.proposal_versions pv
   WHERE NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.proposal_version_id = pv.id)
   ORDER BY pv.id LIMIT 1
  RETURNING id INTO v_id;
  IF v_id IS NULL THEN RAISE EXCEPTION 'bos teklif surumu yok'; END IF;
  INSERT INTO sonuc VALUES (19, 'rezervasyon: alici kurum uyesi', 'GGGG', pg_temp.gorur(pg_temp.fx('kurum_uyesi'), pg_temp.fx('hedef')));
  DELETE FROM public.bookings WHERE id = v_id;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (19, 'rezervasyon: alici kurum uyesi', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T20 teklif talebi: talep sahibi, gonderdigi profesyoneli gorur
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.quote_requests (customer_id, category_id, recipient_count)
  VALUES (pg_temp.fx('musteri'), (SELECT metin::int FROM fx WHERE ad = 'kategori'), 1) RETURNING id INTO v_id;
  INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (v_id, pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (20, 'teklif talebi alicisi', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.quote_request_recipients WHERE request_id = v_id;
  DELETE FROM public.quote_requests WHERE id = v_id;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (20, 'teklif talebi alicisi', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T21 ilan: ilan sahibi basvurani gorur (ilan iptal: kamu dali devrede degil)
DO $$ DECLARE v_l uuid; BEGIN
  INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
  VALUES (pg_temp.fx('musteri'), pg_temp.fx('musteri'), (SELECT metin::int FROM fx WHERE ad = 'kategori'), 'Test ilan', 'Test aciklama', 'cancelled')
  RETURNING id INTO v_l;
  INSERT INTO public.applications (listing_id, applicant_id, cover_message)
  VALUES (v_l, pg_temp.fx('hedef'), 'Test basvuru mesaji, yirmi karakterden uzun');
  INSERT INTO sonuc VALUES (21, 'ilan sahibi basvurani gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.applications WHERE listing_id = v_l;
  DELETE FROM public.listings WHERE id = v_l;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (21, 'ilan sahibi basvurani gorur', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T22 ilan daveti: davet eden, davet ettigi profesyoneli gorur
DO $$ DECLARE v_l uuid; BEGIN
  INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
  VALUES (pg_temp.fx('musteri'), pg_temp.fx('musteri'), (SELECT metin::int FROM fx WHERE ad = 'kategori'), 'Test ilan', 'Test aciklama', 'cancelled')
  RETURNING id INTO v_l;
  INSERT INTO public.listing_invitations (listing_id, inviter_id, professional_id) VALUES (v_l, pg_temp.fx('musteri'), pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (22, 'ilan sahibi davet ettigini gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.listing_invitations WHERE listing_id = v_l;
  DELETE FROM public.listings WHERE id = v_l;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (22, 'ilan sahibi davet ettigini gorur', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T23 ilan: hedef ilan sahibi (iptal ilan), basvuran yabanci profesyonel onu gorur
DO $$ DECLARE v_l uuid; BEGIN
  INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
  VALUES (pg_temp.fx('hedef'), pg_temp.fx('hedef'), (SELECT metin::int FROM fx WHERE ad = 'kategori'), 'Test ilan', 'Test aciklama', 'cancelled')
  RETURNING id INTO v_l;
  INSERT INTO public.applications (listing_id, applicant_id, cover_message)
  VALUES (v_l, pg_temp.fx('yabanci'), 'Test basvuru mesaji, yirmi karakterden uzun');
  INSERT INTO sonuc VALUES (23, 'basvuran, ilan sahibini gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('yabanci'), pg_temp.fx('hedef')));
  DELETE FROM public.applications WHERE listing_id = v_l;
  DELETE FROM public.listings WHERE id = v_l;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (23, 'basvuran, ilan sahibini gorur', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T24 - T25 teklif dosyasi: gonderilmis teklifin alicisi saticiyi gorur; taslakta gormez
-- (teklif satiri normalde yalniz proposal_create ile acilir; iliski dalini tek
-- basina sinamak icin tablo tetikleyicileri bu islem icinde gecici kapatilir)
ALTER TABLE public.proposals DISABLE TRIGGER USER;
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.proposals (seller_organization_id, seller_provider_id, buyer_user_id, title, status)
  VALUES (pg_temp.fx('ajans_org'), pg_temp.fx('hedef'), pg_temp.fx('musteri'), 'Test teklif', 'draft') RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (24, 'taslak teklifin alicisi', '----', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  UPDATE public.proposals SET status = 'sent' WHERE id = v_id;
  INSERT INTO sonuc VALUES (25, 'gonderilmis teklifin alicisi', 'GGGG', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.proposals WHERE id = v_id;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (25, 'teklif dosyasi', 'GGGG', 'HATA ' || SQLERRM);
END $$;
ALTER TABLE public.proposals ENABLE TRIGGER USER;

-- T26 - T27 ekip ve aday: ajans uyesi, etkinliginin ekip uyesini / adayini gorur
DO $$ DECLARE v_e uuid; v_c uuid; v_r uuid; BEGIN
  INSERT INTO public.events (owner_user_id, organization_id, event_type, title)
  VALUES (pg_temp.fx('ajans'), pg_temp.fx('ajans_org'), (SELECT e.event_type FROM public.events e ORDER BY e.created_at LIMIT 1),
          'Guvenlik 10 test etkinligi') RETURNING id INTO v_e;
  INSERT INTO public.crews (event_id, organization_id) VALUES (v_e, pg_temp.fx('ajans_org')) RETURNING id INTO v_c;
  INSERT INTO public.crew_members (crew_id, role_id, provider_id)
  VALUES (v_c, (SELECT metin::int FROM fx WHERE ad = 'rol'), pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (26, 'ekip: ajans uyesi ekip uyesini gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('ajans_uyesi'), pg_temp.fx('hedef')));
  DELETE FROM public.crew_members WHERE crew_id = v_c;
  DELETE FROM public.crews WHERE id = v_c;

  INSERT INTO public.match_runs (event_id, algorithm_version) VALUES (v_e, 'test') RETURNING id INTO v_r;
  INSERT INTO public.match_candidates (match_run_id, provider_id, role_id, match_score, final_rank)
  VALUES (v_r, pg_temp.fx('hedef'), (SELECT metin::int FROM fx WHERE ad = 'rol'), 50, 1);
  INSERT INTO sonuc VALUES (27, 'aday: ajans uyesi adayi gorur', 'GGGG', pg_temp.gorur(pg_temp.fx('ajans_uyesi'), pg_temp.fx('hedef')));
  INSERT INTO sonuc VALUES (28, 'aday varken baska kurulusun uyesi', '----', pg_temp.gorur(pg_temp.fx('kurum_uyesi'), pg_temp.fx('hedef')));
  DELETE FROM public.match_candidates WHERE match_run_id = v_r;
  DELETE FROM public.match_runs WHERE id = v_r;
  DELETE FROM public.events WHERE id = v_e;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (26, 'ekip / aday', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T29 kurulus daveti: davet eden kurulusun uyesi, davet edileni gorur
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.organization_invitations (organization_id, invited_email, invited_user_id, invited_by_id)
  VALUES (pg_temp.fx('ajans_org'), 'guv10-test@example.invalid', pg_temp.fx('hedef'), pg_temp.fx('ajans_uyesi')) RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (29, 'kurulus daveti: davet edilen', 'GGGG', pg_temp.gorur(pg_temp.fx('ajans_uyesi'), pg_temp.fx('hedef')));
  DELETE FROM public.organization_invitations WHERE id = v_id;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (29, 'kurulus daveti: davet edilen', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T30 yetenek havuzu: ajansin havuz kaydina bagli hesap
DO $$ DECLARE v_id uuid; v_t uuid; BEGIN
  SELECT ta.id INTO v_t FROM public.talents ta WHERE ta.user_id = pg_temp.fx('hedef');
  IF v_t IS NULL THEN RAISE EXCEPTION 'hedefin talents satiri yok'; END IF;
  INSERT INTO public.organization_talent_records (organization_id, name, talent_id)
  VALUES (pg_temp.fx('ajans_org'), 'Guvenlik 10 test kaydi', v_t) RETURNING id INTO v_id;
  INSERT INTO sonuc VALUES (30, 'yetenek havuzu kaydi', 'GGGG', pg_temp.gorur(pg_temp.fx('ajans_uyesi'), pg_temp.fx('hedef')));
  DELETE FROM public.organization_talent_records WHERE id = v_id;
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (30, 'yetenek havuzu kaydi', 'GGGG', 'HATA ' || SQLERRM);
END $$;

-- T31 favori iliski SAYILMAZ (tek tarafli)
DO $$ BEGIN
  INSERT INTO public.favorites (user_id, professional_id, provider_id)
  VALUES (pg_temp.fx('musteri'), pg_temp.fx('hedef'), pg_temp.fx('hedef'));
  INSERT INTO sonuc VALUES (31, 'favori iliski sayilmaz', '----', pg_temp.gorur(pg_temp.fx('musteri'), pg_temp.fx('hedef')));
  DELETE FROM public.favorites WHERE user_id = pg_temp.fx('musteri') AND provider_id = pg_temp.fx('hedef');
EXCEPTION WHEN OTHERS THEN
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (31, 'favori iliski sayilmaz', '----', 'HATA ' || SQLERRM);
END $$;

-- T32 sahibi yayinda olmayan kaydini guncelleyebilir (okuyamazsa UPDATE 0 satir doner)
DO $$ DECLARE n int; v text; BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('hedef'));
  BEGIN
    UPDATE public.providers SET district = district WHERE id = pg_temp.fx('hedef');
    GET DIAGNOSTICS n = ROW_COUNT;
    v := n::text;
  EXCEPTION WHEN OTHERS THEN v := 'ENGEL ' || SQLERRM;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (32, 'sahibi kendi kaydini gunceller', '1', v);
END $$;

-- T33 yonetici yayinda olmayan kaydi guncelleyebilir (onay akisi)
DO $$ DECLARE n int; v text; BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  BEGIN
    UPDATE public.providers SET approved_at = approved_at WHERE id = pg_temp.fx('hedef');
    GET DIAGNOSTICS n = ROW_COUNT;
    v := n::text;
  EXCEPTION WHEN OTHERS THEN v := 'ENGEL ' || SQLERRM;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (33, 'yonetici kaydi gunceller', '1', v);
END $$;

-- T34 yeniden yayina girince herkese acilir
UPDATE public.providers SET is_published = true WHERE id = pg_temp.fx('hedef');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (34, 'yeniden yayinda, girissiz', 'GGGG', pg_temp.gorur(NULL, pg_temp.fx('hedef')));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '34 GECTI / 34',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
