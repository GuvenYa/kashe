-- =============================================================================
-- ASAMA 41b - Duzeltme 33 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu: hic iptali olmayan bir musteri ("m") ve onunla hicbir bagi olmayan iki
-- profesyonel ("pro", "yabanci") secilir. Once kimsenin sayiyi okuyamadigi,
-- profesyonelin TEK TARAFLI actigi sohbetin de yetmedigi kanitlanir; musteri
-- yazinca sayi gorunur. Sonra rezervasyonlar (sistem olarak) iptal edilir ve
-- yalniz musterinin KENDI, son 12 aydaki iptallerinin sayildigi kanitlanir.
-- Ardindan teklif topla alicisi, ajansin atadigi profesyonel ve kurum (uyesi
-- yazar / uyesi iptal eder) yollari.
--
-- Sonuc metni: "ad=sayi" ciftleri (ornek "m=2,m2=0"); satir donmediyse "(yok)".
-- Sonuc tablosunda hepsi GECTI olmali (30 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regprocedure('public.fn_duz33_iptal_gecmisi(uuid[])') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 33 gocu uygulanmamis';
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

-- Bakan (NULL = girissiz) verilen musteriler icin ne okuyor? "m=2,m2=0" / "(yok)" / "ENGEL"
CREATE FUNCTION pg_temp.sor(p_bakan uuid, p_ids uuid[]) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN
    PERFORM pg_temp.anonim();
  ELSE
    PERFORM pg_temp.kimlik(p_bakan);
  END IF;
  BEGIN
    SELECT COALESCE(string_agg(COALESCE(f.ad, '?') || '=' || g.iptal_sayisi, ',' ORDER BY f.ad), '(yok)')
      INTO v
      FROM public.fn_duz33_iptal_gecmisi(p_ids) g
      LEFT JOIN fx f ON f.id = g.musteri_id AND f.ad IN ('m', 'm2', 'm3', 'kurum');
  EXCEPTION WHEN insufficient_privilege THEN
    v := 'ENGEL';
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- ---------------------------------------------------------------- fikstur
-- Lumen ajansi (20002) ve uyesi 10112, Anadolu Ilac (30003) ve uyesi 31003,
-- yonetici 090001 sabit; musteriler ve profesyoneller veriden secilir.
DO $$
BEGIN
  INSERT INTO fx VALUES ('ajans', '5a4e0000-0000-4000-8000-000000020002'),
                        ('ajans_uyesi', '5a4e0000-0000-4000-8000-000000010112'),
                        ('kurum', '5a4e0000-0000-4000-8000-000000030003'),
                        ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003'),
                        ('admin', '5a4e0000-0000-4000-8000-000000090001');

  -- m: hic iptali olmayan, en az 5 pazaryeri rezervasyonu olan, Lumen ile sohbeti olmayan musteri
  INSERT INTO fx
  SELECT 'm', p.id
    FROM public.profiles p
   WHERE p.id::text LIKE '5a4e%' AND p.role = 'client'
     AND NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.customer_id = p.id AND b.status = 'cancelled')
     AND (SELECT count(*) FROM public.bookings b
           WHERE b.customer_id = p.id AND b.quote_id IS NOT NULL AND b.status IN ('confirmed', 'completed')) >= 5
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.customer_id = p.id AND c.professional_id = pg_temp.fx('ajans'))
   ORDER BY p.id LIMIT 1;

  -- m2, m3: hic iptali olmayan baska iki musteri
  INSERT INTO fx
  SELECT CASE WHEN x.rn = 1 THEN 'm2' ELSE 'm3' END, x.id
    FROM (SELECT p.id, row_number() OVER (ORDER BY p.id) AS rn
            FROM public.profiles p
           WHERE p.id::text LIKE '5a4e%' AND p.role = 'client' AND p.id <> pg_temp.fx('m')
             AND NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.customer_id = p.id AND b.status = 'cancelled')) x
   WHERE x.rn <= 2;

  -- pro, yabanci: m, m2, m3 ve kurumla sohbeti / talep bagi olmayan iki yayindaki profesyonel
  INSERT INTO fx
  SELECT CASE WHEN x.rn = 1 THEN 'pro' ELSE 'yabanci' END, x.id
    FROM (SELECT p.id, row_number() OVER (ORDER BY p.id) AS rn
            FROM public.profiles p
            JOIN public.providers pr ON pr.id = p.id AND pr.is_published
           WHERE p.id::text LIKE '5a4e%' AND p.role = 'professional' AND NOT p.is_admin
             AND p.suspended_at IS NULL
             AND NOT EXISTS (SELECT 1 FROM public.conversations c
                              WHERE c.professional_id = p.id
                                AND c.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3'), pg_temp.fx('kurum')))
             AND NOT EXISTS (SELECT 1 FROM public.conversation_assignees ca
                               JOIN public.conversations c ON c.id = ca.conversation_id
                              WHERE ca.professional_id = p.id
                                AND c.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3'), pg_temp.fx('kurum')))
             AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                               JOIN public.quote_requests q ON q.id = r.request_id
                              WHERE r.professional_id = p.id
                                AND q.customer_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3'), pg_temp.fx('kurum')))
             AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = p.id)) x
   WHERE x.rn <= 2;

  -- m'nin bes rezervasyonu (r1 - r5) ve kurumun iki rezervasyonu (k1, k2)
  INSERT INTO fx
  SELECT 'r' || x.rn, x.id
    FROM (SELECT b.id, row_number() OVER (ORDER BY b.id) AS rn
            FROM public.bookings b
           WHERE b.customer_id = pg_temp.fx('m') AND b.quote_id IS NOT NULL
             AND b.status IN ('confirmed', 'completed')) x
   WHERE x.rn <= 5;
  INSERT INTO fx
  SELECT 'k' || x.rn, x.id
    FROM (SELECT b.id, row_number() OVER (ORDER BY b.id) AS rn
            FROM public.bookings b
           WHERE b.customer_id = pg_temp.fx('kurum') AND b.quote_id IS NOT NULL
             AND b.status IN ('confirmed', 'completed')) x
   WHERE x.rn <= 2;

  IF (SELECT count(*) FROM fx) <> 17 THEN
    RAISE EXCEPTION 'fikstur eksik: % / 17 (%)', (SELECT count(*) FROM fx),
      (SELECT string_agg(ad, ',' ORDER BY ad) FROM fx);
  END IF;
  IF EXISTS (SELECT 1 FROM public.bookings b WHERE b.customer_id = pg_temp.fx('kurum') AND b.status = 'cancelled') THEN
    RAISE EXCEPTION 'kurumun iptal edilmis rezervasyonu var; test 0 ile baslamali';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.organizations o
                   JOIN public.organization_memberships om ON om.organization_id = o.id
                  WHERE o.legacy_profile_id = pg_temp.fx('kurum')
                    AND om.user_id = pg_temp.fx('kurum_uyesi') AND om.status = 'active') THEN
    RAISE EXCEPTION 'kurum uyesi (31003) Anadolu Ilac uyesi degil';
  END IF;
END $$;

-- ---------------------------------------------------------------- yetki
DO $$ BEGIN
  INSERT INTO sonuc VALUES (1, 'girissiz cagiramaz', 'ENGEL', pg_temp.sor(NULL, ARRAY[pg_temp.fx('m')]));
  INSERT INTO sonuc VALUES (2, 'bagi olmayan profesyonel', '(yok)', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
  INSERT INTO sonuc VALUES (3, 'musteri kendi sayisini sormaz', '(yok)', pg_temp.sor(pg_temp.fx('m'), ARRAY[pg_temp.fx('m')]));
  INSERT INTO sonuc VALUES (4, 'baska musteri', '(yok)', pg_temp.sor(pg_temp.fx('m3'), ARRAY[pg_temp.fx('m')]));
  INSERT INTO sonuc VALUES (5, 'yonetici (bagi yok)', '(yok)', pg_temp.sor(pg_temp.fx('admin'), ARRAY[pg_temp.fx('m')]));
END $$;

-- ---------------------------------------------------------------- tek tarafli sohbet yetmez
-- T6 m ile pro arasinda musteri mesaji OLMAYAN bir sohbet satiri var.
-- Guvenlik 11'den once profesyonel bu satiri kendi kimligiyle acabiliyordu
-- (bulgu 212); artik acamaz (asama44b), satir burada ustun kullaniciyla
-- eklenir. Kural yine sinanir: satir tek basina iliski sayilmaz.
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('m'), pg_temp.fx('pro')) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('sohbet', v_id);
  INSERT INTO sonuc VALUES (6, 'musteri mesaji olmayan sohbet satiri', '(yok)', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T7 profesyonel o sohbete kendisi yazar
DO $$ BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('pro'));
  INSERT INTO public.messages (conversation_id, sender_id, body)
  VALUES (pg_temp.fx('sohbet'), pg_temp.fx('pro'), 'Merhaba, teklif verebilirim.');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (7, 'profesyonelin kendi mesaji', '(yok)', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T8 ucuncu bir kisinin mesaji (sistem olarak eklenir) musteri mesaji sayilmaz
DO $$ BEGIN
  INSERT INTO public.messages (conversation_id, sender_id, body)
  VALUES (pg_temp.fx('sohbet'), pg_temp.fx('yabanci'), 'ucuncu kisi');
  INSERT INTO sonuc VALUES (8, 'ucuncu kisinin mesaji', '(yok)', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T9 musteri yazinca sayi gorunur (iptali yok -> 0)
DO $$ BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('m'));
  INSERT INTO public.messages (conversation_id, sender_id, body)
  VALUES (pg_temp.fx('sohbet'), pg_temp.fx('m'), 'Merhaba, fiyat alabilir miyim?');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (9, 'musteri yazdi: sayi gorunur', 'm=0', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- ---------------------------------------------------------------- ne sayilir
-- T10 musteri bir ay once iptal etti
UPDATE public.bookings SET status = 'cancelled', cancelled_by = pg_temp.fx('m'), cancelled_at = now() - interval '1 month'
 WHERE id = pg_temp.fx('r1');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (10, 'musterinin iptali (1 ay once)', 'm=1', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T11 saglayicinin iptali sayilmaz
UPDATE public.bookings SET status = 'cancelled', cancelled_by = professional_id, cancelled_at = now() - interval '2 days'
 WHERE id = pg_temp.fx('r2');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (11, 'saglayicinin iptali sayilmaz', 'm=1', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T12 13 ay onceki iptal sayilmaz
UPDATE public.bookings SET status = 'cancelled', cancelled_by = pg_temp.fx('m'), cancelled_at = now() - interval '13 months'
 WHERE id = pg_temp.fx('r3');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (12, '13 ay onceki iptal sayilmaz', 'm=1', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T13 yoneticinin iptali sayilmaz
UPDATE public.bookings SET status = 'cancelled', cancelled_by = pg_temp.fx('admin'), cancelled_at = now() - interval '3 days'
 WHERE id = pg_temp.fx('r4');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (13, 'yoneticinin iptali sayilmaz', 'm=1', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T14 kimin iptal ettigi bilinmiyorsa sayilmaz
UPDATE public.bookings SET status = 'cancelled', cancelled_by = NULL, cancelled_at = now() - interval '4 days'
 WHERE id = pg_temp.fx('r5');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (14, 'iptal eden bos ise sayilmaz', 'm=1', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T15 on iki ayin icindeki ikinci iptal sayilir
UPDATE public.bookings SET cancelled_by = pg_temp.fx('m'), cancelled_at = now() - interval '11 months 20 days'
 WHERE id = pg_temp.fx('r2');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (15, '11 ay 20 gun onceki iptal sayilir', 'm=2', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m')]));
  INSERT INTO sonuc VALUES (16, 'bagi olmayan profesyonel (sayi 2 iken)', '(yok)', pg_temp.sor(pg_temp.fx('yabanci'), ARRAY[pg_temp.fx('m')]));
END $$;

-- ---------------------------------------------------------------- teklif topla alicisi
-- T17 m2 teklif topla talebi gonderir; alici "pro". Sohbet yok.
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.quote_requests (customer_id, category_id)
  SELECT pg_temp.fx('m2'), (SELECT min(id) FROM public.service_categories)
  RETURNING id INTO v_id;
  INSERT INTO public.quote_request_recipients (request_id, professional_id) VALUES (v_id, pg_temp.fx('pro'));
  INSERT INTO sonuc VALUES (17, 'teklif topla alicisi (sohbet yok)', 'm2=0', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m2')]));
  INSERT INTO sonuc VALUES (18, 'ayni talep, alici olmayan profesyonel', '(yok)', pg_temp.sor(pg_temp.fx('yabanci'), ARRAY[pg_temp.fx('m2')]));
  INSERT INTO sonuc VALUES (19, 'uc musteri soruldu, ikisiyle bag var', 'm=2,m2=0',
    pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('m3')]));
END $$;

-- ---------------------------------------------------------------- ajans ve atanan profesyonel
-- T20 m Lumen'e yazar (sohbeti musteri acar)
DO $$ DECLARE v_id uuid; BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('m'));
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('m'), pg_temp.fx('ajans')) RETURNING id INTO v_id;
  INSERT INTO public.messages (conversation_id, sender_id, body)
  VALUES (v_id, pg_temp.fx('m'), 'Merhaba, ekip icin teklif alabilir miyim?');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO fx VALUES ('ajans_sohbet', v_id);
  INSERT INTO sonuc VALUES (20, 'ajans hesabi (musteri yazdi)', 'm=2', pg_temp.sor(pg_temp.fx('ajans'), ARRAY[pg_temp.fx('m')]));
  INSERT INTO sonuc VALUES (21, 'ajans uyesi, atanmadi', '(yok)', pg_temp.sor(pg_temp.fx('ajans_uyesi'), ARRAY[pg_temp.fx('m')]));
END $$;

-- T22 ajans uyeyi sohbete atar
INSERT INTO public.conversation_assignees (conversation_id, professional_id)
VALUES (pg_temp.fx('ajans_sohbet'), pg_temp.fx('ajans_uyesi'));
DO $$ BEGIN
  INSERT INTO sonuc VALUES (22, 'ajans uyesi, sohbete atandi', 'm=2', pg_temp.sor(pg_temp.fx('ajans_uyesi'), ARRAY[pg_temp.fx('m')]));
END $$;

-- ---------------------------------------------------------------- kurum
-- T23 kurumla pro arasinda kurum tarafinin mesaji OLMAYAN sohbet satiri
-- (ustun kullaniciyla eklenir, T6 ile ayni gerekce); yetmez
DO $$ DECLARE v_id uuid; BEGIN
  INSERT INTO public.conversations (customer_id, professional_id)
  VALUES (pg_temp.fx('kurum'), pg_temp.fx('pro')) RETURNING id INTO v_id;
  INSERT INTO fx VALUES ('kurum_sohbet', v_id);
  INSERT INTO sonuc VALUES (23, 'kurumla mesajsiz sohbet satiri', '(yok)', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('kurum')]));
END $$;

-- T24 kurumun uyesi kurum adina yazar (kendi kimligiyle, RLS ile)
DO $$ BEGIN
  PERFORM pg_temp.kimlik(pg_temp.fx('kurum_uyesi'));
  INSERT INTO public.messages (conversation_id, sender_id, body)
  VALUES (pg_temp.fx('kurum_sohbet'), pg_temp.fx('kurum_uyesi'), 'Kurum adina yaziyorum.');
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES (24, 'kurum uyesi yazdi: sayi gorunur', 'kurum=0', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('kurum')]));
END $$;

-- T25 kurumun rezervasyonunu uyesi iptal etti; T26 kurum hesabi iptal etti
UPDATE public.bookings SET status = 'cancelled', cancelled_by = pg_temp.fx('kurum_uyesi'), cancelled_at = now() - interval '5 days'
 WHERE id = pg_temp.fx('k1');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (25, 'kurum uyesinin iptali sayilir', 'kurum=1', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('kurum')]));
END $$;
UPDATE public.bookings SET status = 'cancelled', cancelled_by = pg_temp.fx('kurum'), cancelled_at = now() - interval '6 days'
 WHERE id = pg_temp.fx('k2');
DO $$ BEGIN
  INSERT INTO sonuc VALUES (26, 'kurum hesabinin iptali sayilir', 'kurum=2', pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('kurum')]));
END $$;

-- ---------------------------------------------------------------- sinirlar
DO $$
DECLARE
  v_dolgu uuid[];
BEGIN
  INSERT INTO sonuc VALUES (27, 'bos liste', '(yok)', pg_temp.sor(pg_temp.fx('pro'), ARRAY[]::uuid[]));
  INSERT INTO sonuc VALUES (28, 'ayni musteri uc kez: tek satir', 'm=2',
    pg_temp.sor(pg_temp.fx('pro'), ARRAY[pg_temp.fx('m'), pg_temp.fx('m'), pg_temp.fx('m')]));
  SELECT array_agg(gen_random_uuid()) INTO v_dolgu FROM generate_series(1, 200);
  INSERT INTO sonuc VALUES (29, '201. sirada sorulan musteri okunmaz', '(yok)',
    pg_temp.sor(pg_temp.fx('pro'), v_dolgu || pg_temp.fx('m')));
  INSERT INTO sonuc VALUES (30, '200. sirada sorulan musteri okunur', 'm=2',
    pg_temp.sor(pg_temp.fx('pro'), v_dolgu[1:199] || pg_temp.fx('m')));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '30 GECTI / 30',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
