-- =============================================================================
-- ASAMA 42b - Duzeltme 40 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu: aralarinda sohbet olmayan bir musteri ("m") ve bir profesyonel ("p")
-- secilir; islem icinde yeni bir sohbet acilir (c1). Kurum (30003) ile ayni
-- profesyonel arasinda ikinci sohbet (c2), onayli rezervasyonu olan mevcut bir
-- sohbet (cb) ve sohbetlerle bagi olmayan bir profesyonel ("y") kullanilir.
--
--   1 - 12   mesaj sikayeti (RPC): kim edebilir, ne yazilir, kim okur
--   13 - 18  dogrudan ekleme politikasi (uydurma kopya, durum, kaynak)
--   19 - 29  otomatik tarama (temiz, kufur, tehdit, iletisim, rezervasyon
--            sonrasi, sozluk degisikligi, tarama hatasi mesaji dusurmez)
--   30 - 34  okuma / yazma yetkileri (gonderen, yonetici, sozluk, tarama)
--
-- Sonuc tablosunda hepsi GECTI olmali (34 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_duz40_mesaj_sikayet(uuid, text, text)') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 40 gocu uygulanmamis';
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

-- Bakan (NULL = girissiz) mesaji sikayet eder: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.sikayet(p_bakan uuid, p_mesaj uuid, p_neden text, p_aciklama text DEFAULT NULL)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    PERFORM public.fn_duz40_mesaj_sikayet(p_mesaj, p_neden, p_aciklama);
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Gonderen, RLS altinda mesaj yazar; mesajin kimligini `fx`e `p_ad` ile kaydeder.
-- Donus: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.mesaj_at(p_ad text, p_gonderen uuid, p_sohbet uuid, p_govde text)
RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
  v_id uuid := gen_random_uuid();
BEGIN
  PERFORM pg_temp.kimlik(p_gonderen);
  BEGIN
    INSERT INTO public.messages (id, conversation_id, sender_id, body)
    VALUES (v_id, p_sohbet, p_gonderen, p_govde);
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  IF v = 'OK' THEN
    INSERT INTO fx VALUES (p_ad, v_id) ON CONFLICT (ad) DO UPDATE SET id = EXCLUDED.id;
  END IF;
  RETURN v;
END $f$;

-- Mesajin otomatik isareti (sistem gozuyle): "neden:kategoriler" ya da "(yok)".
CREATE FUNCTION pg_temp.oto(p_mesaj uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE(
    (SELECT r.reason || ':' || (SELECT string_agg(k, '+' ORDER BY k)
                                  FROM jsonb_array_elements_text(r.snapshot -> 'kategoriler') k)
       FROM public.reports r
      WHERE r.target_type = 'message' AND r.target_id = p_mesaj AND r.source = 'auto'),
    '(yok)')
$f$;

-- Bakan, RLS altinda dogrudan sikayet eklemeyi dener: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.dogrudan(p_bakan uuid, p_satir jsonb) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  PERFORM pg_temp.kimlik(p_bakan);
  BEGIN
    INSERT INTO public.reports (reporter_id, target_type, target_id, reason, details, status, admin_note, source, snapshot)
    SELECT (p_satir ->> 'reporter_id')::uuid,
           p_satir ->> 'target_type',
           (p_satir ->> 'target_id')::uuid,
           COALESCE(p_satir ->> 'reason', 'other'),
           p_satir ->> 'details',
           COALESCE(p_satir ->> 'status', 'pending'),
           p_satir ->> 'admin_note',
           COALESCE(p_satir ->> 'source', 'user'),
           p_satir -> 'snapshot';
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakanin gorebildigi, verilen mesaja ait sikayet satiri sayisi.
CREATE FUNCTION pg_temp.gorur(p_bakan uuid, p_mesaj uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  PERFORM pg_temp.kimlik(p_bakan);
  SELECT count(*)::text INTO v FROM public.reports r
   WHERE r.target_type = 'message' AND r.target_id = p_mesaj;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- ---------------------------------------------------------------- fikstur
DO $$
DECLARE
  v_c1 uuid;
  v_c2 uuid;
BEGIN
  INSERT INTO fx VALUES ('admin', '5a4e0000-0000-4000-8000-000000090001'),
                        ('kurum', '5a4e0000-0000-4000-8000-000000030003'),
                        ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003');

  -- p: kurumla sohbeti olmayan, askida olmayan profesyonel
  INSERT INTO fx
  SELECT 'p', p.id
    FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.suspended_at IS NULL
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.professional_id = p.id AND c.customer_id = pg_temp.fx('kurum'))
   ORDER BY p.id LIMIT 1;

  -- m: p ile sohbeti olmayan, askida olmayan musteri
  INSERT INTO fx
  SELECT 'm', p.id
    FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.suspended_at IS NULL
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.customer_id = p.id AND c.professional_id = pg_temp.fx('p'))
   ORDER BY p.id LIMIT 1;

  -- y: iki sohbetle de bagi olmayan baska bir profesyonel
  INSERT INTO fx
  SELECT 'y', p.id
    FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND p.suspended_at IS NULL
     AND p.id <> pg_temp.fx('p')
   ORDER BY p.id DESC LIMIT 1;

  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('m'), pg_temp.fx('p')) RETURNING id INTO v_c1;
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('kurum'), pg_temp.fx('p')) RETURNING id INTO v_c2;
  INSERT INTO fx VALUES ('c1', v_c1), ('c2', v_c2);

  -- Sistem olarak yazilan baslangic mesajlari (temiz metin)
  INSERT INTO fx VALUES ('p1', gen_random_uuid()), ('m1', gen_random_uuid()),
                        ('sis', gen_random_uuid()), ('k1', gen_random_uuid());
  INSERT INTO public.messages (id, conversation_id, sender_id, body) VALUES
    (pg_temp.fx('p1'), v_c1, pg_temp.fx('p'), 'Merhaba, teklifimi ilettim.'),
    (pg_temp.fx('m1'), v_c1, pg_temp.fx('m'), 'Tesekkurler, inceliyorum.'),
    (pg_temp.fx('k1'), v_c2, pg_temp.fx('p'), 'Kurum icin teklifim hazir.');
  INSERT INTO public.messages (id, conversation_id, sender_id, body, message_type)
  VALUES (pg_temp.fx('sis'), v_c1, pg_temp.fx('p'), 'Teklif guncellendi.', 'system');

  -- cb: onayli / tamamlanmis rezervasyonu olan mevcut bir sohbet ve musterisi
  INSERT INTO fx
  SELECT 'cb', c.id
    FROM public.conversations c
    JOIN public.profiles pm ON pm.id = c.customer_id
   WHERE pm.id::text LIKE '5a4e%' AND pm.role = 'client' AND pm.suspended_at IS NULL
     AND EXISTS (SELECT 1 FROM public.bookings b
                  WHERE b.conversation_id = c.id AND b.status::text IN ('confirmed', 'completed'))
   ORDER BY c.id LIMIT 1;
  INSERT INTO fx
  SELECT 'cb_m', c.customer_id FROM public.conversations c WHERE c.id = pg_temp.fx('cb');

  IF (SELECT count(*) FROM fx) <> 14 THEN
    RAISE EXCEPTION 'fikstur eksik: % / 14 (%)', (SELECT count(*) FROM fx),
      (SELECT string_agg(ad, ',' ORDER BY ad) FROM fx);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.organizations o
                   JOIN public.organization_memberships om ON om.organization_id = o.id
                  WHERE o.legacy_profile_id = pg_temp.fx('kurum')
                    AND om.user_id = pg_temp.fx('kurum_uyesi') AND om.status = 'active') THEN
    RAISE EXCEPTION 'kurum uyesi (31003) Anadolu Ilac uyesi degil';
  END IF;
  IF EXISTS (SELECT 1 FROM public.reports r WHERE r.target_type = 'message'
              AND r.target_id IN (pg_temp.fx('p1'), pg_temp.fx('m1'), pg_temp.fx('k1'), pg_temp.fx('sis'))) THEN
    RAISE EXCEPTION 'temiz baslangic mesajlari isaretlenmis; sozluk beklenenden genis';
  END IF;
END $$;

-- ---------------------------------------------------------------- mesaj sikayeti
DO $$ BEGIN
  INSERT INTO sonuc VALUES (1, 'girissiz sikayet edemez', '42501',
    pg_temp.sikayet(NULL, pg_temp.fx('p1'), 'harassment'));
  INSERT INTO sonuc VALUES (2, 'sohbette olmayan: mesaj yok gibi', 'P0002',
    pg_temp.sikayet(pg_temp.fx('y'), pg_temp.fx('p1'), 'harassment'));
  INSERT INTO sonuc VALUES (3, 'yonetici de sohbet tarafi degil', 'P0002',
    pg_temp.sikayet(pg_temp.fx('admin'), pg_temp.fx('p1'), 'harassment'));
  INSERT INTO sonuc VALUES (4, 'kendi mesajini sikayet edemez', '22023',
    pg_temp.sikayet(pg_temp.fx('m'), pg_temp.fx('m1'), 'harassment'));
  INSERT INTO sonuc VALUES (5, 'gecersiz neden', '22023',
    pg_temp.sikayet(pg_temp.fx('m'), pg_temp.fx('p1'), 'begenmedim'));
  INSERT INTO sonuc VALUES (6, 'sistem mesaji sikayet edilemez', '22023',
    pg_temp.sikayet(pg_temp.fx('m'), pg_temp.fx('sis'), 'other'));
  INSERT INTO sonuc VALUES (7, 'aciklama 1000 karakteri asamaz', '22023',
    pg_temp.sikayet(pg_temp.fx('m'), pg_temp.fx('p1'), 'other', repeat('a', 1001)));
  INSERT INTO sonuc VALUES (8, 'musteri karsi tarafin mesajini sikayet eder', 'OK',
    pg_temp.sikayet(pg_temp.fx('m'), pg_temp.fx('p1'), 'harassment', '  uygunsuz  '));
  INSERT INTO sonuc VALUES (9, 'satir: kaynak, durum, kopya gercek mesajdan',
    'user|pending|harassment|uygunsuz|Merhaba, teklifimi ilettim.|p|c1',
    (SELECT r.source || '|' || r.status || '|' || r.reason || '|' || r.details || '|' ||
            (r.snapshot ->> 'govde') || '|' ||
            CASE WHEN (r.snapshot ->> 'gonderen')::uuid = pg_temp.fx('p') THEN 'p' ELSE '?' END || '|' ||
            CASE WHEN (r.snapshot ->> 'sohbet')::uuid = pg_temp.fx('c1') THEN 'c1' ELSE '?' END
       FROM public.reports r
      WHERE r.target_type = 'message' AND r.target_id = pg_temp.fx('p1') AND r.reporter_id = pg_temp.fx('m')));
  INSERT INTO sonuc VALUES (10, 'ayni mesaj ikinci kez sikayet edilemez', '23505',
    pg_temp.sikayet(pg_temp.fx('m'), pg_temp.fx('p1'), 'spam'));
  INSERT INTO sonuc VALUES (11, 'profesyonel de musterinin mesajini sikayet eder', 'OK',
    pg_temp.sikayet(pg_temp.fx('p'), pg_temp.fx('m1'), 'spam'));
  INSERT INTO sonuc VALUES (12, 'kurum uyesi kurum sohbetindeki mesaji sikayet eder', 'OK',
    pg_temp.sikayet(pg_temp.fx('kurum_uyesi'), pg_temp.fx('k1'), 'inappropriate'));
END $$;

-- ---------------------------------------------------------------- dogrudan ekleme
DO $$ BEGIN
  INSERT INTO sonuc VALUES (13, 'dogrudan: uydurma kopyali mesaj sikayeti', '42501',
    pg_temp.dogrudan(pg_temp.fx('m'), jsonb_build_object('reporter_id', pg_temp.fx('m'), 'target_type', 'message',
      'target_id', pg_temp.fx('k1'), 'snapshot', jsonb_build_object('govde', 'uydurma'))));
  INSERT INTO sonuc VALUES (14, 'dogrudan: cozulmus durumda eklenemez', '42501',
    pg_temp.dogrudan(pg_temp.fx('m'), jsonb_build_object('reporter_id', pg_temp.fx('m'), 'target_type', 'profile',
      'target_id', pg_temp.fx('p'), 'status', 'resolved')));
  INSERT INTO sonuc VALUES (15, 'dogrudan: yonetici notu yazilamaz', '42501',
    pg_temp.dogrudan(pg_temp.fx('m'), jsonb_build_object('reporter_id', pg_temp.fx('m'), 'target_type', 'profile',
      'target_id', pg_temp.fx('p'), 'admin_note', 'incelendi')));
  INSERT INTO sonuc VALUES (16, 'dogrudan: otomatik kaynak taklit edilemez', '42501',
    pg_temp.dogrudan(pg_temp.fx('m'), jsonb_build_object('target_type', 'profile',
      'target_id', pg_temp.fx('p'), 'source', 'auto')));
  INSERT INTO sonuc VALUES (17, 'dogrudan: baskasi adina eklenemez', '42501',
    pg_temp.dogrudan(pg_temp.fx('m'), jsonb_build_object('reporter_id', pg_temp.fx('y'), 'target_type', 'profile',
      'target_id', pg_temp.fx('p'))));
  INSERT INTO sonuc VALUES (18, 'dogrudan: olagan profil sikayeti calisir (gerileme)', 'OK',
    pg_temp.dogrudan(pg_temp.fx('m'), jsonb_build_object('reporter_id', pg_temp.fx('m'), 'target_type', 'profile',
      'target_id', pg_temp.fx('p'), 'reason', 'fake', 'details', 'deneme')));
END $$;

-- ---------------------------------------------------------------- otomatik tarama
DO $$ BEGIN
  INSERT INTO sonuc VALUES (19, 'temiz mesaj isaretlenmez', 'OK|(yok)',
    pg_temp.mesaj_at('t_temiz', pg_temp.fx('m'), pg_temp.fx('c1'),
      'Klasik muzik olsun, butce 15.000 - 20.000 TL, tarih 2027-03-12. Sikintisiz bir gece istiyoruz.')
    || '|' || pg_temp.oto(pg_temp.fx('t_temiz')));
  INSERT INTO sonuc VALUES (20, 'kufur: mesaj gider, isaretlenir', 'OK|harassment:kufur',
    pg_temp.mesaj_at('t_kufur', pg_temp.fx('m'), pg_temp.fx('c1'), U&'Sen tam bir \015EEREFS\0130ZS\0130N')
    || '|' || pg_temp.oto(pg_temp.fx('t_kufur')));
  INSERT INTO sonuc VALUES (21, 'tehdit isaretlenir', 'OK|harassment:tehdit',
    pg_temp.mesaj_at('t_tehdit', pg_temp.fx('p'), pg_temp.fx('c1'), U&'Paray\0131 vermezsen seni bulurum')
    || '|' || pg_temp.oto(pg_temp.fx('t_tehdit')));
  INSERT INTO sonuc VALUES (22, 'platform disina cekme (rezervasyon yok)', 'OK|other:iletisim',
    pg_temp.mesaj_at('t_wa', pg_temp.fx('m'), pg_temp.fx('c1'), 'WhatsApp''tan yazar misin')
    || '|' || pg_temp.oto(pg_temp.fx('t_wa')));
  INSERT INTO sonuc VALUES (23, 'kufur + iletisim: iki kategori, neden taciz', 'OK|harassment:iletisim+kufur',
    pg_temp.mesaj_at('t_iki', pg_temp.fx('m'), pg_temp.fx('c1'), 'amk telegramdan yaz')
    || '|' || pg_temp.oto(pg_temp.fx('t_iki')));
  INSERT INTO sonuc VALUES (24, 'onayli rezervasyondan sonra iletisim isaretlenmez', 'OK|(yok)',
    pg_temp.mesaj_at('t_cb1', pg_temp.fx('cb_m'), pg_temp.fx('cb'), 'Whatsapp grubunu kuralim mi')
    || '|' || pg_temp.oto(pg_temp.fx('t_cb1')));
  INSERT INTO sonuc VALUES (25, 'rezervasyondan sonra da kufur isaretlenir (yalniz kufur)', 'OK|harassment:kufur',
    pg_temp.mesaj_at('t_cb2', pg_temp.fx('cb_m'), pg_temp.fx('cb'), 'whatsapptan yaz, aptal')
    || '|' || pg_temp.oto(pg_temp.fx('t_cb2')));
END $$;

-- Ayri ifade: sayim, sikayetin yazildigi ifadeden SONRA alinmali.
DO $$
DECLARE
  v text;
BEGIN
  v := pg_temp.sikayet(pg_temp.fx('p'), pg_temp.fx('t_kufur'), 'harassment');
  INSERT INTO sonuc VALUES (26, 'isaretli mesaj uye tarafindan da sikayet edilebilir (iki satir)', 'OK|2',
    v || '|' || (SELECT count(*)::text FROM public.reports r
                  WHERE r.target_type = 'message' AND r.target_id = pg_temp.fx('t_kufur')));
END $$;

-- Sozluk canli: yonetici terim ekler / kapatir; tarama hatasi mesaji dusurmez.
DO $$ BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  INSERT INTO public.moderation_terms (term, match, category) VALUES ('zzdeneme', 'tam', 'kufur');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (27, 'yoneticinin ekledigi terim hemen taranir', 'OK|harassment:kufur',
    pg_temp.mesaj_at('t_yeni', pg_temp.fx('m'), pg_temp.fx('c1'), 'bu bir ZZDENEME mesaji')
    || '|' || pg_temp.oto(pg_temp.fx('t_yeni')));

  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  UPDATE public.moderation_terms SET is_active = false WHERE term = 'zzdeneme';
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (28, 'kapatilan terim taranmaz', 'OK|(yok)',
    pg_temp.mesaj_at('t_kapali', pg_temp.fx('m'), pg_temp.fx('c1'), 'yine zzdeneme')
    || '|' || pg_temp.oto(pg_temp.fx('t_kapali')));

  -- Tarama bozulursa (sozluk tablosu yok) mesaj YINE gider, isaret olusmaz.
  ALTER TABLE public.moderation_terms RENAME TO moderation_terms_gecici;
  INSERT INTO sonuc VALUES (29, 'tarama hatasi mesaj gonderimini dusurmez', 'OK|(yok)',
    pg_temp.mesaj_at('t_hata', pg_temp.fx('m'), pg_temp.fx('c1'), 'amk')
    || '|' || pg_temp.oto(pg_temp.fx('t_hata')));
  ALTER TABLE public.moderation_terms_gecici RENAME TO moderation_terms;
END $$;

-- ---------------------------------------------------------------- yetkiler
DO $$
DECLARE
  v text;
BEGIN
  INSERT INTO sonuc VALUES (30, 'otomatik isareti: gonderen 0, karsi taraf 0, yonetici 1', '0|0|1',
    pg_temp.gorur(pg_temp.fx('p'), pg_temp.fx('t_tehdit')) || '|' ||
    pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('t_tehdit')) || '|' ||
    pg_temp.gorur(pg_temp.fx('admin'), pg_temp.fx('t_tehdit')));
  INSERT INTO sonuc VALUES (31, 'uye sikayeti: sikayet eden 1, sikayet edilen 0, yabanci 0, yonetici 1', '1|0|0|1',
    pg_temp.gorur(pg_temp.fx('m'), pg_temp.fx('p1')) || '|' ||
    pg_temp.gorur(pg_temp.fx('p'), pg_temp.fx('p1')) || '|' ||
    pg_temp.gorur(pg_temp.fx('y'), pg_temp.fx('p1')) || '|' ||
    pg_temp.gorur(pg_temp.fx('admin'), pg_temp.fx('p1')));

  -- Yonetici sohbetin kendisini OKUYAMAZ; yalniz kopyayi gorur.
  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  SELECT (SELECT count(*) FROM public.messages ms WHERE ms.conversation_id = pg_temp.fx('c1'))::text
         || '|' ||
         (SELECT count(*) FROM public.reports r
           WHERE r.target_type = 'message' AND r.snapshot ->> 'sohbet' = pg_temp.fx('c1')::text
             AND r.snapshot ->> 'govde' IS NOT NULL)::text
    INTO v;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (32, 'yonetici: sohbet mesaji 0, kopyali sikayet 8', '0|8', v);

  -- Sozluk: uye okuyamaz / yazamaz; tarama fonksiyonu kimseye acik degil.
  PERFORM pg_temp.kimlik(pg_temp.fx('m'));
  SELECT count(*)::text INTO v FROM public.moderation_terms;
  BEGIN
    INSERT INTO public.moderation_terms (term, match, category) VALUES ('zzuye', 'tam', 'kufur');
    v := v || '|OK';
  EXCEPTION WHEN OTHERS THEN
    v := v || '|' || SQLSTATE;
  END;
  BEGIN
    PERFORM * FROM public.fn_duz40_metin_tara('amk');
    v := v || '|OK';
  EXCEPTION WHEN OTHERS THEN
    v := v || '|' || SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (33, 'uye: sozluk 0 satir, ekleyemez, tarama fonksiyonunu cagiramaz', '0|42501|42501', v);

  -- Karar insanda: yonetici sikayeti kapatir; uye durumu degistiremez.
  PERFORM pg_temp.kimlik(pg_temp.fx('m'));
  UPDATE public.reports SET status = 'dismissed'
   WHERE target_type = 'message' AND target_id = pg_temp.fx('p1');
  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  UPDATE public.reports SET status = 'resolved', resolved_by = pg_temp.fx('admin'), resolved_at = now()
   WHERE target_type = 'message' AND target_id = pg_temp.fx('t_tehdit');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (34, 'durum: uyenin degisikligi islemez, yoneticininki isler', 'pending|resolved',
    (SELECT r.status FROM public.reports r WHERE r.target_type = 'message' AND r.target_id = pg_temp.fx('p1')
        AND r.reporter_id = pg_temp.fx('m'))
    || '|' ||
    (SELECT r.status FROM public.reports r WHERE r.target_type = 'message' AND r.target_id = pg_temp.fx('t_tehdit')));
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
