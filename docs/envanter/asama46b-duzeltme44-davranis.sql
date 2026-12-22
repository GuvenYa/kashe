-- =============================================================================
-- ASAMA 46b - Duzeltme 44 DAVRANIS testi - YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
--
-- Kurgu
--   Adlar islemin icinde BILINEN degerlere cekilir (geri alinir), boylece
--   beklenen metinler sinanan fonksiyondan BAGIMSIZ yazilir:
--     musteri "m"  = Ayşe Nur Kaya        -> Ayşe K.
--     profesyonel "p" = ilker demir özkan -> ilker Ö.   (kucuk harf + Turkce)
--     kurum "k"    = Kaan Erol, unvan "Anadolu Deneme A.Ş."
--     ajans "a"    = Enes Aksoy, unvan "Lumen Deneme Ajans"
--   Teklif ve durum degisimi oturumsuz baglamda yazilir; sinanan sey yalniz
--   tetikleyicinin urettigi BILDIRIM METNI ve teklif dosyasinin alici adidir.
--
-- Sonuc tablosunda hepsi GECTI olmali (22 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_duz44_taraf_adi(text, text, text)') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 44 gocu uygulanmamis';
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

-- Bakan (NULL + p_anonim = girissiz) tek deger sorar: deger / '(NULL)' / SQLSTATE.
CREATE FUNCTION pg_temp.sor(p_bakan uuid, p_sql text, p_anonim boolean DEFAULT false)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE r text;
BEGIN
  IF p_anonim THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql INTO r;
    r := COALESCE(r, '(NULL)');
  EXCEPTION WHEN OTHERS THEN r := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN r;
END $f$;

-- Oturumsuz baglamda sohbet kurar (yoksa), kimligini dondurur.
CREATE FUNCTION pg_temp.sohbet(p_musteri uuid, p_saglayici uuid) RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE v uuid;
BEGIN
  SELECT c.id INTO v FROM public.conversations c
   WHERE c.customer_id = p_musteri AND c.professional_id = p_saglayici LIMIT 1;
  IF v IS NULL THEN
    INSERT INTO public.conversations (customer_id, professional_id)
    VALUES (p_musteri, p_saglayici) RETURNING id INTO v;
  END IF;
  RETURN v;
END $f$;

-- Oturumsuz baglamda teklif yazar; musteriye dusen bildirim metnini dondurur.
-- Teklifin kimligi fx'e `p_ad` ile yazilir.
CREATE FUNCTION pg_temp.teklif(p_ad text, p_sohbet uuid, p_gonderen uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v uuid; v_once timestamptz := clock_timestamp(); v_musteri uuid; r text;
BEGIN
  SELECT customer_id INTO v_musteri FROM public.conversations WHERE id = p_sohbet;
  DELETE FROM public.notifications WHERE user_id = v_musteri AND link = '/mesajlar/' || p_sohbet::text;
  INSERT INTO public.quotes (conversation_id, sender_id, total_amount, services_description, expires_at)
  VALUES (p_sohbet, p_gonderen, 1500, 'asama46b deneme teklifi; islem sonunda geri alinir.', now() + interval '7 days')
  RETURNING id INTO v;
  INSERT INTO fx VALUES (p_ad, v);
  SELECT string_agg(n.body, ' || ' ORDER BY n.body) INTO r
    FROM public.notifications n
   WHERE n.user_id = v_musteri AND n.link = '/mesajlar/' || p_sohbet::text;
  RETURN COALESCE(r, '(YOK)');
END $f$;

-- Oturumsuz baglamda teklifi yanitlar; profesyonele dusen bildirim metnini dondurur.
CREATE FUNCTION pg_temp.yanit(p_teklif uuid, p_durum text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE v_sohbet uuid; v_gonderen uuid; r text;
BEGIN
  SELECT conversation_id, sender_id INTO v_sohbet, v_gonderen FROM public.quotes WHERE id = p_teklif;
  DELETE FROM public.notifications WHERE user_id = v_gonderen AND link = '/mesajlar/' || v_sohbet::text;
  UPDATE public.quotes SET status = p_durum::public.quote_status, responded_at = now() WHERE id = p_teklif;
  SELECT string_agg(n.body, ' || ' ORDER BY n.body) INTO r
    FROM public.notifications n
   WHERE n.user_id = v_gonderen AND n.link = '/mesajlar/' || v_sohbet::text
     AND n.body LIKE '% teklifini %';
  RETURN COALESCE(r, '(YOK)');
END $f$;

-- ---------------------------------------------------------------- fikstur
DO $$
BEGIN
  INSERT INTO fx
  SELECT 'm', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.is_admin IS NOT TRUE
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = p.id)
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'p', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  INSERT INTO fx
  SELECT 'k', p.id FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'business' AND p.is_admin IS NOT TRUE
   ORDER BY p.id LIMIT 1;
  -- Ajans: kendi hesabi (legacy_profile_id) ve saglayici kaydi olan kurulus.
  INSERT INTO fx
  SELECT 'a', o.legacy_profile_id FROM public.organizations o
    JOIN public.profiles p ON p.id = o.legacy_profile_id
   WHERE o.account_type = 'agency' AND p.id::text LIKE '5a4e%' AND p.role = 'agency'
     AND EXISTS (SELECT 1 FROM public.providers pr
                  WHERE pr.organization_id = o.id AND pr.provider_type = 'organization')
   ORDER BY o.id LIMIT 1;
  IF (SELECT count(*) FROM fx) <> 4 THEN
    RAISE EXCEPTION 'fikstur eksik: % / 4', (SELECT count(*) FROM fx);
  END IF;
  INSERT INTO fx
  SELECT 'a_org', o.id FROM public.organizations o WHERE o.legacy_profile_id = pg_temp.fx('a');

  -- Bilinen adlar (islem sonunda geri alinir).
  UPDATE public.profiles SET full_name = 'Ayşe Nur Kaya' WHERE id = pg_temp.fx('m');
  UPDATE public.profiles SET full_name = 'ilker demir özkan' WHERE id = pg_temp.fx('p');
  UPDATE public.profiles SET full_name = 'Kaan Erol', company_name = 'Anadolu Deneme A.Ş.' WHERE id = pg_temp.fx('k');
  UPDATE public.profiles SET full_name = 'Enes Aksoy', company_name = 'Lumen Deneme Ajans' WHERE id = pg_temp.fx('a');

  INSERT INTO fx VALUES
    ('s_mp', pg_temp.sohbet(pg_temp.fx('m'), pg_temp.fx('p'))),
    ('s_kp', pg_temp.sohbet(pg_temp.fx('k'), pg_temp.fx('p'))),
    ('s_ma', pg_temp.sohbet(pg_temp.fx('m'), pg_temp.fx('a'))),
    ('s_ka', pg_temp.sohbet(pg_temp.fx('k'), pg_temp.fx('a')));
END $$;

-- ================================================================ YARDIMCILAR
INSERT INTO sonuc VALUES
(1, 'kamu adi: uc kelime -> ilk kelime + son kelimenin bas harfi', 'Ayşe K.',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('Ayşe Nur Kaya')$q$)),
(2, 'kamu adi: tek kelime kisaltilmaz', 'Kerem',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('Kerem')$q$)),
(3, 'kamu adi: bos / yalniz bosluk -> NULL', '(NULL)|(NULL)',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('   ')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi(NULL)$q$)),
(4, 'kamu adi: fazla bosluk temizlenir, Turkce bas harf buyur (ı, i, ç, ö)', 'ali I.|Ece İ.|Deniz Ç.|ilker Ö.',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('  ali   ışık ')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('Ece ilhan')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('Deniz çelik')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_kamu_adi('ilker demir özkan')$q$)),
(5, 'taraf adi: kurumsal ve ajansta unvan aynen', 'Anadolu İlaç|Lumen',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_taraf_adi('business', 'Kaan Erol', ' Anadolu İlaç ')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_taraf_adi('agency', 'Enes Aksoy', 'Lumen')$q$)),
(6, 'taraf adi: unvansiz kurumsalda yetkili adi kisalir; unvansiz ajansta ad aynen', 'Kaan E.|Enes Aksoy',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_taraf_adi('business', 'Kaan Erol', '  ')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_taraf_adi('agency', 'Enes Aksoy', NULL)$q$)),
(7, 'taraf adi: musteri ve profesyonelde ad kisalir, unvan dikkate alinmaz', 'Kaan E.|İlker D.',
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_taraf_adi('client', 'Kaan Erol', 'Yanlis Unvan')$q$) || '|' ||
 pg_temp.sor(pg_temp.fx('m'), $q$SELECT public.fn_duz44_taraf_adi('professional', 'İlker Demir', NULL)$q$)),
(8, 'girissiz yardimcilari cagiramaz', '42501|42501',
 pg_temp.sor(NULL, $q$SELECT public.fn_duz44_kamu_adi('Ayşe Kaya')$q$, true) || '|' ||
 pg_temp.sor(NULL, $q$SELECT public.fn_duz44_taraf_adi('client', 'Ayşe Kaya', NULL)$q$, true));

-- ================================================================ YENI TEKLIF BILDIRIMI (musteriye)
INSERT INTO sonuc VALUES
(9, 'profesyonel teklif verir: musteriye giden bildirimde "Ad S."', 'ilker Ö. sana bir teklif gönderdi',
 pg_temp.teklif('t_mp', pg_temp.fx('s_mp'), pg_temp.fx('p')));
INSERT INTO sonuc VALUES
(10, 'bildirimde profesyonelin tam adi yok', '0',
 (SELECT count(*)::text FROM public.notifications
   WHERE link = '/mesajlar/' || pg_temp.fx('s_mp')::text AND body LIKE '%demir%'));
INSERT INTO sonuc VALUES
(11, 'ajans teklif verir: bildirimde ticari unvan', 'Lumen Deneme Ajans sana bir teklif gönderdi',
 pg_temp.teklif('t_ma', pg_temp.fx('s_ma'), pg_temp.fx('a')));
INSERT INTO sonuc VALUES
(12, 'kurumsal musteriye teklif: bildirim yine gonderenin kamu adiyla', 'ilker Ö. sana bir teklif gönderdi',
 pg_temp.teklif('t_kp', pg_temp.fx('s_kp'), pg_temp.fx('p')));

-- ================================================================ TEKLIF YANITI BILDIRIMI (profesyonele)
INSERT INTO sonuc VALUES
(13, 'musteri reddeder: profesyonele giden bildirimde "Ad S."', 'Ayşe K. teklifini reddetti',
 pg_temp.yanit(pg_temp.fx('t_mp'), 'declined'));
INSERT INTO sonuc VALUES
(14, 'bildirimde musterinin tam adi yok', '0',
 (SELECT count(*)::text FROM public.notifications
   WHERE link = '/mesajlar/' || pg_temp.fx('s_mp')::text AND (body LIKE '%Nur%' OR body LIKE '%Kaya%')));
INSERT INTO sonuc VALUES
(15, 'kurumsal musteri reddeder: bildirimde ticari unvan (yetkilinin adi degil)', 'Anadolu Deneme A.Ş. teklifini reddetti',
 pg_temp.yanit(pg_temp.fx('t_kp'), 'declined'));
INSERT INTO sonuc VALUES
(16, 'musteri ajansin teklifini reddeder: bildirimde "Ad S."', 'Ayşe K. teklifini reddetti',
 pg_temp.yanit(pg_temp.fx('t_ma'), 'declined'));

-- Unvansiz kurumsal: yetkilinin adi kisalir.
UPDATE public.profiles SET company_name = NULL WHERE id = pg_temp.fx('k');
INSERT INTO sonuc VALUES
(17, 'unvansiz kurumsal hesaba teklif: bildirim gonderenin kamu adiyla', 'ilker Ö. sana bir teklif gönderdi',
 pg_temp.teklif('t_kp2', pg_temp.fx('s_kp'), pg_temp.fx('p')));
INSERT INTO sonuc VALUES
(18, 'unvansiz kurumsal reddeder: yetkilinin adi "Ad S."', 'Kaan E. teklifini reddetti',
 pg_temp.yanit(pg_temp.fx('t_kp2'), 'declined'));
UPDATE public.profiles SET company_name = 'Anadolu Deneme A.Ş.' WHERE id = pg_temp.fx('k');

-- ================================================================ TEKLIF DOSYASI ALICISI
-- Ajans hesabi teklif dosyasi acar ve talebe baglar (uygulamadaki sirayla).
DO $$
DECLARE v1 uuid; v2 uuid; v3 uuid; s1 text; s2 text; s3 text;
BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('a'));
  v1 := public.proposal_create(pg_temp.fx('a_org'), 'asama46b bireysel', NULL);
  BEGIN
    PERFORM public.proposal_link_conversation(v1, pg_temp.fx('s_ma'));
    s1 := 'TAMAM';
  EXCEPTION WHEN OTHERS THEN s1 := SQLSTATE; END;
  v2 := public.proposal_create(pg_temp.fx('a_org'), 'asama46b kurumsal', NULL);
  BEGIN
    PERFORM public.proposal_link_conversation(v2, pg_temp.fx('s_ka'));
    s2 := 'TAMAM';
  EXCEPTION WHEN OTHERS THEN s2 := SQLSTATE; END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO fx VALUES ('d_ma', v1), ('d_ka', v2);
  INSERT INTO sonuc VALUES
  (19, 'teklif dosyasi bireysel musterinin talebine baglanir: alici adi "Ad S."',
   'TAMAM|' || pg_temp.fx('m')::text || '|Ayşe K.',
   s1 || '|' || (SELECT COALESCE(buyer_user_id::text, 'BOS') || '|' || COALESCE(client_name, 'BOS')
                   FROM public.proposals WHERE id = v1)),
  (20, 'teklif dosyasi kurumsalin talebine baglanir: alici adi ticari unvan',
   'TAMAM|' || pg_temp.fx('k')::text || '|Anadolu Deneme A.Ş.',
   s2 || '|' || (SELECT COALESCE(buyer_user_id::text, 'BOS') || '|' || COALESCE(client_name, 'BOS')
                   FROM public.proposals WHERE id = v2));

  -- Yetki degismedi: musteri baglayamaz.
  PERFORM pg_temp.kimlik(pg_temp.fx('m'));
  BEGIN
    PERFORM public.proposal_link_conversation(v1, pg_temp.fx('s_ma'));
    s3 := 'TAMAM';
  EXCEPTION WHEN OTHERS THEN s3 := SQLSTATE; END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES
  (21, 'musteri teklif dosyasini baglayamaz (yetki degismedi)', '42501', s3);
END $$;

INSERT INTO sonuc VALUES
(22, 'teklif dosyasinda musterinin tam adi yok', '0',
 (SELECT count(*)::text FROM public.proposals
   WHERE id = pg_temp.fx('d_ma') AND (client_name LIKE '%Nur%' OR client_name LIKE '%Kaya%')));

SELECT sira, test, beklenen, gercek,
       CASE WHEN beklenen = gercek THEN 'GECTI' ELSE 'KALDI' END AS sonuc
  FROM sonuc ORDER BY sira;

SELECT 'OZET: ' || count(*) FILTER (WHERE beklenen = gercek) || ' / ' || count(*) || ' gecti' AS ozet
  FROM sonuc;

ROLLBACK;
