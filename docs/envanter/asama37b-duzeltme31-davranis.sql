-- =============================================================================
-- ASAMA 37b - Duzeltme 31 DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE CALISTIRILMAZ.
-- Sinanan:
--   - my_crew_jobs: ekibe alinan kisi kendi isini gorur; fiyat / musteri / not
--     donmez; onaylanmamis diger uyelerin adi donmez; baskasi goremez
--   - ekip bildirimlerinin baglantisi (/islerim/ekip/<uye>)
--   - ayni kisi ayni rolde ikinci kez eklenemez (saglayici, havuz kaydi, havuz
--     kaydindan turetilen saglayici)
--   - admin_conversion_summary: yalniz yonetici; sayilar tanima uyuyor
--   - Duzeltme 31-B: tekrar engeli yetki kontrolunden SONRA calisir (yetkisiz
--     cagiran 42501 alir; "bu kisi ekipte" bilgisi sizmaz)
-- Fikstur SABIT DEGIL: dalda bir ajans, havuzunda Kashe uyesine bagli bir kayit,
-- ajansla ilgisi olmayan profesyoneller ve bir musteri secilir; etkinlik, ekip,
-- teklif dosyasi, rezervasyon ve sohbetler islemin icinde eklenir.
-- Sonuc tablosunda hepsi GECTI olmali (23 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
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

-- Bakan olarak tek deger donduren sorgu: deger (metin) / BOS / ENGEL (hata).
-- p_bakan NULL ise girissiz (anon).
CREATE FUNCTION pg_temp.sor(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  r text;
BEGIN
  IF p_bakan IS NULL THEN
    PERFORM pg_temp.anonim();
  ELSE
    PERFORM pg_temp.kimlik(p_bakan);
  END IF;
  BEGIN
    EXECUTE p_sql INTO r;
    r := COALESCE(r, 'BOS');
  EXCEPTION WHEN OTHERS THEN r := 'ENGEL';
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN r;
END $f$;

-- Bakan olarak bir yazma komutu: TAMAM / hata kodu (SQLSTATE).
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  r text := 'TAMAM';
BEGIN
  PERFORM pg_temp.kimlik(p_bakan);
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN r := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN r;
END $f$;

-- Yonetici gozuyle donusum sayilari: "talep|24s payda|24s teklif|teklif|anlasma"
CREATE FUNCTION pg_temp.donusum(p_admin uuid) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  j jsonb;
BEGIN
  PERFORM pg_temp.kimlik(p_admin);
  j := public.admin_conversion_summary(30);
  PERFORM pg_temp.kimlik(NULL);
  RETURN (j ->> 'requests') || '|' || (j ->> 'base_24h') || '|' || (j ->> 'quoted_24h')
         || '|' || (j ->> 'quoted') || '|' || (j ->> 'deals');
END $f$;

CREATE FUNCTION pg_temp.fark(p_once text, p_sonra text) RETURNS text LANGUAGE sql AS $f$
  SELECT string_agg((s.d::bigint - o.d::bigint)::text, '|' ORDER BY o.i)
    FROM unnest(string_to_array(p_once, '|')) WITH ORDINALITY AS o(d, i)
    JOIN unnest(string_to_array(p_sonra, '|')) WITH ORDINALITY AS s(d, i) ON s.i = o.i
$f$;

-- ---------------------------------------------------------------- fikstur + testler
DO $$
DECLARE
  v_admin uuid := '5a4e0000-0000-4000-8000-000000090001';
  v_org uuid;
  v_hesap uuid;
  v_org_ad text;
  v_musteri uuid;
  v_p1 uuid; v_p2 uuid; v_p3 uuid; v_p4 uuid;
  v_havuz_kaydi uuid;      -- ajansin havuzunda, Kashe uyesine bagli kayit
  v_havuz_saglayici uuid;  -- o kaydin saglayicisi
  v_harici uuid;           -- islemde eklenen harici havuz kaydi
  v_r1 int; v_r2 int; v_r3 int;
  v_r1_ad text; v_r2_ad text;
  v_sehir int; v_sehir_ad text; v_tur_ad text;
  v_etkinlik uuid; v_ekip uuid;
  v_u1 uuid; v_u2 uuid; v_u3 uuid;
  v_teklif uuid; v_surum uuid; v_rez uuid;
  v_isler text := 'SELECT public.my_crew_jobs()';
  v_once text; v_sonra text;
  v_s uuid[]; v_sohbet uuid; v_talep uuid; v_kat int;
  v_beklenen text;
BEGIN
  -- Havuzunda Kashe uyesine (saglayiciya) bagli kayit olan bir ajans + kendi hesabi
  SELECT o.id, o.legacy_profile_id, o.display_name, t.id, p.id
    INTO v_org, v_hesap, v_org_ad, v_havuz_kaydi, v_havuz_saglayici
    FROM public.organizations o
    JOIN public.organization_talent_records t ON t.organization_id = o.id AND t.talent_id IS NOT NULL
    JOIN public.providers p ON p.talent_id = t.talent_id AND p.provider_type = 'professional'
   WHERE o.account_type = 'agency' AND o.legacy_profile_id IS NOT NULL
   ORDER BY o.id, t.id
   LIMIT 1;
  IF v_org IS NULL THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: havuzunda Kashe uyesi olan ajans yok';
  END IF;

  SELECT id INTO v_musteri FROM public.profiles
   WHERE role = 'client' AND email LIKE 'sahne+%' ORDER BY id LIMIT 1;

  -- Ajansla ilgisi olmayan, adi iki sozcuklu dort profesyonel; musteriyle sohbeti yok
  SELECT array_agg(id ORDER BY id) INTO v_s
    FROM (SELECT p.id
            FROM public.providers p
           WHERE p.provider_type = 'professional'
             AND p.id <> v_havuz_saglayici
             AND p.display_name ~ '^\S+ \S+$'
             AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om
                              WHERE om.organization_id = v_org AND om.user_id = p.id)
             AND NOT EXISTS (SELECT 1 FROM public.organization_talent_records t
                              WHERE t.organization_id = v_org AND t.talent_id = p.talent_id)
             AND NOT EXISTS (SELECT 1 FROM public.conversations c
                              WHERE c.customer_id = v_musteri AND c.professional_id = p.id)
           ORDER BY p.id
           LIMIT 4) s;
  IF COALESCE(array_length(v_s, 1), 0) < 4 THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: dort bagimsiz profesyonel yok';
  END IF;
  v_p1 := v_s[1]; v_p2 := v_s[2]; v_p3 := v_s[3]; v_p4 := v_s[4];

  SELECT id, name_tr INTO v_r1, v_r1_ad FROM public.service_roles WHERE is_active ORDER BY id LIMIT 1;
  SELECT id, name_tr INTO v_r2, v_r2_ad FROM public.service_roles WHERE is_active ORDER BY id OFFSET 1 LIMIT 1;
  SELECT id INTO v_r3 FROM public.service_roles WHERE is_active ORDER BY id OFFSET 2 LIMIT 1;
  SELECT id, name INTO v_sehir, v_sehir_ad FROM public.turkish_cities ORDER BY id LIMIT 1;
  SELECT name_tr INTO v_tur_ad FROM public.event_types WHERE key = 'corporate';

  -- Ajansin etkinligi ve ekibi
  INSERT INTO public.events (owner_user_id, organization_id, event_type, title, start_date, city_id, status)
  VALUES (v_hesap, v_org, 'corporate', 'Asama37 etkinligi', current_date + 30, v_sehir, 'confirmed')
  RETURNING id INTO v_etkinlik;
  INSERT INTO public.crews (event_id, organization_id, created_by)
  VALUES (v_etkinlik, v_org, v_hesap) RETURNING id INTO v_ekip;

  -- Uyeler: p1 (rol 1, onerildi), p2 (rol 2, onaylandi), p3 (rol 1, onerildi)
  INSERT INTO public.crew_members (crew_id, role_id, provider_id, status, note)
  VALUES (v_ekip, v_r1, v_p1, 'proposed', 'ic not - gorunmemeli') RETURNING id INTO v_u1;
  INSERT INTO public.crew_members (crew_id, role_id, provider_id, status)
  VALUES (v_ekip, v_r2, v_p2, 'confirmed') RETURNING id INTO v_u2;
  INSERT INTO public.crew_members (crew_id, role_id, provider_id, status)
  VALUES (v_ekip, v_r1, v_p3, 'proposed') RETURNING id INTO v_u3;

  INSERT INTO fx VALUES ('admin', v_admin), ('hesap', v_hesap), ('p1', v_p1), ('p2', v_p2),
                        ('p3', v_p3), ('p4', v_p4), ('u1', v_u1), ('u2', v_u2);

  -- T1 kisa ad
  INSERT INTO sonuc VALUES (1, 'kisa ad: son sozcuk bas harfe iner', 'İlker S.|ali can İ.|Tek|BOS',
    public.fn_duz31_kisa_ad('İlker Sezer') || '|' || public.fn_duz31_kisa_ad('  ali   can ilhan ')
    || '|' || public.fn_duz31_kisa_ad('Tek') || '|' || COALESCE(public.fn_duz31_kisa_ad('  '), 'BOS'));

  -- T2 "ekibine ekledi" bildirimi is ozeti sayfasina gider
  INSERT INTO sonuc VALUES (2, 'ekleme bildirimi is sayfasina gider', '/islerim/ekip/' || v_u1::text,
    (SELECT link FROM public.notifications
      WHERE user_id = v_p1 AND type = 'team' AND body LIKE '%Asama37 etkinligi%'
      ORDER BY created_at DESC LIMIT 1));

  -- T3 ekibe alinan kisi isini gorur (temel alanlar)
  v_beklenen := 'proposed|draft|confirmed|Asama37 etkinligi|' || v_tur_ad || '|' || v_sehir_ad || '|'
                || v_r1_ad || '|organization|' || v_org_ad || '|false';
  INSERT INTO sonuc VALUES (3, 'uye kendi isini gorur', '1|' || v_beklenen,
    pg_temp.sor(v_p1, 'SELECT jsonb_array_length(j)::text || ''|'' || (j->0->>''member_status'') || ''|'' || (j->0->>''crew_status'')
       || ''|'' || (j->0->>''event_status'') || ''|'' || (j->0->>''event_title'') || ''|'' || (j->0->>''event_type'')
       || ''|'' || (j->0->>''city'') || ''|'' || (j->0->>''role'') || ''|'' || (j->0->>''builder_kind'')
       || ''|'' || (j->0->>''builder_name'') || ''|'' || (j->0->>''booked'') FROM (' || v_isler || ' AS j) s'));

  -- T4 donen alanlar SABIT: fiyat, musteri, not yok
  INSERT INTO sonuc VALUES (4, 'donen alanlar sabit (fiyat / musteri / not yok)',
    'added_at,booked,builder_kind,builder_name,builder_provider_id,city,crew_status,end_date,end_time,event_status,event_title,event_type,member_id,member_status,others,others_pending,role,start_date,start_time',
    pg_temp.sor(v_p1, 'SELECT string_agg(k, '','' ORDER BY k) FROM (SELECT jsonb_object_keys(j->0) AS k FROM (' || v_isler || ' AS j) s) t'));

  -- T5 diger uyeler: yalniz ONAYLI olan, kisa adla; netlesmeyen sayi olarak
  INSERT INTO sonuc VALUES (5, 'diger uyeler: yalniz onayli, kisa ad',
    '1|' || public.fn_duz31_kisa_ad((SELECT display_name FROM public.providers WHERE id = v_p2)) || '|' || v_r2_ad || '|1',
    pg_temp.sor(v_p1, 'SELECT jsonb_array_length(j->0->''others'')::text || ''|'' || (j->0->''others''->0->>''name'')
       || ''|'' || (j->0->''others''->0->>''role'') || ''|'' || (j->0->>''others_pending'') FROM (' || v_isler || ' AS j) s'));

  -- T6 onayli uye: digerleri onaysiz oldugu icin ad gormez
  INSERT INTO sonuc VALUES (6, 'onaysiz uyelerin adi donmez', 'confirmed|0|2',
    pg_temp.sor(v_p2, 'SELECT (j->0->>''member_status'') || ''|'' || jsonb_array_length(j->0->''others'')::text
       || ''|'' || (j->0->>''others_pending'') FROM (' || v_isler || ' AS j) s'));

  -- T7 ekipte olmayan profesyonel hicbir sey gormez
  INSERT INTO sonuc VALUES (7, 'ekipte olmayan gormez', '0',
    pg_temp.sor(v_p4, 'SELECT jsonb_array_length(public.my_crew_jobs())::text'));

  -- T8 girissiz cagiramaz
  INSERT INTO sonuc VALUES (8, 'girissiz cagiramaz', 'ENGEL',
    pg_temp.sor(NULL, 'SELECT jsonb_array_length(public.my_crew_jobs())::text'));

  -- T9 baskasinin uye kimligiyle okunamaz
  INSERT INTO sonuc VALUES (9, 'baskasinin uye satiri okunamaz', '0|1',
    pg_temp.sor(v_p1, 'SELECT jsonb_array_length(public.my_crew_jobs(' || quote_literal(v_u2) || '))::text')
    || '|' || pg_temp.sor(v_p1, 'SELECT jsonb_array_length(public.my_crew_jobs(' || quote_literal(v_u1) || '))::text'));

  -- T10 kendi kurdugu ekip "alindigi is" degil (ajans hesabi kendi ekibinde uye)
  INSERT INTO public.crew_members (crew_id, role_id, provider_id, status)
  VALUES (v_ekip, v_r3, v_hesap, 'confirmed');
  INSERT INTO sonuc VALUES (10, 'kendi ekibi listelenmez', '0',
    pg_temp.sor(v_hesap, 'SELECT jsonb_array_length(public.my_crew_jobs())::text'));
  DELETE FROM public.crew_members WHERE crew_id = v_ekip AND provider_id = v_hesap;

  -- T11 reddeden uye isi gormez; digerlerinin "netlesmeyen" sayisindan da duser
  UPDATE public.crew_members SET status = 'declined' WHERE id = v_u3;
  INSERT INTO sonuc VALUES (11, 'reddeden uye listede yok', '0|0',
    pg_temp.sor(v_p3, 'SELECT jsonb_array_length(public.my_crew_jobs())::text')
    || '|' || pg_temp.sor(v_p1, 'SELECT (j->0->>''others_pending'') FROM (' || v_isler || ' AS j) s'));

  -- T12 ekibe bagli teklifin rezervasyonu olusunca "is kesinlesti"
  PERFORM set_config('kashe.faz7_rpc', '1', true);
  INSERT INTO public.proposals (seller_organization_id, seller_provider_id, buyer_user_id, event_id, crew_id, title, created_by, status)
  VALUES (v_org, v_hesap, v_musteri, v_etkinlik, v_ekip, 'Asama37 teklifi', v_hesap, 'approved')
  RETURNING id INTO v_teklif;
  INSERT INTO public.proposal_versions (proposal_id, version_no, total_amount, created_by, approved_at)
  VALUES (v_teklif, 1, 5000, v_hesap, now()) RETURNING id INTO v_surum;
  PERFORM set_config('kashe.faz7_rpc', '', true);
  INSERT INTO public.bookings (proposal_version_id, customer_id, seller_provider_id, event_id, event_date, total_amount, status)
  VALUES (v_surum, v_musteri, v_hesap, v_etkinlik, current_date + 30, 5000, 'confirmed')
  RETURNING id INTO v_rez;
  INSERT INTO sonuc VALUES (12, 'rezervasyon olusunca is kesinlesir', 'true',
    pg_temp.sor(v_p1, 'SELECT (j->0->>''booked'') FROM (' || v_isler || ' AS j) s'));

  -- T13 "is kesinlesti" bildirimi de is ozeti sayfasina gider (reddeden almaz).
  --     Yalniz bu testin etkinligine bakilir: dalda kisinin eski bildirimleri olabilir.
  INSERT INTO sonuc VALUES (13, 'kesinlesme bildirimi is sayfasina gider', '/islerim/ekip/' || v_u1::text || '|0',
    COALESCE((SELECT link FROM public.notifications
               WHERE user_id = v_p1 AND type = 'team' AND body LIKE '%Asama37 etkinligi%' AND body LIKE '%iş kesinleşti%'
               ORDER BY created_at DESC LIMIT 1), 'YOK')
    || '|' || (SELECT count(*) FROM public.notifications
                WHERE user_id = v_p3 AND type = 'team' AND body LIKE '%Asama37 etkinligi%' AND body LIKE '%iş kesinleşti%')::text);

  -- T14 rezervasyon iptal edilirse "kesinlesti" duser
  UPDATE public.bookings
     SET status = 'cancelled', cancelled_at = now(), cancelled_by = v_musteri, cancellation_reason = 'asama37'
   WHERE id = v_rez;
  INSERT INTO sonuc VALUES (14, 'iptal edilen rezervasyon kesinlesme saymaz', 'false',
    pg_temp.sor(v_p1, 'SELECT (j->0->>''booked'') FROM (' || v_isler || ' AS j) s'));

  -- T15 ayni saglayici ayni rolde ikinci kez eklenemez (ajans hesabi, istemci yolu)
  INSERT INTO sonuc VALUES (15, 'ayni kisi ayni rolde ikinci kez eklenemez', '23505',
    pg_temp.dene(v_hesap, 'INSERT INTO public.crew_members (crew_id, role_id, provider_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r1 || ', ' || quote_literal(v_p1) || ', ''proposed'')'));

  -- T23 (Duzeltme 31-B, bulgu 189) ekibe ekleme yetkisi olmayan biri, ekipteki
  --     kisiyi ayni role eklemeyi denerse "yetkin yok" alir: tekrar engeli
  --     yetki kontrolunden SONRA calisir (23505 gelseydi uyelik bilgisi sizardi)
  INSERT INTO sonuc VALUES (23, 'yetkisiz ekleme tekrar engelinden once reddedilir', '42501',
    pg_temp.dene(v_p4, 'INSERT INTO public.crew_members (crew_id, role_id, provider_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r1 || ', ' || quote_literal(v_p1) || ', ''proposed'')'));

  -- T16 ayni kisi FARKLI rolde eklenebilir
  INSERT INTO sonuc VALUES (16, 'ayni kisi farkli rolde eklenebilir', 'TAMAM',
    pg_temp.dene(v_hesap, 'INSERT INTO public.crew_members (crew_id, role_id, provider_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r3 || ', ' || quote_literal(v_p1) || ', ''proposed'')'));

  -- T17 ayni HARICI havuz kaydi ayni rolde: ilki olur, ikincisi olmaz
  INSERT INTO public.organization_talent_records (organization_id, name)
  VALUES (v_org, 'Asama Harici') RETURNING id INTO v_harici;
  INSERT INTO sonuc VALUES (17, 'ayni havuz kaydi ayni rolde ikinci kez eklenemez', 'TAMAM|23505',
    pg_temp.dene(v_hesap, 'INSERT INTO public.crew_members (crew_id, role_id, talent_record_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r1 || ', ' || quote_literal(v_harici) || ', ''proposed'')')
    || '|' ||
    pg_temp.dene(v_hesap, 'INSERT INTO public.crew_members (crew_id, role_id, talent_record_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r1 || ', ' || quote_literal(v_harici) || ', ''proposed'')'));

  -- T18 adaylardan eklenmis kisi, havuz kaydi uzerinden ayni role eklenemez
  --     (tetikleyici turetilen provider_id'ye bakar; "iki Naz Guler" olmaz)
  INSERT INTO sonuc VALUES (18, 'havuz kaydindan turetilen kisi de yakalanir', 'TAMAM|23505',
    pg_temp.dene(v_hesap, 'INSERT INTO public.crew_members (crew_id, role_id, provider_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r2 || ', ' || quote_literal(v_havuz_saglayici) || ', ''proposed'')')
    || '|' ||
    pg_temp.dene(v_hesap, 'INSERT INTO public.crew_members (crew_id, role_id, talent_record_id, status) VALUES ('
      || quote_literal(v_ekip) || ', ' || v_r2 || ', ' || quote_literal(v_havuz_kaydi) || ', ''proposed'')'));

  -- T19 donusum sayilarini yonetici olmayan okuyamaz
  INSERT INTO sonuc VALUES (19, 'donusum ozeti yalniz yoneticiye', 'ENGEL|ENGEL',
    pg_temp.sor(v_p1, 'SELECT (public.admin_conversion_summary(30) ->> ''requests'')')
    || '|' || pg_temp.sor(NULL, 'SELECT (public.admin_conversion_summary(30) ->> ''requests'')'));

  -- T20 yonetici: toplam talep = dogrudan sohbetler + teklif topla talepleri (son 30 gun)
  v_once := pg_temp.donusum(v_admin);
  INSERT INTO sonuc VALUES (20, 'toplam talep bagimsiz sayimla ayni',
    ((SELECT count(*) FROM public.conversations c
       WHERE c.created_at >= now() - interval '30 days'
         AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r WHERE r.conversation_id = c.id))
     + (SELECT count(*) FROM public.quote_requests q WHERE q.created_at >= now() - interval '30 days'))::text,
    split_part(v_once, '|', 1));

  -- T21 bilinen dort talep eklenince sayilar tanima gore artar
  --   A dogrudan, 2 gun once; 1 saat sonra teklif, kabul        -> talep, 24s payda, 24s teklif, teklif, anlasma
  --   B dogrudan, 3 gun once; 30 saat sonra teklif, bekliyor     -> talep, 24s payda, teklif
  --   C dogrudan, 2 saat once; teklif yok                        -> talep
  --   D teklif topla, 2 gun once, 2 alici; biri 3 saat sonra teklif verdi, kabul
  --     (alicinin sohbeti ayrica "dogrudan talep" SAYILMAZ)      -> talep, 24s payda, 24s teklif, teklif, anlasma
  INSERT INTO public.conversations (customer_id, professional_id, event_type, created_at)
  VALUES (v_musteri, v_p1, 'wedding', now() - interval '2 days') RETURNING id INTO v_sohbet;
  INSERT INTO public.quotes (conversation_id, sender_id, total_amount, services_description, expires_at, status, created_at)
  VALUES (v_sohbet, v_p1, 1000, 'asama37 teklif metni A', now() + interval '5 days', 'accepted', now() - interval '47 hours');

  INSERT INTO public.conversations (customer_id, professional_id, event_type, created_at)
  VALUES (v_musteri, v_p2, 'wedding', now() - interval '3 days') RETURNING id INTO v_sohbet;
  INSERT INTO public.quotes (conversation_id, sender_id, total_amount, services_description, expires_at, status, created_at)
  VALUES (v_sohbet, v_p2, 1000, 'asama37 teklif metni B', now() + interval '5 days', 'pending', now() - interval '42 hours');

  INSERT INTO public.conversations (customer_id, professional_id, event_type, created_at)
  VALUES (v_musteri, v_p3, 'wedding', now() - interval '2 hours');

  SELECT id INTO v_kat FROM public.service_categories WHERE is_active ORDER BY id LIMIT 1;
  INSERT INTO public.quote_requests (customer_id, category_id, created_at)
  VALUES (v_musteri, v_kat, now() - interval '2 days') RETURNING id INTO v_talep;
  INSERT INTO public.conversations (customer_id, professional_id, event_type, created_at)
  VALUES (v_musteri, v_p4, 'wedding', now() - interval '45 hours') RETURNING id INTO v_sohbet;
  INSERT INTO public.quotes (conversation_id, sender_id, total_amount, services_description, expires_at, status, created_at)
  VALUES (v_sohbet, v_p4, 1000, 'asama37 teklif metni D', now() + interval '5 days', 'accepted', now() - interval '45 hours');
  INSERT INTO public.quote_request_recipients (request_id, professional_id, conversation_id)
  VALUES (v_talep, v_p4, v_sohbet), (v_talep, v_havuz_saglayici, NULL);

  v_sonra := pg_temp.donusum(v_admin);
  INSERT INTO sonuc VALUES (21, 'dort bilinen talep: sayilar tanima uyar', '4|3|2|3|2',
    pg_temp.fark(v_once, v_sonra));

  -- T22 pencere 1 - 365 gune kirpilir
  INSERT INTO sonuc VALUES (22, 'pencere 1 - 365 gune kirpilir', '1|365|30',
    pg_temp.sor(v_admin, 'SELECT (public.admin_conversion_summary(0) ->> ''window_days'') || ''|'' ||
       (public.admin_conversion_summary(9999) ->> ''window_days'') || ''|'' ||
       (public.admin_conversion_summary(NULL) ->> ''window_days'')'));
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
