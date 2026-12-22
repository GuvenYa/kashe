-- =============================================================================
-- ASAMA 38b - Duzeltme 32-D DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE CALISTIRILMAZ.
-- Sinanan:
--   - events.source_conversation_id ve messages.proposal_id dogrudan yazilamaz;
--     proposals'in yeni kolonu da (kolon yetkisi)
--   - event_link_conversation / proposal_link_conversation: yetki, yabanci
--     sohbet, RFP yaniti, gonderilmis teklif, bag kaldirma
--   - gonderilen surum sohbete teklif satiri + musteriye bildirim yazar;
--     kaynak sohbeti olmayan teklifte yazmaz
--   - durum satirlari: revizyon istegi, yeni surum, onay, kapatma, sure dolumu
--   - proposal_buyer_link: yalniz alici (ve alici kurumun yoneticisi); taslakta
--     ve kapatilmis teklifte yok; eski baglanti silinir, sayac tasinir
--   - onayli teklifin rezervasyonu musteriye baglanir
-- Fikstur SABIT DEGIL: dalda iki ajans, ajansla sohbeti olmayan iki bireysel
-- musteri, yonetici uyesi olan bir kurum ve ilgisiz bir profesyonel secilir;
-- sohbetler, etkinlikler ve teklifler islemin icinde eklenir.
-- Jetonlar sonuc tablosuna YAZILMAZ (yalniz uzunluk / gecerlilik).
-- Sonuc tablosunda hepsi GECTI olmali (31 test).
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

-- Bakan olarak tek deger: deger (metin) / BOS / hata kodu (SQLSTATE).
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
  EXCEPTION WHEN OTHERS THEN r := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN r;
END $f$;

-- Bakan olarak bir komut: TAMAM / hata kodu (SQLSTATE). p_bakan NULL = girissiz.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  r text := 'TAMAM';
BEGIN
  IF p_bakan IS NULL THEN
    PERFORM pg_temp.anonim();
  ELSE
    PERFORM pg_temp.kimlik(p_bakan);
  END IF;
  BEGIN
    EXECUTE p_sql;
  EXCEPTION WHEN OTHERS THEN r := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN r;
END $f$;

-- Ajans hesabiyla teklif acar (RPC), istenirse sohbete baglar, bir kalem ekler,
-- istenirse gonderir. Uygulamadaki sirayla ayni: proposal_create ->
-- proposal_link_conversation -> kalem -> proposal_send.
CREATE FUNCTION pg_temp.teklif_ac(p_hesap uuid, p_org uuid, p_baslik text, p_sohbet uuid,
                                  p_gonder boolean, p_etkinlik uuid DEFAULT NULL)
RETURNS uuid LANGUAGE plpgsql AS $f$
DECLARE
  v uuid;
BEGIN
  PERFORM pg_temp.kimlik(p_hesap);
  v := public.proposal_create(p_org, p_baslik, p_etkinlik);
  IF p_sohbet IS NOT NULL THEN
    PERFORM public.proposal_link_conversation(v, p_sohbet);
  END IF;
  INSERT INTO public.proposal_items (proposal_version_id, description, quantity, unit_client_price)
  SELECT current_version_id, 'Asama38 kalemi', 1, 1000 FROM public.proposals WHERE id = v;
  IF p_gonder THEN
    PERFORM public.proposal_send(v, 14);
  END IF;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Sohbette govdesi verilen sistem satiri: "adet|gonderen|proposal_id ya da BOS".
-- (Tek islemde now() sabit oldugu icin "son satir" zamanla secilemez.)
CREATE FUNCTION pg_temp.satir(p_sohbet uuid, p_govde text) RETURNS text LANGUAGE sql AS $f$
  SELECT count(*)::text || '|' || COALESCE(max(m.sender_id::text), 'YOK')
         || '|' || COALESCE(max(m.proposal_id::text), 'BOS')
    FROM public.messages m
   WHERE m.conversation_id = p_sohbet AND m.message_type = 'system' AND m.body = p_govde
$f$;

-- ---------------------------------------------------------------- fikstur + testler
DO $$
DECLARE
  v_org uuid; v_hesap uuid; v_org_ad text;
  v_org2 uuid; v_hesap2 uuid;
  v_musteri uuid; v_musteri_ad text; v_baska uuid;
  v_kurum uuid; v_kurum_ad text; v_kurum_org uuid; v_kurum_yon uuid;
  v_pro uuid;
  v_sohbet uuid; v_sohbet2 uuid; v_yabanci uuid; v_kurum_sohbet uuid;
  v_etkinlik uuid; v_kisisel uuid;
  v_teklif uuid; v_t2 uuid; v_t3 uuid; v_t4 uuid; v_t5 uuid; v_t6 uuid; v_t7 uuid;
  v_rfp uuid;
  v_jeton text; v_jeton2 text; v_jeton3 text;
  v_ilk_link uuid;
  v_m uuid[]; v_s text; v_n bigint; v_rez text;
BEGIN
  -- NOT: bir komutun icindeki fonksiyonun yazdigi satiri AYNI komuttaki alt
  -- sorgu gormez; bu yuzden yazma (v_s := ...) ve okuma ayri komutlardadir.
  -- Iki ajans: kendi hesabi ve saglayici kaydi olan
  SELECT o.id, o.legacy_profile_id, o.display_name INTO v_org, v_hesap, v_org_ad
    FROM public.organizations o
   WHERE o.account_type = 'agency' AND o.legacy_profile_id IS NOT NULL
     AND EXISTS (SELECT 1 FROM public.providers p
                  WHERE p.organization_id = o.id AND p.provider_type = 'organization')
   ORDER BY o.id LIMIT 1;
  SELECT o.id, o.legacy_profile_id INTO v_org2, v_hesap2
    FROM public.organizations o
   WHERE o.account_type = 'agency' AND o.legacy_profile_id IS NOT NULL AND o.id <> v_org
   ORDER BY o.id LIMIT 1;
  IF v_org IS NULL OR v_org2 IS NULL THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: iki ajans yok';
  END IF;

  -- Iki bireysel musteri: adi dolu, hicbir kurulusun uyesi degil, ajansla sohbeti yok
  SELECT array_agg(id ORDER BY id) INTO v_m
    FROM (SELECT pf.id
            FROM public.profiles pf
           WHERE pf.role = 'client' AND pf.email LIKE 'sahne+%'
             AND NULLIF(trim(pf.full_name), '') IS NOT NULL
             AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om WHERE om.user_id = pf.id)
             AND NOT EXISTS (SELECT 1 FROM public.conversations c
                              WHERE c.customer_id = pf.id AND c.professional_id = v_hesap)
           ORDER BY pf.id LIMIT 2) s;
  v_musteri := v_m[1];
  v_baska := v_m[2];
  IF v_musteri IS NULL OR v_baska IS NULL THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: iki bagimsiz musteri yok';
  END IF;
  -- Duzeltme 44 sonrasi: teklif dosyasinin alici adi bireysel musteride kamu adidir
  -- ("Ad S."); beklenen deger de ayni kuralla hesaplanir (asama46b ayrica sinar).
  SELECT public.fn_duz44_kamu_adi(full_name) INTO v_musteri_ad FROM public.profiles WHERE id = v_musteri;

  -- Kurum musterisi + yonetici uyesi (kurumun kendi hesabi degil)
  SELECT o.id, o.legacy_profile_id, trim(pf.company_name), om.user_id
    INTO v_kurum_org, v_kurum, v_kurum_ad, v_kurum_yon
    FROM public.organizations o
    JOIN public.profiles pf ON pf.id = o.legacy_profile_id
    JOIN public.organization_memberships om ON om.organization_id = o.id
   WHERE o.account_type = 'business' AND om.status = 'active'
     AND om.user_id <> o.legacy_profile_id
     AND public.map_org_role_to_legacy(om.role)::text IN ('manager', 'owner')
     AND pf.role::text = 'business' AND NULLIF(trim(pf.company_name), '') IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.customer_id = o.legacy_profile_id AND c.professional_id = v_hesap)
   ORDER BY o.id, om.user_id LIMIT 1;
  IF v_kurum IS NULL THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: yonetici uyesi olan kurum yok';
  END IF;

  -- Ajansla ilgisi olmayan profesyonel (yabanci sohbet icin)
  SELECT p.id INTO v_pro
    FROM public.providers p
   WHERE p.provider_type = 'professional'
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships om
                      WHERE om.organization_id = v_org AND om.user_id = p.id)
     AND NOT EXISTS (SELECT 1 FROM public.conversations c
                      WHERE c.customer_id = v_musteri AND c.professional_id = p.id)
   ORDER BY p.id LIMIT 1;
  IF v_pro IS NULL THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: bagimsiz profesyonel yok';
  END IF;

  -- Sohbetler: musteri -> ajans, baska musteri -> ajans, musteri -> ilgisiz
  -- profesyonel (yabanci), kurum -> ajans
  INSERT INTO public.conversations (customer_id, professional_id, event_type)
  VALUES (v_musteri, v_hesap, 'corporate') RETURNING id INTO v_sohbet;
  INSERT INTO public.conversations (customer_id, professional_id, event_type)
  VALUES (v_baska, v_hesap, 'corporate') RETURNING id INTO v_sohbet2;
  INSERT INTO public.conversations (customer_id, professional_id, event_type)
  VALUES (v_musteri, v_pro, 'corporate') RETURNING id INTO v_yabanci;
  INSERT INTO public.conversations (customer_id, professional_id, event_type)
  VALUES (v_kurum, v_hesap, 'corporate') RETURNING id INTO v_kurum_sohbet;

  -- Ajansin kurulus adina etkinligi + ajans hesabinin kisisel etkinligi
  INSERT INTO public.events (owner_user_id, organization_id, event_type, title, start_date, status)
  VALUES (v_hesap, v_org, 'corporate', 'Asama38 etkinligi', current_date + 30, 'confirmed')
  RETURNING id INTO v_etkinlik;
  INSERT INTO public.events (owner_user_id, event_type, title, start_date, status)
  VALUES (v_hesap, 'corporate', 'Asama38 kisisel', current_date + 30, 'confirmed')
  RETURNING id INTO v_kisisel;

  -- T1 kaynak talep dogrudan yazilamaz (guncelleme ve ekleme)
  v_s := pg_temp.dene(v_hesap, 'UPDATE public.events SET source_conversation_id = ' || quote_literal(v_sohbet)
      || ' WHERE id = ' || quote_literal(v_etkinlik))
    || '|' ||
    pg_temp.dene(v_hesap, 'INSERT INTO public.events (owner_user_id, organization_id, event_type, title, source_conversation_id) VALUES ('
      || quote_literal(v_hesap) || ', ' || quote_literal(v_org) || ', ''corporate'', ''Asama38 dogrudan'', ' || quote_literal(v_sohbet) || ')');
  INSERT INTO sonuc VALUES (1, 'etkinlikte kaynak talep dogrudan yazilamaz', '42501|42501|BOS',
    v_s || '|' || COALESCE((SELECT source_conversation_id::text FROM public.events WHERE id = v_etkinlik), 'BOS'));

  -- T2 kaynak talep disindaki alanlar eskisi gibi guncellenir (koruma yalniz o kolona bakar)
  v_s := pg_temp.dene(v_hesap, 'UPDATE public.events SET title = ''Asama38 etkinligi (duzenlendi)'' WHERE id = ' || quote_literal(v_etkinlik));
  INSERT INTO sonuc VALUES (2, 'etkinligin diger alanlari guncellenir', 'TAMAM|Asama38 etkinligi (duzenlendi)',
    v_s || '|' || (SELECT title FROM public.events WHERE id = v_etkinlik));
  UPDATE public.events SET title = 'Asama38 etkinligi' WHERE id = v_etkinlik;

  -- T3 etkinligi talebe baglama: yetkisiz ajans ve girissiz yapamaz
  INSERT INTO sonuc VALUES (3, 'etkinlik baglama: yetkisiz / girissiz', '42501|42501',
    pg_temp.dene(v_hesap2, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet) || ')')
    || '|' ||
    pg_temp.dene(NULL, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet) || ')'));

  -- T4 yabanci sohbet ve kurulussuz etkinlik baglanmaz
  INSERT INTO sonuc VALUES (4, 'etkinlik baglama: yabanci sohbet / kisisel etkinlik', '22023|P0002',
    pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_yabanci) || ')')
    || '|' ||
    pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_kisisel) || ', ' || quote_literal(v_sohbet) || ')'));

  -- T5 ajans hesabi etkinligi kendi talebine baglar
  v_s := pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet) || ')');
  INSERT INTO sonuc VALUES (5, 'etkinlik talebe baglanir', 'TAMAM|' || v_sohbet::text,
    v_s || '|' || COALESCE((SELECT source_conversation_id::text FROM public.events WHERE id = v_etkinlik), 'BOS'));

  -- T6 baska talebe yeniden baglanmaz; ayni talep yinelenebilir
  INSERT INTO sonuc VALUES (6, 'bagli etkinlik baska talebe gecmez', '22023|TAMAM',
    pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet2) || ')')
    || '|' ||
    pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet) || ')'));

  -- T7 teklif talebe baglanir: alici sohbetin musterisi, adi profilden (kamu adi)
  v_teklif := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 teklifi', NULL, false, v_etkinlik);
  v_s := pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_teklif) || ', '
      || '(SELECT source_conversation_id FROM public.events WHERE id = ' || quote_literal(v_etkinlik) || '))');
  INSERT INTO sonuc VALUES (7, 'teklif talebe baglanir, alici otomatik',
    'TAMAM|' || v_sohbet::text || '|' || v_musteri::text || '|' || v_musteri_ad,
    v_s || '|' || (SELECT COALESCE(source_conversation_id::text, 'BOS') || '|' || COALESCE(buyer_user_id::text, 'BOS')
                      || '|' || COALESCE(client_name, 'BOS')
                 FROM public.proposals WHERE id = v_teklif));

  -- T8 teklif baglama: yetkisiz ajans, yabanci sohbet, olmayan teklif
  v_t2 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 ikinci teklif', NULL, false);
  INSERT INTO sonuc VALUES (8, 'teklif baglama: yetkisiz / yabanci sohbet / olmayan teklif', '42501|22023|P0002',
    pg_temp.dene(v_hesap2, 'SELECT public.proposal_link_conversation(' || quote_literal(v_t2) || ', ' || quote_literal(v_sohbet) || ')')
    || '|' ||
    pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_t2) || ', ' || quote_literal(v_yabanci) || ')')
    || '|' ||
    pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(gen_random_uuid()) || ', ' || quote_literal(v_sohbet) || ')'));

  -- T9 teklifin kaynak sohbeti ve alicisi dogrudan yazilamaz (kolon yetkisi)
  INSERT INTO sonuc VALUES (9, 'teklifte kaynak sohbet / alici dogrudan yazilamaz', '42501|42501',
    pg_temp.dene(v_hesap, 'UPDATE public.proposals SET source_conversation_id = ' || quote_literal(v_sohbet2)
      || ' WHERE id = ' || quote_literal(v_teklif))
    || '|' ||
    pg_temp.dene(v_hesap, 'UPDATE public.proposals SET buyer_user_id = ' || quote_literal(v_baska)
      || ' WHERE id = ' || quote_literal(v_teklif)));

  -- T10 taslak: musteri teklifi gormez, baglanti uretemez
  INSERT INTO sonuc VALUES (10, 'taslak teklif musteriye kapali', '0|22023',
    pg_temp.sor(v_musteri, 'SELECT count(*)::text FROM public.proposals WHERE id = ' || quote_literal(v_teklif))
    || '|' ||
    pg_temp.sor(v_musteri, 'SELECT length(public.proposal_buyer_link(' || quote_literal(v_teklif) || '))::text'));

  -- T11 gonderim sohbete teklif satiri yazar (gonderen: ajansin profili)
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_send(' || quote_literal(v_teklif) || ', 14)');
  INSERT INTO sonuc VALUES (11, 'gonderim sohbete teklif satiri yazar',
    '1|1|' || v_hesap::text || '|' || v_teklif::text,
    (SELECT count(*)::text FROM public.messages WHERE conversation_id = v_sohbet AND proposal_id = v_teklif)
    || '|' || pg_temp.satir(v_sohbet, 'Teklif dosyası gönderildi: Asama38 teklifi'));

  -- T12 musteriye bildirim (sohbete goturur)
  INSERT INTO sonuc VALUES (12, 'gonderim musteriye bildirim yazar',
    '1|/mesajlar/' || v_sohbet::text || '|' || v_org_ad || ' sana bir teklif gönderdi: Asama38 teklifi',
    (SELECT count(*)::text || '|' || max(link) || '|' || max(body)
       FROM public.notifications
      WHERE user_id = v_musteri AND type = 'proposal' AND body LIKE '%Asama38 teklifi'));

  -- T13 kullanici teklif satiri ekleyemez; duz mesaj eskisi gibi
  INSERT INTO sonuc VALUES (13, 'proposal_id dolu mesaj dogrudan eklenemez', '42501|42501|TAMAM',
    pg_temp.dene(v_musteri, 'INSERT INTO public.messages (conversation_id, sender_id, body, proposal_id) VALUES ('
      || quote_literal(v_sohbet) || ', ' || quote_literal(v_musteri) || ', ''asama38 sahte kart'', ' || quote_literal(v_teklif) || ')')
    || '|' ||
    pg_temp.dene(v_hesap, 'INSERT INTO public.messages (conversation_id, sender_id, body, proposal_id) VALUES ('
      || quote_literal(v_sohbet) || ', ' || quote_literal(v_hesap) || ', ''asama38 sahte kart'', ' || quote_literal(v_teklif) || ')')
    || '|' ||
    pg_temp.dene(v_musteri, 'INSERT INTO public.messages (conversation_id, sender_id, body) VALUES ('
      || quote_literal(v_sohbet) || ', ' || quote_literal(v_musteri) || ', ''asama38 duz mesaj'')'));

  -- T14 musteri teklif satirini okundu isaretler (koruma okumayi engellemez)
  v_s := pg_temp.dene(v_musteri, 'UPDATE public.messages SET read_at = now() WHERE proposal_id = ' || quote_literal(v_teklif));
  INSERT INTO sonuc VALUES (14, 'teklif satiri okundu isaretlenir', 'TAMAM|1',
    v_s || '|' || (SELECT count(*)::text FROM public.messages WHERE proposal_id = v_teklif AND read_at IS NOT NULL));

  -- T15 alici kendi oturumuyla baglanti uretir: 64 hane, 1 gun omurlu, aliciya yazili
  v_jeton := pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')');
  SELECT id INTO v_ilk_link FROM public.portal_access_links
   WHERE resource_id = v_teklif AND buyer_user_id = v_musteri;
  INSERT INTO sonuc VALUES (15, 'alici baglantisi: bicim, omur, sahip', 'true|1|true|true',
    (v_jeton ~ '^[0-9a-f]{64}$')::text
    || '|' || (SELECT count(*)::text FROM public.portal_access_links
                WHERE resource_id = v_teklif AND buyer_user_id = v_musteri AND revoked_at IS NULL)
    || '|' || (SELECT (expires_at BETWEEN now() + interval '23 hours' AND now() + interval '25 hours')::text
                 FROM public.portal_access_links WHERE id = v_ilk_link)
    || '|' || (SELECT (token_hash = encode(extensions.digest(v_jeton, 'sha256'), 'hex'))::text
                 FROM public.portal_access_links WHERE id = v_ilk_link));

  -- T16 baglanti portali acar; teklif "goruntulendi" olur
  v_s := public.portal_proposal_view(v_jeton) ->> 'title';
  INSERT INTO sonuc VALUES (16, 'alici baglantisi portali acar', 'Asama38 teklifi|viewed|1',
    v_s || '|' || (SELECT status::text FROM public.proposals WHERE id = v_teklif)
    || '|' || (SELECT view_count::text FROM public.portal_access_links WHERE id = v_ilk_link));

  -- T17 alici olmayan baglanti uretemez (teklifin varligi da soylenmez)
  INSERT INTO sonuc VALUES (17, 'baskasi baglanti uretemez', 'P0002|P0002|42501',
    pg_temp.sor(v_baska, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')')
    || '|' ||
    pg_temp.sor(v_hesap, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')')
    || '|' ||
    pg_temp.sor(NULL, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')'));

  -- T18 yeni baglanti: eski satir silinir, goruntuleme sayaci tasinir, eski jeton gecersiz
  UPDATE public.portal_access_links SET created_at = now() - interval '10 minutes' WHERE id = v_ilk_link;
  v_jeton2 := pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')');
  BEGIN
    PERFORM public.portal_proposal_view(v_jeton);
    v_s := 'ACILDI';
  EXCEPTION WHEN OTHERS THEN v_s := SQLSTATE;
  END;
  INSERT INTO sonuc VALUES (18, 'yeni baglanti eskisinin yerine gecer', 'true|1|1|P0002',
    (v_jeton2 ~ '^[0-9a-f]{64}$' AND v_jeton2 <> v_jeton)::text
    || '|' || (SELECT count(*)::text FROM public.portal_access_links
                WHERE resource_id = v_teklif AND buyer_user_id = v_musteri)
    || '|' || (SELECT max(view_count)::text FROM public.portal_access_links
                WHERE resource_id = v_teklif AND buyer_user_id = v_musteri)
    || '|' || v_s);

  -- T19 hemen ardindan uretilen baglanti oncekini silmez (cift tiklama)
  v_jeton3 := pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')');
  v_s := public.portal_proposal_view(v_jeton2) ->> 'title';
  INSERT INTO sonuc VALUES (19, 'pes pese uretimde ilk baglanti gecerli kalir', '2|Asama38 teklifi',
    (SELECT count(*)::text FROM public.portal_access_links
      WHERE resource_id = v_teklif AND buyer_user_id = v_musteri AND revoked_at IS NULL)
    || '|' || v_s);

  -- T20 gonderilmis teklifin alicisi degismez
  INSERT INTO sonuc VALUES (20, 'gonderilmis teklifte alici degismez', '22023|22023',
    pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_teklif) || ', NULL)')
    || '|' ||
    pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_teklif) || ', ' || quote_literal(v_sohbet2) || ')'));

  -- T21 revizyon istegi sohbete duz satir yazar (gonderen: musteri; kart degil)
  PERFORM public.portal_proposal_request_revision(v_jeton3, 'Asama38 revizyon notu');
  INSERT INTO sonuc VALUES (21, 'revizyon istegi sohbette gorunur', '1|' || v_musteri::text || '|BOS',
    pg_temp.satir(v_sohbet, 'Teklif dosyası için revizyon istendi: Asama38 teklifi'));

  -- T22 yeni surum gonderilince "guncellendi" satiri ve bildirimi
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_new_version(' || quote_literal(v_teklif) || ')');
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_send(' || quote_literal(v_teklif) || ', 14)');
  INSERT INTO sonuc VALUES (22, 'yeni surum: guncellendi satiri ve bildirimi',
    '2|1|' || v_hesap::text || '|' || v_teklif::text || '|1',
    (SELECT count(*)::text FROM public.messages WHERE conversation_id = v_sohbet AND proposal_id = v_teklif)
    || '|' || pg_temp.satir(v_sohbet, 'Teklif dosyası güncellendi (sürüm 2): Asama38 teklifi')
    || '|' || (SELECT count(*)::text FROM public.notifications
                WHERE user_id = v_musteri AND type = 'proposal'
                  AND body = v_org_ad || ' teklifini güncelledi: Asama38 teklifi'));

  -- T23 yeni gonderim eski baglantilari iptal eder; alici yenisini uretir ve onaylar
  BEGIN
    PERFORM public.portal_proposal_view(v_jeton3);
    v_s := 'ACILDI';
  EXCEPTION WHEN OTHERS THEN v_s := SQLSTATE;
  END;
  v_jeton := pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')');
  PERFORM public.portal_proposal_approve(v_jeton, 'Asama Otuzsekiz');
  INSERT INTO sonuc VALUES (23, 'onay sohbette gorunur',
    '22023|approved|1|' || v_musteri::text || '|BOS',
    v_s || '|' || (SELECT status::text FROM public.proposals WHERE id = v_teklif)
    || '|' || pg_temp.satir(v_sohbet, 'Teklif dosyası onaylandı: Asama38 teklifi'));

  -- T24 onayli teklifin rezervasyonu musteriye baglanir
  v_rez := pg_temp.sor(v_hesap, 'SELECT public.booking_from_proposal(' || quote_literal(v_teklif) || ')');
  INSERT INTO sonuc VALUES (24, 'rezervasyon musteriye baglanir', v_musteri::text,
    COALESCE((SELECT customer_id::text FROM public.bookings WHERE id::text = v_rez), 'YOK (' || v_rez || ')'));

  -- T25 kapatma sohbette gorunur; kapatilan teklife baglanti uretilmez
  v_t3 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 kapatilan', v_sohbet, true);
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_set_status(' || quote_literal(v_t3) || ', ''declined'')');
  INSERT INTO sonuc VALUES (25, 'kapatma sohbette gorunur, baglanti uretilmez',
    '1|' || v_hesap::text || '|BOS|22023',
    pg_temp.satir(v_sohbet, 'Teklif dosyası kapatıldı: Asama38 kapatilan')
    || '|' || pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_t3) || ')'));

  -- T26 sure dolumu sohbette gorunur
  v_t4 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 suresi dolan', v_sohbet, true);
  PERFORM set_config('kashe.faz7_rpc', '1', true);
  UPDATE public.proposal_versions SET valid_until = now() - interval '1 day' WHERE proposal_id = v_t4;
  PERFORM set_config('kashe.faz7_rpc', '0', true);
  PERFORM public.proposals_expire_stale();
  INSERT INTO sonuc VALUES (26, 'sure dolumu sohbette gorunur',
    'expired|1|' || v_hesap::text || '|BOS',
    (SELECT status::text FROM public.proposals WHERE id = v_t4)
    || '|' || pg_temp.satir(v_sohbet, 'Teklif dosyasının süresi doldu: Asama38 suresi dolan'));

  -- T27 taslakta bag kaldirilir: kaynak sohbet ve alici bosalir
  v_t5 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 bagi kalkan', v_sohbet, false);
  v_s := pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_t5) || ', NULL)');
  INSERT INTO sonuc VALUES (27, 'taslakta bag kaldirilir', 'TAMAM|BOS|BOS',
    v_s || '|' || (SELECT COALESCE(source_conversation_id::text, 'BOS') || '|' || COALESCE(buyer_user_id::text, 'BOS')
                 FROM public.proposals WHERE id = v_t5));

  -- T28 RFP yaniti talebe baglanmaz (alici kurulustur)
  PERFORM set_config('kashe.faz7_rpc', '1', true);
  INSERT INTO public.rfps (organization_id, event_id, title, created_by)
  VALUES (v_kurum_org, v_etkinlik, 'Asama38 teklif talebi', v_kurum) RETURNING id INTO v_rfp;
  PERFORM set_config('kashe.faz7_rpc', '0', true);
  UPDATE public.proposals SET rfp_id = v_rfp WHERE id = v_t5;
  INSERT INTO sonuc VALUES (28, 'RFP yaniti talebe baglanmaz', '22023',
    pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_t5) || ', ' || quote_literal(v_sohbet) || ')'));

  -- T29 kaynak sohbeti olmayan teklif: gonderim sohbete ve bildirime dokunmaz
  SELECT count(*) INTO v_n FROM public.messages WHERE conversation_id IN (v_sohbet, v_sohbet2, v_kurum_sohbet);
  v_t6 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 bagsiz teklif', NULL, true);
  INSERT INTO sonuc VALUES (29, 'bagsiz teklif sohbete yazmaz', '0|0|0',
    ((SELECT count(*) FROM public.messages WHERE conversation_id IN (v_sohbet, v_sohbet2, v_kurum_sohbet)) - v_n)::text
    || '|' || (SELECT count(*)::text FROM public.messages WHERE proposal_id = v_t6)
    || '|' || (SELECT count(*)::text FROM public.notifications WHERE type = 'proposal' AND body LIKE '%Asama38 bagsiz teklif'));

  -- T30 kurum musterisi: alici adi ticari unvan; kurumun yoneticisi baglanti uretir
  v_t7 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama38 kurum teklifi', v_kurum_sohbet, true);
  INSERT INTO sonuc VALUES (30, 'kurum musterisi: unvan + yonetici uye acabilir',
    v_kurum::text || '|' || v_kurum_ad || '|64|P0002',
    (SELECT buyer_user_id::text || '|' || client_name FROM public.proposals WHERE id = v_t7)
    || '|' || pg_temp.sor(v_kurum_yon, 'SELECT length(public.proposal_buyer_link(' || quote_literal(v_t7) || '))::text')
    || '|' || pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_t7) || ')'));

  -- T31 baglanti listesi: ajans alici kolonunu okur, jeton ozeti hic okunmaz;
  --     musteri baglanti satirlarini goremez
  INSERT INTO sonuc VALUES (31, 'baglanti listesi: alici kolonu acik, jeton ozeti kapali', 'true|42501|0',
    pg_temp.sor(v_hesap, 'SELECT (count(*) >= 1)::text FROM public.portal_access_links WHERE resource_id = '
      || quote_literal(v_teklif) || ' AND buyer_user_id = ' || quote_literal(v_musteri))
    || '|' ||
    pg_temp.sor(v_hesap, 'SELECT count(token_hash)::text FROM public.portal_access_links WHERE resource_id = ' || quote_literal(v_teklif))
    || '|' ||
    pg_temp.sor(v_musteri, 'SELECT count(*)::text FROM public.portal_access_links WHERE resource_id = ' || quote_literal(v_teklif)));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '31 GECTI / 31',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
