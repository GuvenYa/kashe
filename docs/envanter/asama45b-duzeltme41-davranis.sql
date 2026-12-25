-- =============================================================================
-- ASAMA 45b - Duzeltme 41 DAVRANIS testi - YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu
--   Ilanlar kapali: musteri "m", kurum "k", profesyonel "p", yonetici "y".
--   Test ilanlari oturumsuz baglamda (kapi serbest) farkli durumlarda kurulur;
--   oturumlu hic kimsenin yeni ilan / basvuru / davet ekleyemedigi ve ilani
--   yeniden yayina alamadigi, zararsiz gecislerin (iptal, taslaga geri alma,
--   metin duzeltme, basvuruyu geri cekme) surdugu kanitlanir.
--   Ust sinir: musterinin talebine 50 alici eklenir, 51.'si reddedilir; sinir
--   talep basinadir; tek istekte 51 satir hic yazilmaz.
--   Gorunurluk: kamusal iliskisi yalniz KAPALI ilan olan musteri "g" girissize
--   ve iliskisiz profesyonele gorunmez; ilanina basvurmus profesyonel ve kendisi
--   gormeye devam eder; yorum yazari musteri herkese acik kalir.
--
-- Sonuc sutunu: 'OK', 'KAPALI' (Duzeltme 41 kapisi), 'BOS' (satir donmedi) ya da
-- SQLSTATE. Sonuc tablosunda hepsi GECTI olmali (29 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_duz41_ilanlar_kapali()') IS NULL
     OR to_regprocedure('public.fn_duz41_alici_ust_siniri()') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 41 gocu uygulanmamis';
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

-- Bakan (NULL = oturumsuz ustun baglam, 'anon' icin p_anonim) bir SQL calistirir:
-- 'OK', 'KAPALI' (kapi mesaji), 'BOS' (satir etkilenmedi) ya da SQLSTATE.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text, p_anonim boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text; n bigint;
BEGIN
  IF p_anonim THEN PERFORM pg_temp.anonim();
  ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql;
    GET DIAGNOSTICS n = ROW_COUNT;
    v := CASE WHEN n = 0 THEN 'BOS' ELSE 'OK' END;
  EXCEPTION WHEN OTHERS THEN
    v := CASE WHEN SQLERRM LIKE 'Ilanlar bolumu kapandi%' THEN 'KAPALI' ELSE SQLSTATE END;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Oturumsuz baglamda test ilani kurar (kapi serbest), kimligini fx'e yazar.
CREATE FUNCTION pg_temp.ilan_kur(p_ad text, p_sahip uuid, p_durum text) RETURNS void LANGUAGE plpgsql AS $f$
DECLARE v uuid;
BEGIN
  INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
  VALUES (p_sahip, p_sahip, (SELECT id FROM public.service_categories ORDER BY id LIMIT 1),
          'asama45b ' || p_ad, 'asama45b test ilani; islem sonunda geri alinir.',
          p_durum::public.listing_status)
  RETURNING id INTO v;
  INSERT INTO fx VALUES (p_ad, v);
END $f$;

-- ---------------------------------------------------------------- fikstur
DO $$
DECLARE
  v_talep uuid; v_talep2 uuid; v_talep3 uuid; v_bas uuid;
BEGIN
  INSERT INTO fx
  SELECT 'm', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'k', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'business' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'p', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'y', p.id FROM public.profiles p
   WHERE p.is_admin IS TRUE
   ORDER BY p.id LIMIT 1;
  IF (SELECT count(*) FROM fx) <> 4 THEN
    RAISE EXCEPTION 'fikstur eksik: % / 4', (SELECT count(*) FROM fx);
  END IF;

  -- m'nin farkli durumlarda ilanlari (oturumsuz baglam: kapi serbest).
  PERFORM pg_temp.ilan_kur('taslak', pg_temp.fx('m'), 'draft');
  PERFORM pg_temp.ilan_kur('kapali', pg_temp.fx('m'), 'closed');
  PERFORM pg_temp.ilan_kur('dolu', pg_temp.fx('m'), 'filled');
  PERFORM pg_temp.ilan_kur('iptal', pg_temp.fx('m'), 'cancelled');
  PERFORM pg_temp.ilan_kur('reddedilmis', pg_temp.fx('m'), 'rejected');
  PERFORM pg_temp.ilan_kur('bekleyen', pg_temp.fx('m'), 'pending_approval');
  PERFORM pg_temp.ilan_kur('yayinda', pg_temp.fx('m'), 'published');
  PERFORM pg_temp.ilan_kur('yayinda2', pg_temp.fx('m'), 'published');

  -- p'nin 'yayinda2' ilanina bekleyen basvurusu (geri cekme testi icin).
  INSERT INTO public.applications (listing_id, applicant_id, cover_message, status)
  VALUES (pg_temp.fx('yayinda2'), pg_temp.fx('p'), 'asama45b basvuru metni, islem sonunda geri alinir.', 'pending')
  RETURNING id INTO v_bas;
  INSERT INTO fx VALUES ('basvuru', v_bas);

  -- m'nin uc acik talebi (ust sinir testleri).
  INSERT INTO public.quote_requests (customer_id, category_id, status)
  VALUES (pg_temp.fx('m'), (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'active')
  RETURNING id INTO v_talep;
  INSERT INTO public.quote_requests (customer_id, category_id, status)
  VALUES (pg_temp.fx('m'), (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'active')
  RETURNING id INTO v_talep2;
  INSERT INTO public.quote_requests (customer_id, category_id, status)
  VALUES (pg_temp.fx('m'), (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'active')
  RETURNING id INTO v_talep3;
  INSERT INTO fx VALUES ('talep', v_talep), ('talep2', v_talep2), ('talep3', v_talep3);

  IF (SELECT count(*) FROM public.profiles
       WHERE id::text LIKE '5a4e%' AND role = 'professional') < 52 THEN
    RAISE EXCEPTION 'ust sinir testi icin en az 52 profesyonel gerekir';
  END IF;

  -- Gorunurluk: yorumu olmayan musteri "g" (kamusal iliskisi yalniz ilan olabilir);
  -- "x" g ile hicbir iliskisi olmayan, "b" g'nin ilanina basvuracak profesyonel.
  INSERT INTO fx
  SELECT 'g', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
     AND p.is_published IS NOT TRUE
     AND p.id <> pg_temp.fx('m')
     AND NOT EXISTS (SELECT 1 FROM public.reviews r WHERE r.customer_id = p.id OR r.created_by = p.id)
   ORDER BY p.id LIMIT 1;
  IF pg_temp.fx('g') IS NULL THEN
    RAISE EXCEPTION 'fikstur eksik: yorumu olmayan musteri (g) bulunamadi';
  END IF;
  INSERT INTO fx
  SELECT CASE row_number() OVER (ORDER BY p.id) WHEN 1 THEN 'x' ELSE 'b' END, p.id
    FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_admin IS NOT TRUE
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.customer_id = pg_temp.fx('g') AND c.professional_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversation_assignees ca
                       JOIN public.conversations c ON c.id = ca.conversation_id
                      WHERE c.customer_id = pg_temp.fx('g') AND ca.professional_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.bookings bk
                      WHERE bk.customer_id = pg_temp.fx('g')
                        AND (bk.professional_id = p.id OR bk.seller_provider_id = p.id))
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                       JOIN public.quote_requests q ON q.id = r.request_id
                      WHERE (q.customer_id = pg_temp.fx('g') OR q.created_by = pg_temp.fx('g'))
                        AND r.professional_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.applications a
                       JOIN public.listings l ON l.id = a.listing_id
                      WHERE (l.creator_id = pg_temp.fx('g') OR l.created_by = pg_temp.fx('g'))
                        AND a.applicant_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.listing_invitations i
                       JOIN public.listings l ON l.id = i.listing_id
                      WHERE (i.inviter_id = pg_temp.fx('g') OR l.creator_id = pg_temp.fx('g'))
                        AND i.professional_id = p.id)
   ORDER BY p.id LIMIT 2;
  IF pg_temp.fx('x') IS NULL OR pg_temp.fx('b') IS NULL THEN
    RAISE EXCEPTION 'fikstur eksik: g ile iliskisiz iki profesyonel bulunamadi';
  END IF;
  PERFORM pg_temp.ilan_kur('g_kapali', pg_temp.fx('g'), 'closed');

  -- Yorum yazari bir musteri (herkese acik kalan iliski).
  INSERT INTO fx
  SELECT 'yorumcu', r.customer_id FROM public.reviews r
    JOIN public.profiles p ON p.id = r.customer_id
   WHERE p.role = 'client' AND p.is_published IS NOT TRUE
   ORDER BY r.customer_id LIMIT 1;
  IF pg_temp.fx('yorumcu') IS NULL THEN
    RAISE EXCEPTION 'fikstur eksik: yorum yazari musteri bulunamadi';
  END IF;
END $$;

-- Alici adaylari: sirali profesyoneller (1..n).
CREATE TEMP TABLE aday ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY p.id) AS sira, p.id
  FROM public.profiles p
 WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional';
GRANT ALL ON aday TO anon, authenticated;

-- Teklif talebi alicilari: Guvenlik 12'den beri alici yalniz YAYINDAKI (ya da talep
-- sahibiyle iliskili) saglayici olabilir; ust sinir testleri yayindakilerle kurulur.
CREATE TEMP TABLE alici_aday ON COMMIT DROP AS
SELECT row_number() OVER (ORDER BY p.id) AS sira, p.id
  FROM public.profiles p
 WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_published;
GRANT ALL ON alici_aday TO anon, authenticated;

-- ================================================================ ILANLAR
INSERT INTO sonuc VALUES
(1, 'musteri yeni ilan (taslak) ekleyemez', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
      VALUES (%L, %L, (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'asama45b yeni', 'asama45b yeni ilan denemesi metni.', 'draft')$q$,
   pg_temp.fx('m'), pg_temp.fx('m')))),
(2, 'musteri yeni ilani onaya gonderilmis olarak da ekleyemez', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
      VALUES (%L, %L, (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'asama45b yeni', 'asama45b yeni ilan denemesi metni.', 'pending_approval')$q$,
   pg_temp.fx('m'), pg_temp.fx('m')))),
(3, 'kurum yeni ilan ekleyemez', 'KAPALI',
 pg_temp.dene(pg_temp.fx('k'), format(
   $q$INSERT INTO public.listings (creator_id, created_by, category_id, title, description, status)
      VALUES (%L, %L, (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'asama45b kurum', 'asama45b kurum ilani denemesi metni.', 'draft')$q$,
   pg_temp.fx('k'), pg_temp.fx('k')))),
(4, 'girissiz ilan ekleyemez (yetki yok)', '42501',
 pg_temp.dene(NULL, format(
   $q$INSERT INTO public.listings (creator_id, category_id, title, description)
      VALUES (%L, (SELECT id FROM public.service_categories ORDER BY id LIMIT 1), 'asama45b anonim', 'asama45b girissiz deneme metni.')$q$,
   pg_temp.fx('m')), true)),
(5, 'sahip taslagi onaya gonderemez', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET status = 'pending_approval' WHERE id = %L$q$, pg_temp.fx('taslak')))),
(6, 'sahip reddedilmis ilani yeniden onaya gonderemez', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET status = 'pending_approval' WHERE id = %L$q$, pg_temp.fx('reddedilmis')))),
(7, 'sahip kapali ilani yayina alamaz', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET status = 'published' WHERE id = %L$q$, pg_temp.fx('kapali')))),
(8, 'sahip dolu ilani yeniden acamaz', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET status = 'published' WHERE id = %L$q$, pg_temp.fx('dolu')))),
(9, 'yonetici bekleyen ilani onaylayamaz (yayina alamaz)', 'KAPALI',
 pg_temp.dene(pg_temp.fx('y'), format(
   $q$UPDATE public.listings SET status = 'published' WHERE id = %L$q$, pg_temp.fx('bekleyen')))),
(10, 'yonetici kapali ilani yayina alamaz', 'KAPALI',
 pg_temp.dene(pg_temp.fx('y'), format(
   $q$UPDATE public.listings SET status = 'published' WHERE id = %L$q$, pg_temp.fx('kapali')))),
(11, 'sahip iptal edilmis ilani taslaga geri alabilir (zararsiz gecis)', 'OK',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET status = 'draft' WHERE id = %L$q$, pg_temp.fx('iptal')))),
(12, 'sahip taslagi iptal edebilir', 'OK',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET status = 'cancelled' WHERE id = %L$q$, pg_temp.fx('taslak')))),
(13, 'sahip kapali ilanin metnini duzeltebilir (durum degismez)', 'OK',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$UPDATE public.listings SET title = 'asama45b kapali (duzeltildi)' WHERE id = %L$q$, pg_temp.fx('kapali')))),
(14, 'oturumsuz baglam (goc, servis) ilan durumunu degistirebilir', 'OK',
 pg_temp.dene(NULL, format(
   $q$UPDATE public.listings SET status = 'closed' WHERE id = %L$q$, pg_temp.fx('yayinda'))));

-- ================================================================ BASVURU / DAVET
-- 'yayinda2' ilani oturumsuz baglamda yayinda tutuluyor: politika kosulu (ilan
-- yayinda) saglansa bile kapi reddetmeli.
INSERT INTO sonuc VALUES
(15, 'profesyonel yayindaki ilana basvuramaz', 'KAPALI',
 pg_temp.dene((SELECT id FROM aday WHERE sira = 2), format(
   $q$INSERT INTO public.applications (listing_id, applicant_id, cover_message)
      VALUES (%L, %L, 'asama45b basvuru denemesi metni.')$q$,
   pg_temp.fx('yayinda2'), (SELECT id FROM aday WHERE sira = 2)))),
(16, 'sahip profesyoneli yayindaki ilanina davet edemez', 'KAPALI',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.listing_invitations (listing_id, inviter_id, professional_id)
      VALUES (%L, %L, %L)$q$,
   pg_temp.fx('yayinda2'), pg_temp.fx('m'), pg_temp.fx('p')))),
(17, 'basvuran bekleyen basvurusunu geri cekebilir (degismedi)', 'OK',
 pg_temp.dene(pg_temp.fx('p'), format(
   $q$UPDATE public.applications SET status = 'withdrawn' WHERE id = %L$q$, pg_temp.fx('basvuru')))),
(18, 'girissiz yayindaki test ilanini gorur (okuma politikasi degismedi)', 'OK',
 pg_temp.dene(NULL, format(
   $q$SELECT 1 FROM public.listings WHERE id = %L$q$, pg_temp.fx('yayinda2')), true));

-- ================================================================ UST SINIR (50)
INSERT INTO sonuc VALUES
(19, 'musteri talebine 50 alici ekler', 'OK',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.quote_request_recipients (request_id, professional_id, status)
      SELECT %L, a.id, 'sent' FROM alici_aday a WHERE a.sira <= 50$q$, pg_temp.fx('talep'))));
INSERT INTO sonuc VALUES
(20, '51. alici reddedilir', '23514',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.quote_request_recipients (request_id, professional_id, status)
      SELECT %L, a.id, 'sent' FROM alici_aday a WHERE a.sira = 51$q$, pg_temp.fx('talep'))));
INSERT INTO sonuc VALUES
(21, 'talepte tam 50 alici var', '50',
 (SELECT count(*)::text FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep'))),
(22, 'tek istekte 51 satir: reddedilir', '23514',
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.quote_request_recipients (request_id, professional_id, status)
      SELECT %L, a.id, 'sent' FROM alici_aday a WHERE a.sira <= 51$q$, pg_temp.fx('talep2'))));
INSERT INTO sonuc VALUES
(23, 'reddedilen istekten satir kalmaz; sinir talep basinadir (ayri talep 20 alici alir)', '0/OK',
 (SELECT count(*)::text FROM public.quote_request_recipients WHERE request_id = pg_temp.fx('talep2'))
 || '/' ||
 pg_temp.dene(pg_temp.fx('m'), format(
   $q$INSERT INTO public.quote_request_recipients (request_id, professional_id, status)
      SELECT %L, a.id, 'sent' FROM alici_aday a WHERE a.sira <= 20$q$, pg_temp.fx('talep3')))),
(24, 'baska musteri m''nin talebine alici ekleyemez (politika degismedi)', '42501',
 pg_temp.dene((SELECT p.id FROM public.profiles p
                WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
                  AND p.id <> pg_temp.fx('m') ORDER BY p.id LIMIT 1),
   format($q$INSERT INTO public.quote_request_recipients (request_id, professional_id, status)
             SELECT %L, a.id, 'sent' FROM alici_aday a WHERE a.sira = 52$q$, pg_temp.fx('talep3'))));

-- ================================================================ GORUNURLUK
-- Basvuran "b": g'nin kapali ilanina basvurusu oturumsuz baglamda kurulur.
INSERT INTO public.applications (listing_id, applicant_id, cover_message, status)
VALUES (pg_temp.fx('g_kapali'), pg_temp.fx('b'),
        'asama45b gorunurluk basvurusu, islem sonunda geri alinir.', 'pending');

INSERT INTO sonuc VALUES
(25, 'girissiz, kamusal iliskisi yalniz kapali ilan olan musteriyi goremez', 'BOS',
 pg_temp.dene(NULL, format($q$SELECT 1 FROM public.profiles WHERE id = %L$q$, pg_temp.fx('g')), true)),
(26, 'iliskisiz profesyonel kapali ilan sahibini goremez', 'BOS',
 pg_temp.dene(pg_temp.fx('x'),
   format($q$SELECT 1 FROM public.profiles WHERE id = %L$q$, pg_temp.fx('g')))),
(27, 'ilana basvurmus profesyonel sahibi gormeye devam eder', 'OK',
 pg_temp.dene(pg_temp.fx('b'),
   format($q$SELECT 1 FROM public.profiles WHERE id = %L$q$, pg_temp.fx('g')))),
(28, 'musteri kendi profilini gorur', 'OK',
 pg_temp.dene(pg_temp.fx('g'), format($q$SELECT 1 FROM public.profiles WHERE id = %L$q$, pg_temp.fx('g')))),
(29, 'girissiz, yorum yazari musteriyi gormeye devam eder', 'OK',
 pg_temp.dene(NULL, format($q$SELECT 1 FROM public.profiles WHERE id = %L$q$, pg_temp.fx('yorumcu')), true));

SELECT sira, test, beklenen, gercek,
       CASE WHEN beklenen = gercek THEN 'GECTI' ELSE 'KALDI' END AS sonuc
  FROM sonuc ORDER BY sira;

SELECT 'OZET: ' || count(*) FILTER (WHERE beklenen = gercek) || ' / ' || count(*) || ' gecti' AS ozet
  FROM sonuc;

ROLLBACK;
