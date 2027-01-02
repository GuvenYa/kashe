-- =============================================================================
-- ASAMA 54b - Teklif ucreti Asama B (bakiye ve defter) DAVRANIS testi
-- YALNIZ DAL (Sahne verisi)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
--
-- Kurgu (hepsi islem icinde kurulur)
--   Musteriler: m (...040001), m2 (...040002), kurum (...030003) ve uyesi.
--   Saglayicilar: bu musterilerle sohbeti ve talebi olmayan, yayindaki 24
--   profesyonel (sag 1 - 24); hepsi ucretsiz donemden once onaylanmis sayilir
--   (sag 24 haric: yeni saglayici). Kategori: islem icinde acilan bos kategori.
--   Ucretsiz donem bitmis (free_until = dun). Tahsilat anahtari testlerin
--   icinde acilip kapatilir. Butce 5.000 TL -> ucret 50 / 60 / 65 / 75;
--   butce 30 - 50 bin -> 200 / 230 / 260 / 290.
--
-- Sonuc tablosunda hepsi GECTI olmali (80 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF to_regclass('public.wallet_ledger') IS NULL
     OR to_regprocedure('public.teklif_talebi_iade(uuid, text)') IS NULL THEN
    RAISE EXCEPTION 'Teklif ucreti Asama B gocu uygulanmamis';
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
    v_id, p_sohbet, p_pro, p_tutar, 'Asama 54b test teklifi', p_talep));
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

-- Ucret kaydi: durum|neden|sira|ucret|odenmis kismi|hediye kismi.
CREATE FUNCTION pg_temp.uc_satir(f public.offer_fees) RETURNS text LANGUAGE sql AS $f$
  SELECT concat_ws('|', f.status, COALESCE(f.free_reason, '-'), f.ordinal::text, f.fee::int::text,
                   trim_scale(f.paid_part)::text, trim_scale(f.gift_part)::text)
$f$;
CREATE FUNCTION pg_temp.uc(p_pro uuid, p_talep uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT pg_temp.uc_satir(f) FROM public.offer_fees f
                    WHERE f.provider_id = p_pro AND f.quote_request_id = p_talep), 'yok')
$f$;
CREATE FUNCTION pg_temp.uc_sohbet(p_sohbet uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT string_agg(f.kind || ' ' || pg_temp.uc_satir(f), ' ; ' ORDER BY f.created_at, f.id)
                     FROM public.offer_fees f WHERE f.conversation_id = p_sohbet), 'yok')
$f$;
CREATE FUNCTION pg_temp.uc_id(p_pro uuid, p_talep uuid) RETURNS uuid LANGUAGE sql AS $f$
  SELECT f.id FROM public.offer_fees f WHERE f.provider_id = p_pro AND f.quote_request_id = p_talep
$f$;

-- Cuzdan: odenmis|hediye|ayrilan odenmis|ayrilan hediye ('yok' = satir yok).
CREATE FUNCTION pg_temp.cuzdan(p uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT concat_ws('|', trim_scale(w.paid_balance)::text, trim_scale(w.gift_balance)::text,
                                    trim_scale(w.held_paid)::text, trim_scale(w.held_gift)::text)
                     FROM public.provider_wallets w WHERE w.provider_id = p), 'yok')
$f$;

-- Defter: son satir (tur:degisimler=sonrasi), turlerin sirasi, tur sayisi, son not.
CREATE FUNCTION pg_temp.defter_son(p uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT l.entry_type || ':' || concat_ws('/', trim_scale(l.paid_delta)::text, trim_scale(l.gift_delta)::text,
                                                           trim_scale(l.held_paid_delta)::text, trim_scale(l.held_gift_delta)::text)
                          || '=' || concat_ws('/', trim_scale(l.paid_after)::text, trim_scale(l.gift_after)::text,
                                              trim_scale(l.held_paid_after)::text, trim_scale(l.held_gift_after)::text)
                     FROM public.wallet_ledger l WHERE l.provider_id = p ORDER BY l.id DESC LIMIT 1), 'yok')
$f$;
CREATE FUNCTION pg_temp.defter_tur(p uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT string_agg(l.entry_type, ',' ORDER BY l.id)
                     FROM public.wallet_ledger l WHERE l.provider_id = p), 'yok')
$f$;
CREATE FUNCTION pg_temp.defter_not(p uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT COALESCE((SELECT l.note FROM public.wallet_ledger l WHERE l.provider_id = p ORDER BY l.id DESC LIMIT 1), '-')
$f$;

-- Yonetici islemleri: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.yukle(p uuid, p_tutar numeric, p_hediye boolean DEFAULT false,
                              p_ref text DEFAULT NULL, p_not text DEFAULT NULL) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.dene(pg_temp.fx('admin'),
           format('SELECT public.bakiye_yukle(%L, %s, %L, %L, %L)', p, p_tutar, p_hediye, p_ref, p_not))
$f$;
CREATE FUNCTION pg_temp.cek(p uuid, p_tutar numeric, p_not text DEFAULT 'Asama 54b cekim') RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.dene(pg_temp.fx('admin'),
           format('SELECT public.bakiye_cek(%L, %s, NULL, %L)', p, p_tutar, p_not))
$f$;
CREATE FUNCTION pg_temp.duzelt(p uuid, p_odenmis numeric, p_hediye numeric,
                               p_not text DEFAULT 'Asama 54b duzeltme') RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.dene(pg_temp.fx('admin'),
           format('SELECT public.bakiye_duzelt(%L, %s, %s, %L)', p, p_odenmis, p_hediye, p_not))
$f$;
CREATE FUNCTION pg_temp.ayar(p_json text) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.dene(pg_temp.fx('admin'), format('SELECT public.teklif_ucreti_ayar_guncelle(%L::jsonb)', p_json))
$f$;
-- Iade: sonucun 'sonuc' alani ya da SQLSTATE.
CREATE FUNCTION pg_temp.iade(p_bakan uuid, p_ucret uuid, p_not text DEFAULT 'Asama 54b iade') RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_bakan, format('SELECT public.teklif_ucreti_iade(%L, %L) ->> ''sonuc''', p_ucret, p_not))
$f$;
CREATE FUNCTION pg_temp.talep_iade(p_bakan uuid, p_talep uuid, p_not text DEFAULT 'Asama 54b sahte talep') RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_bakan, format(
    'SELECT concat_ws('' '', ''kapatildi='' || (j ->> ''kapatildi''), ''iade='' || (j ->> ''iade''),
                      ''serbest='' || (j ->> ''serbest''), ''tutar='' || trim_scale((j ->> ''tutar'')::numeric))
       FROM public.teklif_talebi_iade(%L, %L) j', p_talep, p_not))
$f$;

-- Musteri tarafi (ya da baskasi) teklifleri goruldu diye isaretler: sayi ya da SQLSTATE.
CREATE FUNCTION pg_temp.gor(p_bakan uuid, VARIADIC p_teklifler uuid[]) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sayi(p_bakan, format('SELECT public.teklif_goruldu(%L::uuid[])', p_teklifler))
$f$;

-- Bakan teklifin durumunu degistirir: 'OK <son durum>' ya da 'SQLSTATE <son durum>'.
CREATE FUNCTION pg_temp.durum(p_bakan uuid, p_teklif uuid, p_durum text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  v := pg_temp.dene(p_bakan, format('UPDATE public.quotes SET status = %L WHERE id = %L', p_durum, p_teklif));
  RETURN v || ' ' || (SELECT q.status::text FROM public.quotes q WHERE q.id = p_teklif);
END $f$;

-- Sistem: teklifi suresi gecmis hale getirir (durumu degismez).
CREATE FUNCTION pg_temp.gecmis(p_teklif uuid) RETURNS text LANGUAGE sql AS $f$
  SELECT pg_temp.sistem(format(
    'UPDATE public.quotes SET created_at = now() - interval ''3 days'', expires_at = now() - interval ''1 hour''
      WHERE id = %L', p_teklif))
$f$;

-- Saglayici kimligiyle onizleme: durum|neden|sira|ucret|tahsilat|yeterli|kullanilabilir.
CREATE FUNCTION pg_temp.onizle(p_bakan uuid, p_alici uuid, p_sohbet uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  j jsonb;
  v text;
BEGIN
  PERFORM pg_temp.kimlik(p_bakan);
  BEGIN
    j := public.teklif_ucreti_onizle(p_alici, p_sohbet);
    v := concat_ws('|', j ->> 'durum', COALESCE(j ->> 'neden', '-'), COALESCE(j ->> 'sira', '-'),
                   COALESCE((j ->> 'ucret')::numeric::int::text, '-'),
                   COALESCE(j ->> 'tahsilat', '-'),
                   COALESCE(j -> 'bakiye' ->> 'yeterli', '-'),
                   COALESCE(trim_scale((j -> 'bakiye' ->> 'kullanilabilir')::numeric)::text, '-'));
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakiye ozeti (bakiyem) tek satirda.
CREATE FUNCTION pg_temp.bakiyem(p_bakan uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  j jsonb;
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    j := public.bakiyem();
    v := concat_ws('|', trim_scale((j ->> 'odenmis')::numeric), trim_scale((j ->> 'hediye')::numeric),
                   trim_scale((j ->> 'ayrilan')::numeric), trim_scale((j ->> 'kullanilabilir')::numeric),
                   trim_scale((j ->> 'cekilebilir')::numeric), j ->> 'tahsilat_acik',
                   trim_scale((j ->> 'en_az_yukleme')::numeric), ((j ->> 'ucretsiz_bitis') IS NOT NULL)::text);
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Degismezler: bozuk bir sey yoksa 'OK', varsa ilk bozuklugun adi.
--   1) her cuzdan = o saglayicinin defter degisimlerinin toplami
--   2) defter zinciri: her satirin sonrasi = onceki satirin sonrasi + degisim
--   3) ayrilmis ucretlerin kovalari toplami = cuzdandaki ayrilan
--   4) kesilmis her ucretin tam bir kesim satiri; bir ucretin en cok bir iade satiri
CREATE FUNCTION pg_temp.degismezler() RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  IF EXISTS (
    SELECT 1 FROM public.provider_wallets w
      LEFT JOIN (SELECT l.provider_id, sum(l.paid_delta) p, sum(l.gift_delta) g,
                        sum(l.held_paid_delta) hp, sum(l.held_gift_delta) hg
                   FROM public.wallet_ledger l GROUP BY 1) d ON d.provider_id = w.provider_id
     WHERE (w.paid_balance, w.gift_balance, w.held_paid, w.held_gift)
           IS DISTINCT FROM (COALESCE(d.p, 0), COALESCE(d.g, 0), COALESCE(d.hp, 0), COALESCE(d.hg, 0))) THEN
    RETURN 'cuzdan defter toplamina esit degil';
  END IF;
  IF EXISTS (
    SELECT 1 FROM (
      SELECT l.*,
             lag(l.paid_after, 1, 0::numeric) OVER x AS op, lag(l.gift_after, 1, 0::numeric) OVER x AS og,
             lag(l.held_paid_after, 1, 0::numeric) OVER x AS ohp, lag(l.held_gift_after, 1, 0::numeric) OVER x AS ohg
        FROM public.wallet_ledger l
       WHERE EXISTS (SELECT 1 FROM public.provider_wallets w WHERE w.provider_id = l.provider_id)
      WINDOW x AS (PARTITION BY l.provider_id ORDER BY l.id)) z
     WHERE (z.paid_after, z.gift_after, z.held_paid_after, z.held_gift_after)
           IS DISTINCT FROM (z.op + z.paid_delta, z.og + z.gift_delta,
                             z.ohp + z.held_paid_delta, z.ohg + z.held_gift_delta)) THEN
    RETURN 'defter zinciri kopuk';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.provider_wallets w
      LEFT JOIN (SELECT f.provider_id, sum(f.paid_part) p, sum(f.gift_part) g
                   FROM public.offer_fees f WHERE f.status = 'ayrildi' GROUP BY 1) a ON a.provider_id = w.provider_id
     WHERE (w.held_paid, w.held_gift) IS DISTINCT FROM (COALESCE(a.p, 0), COALESCE(a.g, 0))) THEN
    RETURN 'ayrilan tutar ayrilmis ucretlere esit degil';
  END IF;
  IF EXISTS (
    SELECT 1 FROM public.offer_fees f
     WHERE f.status = 'kesildi'
       AND (SELECT count(*) FROM public.wallet_ledger l
             WHERE l.offer_fee_id = f.id AND l.entry_type = 'kesim') <> 1)
     OR EXISTS (
    SELECT 1 FROM public.wallet_ledger l
     WHERE l.entry_type IN ('kesim', 'iade') AND l.offer_fee_id IS NOT NULL
     GROUP BY l.offer_fee_id, l.entry_type HAVING count(*) > 1) THEN
    RETURN 'kesim ya da iade satiri sayisi yanlis';
  END IF;
  RETURN 'OK';
END $f$;

-- ================================================================ KURGU
DO $$
DECLARE
  v_kat int;
BEGIN
  INSERT INTO fx VALUES
    ('admin',       '5a4e0000-0000-4000-8000-000000090001', NULL),
    ('m',           '5a4e0000-0000-4000-8000-000000040001', NULL),
    ('m2',          '5a4e0000-0000-4000-8000-000000040002', NULL),
    ('kurum',       '5a4e0000-0000-4000-8000-000000030003', NULL),
    ('kurum_uyesi', '5a4e0000-0000-4000-8000-000000031003', NULL);

  IF EXISTS (SELECT 1 FROM public.test_accounts t
              WHERE t.profile_id IN (pg_temp.fx('m'), pg_temp.fx('m2'), pg_temp.fx('kurum'))) THEN
    RAISE EXCEPTION 'kurgu: musteri hesaplarindan biri test hesabi olarak isaretli';
  END IF;

  INSERT INTO sag
  SELECT row_number() OVER (ORDER BY p.id), p.id
    FROM public.profiles p
    JOIN public.providers v ON v.id = p.id
   WHERE p.role = 'professional' AND p.is_published AND v.approval_status = 'approved'
     AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.provider_wallets w WHERE w.provider_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.wallet_ledger l WHERE l.provider_id = p.id)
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
   LIMIT 24;
  IF (SELECT count(*) FROM sag) <> 24 THEN
    RAISE EXCEPTION 'kurgu: 24 uygun saglayici bulunamadi (% bulundu)', (SELECT count(*) FROM sag);
  END IF;

  INSERT INTO public.service_categories (slug, name_tr)
  VALUES ('asama54b-test', 'Asama 54b test') RETURNING id INTO v_kat;
  INSERT INTO fx VALUES ('kat0', NULL, v_kat::text);

  -- Baslangic: ucretsiz donem dun bitti, tahsilat KAPALI, diger ayarlar varsayilan.
  UPDATE public.offer_fee_settings
     SET free_until = now() - interval '1 day', charging_enabled = false, min_topup = 250,
         step_pct = 0.15, max_offers = 5, max_offers_wide = 8,
         wide_recipient_threshold = 20, welcome_free_offers = 3;

  -- Saglayicilar ucretsiz donemden once onaylanmis; sag 24 yeni saglayici.
  -- Onay tarihi korumali alandir; kurgu icin koruma islem icinde gecici kapatilir.
  PERFORM set_config('kashe.sync_bypass', 'on', true);
  UPDATE public.providers SET approved_at = now() - interval '30 days' WHERE id IN (SELECT id FROM sag WHERE n < 24);
  UPDATE public.providers SET approved_at = now() WHERE id = pg_temp.s(24);
  PERFORM set_config('kashe.sync_bypass', 'off', true);
  IF (SELECT count(*) FROM public.providers pv JOIN sag g ON g.id = pv.id
       WHERE (g.n < 24 AND pv.approved_at = now() - interval '30 days')
          OR (g.n = 24 AND pv.approved_at = now())) <> 24 THEN
    RAISE EXCEPTION 'kurgu: saglayici onay tarihleri yazilamadi';
  END IF;

  INSERT INTO fx VALUES
    ('denetim0', NULL, (SELECT count(*)::text FROM public.admin_audit_log)),
    ('defter0', NULL, (SELECT count(*)::text FROM public.wallet_ledger));
END $$;

-- ===================================================== A. KAPALI GELIR
DO $$
DECLARE
  ta uuid;
  v text;
BEGIN
  ta := pg_temp.talep('ta', pg_temp.fx('m'), 5000, 5000, true, ARRAY[1, 21, 22, 23, 24]);

  v := pg_temp.teklif('q21', pg_temp.s(21), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(21)), ta, 5000);
  INSERT INTO sonuc VALUES
    (1, 'tahsilat kapali, ucretsiz donem bitmis: kayit golge, cuzdan acilmaz, defter yazilmaz',
        'OK golge|-|1|50|0|0 yok 0',
        v || ' ' || pg_temp.uc(pg_temp.s(21), ta) || ' ' || pg_temp.cuzdan(pg_temp.s(21)) || ' '
        || (SELECT count(*) - pg_temp.fxm('defter0')::int FROM public.wallet_ledger)),
    (2, 'tahsilat kapaliyken onizleme: golge, tahsilat yok, bakiye bilgisi yok',
        'golge|-|2|60|false|-|-',
        pg_temp.onizle(pg_temp.s(1), pg_temp.alici(ta, pg_temp.s(1)), NULL));

  v := pg_temp.ayar('{"charging_enabled": true}');
  INSERT INTO sonuc VALUES
    (3, 'yonetici tahsilati acar', 'OK true',
        v || ' ' || (SELECT s.charging_enabled::text FROM public.offer_fee_settings s));

  v := pg_temp.ayar('{"free_until": null}') || ' '
       || pg_temp.teklif('q22', pg_temp.s(22), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(22)), ta, 5000);
  INSERT INTO sonuc VALUES
    (4, 'tahsilat acik ama ucretsiz donem suruyor: golge / lansman, ayirma yok',
        'OK OK golge|lansman|2|60|0|0 yok',
        v || ' ' || pg_temp.uc(pg_temp.s(22), ta) || ' ' || pg_temp.cuzdan(pg_temp.s(22)));

  v := pg_temp.dene(pg_temp.fx('admin'),
         'SELECT public.teklif_ucreti_ayar_guncelle(jsonb_build_object(''free_until'', now() - interval ''1 day''))');
  INSERT INTO public.test_accounts (profile_id, note) VALUES (pg_temp.s(23), 'asama54b');
  v := v || ' ' || pg_temp.teklif('q23', pg_temp.s(23), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(23)), ta, 5000);
  INSERT INTO sonuc VALUES
    (5, 'tahsilat acik, test hesabi: ucretsiz / test_hesabi, ayirma yok',
        'OK OK ucretsiz|test_hesabi|3|65|0|0 yok',
        v || ' ' || pg_temp.uc(pg_temp.s(23), ta) || ' ' || pg_temp.cuzdan(pg_temp.s(23)));

  v := pg_temp.teklif('q24', pg_temp.s(24), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(24)), ta, 5000);
  INSERT INTO sonuc VALUES
    (6, 'tahsilat acik, yeni saglayicinin ilk teklifi: ucretsiz / ilk_teklifler, ayirma yok',
        'OK ucretsiz|ilk_teklifler|4|75|0|0 yok',
        v || ' ' || pg_temp.uc(pg_temp.s(24), ta) || ' ' || pg_temp.cuzdan(pg_temp.s(24)));
END $$;

-- ================================================ B. YUKLEME VE ERISIM
DO $$
DECLARE
  v text;
BEGIN
  INSERT INTO sonuc VALUES
    (7, 'bakiye_yukle: uye ve girissiz ziyaretci cagiramaz', '42501 42501',
        pg_temp.dene(pg_temp.s(1), format('SELECT public.bakiye_yukle(%L, 1000)', pg_temp.s(1))) || ' '
        || pg_temp.dene(NULL, format('SELECT public.bakiye_yukle(%L, 1000)', pg_temp.s(1))));

  v := pg_temp.yukle(pg_temp.s(1), 249.99) || ' ' || pg_temp.yukle(pg_temp.s(1), 250);
  INSERT INTO sonuc VALUES
    (8, 'en az yukleme 250 TL: 249,99 reddedilir, 250 kabul edilir', '22023 OK 250|0|0|0',
        v || ' ' || pg_temp.cuzdan(pg_temp.s(1))),
    (9, 'yukleme defter satiri: degisim ve sonrasi', 'yukleme:250/0/0/0=250/0/0/0',
        pg_temp.defter_son(pg_temp.s(1)));

  v := pg_temp.yukle(pg_temp.s(1), 100, true) || ' '
       || pg_temp.yukle(pg_temp.s(1), 100, true, NULL, 'Asama 54b hediye kredisi');
  INSERT INTO sonuc VALUES
    (10, 'hediye kredisi: aciklamasiz reddedilir; en az tutar aranmaz', '22023 OK 250|100|0|0',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(1)));

  v := pg_temp.yukle(pg_temp.s(18), 250, false, 'DEKONT-54B-1') || ' '
       || pg_temp.yukle(pg_temp.s(19), 250, false, 'DEKONT-54B-1');
  INSERT INTO sonuc VALUES
    (11, 'ayni referansla ikinci yukleme yazilmaz', 'OK 23505 250|0|0|0 yok',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(18)) || ' ' || pg_temp.cuzdan(pg_temp.s(19))),
    (12, 'musteri hesabina yukleme yapilamaz; gecersiz tutarlar reddedilir',
         'P0002 22023 22023 22023 22023',
         pg_temp.yukle(pg_temp.fx('m'), 500) || ' ' || pg_temp.yukle(pg_temp.s(2), 0) || ' '
         || pg_temp.yukle(pg_temp.s(2), -5) || ' ' || pg_temp.yukle(pg_temp.s(2), 1000000.01) || ' '
         || pg_temp.yukle(pg_temp.s(2), 300.005));

  INSERT INTO sonuc VALUES
    (13, 'cuzdan okuma: saglayici yalniz kendisininkini; musteri hic; yonetici hepsini; girissiz yetkisiz',
         '1 0 0 true 42501',
         pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.provider_wallets') || ' '
         || pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.provider_wallets WHERE provider_id <> auth.uid()') || ' '
         || pg_temp.sayi(pg_temp.fx('m'), 'SELECT count(*) FROM public.provider_wallets') || ' '
         || (pg_temp.sayi(pg_temp.fx('admin'), 'SELECT count(*) FROM public.provider_wallets')
             = pg_temp.sistem_deger('SELECT count(*) FROM public.provider_wallets'))::text || ' '
         || pg_temp.sayi(NULL, 'SELECT count(*) FROM public.provider_wallets')),
    (14, 'defter okuma: saglayici yalniz kendi satirlarini; musteri hic; girissiz yetkisiz', '2 0 0 42501',
         pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.wallet_ledger') || ' '
         || pg_temp.sayi(pg_temp.s(1), 'SELECT count(*) FROM public.wallet_ledger WHERE provider_id <> auth.uid()') || ' '
         || pg_temp.sayi(pg_temp.fx('m'), 'SELECT count(*) FROM public.wallet_ledger') || ' '
         || pg_temp.sayi(NULL, 'SELECT count(*) FROM public.wallet_ledger')),
    (15, 'uye cuzdana ve deftere dogrudan yazamaz (ekleme, guncelleme, silme)',
         '42501 42501 42501 42501 42501 42501',
         pg_temp.dene(pg_temp.s(1), format('INSERT INTO public.provider_wallets (provider_id, paid_balance) VALUES (%L, 9999)', pg_temp.s(2))) || ' '
         || pg_temp.dene(pg_temp.s(1), 'UPDATE public.provider_wallets SET paid_balance = 9999') || ' '
         || pg_temp.dene(pg_temp.s(1), 'DELETE FROM public.provider_wallets') || ' '
         || pg_temp.dene(pg_temp.s(1), format(
              'INSERT INTO public.wallet_ledger (provider_id, entry_type, paid_delta, paid_after, gift_after, held_paid_after, held_gift_after)
               VALUES (%L, ''yukleme'', 9999, 9999, 0, 0, 0)', pg_temp.s(1))) || ' '
         || pg_temp.dene(pg_temp.s(1), 'UPDATE public.wallet_ledger SET note = ''x''') || ' '
         || pg_temp.dene(pg_temp.s(1), 'DELETE FROM public.wallet_ledger')),
    (16, 'defter satiri sistem icin de degismez: guncelleme, silme ve bosaltma engelli', '42501 42501 42501',
         pg_temp.sistem('UPDATE public.wallet_ledger SET note = ''x''') || ' '
         || pg_temp.sistem('DELETE FROM public.wallet_ledger') || ' '
         || pg_temp.sistem('TRUNCATE public.wallet_ledger')),
    (17, 'bakiyem: bakiyesi olan, olmayan, girissiz',
         '250|100|0|350|250|true|250|true ; 0|0|0|0|0|true|250|true ; 42501',
         pg_temp.bakiyem(pg_temp.s(1)) || ' ; ' || pg_temp.bakiyem(pg_temp.s(2)) || ' ; ' || pg_temp.bakiyem(NULL));
END $$;

-- ========================================================== C. AYIRMA
DO $$
DECLARE
  t2 uuid; t3 uuid; t4 uuid;
  c uuid;
  v text;
BEGIN
  t2 := pg_temp.talep('t2', pg_temp.fx('m'), 30000, 50000, true, ARRAY[1, 2, 3, 4, 5, 6, 7, 8]);
  t3 := pg_temp.talep('t3', pg_temp.fx('m'), 5000, 5000, true, ARRAY[3]);

  c := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(2));
  v := pg_temp.teklif('q2', pg_temp.s(2), c, t2, 40000);
  INSERT INTO sonuc VALUES
    (18, 'bakiye yok: teklif reddedilir (TU002); teklif, ucret kaydi, cuzdan ve defter yazilmaz',
         'TU002 0 yok yok yok',
         v || ' ' || (SELECT count(*) FROM public.quotes q WHERE q.conversation_id = c) || ' '
         || pg_temp.uc(pg_temp.s(2), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(2)) || ' '
         || pg_temp.defter_tur(pg_temp.s(2)));

  v := pg_temp.teklif('q1', pg_temp.s(1), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(1)), t2, 40000);
  INSERT INTO sonuc VALUES
    (19, 'bakiye var: ucret ayrilir; once hediye kredisi (100), kalani odenmis bakiyeden (100)',
         'OK ayrildi|-|1|200|100|100 250|100|100|100',
         v || ' ' || pg_temp.uc(pg_temp.s(1), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(1))),
    (20, 'ayirma defter satiri: bakiye degismez, ayrilan artar; kullanilabilir 150',
         'ayirma:0/0/100/100=250/100/100/100 150 true',
         pg_temp.defter_son(pg_temp.s(1)) || ' '
         || trim_scale(public.fn_tu_kullanilabilir(pg_temp.s(1))) || ' '
         || (SELECT (f.held_at IS NOT NULL)::text FROM public.offer_fees f WHERE f.id = pg_temp.uc_id(pg_temp.s(1), t2)));

  v := pg_temp.yukle(pg_temp.s(3), 250);
  INSERT INTO sonuc VALUES
    (21, 'onizleme: tahsilat var; bakiyesi yeten ve yetmeyen saglayici',
         'OK ayrildi|-|2|230|true|true|250 ayrildi|-|2|230|true|false|0',
         v || ' ' || pg_temp.onizle(pg_temp.s(3), pg_temp.alici(t2, pg_temp.s(3)), NULL) || ' '
         || pg_temp.onizle(pg_temp.s(2), pg_temp.alici(t2, pg_temp.s(2)), NULL));

  v := pg_temp.teklif('q3', pg_temp.s(3), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(3)), t2, 40000);
  INSERT INTO sonuc VALUES
    (22, 'ikinci teklif 230 TL: ayrilir, kullanilabilir 20 kalir',
         'OK ayrildi|-|2|230|230|0 250|0|230|0',
         v || ' ' || pg_temp.uc(pg_temp.s(3), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(3)));

  v := pg_temp.teklif('q3b', pg_temp.s(3), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(3)), t3, 5000);
  INSERT INTO sonuc VALUES
    (23, 'ayrilan tutar sonraki teklifte hesaba katilir: kalan 20 TL, 50 TL''lik teklif reddedilir',
         'TU002 yok 250|0|230|0',
         v || ' ' || pg_temp.uc(pg_temp.s(3), t3) || ' ' || pg_temp.cuzdan(pg_temp.s(3)));

  v := pg_temp.yukle(pg_temp.s(4), 260) || ' ' || pg_temp.duzelt(pg_temp.s(4), -0.01, 0) || ' '
       || pg_temp.onizle(pg_temp.s(4), pg_temp.alici(t2, pg_temp.s(4)), NULL) || ' '
       || pg_temp.teklif('q4', pg_temp.s(4), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(4)), t2, 40000) || ' '
       || pg_temp.duzelt(pg_temp.s(4), 0.01, 0) || ' '
       || pg_temp.onizle(pg_temp.s(4), pg_temp.alici(t2, pg_temp.s(4)), NULL) || ' '
       || pg_temp.teklif('q4', pg_temp.s(4), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(4)), t2, 40000);
  INSERT INTO sonuc VALUES
    (24, 'sinir: bakiye ucretten 1 kurus azsa reddedilir, tam yetiyorsa ayrilir (260 TL); onizleme de ayni seyi soyler',
         'OK OK ayrildi|-|3|260|true|false|259.99 TU002 OK ayrildi|-|3|260|true|true|260 OK ayrildi|-|3|260|260|0 260|0|260|0',
         v || ' ' || pg_temp.uc(pg_temp.s(4), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(4)));

  c := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(5), '15k_30k');
  v := pg_temp.yukle(pg_temp.s(5), 250) || ' ' || pg_temp.teklif('q5', pg_temp.s(5), c, NULL, 22000);
  INSERT INTO sonuc VALUES
    (25, 'dogrudan teklifte de ucret ayrilir (butce araligi 15-30 bin: 100 TL)',
         'OK OK dogrudan ayrildi|-|1|100|100|0 250|0|100|0',
         v || ' ' || pg_temp.uc_sohbet(c) || ' ' || pg_temp.cuzdan(pg_temp.s(5)));

  v := pg_temp.teklif('q1b', pg_temp.s(1), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(1)), t2, 39000);
  INSERT INTO sonuc VALUES
    (26, 'ayni ise duzeltilmis teklif yeni ayirma yapmaz',
         'OK 250|100|100|100 yukleme,hediye,ayirma',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(1)) || ' ' || pg_temp.defter_tur(pg_temp.s(1)));

  t4 := pg_temp.talep('t4', pg_temp.fx('m'), 5000, 5000, true, ARRAY[6, 7]);
  v := pg_temp.yukle(pg_temp.s(6), 250) || ' ' || pg_temp.yukle(pg_temp.s(7), 250) || ' '
       || pg_temp.ayar('{"max_offers": 1}') || ' '
       || pg_temp.teklif('q6', pg_temp.s(6), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(6)), t4, 5000) || ' '
       || pg_temp.teklif('q7', pg_temp.s(7), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(7)), t4, 5000) || ' '
       || pg_temp.ayar('{"max_offers": 5}');
  INSERT INTO sonuc VALUES
    (27, 'kontenjan doluysa teklif TU001 ile reddedilir; bakiyeye dokunulmaz',
         'OK OK OK OK TU001 OK 250|0|50|0 250|0|0|0 yukleme',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(6)) || ' ' || pg_temp.cuzdan(pg_temp.s(7)) || ' '
         || pg_temp.defter_tur(pg_temp.s(7))),
    (28, 'ucreti ayrilan teklifle alici satiri yanitlandi yapilir', 'OK quoted',
         pg_temp.yanitla(pg_temp.s(6), t4, pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(6))));

  -- Ekip uyesi (atanan): sag 20, sag 8'in sohbetinde.
  c := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(8));
  INSERT INTO public.conversation_assignees (conversation_id, professional_id, assigned_by)
  VALUES (c, pg_temp.s(20), pg_temp.s(8));
  v := pg_temp.yukle(pg_temp.s(8), 300);
  INSERT INTO sonuc VALUES
    (29, 'onizleme: hesap sahibi kullanilabilir tutari gorur, ekip uyesi yalniz yeterli mi bilgisini',
         'OK ayrildi|-|4|290|true|true|300 ayrildi|-|4|290|true|true|-',
         v || ' ' || pg_temp.onizle(pg_temp.s(8), NULL, c) || ' ' || pg_temp.onizle(pg_temp.s(20), NULL, c));

  v := pg_temp.dene(pg_temp.s(20), format(
         'INSERT INTO public.quotes (id, conversation_id, sender_id, total_amount, services_description, expires_at, quote_request_id)
          VALUES (%L, %L, %L, 40000, ''Asama 54b ekip uyesi teklifi'', now() + interval ''3 days'', %L)',
         gen_random_uuid(), c, pg_temp.s(8), t2));
  INSERT INTO sonuc VALUES
    (30, 'ekip uyesinin gonderdigi teklifin ucreti hesap sahibinin bakiyesinden ayrilir',
         'OK ayrildi|-|4|290|290|0 300|0|290|0 yok',
         v || ' ' || pg_temp.uc(pg_temp.s(8), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(8)) || ' '
         || pg_temp.cuzdan(pg_temp.s(20)));
END $$;

-- =========================================================== D. KESIM
DO $$
DECLARE
  t2 uuid := pg_temp.fx('t2');
  t4 uuid := pg_temp.fx('t4');
  tk uuid;
  c uuid;
  v text;
BEGIN
  v := pg_temp.gor(pg_temp.fx('m'), pg_temp.fx('q1'));
  INSERT INTO sonuc VALUES
    (31, 'musteri teklifi gorur: ucret kesilir; hediye ve odenmis bakiye kendi kovasindan duser',
         '1 kesildi|-|1|200|100|100 150|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(1), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(1))),
    (32, 'kesim defter satiri; kesim ve gorulme zamani yazilir',
         'kesim:-100/-100/-100/-100=150/0/0/0 true true',
         pg_temp.defter_son(pg_temp.s(1)) || ' '
         || (SELECT (f.captured_at IS NOT NULL)::text || ' ' || (f.viewed_at IS NOT NULL)::text
               FROM public.offer_fees f WHERE f.id = pg_temp.uc_id(pg_temp.s(1), t2)));

  v := pg_temp.gor(pg_temp.fx('m'), pg_temp.fx('q1'), pg_temp.fx('q1b'));
  INSERT INTO sonuc VALUES
    (33, 'ayni isin ikinci teklifi de gorulur: yeni kesim yok, bakiye degismez',
         '1 150|0|0|0 yukleme,hediye,ayirma,kesim',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(1)) || ' ' || pg_temp.defter_tur(pg_temp.s(1)));

  v := pg_temp.gor(pg_temp.s(3), pg_temp.fx('q3')) || ' ' || pg_temp.gor(pg_temp.fx('m2'), pg_temp.fx('q3'));
  INSERT INTO sonuc VALUES
    (34, 'saglayici kendi teklifini, baska musteri baskasinin teklifini goruldu yapamaz: kesim yok',
         '0 0 ayrildi|-|2|230|230|0', v || ' ' || pg_temp.uc(pg_temp.s(3), t2));

  v := pg_temp.durum(pg_temp.fx('m'), pg_temp.fx('q3'), 'accepted');
  INSERT INTO sonuc VALUES
    (35, 'musteri goruldu kaydi olmadan kabul ederse ucret yine kesilir',
         'OK accepted kesildi|-|2|230|230|0 20|0|0|0 true',
         v || ' ' || pg_temp.uc(pg_temp.s(3), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(3)) || ' '
         || (SELECT (f.viewed_at IS NOT NULL)::text FROM public.offer_fees f
              WHERE f.id = pg_temp.uc_id(pg_temp.s(3), t2)));

  v := pg_temp.durum(pg_temp.fx('m'), pg_temp.fx('q4'), 'declined');
  INSERT INTO sonuc VALUES
    (36, 'musteri goruldu kaydi olmadan reddederse ucret yine kesilir',
         'OK declined kesildi|-|3|260|260|0 0|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(4), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(4)));

  c := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(5));
  v := pg_temp.sistem(format('UPDATE public.quotes SET status = ''declined'' WHERE id = %L', pg_temp.fx('q5')));
  INSERT INTO sonuc VALUES
    (37, 'teklifi sistem reddederse ucret kesilmez, serbest kalir',
         'OK dogrudan serbest|-|1|100|100|0 250|0|0|0 serbest:0/0/-100/0=250/0/0/0',
         v || ' ' || pg_temp.uc_sohbet(c) || ' ' || pg_temp.cuzdan(pg_temp.s(5)) || ' '
         || pg_temp.defter_son(pg_temp.s(5)));

  v := pg_temp.teklif('q6b', pg_temp.s(6), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(6)), t4, 4800) || ' '
       || pg_temp.gor(pg_temp.fx('m'), pg_temp.fx('q6b'));
  INSERT INTO sonuc VALUES
    (38, 'yalniz duzeltilmis teklif gorulurse isin ucreti bir kez kesilir',
         'OK 1 kesildi|-|1|50|50|0 200|0|0|0 yukleme,ayirma,kesim',
         v || ' ' || pg_temp.uc(pg_temp.s(6), t4) || ' ' || pg_temp.cuzdan(pg_temp.s(6)) || ' '
         || pg_temp.defter_tur(pg_temp.s(6)));

  tk := pg_temp.talep('tk', pg_temp.fx('kurum'), 5000, 5000, true, ARRAY[9]);
  v := pg_temp.yukle(pg_temp.s(9), 250) || ' '
       || pg_temp.teklif('q9', pg_temp.s(9), pg_temp.sohbet(pg_temp.fx('kurum'), pg_temp.s(9)), tk, 5000) || ' '
       || pg_temp.gor(pg_temp.fx('kurum_uyesi'), pg_temp.fx('q9'));
  INSERT INTO sonuc VALUES
    (39, 'kurum ekibinin uyesi gorunce de ucret kesilir',
         'OK OK 1 kesildi|-|1|50|50|0 200|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(9), tk) || ' ' || pg_temp.cuzdan(pg_temp.s(9)));
END $$;

-- ================================================= E. SERBEST BIRAKMA
DO $$
DECLARE
  t2 uuid := pg_temp.fx('t2');
  t5 uuid; t5b uuid;
  c uuid;
  v text;
  n int;
BEGIN
  t5  := pg_temp.talep('t5',  pg_temp.fx('m'), 5000, 5000, true, ARRAY[10, 11, 12]);
  t5b := pg_temp.talep('t5b', pg_temp.fx('m'), 5000, 5000, true, ARRAY[13, 14, 15]);
  FOR n IN 10 .. 15 LOOP
    PERFORM pg_temp.yukle(pg_temp.s(n), 250);
  END LOOP;

  v := pg_temp.teklif('q10', pg_temp.s(10), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(10)), t5, 5000) || ' '
       || pg_temp.durum(pg_temp.s(10), pg_temp.fx('q10'), 'withdrawn');
  INSERT INTO sonuc VALUES
    (40, 'gorulmeden geri cekilen teklifin ucreti serbest kalir',
         'OK OK withdrawn serbest|-|1|50|50|0 250|0|0|0 yukleme,ayirma,serbest',
         v || ' ' || pg_temp.uc(pg_temp.s(10), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(10)) || ' '
         || pg_temp.defter_tur(pg_temp.s(10)));

  v := pg_temp.durum(pg_temp.s(1), pg_temp.fx('q1'), 'withdrawn');
  INSERT INTO sonuc VALUES
    (41, 'gorulduktan sonra geri cekilen teklifin ucreti geri gelmez',
         'OK withdrawn kesildi|-|1|200|100|100 150|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(1), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(1)));

  v := pg_temp.teklif('q11', pg_temp.s(11), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(11)), t5, 5000) || ' '
       || pg_temp.gecmis(pg_temp.fx('q11')) || ' '
       || pg_temp.sistem('SELECT public.quotes_expire_stale()');
  INSERT INTO sonuc VALUES
    (42, 'suresi dolan teklif (gunluk sure sonu isi): ucret serbest kalir',
         'OK OK OK expired serbest|-|2|60|60|0 250|0|0|0',
         v || ' ' || (SELECT q.status::text FROM public.quotes q WHERE q.id = pg_temp.fx('q11')) || ' '
         || pg_temp.uc(pg_temp.s(11), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(11)));

  v := pg_temp.teklif('q12', pg_temp.s(12), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(12)), t5, 5000) || ' '
       || pg_temp.teklif('q12b', pg_temp.s(12), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(12)), t5, 4900) || ' '
       || pg_temp.durum(pg_temp.s(12), pg_temp.fx('q12'), 'withdrawn');
  INSERT INTO sonuc VALUES
    (43, 'iki teklifli iste biri geri cekilince ayirma surer (digeri hala bekliyor)',
         'OK OK OK withdrawn ayrildi|-|3|65|65|0 250|0|65|0',
         v || ' ' || pg_temp.uc(pg_temp.s(12), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(12)));
  v := pg_temp.durum(pg_temp.s(12), pg_temp.fx('q12b'), 'withdrawn');
  INSERT INTO sonuc VALUES
    (44, 'isin son bekleyen teklifi de geri cekilince ucret serbest kalir',
         'OK withdrawn serbest|-|3|65|65|0 250|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(12), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(12)));

  v := pg_temp.teklif('q13', pg_temp.s(13), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(13)), t5b, 5000) || ' '
       || pg_temp.gecmis(pg_temp.fx('q13')) || ' '
       || pg_temp.gor(pg_temp.fx('m'), pg_temp.fx('q13'));
  INSERT INTO sonuc VALUES
    (45, 'suresi gecmis (durumu henuz bekleyen) teklif gorulurse ucret kesilmez, serbest kalir',
         'OK OK 1 serbest|-|1|50|50|0 250|0|0|0 teklif sona erdikten sonra goruldu',
         v || ' ' || pg_temp.uc(pg_temp.s(13), t5b) || ' ' || pg_temp.cuzdan(pg_temp.s(13)) || ' '
         || pg_temp.defter_not(pg_temp.s(13)));

  v := pg_temp.teklif('q14', pg_temp.s(14), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(14)), t5b, 5000) || ' '
       || pg_temp.gecmis(pg_temp.fx('q14')) || ' '
       || pg_temp.teklif('q15', pg_temp.s(15), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(15)), t5b, 5000) || ' '
       || pg_temp.sistem_deger('SELECT public.teklif_ucreti_serbest_tara()');
  INSERT INTO sonuc VALUES
    (46, 'tarama: suresi gecmis teklifin ayirmasini birakir (1 kayit), acik teklifinkine dokunmaz',
         'OK OK OK 1 serbest|-|2|60|60|0 ayrildi|-|3|65|65|0 tarama: acik teklif kalmadi',
         v || ' ' || pg_temp.uc(pg_temp.s(14), t5b) || ' ' || pg_temp.uc(pg_temp.s(15), t5b) || ' '
         || pg_temp.defter_not(pg_temp.s(14))),
    (47, 'taramayi uye ve yonetici cagiramaz (yalniz zamanlanmis is)', '42501 42501',
         pg_temp.dene(pg_temp.s(1), 'SELECT public.teklif_ucreti_serbest_tara()') || ' '
         || pg_temp.dene(pg_temp.fx('admin'), 'SELECT public.teklif_ucreti_serbest_tara()'));

  v := pg_temp.onizle(pg_temp.s(10), pg_temp.alici(t5, pg_temp.s(10)), NULL) || ' '
       || pg_temp.teklif('q10b', pg_temp.s(10), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(10)), t5, 5000);
  INSERT INTO sonuc VALUES
    (48, 'serbest kalan ise yeni teklif: onizleme tahsilati bildirir, ucret yeniden ayrilir (geri cekip yeniden gondermek ucretsiz degil)',
         'serbest|-|1|50|true|true|250 OK ayrildi|-|1|50|50|0 250|0|50|0 yukleme,ayirma,serbest,ayirma',
         v || ' ' || pg_temp.uc(pg_temp.s(10), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(10)) || ' '
         || pg_temp.defter_tur(pg_temp.s(10)));
  v := pg_temp.gor(pg_temp.fx('m'), pg_temp.fx('q10b'));
  INSERT INTO sonuc VALUES
    (49, 'yeniden ayrilan ucret, yeni teklif gorulunce kesilir',
         '1 kesildi|-|1|50|50|0 200|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(10), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(10)));

  c := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(11));
  v := pg_temp.cek(pg_temp.s(11), 250) || ' '
       || pg_temp.teklif('q11b', pg_temp.s(11), c, t5, 5000);
  INSERT INTO sonuc VALUES
    (50, 'yeniden ayirmada bakiye yetmezse yeni teklif reddedilir',
         'OK TU002 1 serbest|-|2|60|60|0 0|0|0|0',
         v || ' ' || (SELECT count(*) FROM public.quotes q WHERE q.conversation_id = c) || ' '
         || pg_temp.uc(pg_temp.s(11), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(11)));

  v := pg_temp.ayar('{"charging_enabled": false}') || ' '
       || pg_temp.teklif('q12c', pg_temp.s(12), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(12)), t5, 4800) || ' '
       || pg_temp.ayar('{"charging_enabled": true}');
  INSERT INTO sonuc VALUES
    (51, 'tahsilat kapaliyken serbest kalan ise yeni teklif: ucret yeniden ayrilmaz',
         'OK OK OK serbest|-|3|65|65|0 250|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(12), t5) || ' ' || pg_temp.cuzdan(pg_temp.s(12)));

  c := pg_temp.sohbet(pg_temp.fx('m2'), pg_temp.s(5));
  v := pg_temp.teklif('q5b', pg_temp.s(5), c, NULL, 21000);
  INSERT INTO sonuc VALUES
    (80, 'dogrudan teklifte de serbest kalan ise yeni teklif gelince ucret yeniden ayrilir',
         'OK dogrudan ayrildi|-|1|100|100|0 250|0|100|0',
         v || ' ' || pg_temp.uc_sohbet(c) || ' ' || pg_temp.cuzdan(pg_temp.s(5)));

  c := pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(15));
  v := pg_temp.sistem(format('DELETE FROM public.conversations WHERE id = %L', c));
  INSERT INTO sonuc VALUES
    (52, 'sohbet silinirse ayrilan tutar serbest kalir; ucret kaydi gider, defter satirlari kalir',
         'OK yok 250|0|0|0 serbest:0/0/-65/0=250/0/0/0 ucret kaydi silindi yukleme,ayirma,serbest',
         v || ' ' || pg_temp.uc(pg_temp.s(15), t5b) || ' ' || pg_temp.cuzdan(pg_temp.s(15)) || ' '
         || pg_temp.defter_son(pg_temp.s(15)) || ' ' || pg_temp.defter_not(pg_temp.s(15)) || ' '
         || pg_temp.defter_tur(pg_temp.s(15)));

  v := pg_temp.sistem(format('DELETE FROM public.offer_fees WHERE id = %L', pg_temp.uc_id(pg_temp.s(6), pg_temp.fx('t4'))));
  INSERT INTO sonuc VALUES
    (53, 'kesilmis ucretin kaydi silinirse bakiye degismez, defter kalir',
         'OK yok 200|0|0|0 yukleme,ayirma,kesim',
         v || ' ' || pg_temp.uc(pg_temp.s(6), pg_temp.fx('t4')) || ' ' || pg_temp.cuzdan(pg_temp.s(6)) || ' '
         || pg_temp.defter_tur(pg_temp.s(6)));
END $$;

-- ============================================================ F. IADE
DO $$
DECLARE
  t2 uuid := pg_temp.fx('t2');
  ta uuid := pg_temp.fx('ta');
  t6 uuid; t7 uuid;
  u1 uuid := pg_temp.uc_id(pg_temp.s(1), pg_temp.fx('t2'));
  v text;
BEGIN
  INSERT INTO sonuc VALUES
    (54, 'iade fonksiyonlarini uye ve girissiz ziyaretci cagiramaz', '42501 42501 42501 42501',
         pg_temp.iade(pg_temp.s(1), u1) || ' ' || pg_temp.talep_iade(pg_temp.s(1), t2) || ' '
         || pg_temp.iade(NULL, u1) || ' ' || pg_temp.talep_iade(NULL, t2)),
    (55, 'iade aciklamasiz yapilamaz', '22023 22023',
         pg_temp.iade(pg_temp.fx('admin'), u1, '') || ' ' || pg_temp.talep_iade(pg_temp.fx('admin'), t2, 'x'));

  v := pg_temp.iade(pg_temp.fx('admin'), u1);
  INSERT INTO sonuc VALUES
    (56, 'yonetici kesilmis ucreti iade eder: para ciktigi kovalara doner',
         'iade iade|-|1|200|100|100 250|100|0|0 iade:100/100/0/0=250/100/0/0',
         v || ' ' || pg_temp.uc(pg_temp.s(1), t2) || ' ' || pg_temp.cuzdan(pg_temp.s(1)) || ' '
         || pg_temp.defter_son(pg_temp.s(1)));
  v := pg_temp.iade(pg_temp.fx('admin'), u1);
  INSERT INTO sonuc VALUES
    (57, 'ayni ucret ikinci kez iade edilmez', 'yok 250|100|0|0 1',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(1)) || ' '
         || (SELECT count(*) FROM public.wallet_ledger l WHERE l.offer_fee_id = u1 AND l.entry_type = 'iade'));

  t6 := pg_temp.talep('t6', pg_temp.fx('m'), 5000, 5000, true, ARRAY[16]);
  v := pg_temp.yukle(pg_temp.s(16), 250) || ' '
       || pg_temp.teklif('q16', pg_temp.s(16), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(16)), t6, 5000) || ' '
       || pg_temp.iade(pg_temp.fx('admin'), pg_temp.uc_id(pg_temp.s(16), t6));
  INSERT INTO sonuc VALUES
    (58, 'ayrilmis (kesilmemis) ucretin iadesi: ayirma birakilir, kayit iade olur',
         'OK OK serbest iade|-|1|50|50|0 250|0|0|0 yukleme,ayirma,serbest',
         v || ' ' || pg_temp.uc(pg_temp.s(16), t6) || ' ' || pg_temp.cuzdan(pg_temp.s(16)) || ' '
         || pg_temp.defter_tur(pg_temp.s(16)));
  v := pg_temp.onizle(pg_temp.s(16), pg_temp.alici(t6, pg_temp.s(16)), NULL) || ' '
       || pg_temp.teklif('q16b', pg_temp.s(16), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(16)), t6, 4900);
  INSERT INTO sonuc VALUES
    (59, 'iade edilen ise yeni teklif: onizleme tahsilat bildirmez, ucret yeniden ayrilmaz',
         'iade|-|1|50|false|-|- OK iade|-|1|50|50|0 250|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(16), t6) || ' ' || pg_temp.cuzdan(pg_temp.s(16)));

  v := pg_temp.iade(pg_temp.fx('admin'), pg_temp.uc_id(pg_temp.s(21), ta));
  INSERT INTO sonuc VALUES
    (60, 'golge kaydin iadesi yoktur (para hareketi olmamisti)', 'yok golge|-|1|50|0|0 yok',
         v || ' ' || pg_temp.uc(pg_temp.s(21), ta) || ' ' || pg_temp.cuzdan(pg_temp.s(21)));

  -- Talep iadesi: t7'de bir golge, bir kesilmis, bir ayrilmis ucret.
  t7 := pg_temp.talep('t7', pg_temp.fx('m'), 5000, 5000, true, ARRAY[17, 18, 19, 20]);
  v := pg_temp.ayar('{"charging_enabled": false}') || ' '
       || pg_temp.teklif('q17', pg_temp.s(17), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(17)), t7, 5000) || ' '
       || pg_temp.ayar('{"charging_enabled": true}') || ' '
       || pg_temp.yukle(pg_temp.s(19), 250) || ' '
       || pg_temp.teklif('q18', pg_temp.s(18), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(18)), t7, 5000) || ' '
       || pg_temp.teklif('q19', pg_temp.s(19), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(19)), t7, 5000) || ' '
       || pg_temp.gor(pg_temp.fx('m'), pg_temp.fx('q18'));
  v := v || ' ' || pg_temp.cuzdan(pg_temp.s(18)) || ' ' || pg_temp.cuzdan(pg_temp.s(19)) || ' -> '
       || pg_temp.talep_iade(pg_temp.fx('admin'), t7);
  INSERT INTO sonuc VALUES
    (61, 'talep iadesi (once: bir golge, bir kesilmis, bir ayrilmis ucret): talep kapanir; kesilmis ucret iade edilir, ayrilmis ucret birakilir, golge kayda dokunulmaz',
         'OK OK OK OK OK OK 1 190|0|0|0 250|0|65|0 -> kapatildi=true iade=1 serbest=1 tutar=60 closed golge|-|1|50|0|0 iade|-|2|60|60|0 iade|-|3|65|65|0',
         v || ' ' || (SELECT q.status::text FROM public.quote_requests q WHERE q.id = t7) || ' '
         || pg_temp.uc(pg_temp.s(17), t7) || ' ' || pg_temp.uc(pg_temp.s(18), t7) || ' '
         || pg_temp.uc(pg_temp.s(19), t7)),
    (62, 'talep iadesinden sonra bakiyeler eski haline doner', '250|0|0|0 250|0|0|0',
         pg_temp.cuzdan(pg_temp.s(18)) || ' ' || pg_temp.cuzdan(pg_temp.s(19)));

  v := pg_temp.yukle(pg_temp.s(20), 250) || ' '
       || pg_temp.teklif('q20', pg_temp.s(20), pg_temp.sohbet(pg_temp.fx('m'), pg_temp.s(20)), t7, 5000);
  INSERT INTO sonuc VALUES
    (63, 'iade edilip kapatilan talebe yeni teklif verilemez; bakiyeye dokunulmaz',
         'OK 22023 yok 250|0|0|0',
         v || ' ' || pg_temp.uc(pg_temp.s(20), t7) || ' ' || pg_temp.cuzdan(pg_temp.s(20))),
    (64, 'ayni talebin ikinci iadesi hicbir sey yapmaz', 'kapatildi=false iade=0 serbest=0 tutar=0',
         pg_temp.talep_iade(pg_temp.fx('admin'), t7)),
    (65, 'olmayan ucret ve olmayan talep icin iade: bulunamadi', 'P0002 P0002',
         pg_temp.iade(pg_temp.fx('admin'), gen_random_uuid()) || ' '
         || pg_temp.talep_iade(pg_temp.fx('admin'), gen_random_uuid()));
END $$;

-- ================================================ G. CEKIM VE DUZELTME
DO $$
DECLARE
  v text;
BEGIN
  v := pg_temp.yukle(pg_temp.s(22), 100, true, NULL, 'Asama 54b yalniz hediye');
  INSERT INTO sonuc VALUES
    (66, 'cekim: cekilebilirden fazlasi ve hediye kredisi cekilemez; aciklama zorunlu',
         'OK 22023 22023 22023 P0002',
         v || ' ' || pg_temp.cek(pg_temp.s(1), 250.01) || ' ' || pg_temp.cek(pg_temp.s(22), 50) || ' '
         || pg_temp.cek(pg_temp.s(1), 100, '') || ' ' || pg_temp.cek(pg_temp.s(2), 10));

  v := pg_temp.cek(pg_temp.s(1), 200);
  INSERT INTO sonuc VALUES
    (67, 'cekim: odenmis bakiye duser, hediye kredisine dokunulmaz',
         'OK 50|100|0|0 cekim:-200/0/0/0=50/100/0/0',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(1)) || ' ' || pg_temp.defter_son(pg_temp.s(1)));

  v := pg_temp.cek(pg_temp.s(8), 100) || ' ' || pg_temp.cek(pg_temp.s(8), 10);
  INSERT INTO sonuc VALUES
    (68, 'bekleyen teklife ayrilmis tutar cekilemez (300 bakiye, 290 ayrilan: 100 olmaz, 10 olur)',
         '22023 OK 290|0|290|0', v || ' ' || pg_temp.cuzdan(pg_temp.s(8)));

  v := pg_temp.duzelt(pg_temp.s(22), 0, -50, '') || ' ' || pg_temp.duzelt(pg_temp.s(22), 0, 0) || ' '
       || pg_temp.duzelt(pg_temp.s(8), -10, 0) || ' ' || pg_temp.duzelt(pg_temp.fx('m'), 100, 0) || ' '
       || pg_temp.duzelt(pg_temp.s(22), 0, -50);
  INSERT INTO sonuc VALUES
    (69, 'duzeltme: aciklamasiz, sifir, ayrilanin altina indiren ve musteriye yapilan reddedilir; gecerli olan yazilir',
         '22023 22023 22023 P0002 OK 0|50|0|0 duzeltme:0/-50/0/0=0/50/0/0',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(22)) || ' ' || pg_temp.defter_son(pg_temp.s(22))),
    (70, 'cekim ve duzeltmeyi uye cagiramaz', '42501 42501',
         pg_temp.dene(pg_temp.s(1), format('SELECT public.bakiye_cek(%L, 10, NULL, ''kendi kendime'')', pg_temp.s(1))) || ' '
         || pg_temp.dene(pg_temp.s(1), format('SELECT public.bakiye_duzelt(%L, 1000, 0, ''kendi kendime'')', pg_temp.s(1)))),
    (71, 'yonetici islemleri denetim kaydina yazilir (alti islem turu)',
         'offer_fee_refund,quote_request_refund,wallet_adjust,wallet_gift,wallet_payout,wallet_topup',
         (SELECT string_agg(DISTINCT a.action, ',' ORDER BY a.action)
            FROM public.admin_audit_log a
           WHERE a.created_at = now() AND a.admin_id = pg_temp.fx('admin')
             AND a.action IN ('offer_fee_refund', 'quote_request_refund', 'wallet_adjust',
                              'wallet_gift', 'wallet_payout', 'wallet_topup')));
END $$;

-- ========================================== H. DEGISMEZLER VE KORUMA
DO $$
DECLARE
  u3 uuid := pg_temp.uc_id(pg_temp.s(3), pg_temp.fx('t2'));
  j jsonb;
  v text;
BEGIN
  INSERT INTO sonuc VALUES
    (72, 'degismezler: cuzdan = defter toplami, defter zinciri, ayrilan = ayrilmis ucretler, tek kesim / tek iade',
         'OK', pg_temp.degismezler()),
    (73, 'cuzdan eksiye dusemez; ayrilan bakiyeyi asamaz (tablo kisitlari)', '23514 23514',
         pg_temp.sistem(format('UPDATE public.provider_wallets SET paid_balance = -1 WHERE provider_id = %L', pg_temp.s(1))) || ' '
         || pg_temp.sistem(format('UPDATE public.provider_wallets SET held_paid = paid_balance + 1 WHERE provider_id = %L', pg_temp.s(1)))),
    (74, 'bir ucret iki kez kesilemez (tekillik indeksi); defter bicimi korunur (eksi yukleme yazilamaz)',
         '23505 23514',
         pg_temp.sistem(format(
           'INSERT INTO public.wallet_ledger (provider_id, entry_type, paid_delta, held_paid_delta,
                                              paid_after, gift_after, held_paid_after, held_gift_after, offer_fee_id)
            VALUES (%L, ''kesim'', -1, -1, 0, 0, 0, 0, %L)', pg_temp.s(3), u3)) || ' '
         || pg_temp.sistem(format(
           'INSERT INTO public.wallet_ledger (provider_id, entry_type, paid_delta,
                                              paid_after, gift_after, held_paid_after, held_gift_after)
            VALUES (%L, ''yukleme'', -5, 0, 0, 0, 0)', pg_temp.s(3))));

  v := pg_temp.dene(pg_temp.s(1), 'SELECT public.teklif_ucreti_ayar_guncelle(''{"charging_enabled": false}'')') || ' '
       || pg_temp.ayar('{"min_topup": 0}') || ' ' || pg_temp.ayar('{"min_topup": 500}') || ' '
       || pg_temp.yukle(pg_temp.s(2), 300) || ' ' || pg_temp.ayar('{"min_topup": 250}') || ' '
       || pg_temp.yukle(pg_temp.s(2), 300);
  INSERT INTO sonuc VALUES
    (75, 'ayar: uye tahsilati kapatamaz; en az yukleme 0 olamaz; 500 yapilinca 300 TL yuklenemez',
         '42501 23514 OK 22023 OK OK 300|0|0|0', v || ' ' || pg_temp.cuzdan(pg_temp.s(2)));

  PERFORM pg_temp.kimlik(pg_temp.fx('admin'));
  j := public.teklif_ucreti_ozeti(30);
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO sonuc VALUES
    (76, 'yonetici ozeti: bakiye toplamlari cuzdanlarla, kesim sayisi defterle ayni; ayarda tahsilat gorunur',
         'true true true true',
         ((j -> 'bakiye' ->> 'odenmis')::numeric = (SELECT sum(w.paid_balance) FROM public.provider_wallets w))::text || ' '
         || ((j -> 'bakiye' ->> 'cuzdan')::int = (SELECT count(*) FROM public.provider_wallets))::text || ' '
         || ((SELECT (x ->> 'kayit')::int FROM jsonb_array_elements(j -> 'defter') x WHERE x ->> 'tur' = 'kesim')
             = (SELECT count(*) FROM public.wallet_ledger l
                 WHERE l.entry_type = 'kesim' AND l.created_at >= now() - interval '30 days'))::text || ' '
         || COALESCE((j -> 'ayar' ->> 'charging_enabled'), '-'));

  INSERT INTO sonuc VALUES
    (77, 'musteri bakiye ve defterden hicbir sey gormez; bakiyem sifir doner', '0 0 0|0|0|0|0|true|250|true',
         pg_temp.sayi(pg_temp.fx('m'), 'SELECT count(*) FROM public.provider_wallets') || ' '
         || pg_temp.sayi(pg_temp.fx('m'), 'SELECT count(*) FROM public.wallet_ledger') || ' '
         || pg_temp.bakiyem(pg_temp.fx('m')));

  v := pg_temp.sistem(format('DELETE FROM public.provider_wallets WHERE provider_id = %L', pg_temp.s(1))) || ' '
       || pg_temp.sistem(format('DELETE FROM public.provider_wallets WHERE provider_id = %L', pg_temp.s(22)));
  INSERT INTO sonuc VALUES
    (78, 'odenmis bakiyesi olan cuzdan silinemez; yalniz hediyesi olan silinir, defteri kalir',
         '55000 OK 50|100|0|0 yok hediye,duzeltme',
         v || ' ' || pg_temp.cuzdan(pg_temp.s(1)) || ' ' || pg_temp.cuzdan(pg_temp.s(22)) || ' '
         || pg_temp.defter_tur(pg_temp.s(22))),
    (79, 'degismezler butun testlerden sonra da saglanir', 'OK', pg_temp.degismezler());
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 999, 'OZET', '80 GECTI / 80',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
