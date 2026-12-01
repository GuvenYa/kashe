-- =============================================================================
-- ASAMA 39b - Duzeltme 32-E DAVRANIS testi - YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE CALISTIRILMAZ.
-- Sinanan:
--   - proposals.source_request_no dogrudan yazilamaz; proposal_link_conversation
--     baglarken yazar, bagi kaldirirken siler
--   - conversation_proposal_state: yalniz sohbeti gorebilen; hic gonderilmemis
--     taslak yok sayilir; tutar son GONDERILEN surumden (taslak sizmaz); atanan
--     ekip uyesi teklif yetkisi yoksa tutari almaz; guncel talebin dosyasi
--   - fn_duz12_talep_yanitlandi: gonderilmis teklif dosyasi yanit sayilir,
--     kapatilan sayilmaz; yeni talep numara alir
--   - get_contact_info: sohbete bagli teklif dosyasinin onayli rezervasyonu
--     iletisimi iki tarafa acar; ucuncu kisiye, sohbete bagli olmayan teklifin
--     rezervasyonunda ve iptalde acmaz; kisa teklif kolu eskisi gibi
--   - events.source_request_no dogrudan yazilamaz; event_link_conversation ilk
--     baglamada yazar, yeniden baglamada korur; etkinlikten acilan teklif
--     dosyasi numarayi etkinlikten alir
-- Fikstur SABIT DEGIL (asama38b ile ayni secim); sohbetler ve teklifler islemin
-- icinde eklenir. Jetonlar sonuc tablosuna YAZILMAZ.
-- Sonuc tablosunda hepsi GECTI olmali (25 test).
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
  SELECT current_version_id, 'Asama39 kalemi', 1, 1000 FROM public.proposals WHERE id = v;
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

-- Bakan olarak sohbetin teklif dosyasi ozeti:
-- "durum|guncelleniyor|surum|tutar|rezervasyon|iletisim"; sohbeti goremeyene BOS.
CREATE FUNCTION pg_temp.ozet(p_bakan uuid, p_sohbet uuid) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  RETURN pg_temp.sor(p_bakan,
    'SELECT CASE WHEN r IS NULL THEN NULL ELSE '
    || 'COALESCE(r->''proposal''->>''status'', ''YOK'') || ''|'' || COALESCE(r->''proposal''->>''updating'', ''-'') '
    || '|| ''|'' || COALESCE(r->''proposal''->>''version_no'', ''-'') '
    || '|| ''|'' || COALESCE(r->''proposal''->>''total_amount'', ''GIZLI'') '
    || '|| ''|'' || COALESCE(r->''proposal''->''booking''->>''status'', ''BOS'') '
    || '|| ''|'' || (r->>''contact_open'') END '
    || 'FROM (SELECT public.conversation_proposal_state(' || quote_nullable(p_sohbet) || ') AS r) x');
END $f$;

-- Bakan, hedef profilin iletisimini kac satir olarak aliyor (0 / 1) ya da hata kodu.
CREATE FUNCTION pg_temp.iletisim(p_bakan uuid, p_hedef uuid) RETURNS text LANGUAGE plpgsql AS $f$
BEGIN
  RETURN pg_temp.sor(p_bakan, 'SELECT count(*)::text FROM public.get_contact_info(' || quote_literal(p_hedef) || ')');
END $f$;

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
  v_teklif uuid; v_t2 uuid; v_t3 uuid; v_t4 uuid; v_t5 uuid; v_t6 uuid;
  v_jeton text;
  v_m uuid[]; v_s text; v_rez text; v_rez2 text;
  v_tutar1 text; v_tutar2 text; v_kt text;
  v_k_sohbet uuid; v_k_musteri uuid; v_k_pro uuid;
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
  SELECT trim(full_name) INTO v_musteri_ad FROM public.profiles WHERE id = v_musteri;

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
  VALUES (v_hesap, v_org, 'corporate', 'Asama39 etkinligi', current_date + 30, 'confirmed')
  RETURNING id INTO v_etkinlik;
  INSERT INTO public.events (owner_user_id, event_type, title, start_date, status)
  VALUES (v_hesap, 'corporate', 'Asama39 kisisel', current_date + 30, 'confirmed')
  RETURNING id INTO v_kisisel;


  -- T1 talep numarasi dogrudan yazilamaz
  v_teklif := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 teklifi', NULL, false);
  INSERT INTO sonuc VALUES (1, 'talep numarasi dogrudan yazilamaz', '42501|BOS',
    pg_temp.dene(v_hesap, 'UPDATE public.proposals SET source_request_no = 7 WHERE id = ' || quote_literal(v_teklif))
    || '|' || COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_teklif), 'BOS'));

  -- T2 baglama talep numarasini yazar, bagi kaldirma siler
  v_s := pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_teklif) || ', ' || quote_literal(v_sohbet) || ')');
  v_s := v_s || '|' || COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_teklif), 'BOS');
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_teklif) || ', NULL)');
  v_s := v_s || '|' || COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_teklif), 'BOS');
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_link_conversation(' || quote_literal(v_teklif) || ', ' || quote_literal(v_sohbet) || ')');
  INSERT INTO sonuc VALUES (2, 'baglama talep numarasini yazar, kaldirma siler', 'TAMAM|1|BOS|1',
    v_s || '|' || COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_teklif), 'BOS'));

  -- T3 hic gonderilmemis taslak: ozet bos, talep yanitlanmamis
  INSERT INTO sonuc VALUES (3, 'gonderilmemis taslak ozete girmez, yanit sayilmaz', 'YOK|-|-|GIZLI|BOS|false|YOK|-|-|GIZLI|BOS|false|false',
    pg_temp.ozet(v_musteri, v_sohbet) || '|' || pg_temp.ozet(v_hesap, v_sohbet)
    || '|' || pg_temp.sor(v_hesap, 'SELECT public.fn_duz12_talep_yanitlandi(' || quote_literal(v_sohbet) || ')::text'));

  -- T4 gonderilince: iki taraf ayni ozeti gorur (tutar son gonderilen surumden)
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_send(' || quote_literal(v_teklif) || ', 14)');
  SELECT total_amount::text INTO v_tutar1 FROM public.proposal_versions WHERE proposal_id = v_teklif AND version_no = 1;
  INSERT INTO sonuc VALUES (4, 'gonderilen teklif dosyasi iki tarafin ozetinde',
    'sent|false|1|' || v_tutar1 || '|BOS|false|sent|false|1|' || v_tutar1 || '|BOS|false',
    pg_temp.ozet(v_musteri, v_sohbet) || '|' || pg_temp.ozet(v_hesap, v_sohbet));

  -- T5 gonderilmis teklif dosyasi talebin yaniti sayilir
  INSERT INTO sonuc VALUES (5, 'gonderilmis teklif dosyasi yanit sayilir', 'true',
    pg_temp.sor(v_musteri, 'SELECT public.fn_duz12_talep_yanitlandi(' || quote_literal(v_sohbet) || ')::text'));

  -- T6 sohbeti goremeyen ozet alamaz (baska musteri, baska ajans, ilgisiz profesyonel, girissiz)
  INSERT INTO sonuc VALUES (6, 'sohbeti goremeyen ozet alamaz', 'BOS|BOS|BOS|42501',
    pg_temp.ozet(v_baska, v_sohbet) || '|' || pg_temp.ozet(v_hesap2, v_sohbet)
    || '|' || pg_temp.ozet(v_pro, v_sohbet) || '|' || pg_temp.ozet(NULL, v_sohbet));

  -- T7 olmayan / bos sohbet
  INSERT INTO sonuc VALUES (7, 'olmayan ya da bos sohbet: ozet yok', 'BOS|BOS',
    pg_temp.ozet(v_musteri, gen_random_uuid()) || '|' || pg_temp.ozet(v_musteri, NULL));

  -- T8 atanan ekip uyesi: sohbeti gorur, teklif yetkisi yoksa tutari almaz
  INSERT INTO public.conversation_assignees (conversation_id, professional_id, assigned_by)
  VALUES (v_sohbet, v_pro, v_hesap);
  INSERT INTO sonuc VALUES (8, 'atanan uye tutari almaz', 'sent|false|1|GIZLI|BOS|false',
    pg_temp.ozet(v_pro, v_sohbet));
  DELETE FROM public.conversation_assignees WHERE conversation_id = v_sohbet AND professional_id = v_pro;

  -- T9 rezervasyon yokken iletisim kapali (iki yon)
  INSERT INTO sonuc VALUES (9, 'rezervasyon yokken iletisim kapali', '0|0',
    pg_temp.iletisim(v_musteri, v_hesap) || '|' || pg_temp.iletisim(v_hesap, v_musteri));

  -- T10 revizyon istegi ozete yansir
  v_jeton := pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')');
  PERFORM public.portal_proposal_request_revision(v_jeton, 'Asama39 revizyon notu');
  INSERT INTO sonuc VALUES (10, 'revizyon istegi ozette', 'revision_requested|false|1|' || v_tutar1 || '|BOS|false',
    pg_temp.ozet(v_musteri, v_sohbet));

  -- T11 yeni surum taslakta: ozet "guncelleniyor", tutar ve surum SON GONDERILENDEN
  --     (taslaktaki yeni fiyat musteriye sizmaz)
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_new_version(' || quote_literal(v_teklif) || ')');
  PERFORM pg_temp.dene(v_hesap, 'UPDATE public.proposal_items SET unit_client_price = 5000 WHERE proposal_version_id = '
    || '(SELECT current_version_id FROM public.proposals WHERE id = ' || quote_literal(v_teklif) || ')');
  INSERT INTO sonuc VALUES (11, 'taslak surum sizmaz: guncelleniyor + son gonderilen tutar',
    'draft|true|1|' || v_tutar1 || '|BOS|false|true',
    pg_temp.ozet(v_musteri, v_sohbet)
    || '|' || pg_temp.sor(v_musteri, 'SELECT public.fn_duz12_talep_yanitlandi(' || quote_literal(v_sohbet) || ')::text'));

  -- T12 ikinci surum gonderilince ozet onu gosterir
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_send(' || quote_literal(v_teklif) || ', 14)');
  SELECT total_amount::text INTO v_tutar2 FROM public.proposal_versions WHERE proposal_id = v_teklif AND version_no = 2;
  INSERT INTO sonuc VALUES (12, 'ikinci surum ozette', 'sent|false|2|' || v_tutar2 || '|BOS|false|true',
    pg_temp.ozet(v_musteri, v_sohbet) || '|' || (v_tutar2 <> v_tutar1)::text);

  -- T13 onay: rezervasyon olusana kadar iletisim kapali
  v_jeton := pg_temp.sor(v_musteri, 'SELECT public.proposal_buyer_link(' || quote_literal(v_teklif) || ')');
  PERFORM public.portal_proposal_approve(v_jeton, 'Asama Otuzdokuz');
  INSERT INTO sonuc VALUES (13, 'onay tek basina iletisimi acmaz', 'approved|false|2|' || v_tutar2 || '|BOS|false|0|0',
    pg_temp.ozet(v_musteri, v_sohbet)
    || '|' || pg_temp.iletisim(v_musteri, v_hesap) || '|' || pg_temp.iletisim(v_hesap, v_musteri));

  -- T14 rezervasyon: ozette gorunur, iletisim IKI tarafa acilir
  v_rez := pg_temp.sor(v_hesap, 'SELECT public.booking_from_proposal(' || quote_literal(v_teklif) || ')');
  INSERT INTO sonuc VALUES (14, 'rezervasyon iletisimi iki tarafa acar', 'approved|false|2|' || v_tutar2 || '|confirmed|true|1|1',
    pg_temp.ozet(v_hesap, v_sohbet)
    || '|' || pg_temp.iletisim(v_musteri, v_hesap) || '|' || pg_temp.iletisim(v_hesap, v_musteri));

  -- T15 ucuncu kisilere acilmaz: ajansla sohbeti olan baska musteri, baska ajans, ilgisiz profesyonel
  INSERT INTO sonuc VALUES (15, 'iletisim ucuncu kisiye acilmaz', '0|0|0|0',
    pg_temp.iletisim(v_baska, v_hesap) || '|' || pg_temp.iletisim(v_hesap, v_baska)
    || '|' || pg_temp.iletisim(v_hesap2, v_musteri) || '|' || pg_temp.iletisim(v_pro, v_musteri));

  -- T16 sohbete BAGLI OLMAYAN teklifin rezervasyonu iletisimi acmaz
  --     (alici baska yoldan baglanmis; ayni iki kisi arasinda sohbet var ama teklif o sohbetten degil)
  v_t2 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 bagsiz', NULL, false);
  UPDATE public.proposals SET buyer_user_id = v_baska WHERE id = v_t2;
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_send(' || quote_literal(v_t2) || ', 14)');
  v_jeton := pg_temp.sor(v_baska, 'SELECT public.proposal_buyer_link(' || quote_literal(v_t2) || ')');
  PERFORM public.portal_proposal_approve(v_jeton, 'Asama Otuzdokuz');
  v_rez2 := pg_temp.sor(v_hesap, 'SELECT public.booking_from_proposal(' || quote_literal(v_t2) || ')');
  INSERT INTO sonuc VALUES (16, 'sohbete bagli olmayan teklifin rezervasyonu iletisimi acmaz',
    'confirmed|0|0|YOK|-|-|GIZLI|BOS|false',
    COALESCE((SELECT status::text FROM public.bookings WHERE id::text = v_rez2), 'REZ YOK (' || v_rez2 || ')')
    || '|' || pg_temp.iletisim(v_baska, v_hesap) || '|' || pg_temp.iletisim(v_hesap, v_baska)
    || '|' || pg_temp.ozet(v_baska, v_sohbet2));

  -- T17 kurum musterisi: kurumun uyesi ozeti (tutarla) gorur; rezervasyonla iletisim uyeye de acilir
  v_t3 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 kurum', v_kurum_sohbet, true);
  SELECT total_amount::text INTO v_kt FROM public.proposal_versions WHERE proposal_id = v_t3 AND version_no = 1;
  v_s := pg_temp.ozet(v_kurum_yon, v_kurum_sohbet) || '|' || pg_temp.iletisim(v_kurum_yon, v_hesap);
  v_jeton := pg_temp.sor(v_kurum_yon, 'SELECT public.proposal_buyer_link(' || quote_literal(v_t3) || ')');
  PERFORM public.portal_proposal_approve(v_jeton, 'Asama Otuzdokuz');
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.booking_from_proposal(' || quote_literal(v_t3) || ')');
  INSERT INTO sonuc VALUES (17, 'kurum uyesi ozeti gorur, rezervasyonla iletisim acilir',
    'sent|false|1|' || v_kt || '|BOS|false|0|approved|false|1|' || v_kt || '|confirmed|true|1',
    v_s || '|' || pg_temp.ozet(v_kurum_yon, v_kurum_sohbet) || '|' || pg_temp.iletisim(v_kurum_yon, v_hesap));

  -- T18 yanitlanmis talepten sonra YENI talep numara alir; ozet yeni talebe gecer,
  --     iletisim eski isin rezervasyonuyla acik kalir
  v_s := pg_temp.dene(v_musteri, 'SELECT public.sistem_mesaji_ekle(' || quote_literal(v_sohbet) || ', ''yeni_talep'', NULL, NULL)');
  INSERT INTO sonuc VALUES (18, 'teklif dosyasiyla yanitlanan talepten sonra yeni talep numara alir',
    'TAMAM|2|false|YOK|-|-|GIZLI|BOS|true',
    v_s || '|' || (SELECT request_count::text FROM public.conversations WHERE id = v_sohbet)
    || '|' || pg_temp.sor(v_musteri, 'SELECT public.fn_duz12_talep_yanitlandi(' || quote_literal(v_sohbet) || ')::text')
    || '|' || pg_temp.ozet(v_musteri, v_sohbet));

  -- T19 yeni talebe baglanan teklif 2 numarayi alir; kapatilan teklif yanit sayilmaz
  v_t4 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 ikinci talep', v_sohbet, true);
  v_s := COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_t4), 'BOS')
    || '|' || pg_temp.sor(v_musteri, 'SELECT public.fn_duz12_talep_yanitlandi(' || quote_literal(v_sohbet) || ')::text');
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_set_status(' || quote_literal(v_t4) || ', ''declined'')');
  INSERT INTO sonuc VALUES (19, 'kapatilan teklif dosyasi yanit sayilmaz', '2|true|false|declined',
    v_s || '|' || pg_temp.sor(v_musteri, 'SELECT public.fn_duz12_talep_yanitlandi(' || quote_literal(v_sohbet) || ')::text')
    || '|' || split_part(pg_temp.ozet(v_musteri, v_sohbet), '|', 1));

  -- T20 ayni talepte iki teklif dosyasi: ozet EN SON gonderileni gosterir
  v_t5 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 ikinci talep (yeni)', v_sohbet, false);
  -- (Tek islemde now() sabit: gonderim zamanlari esit kalir; siralamanin ikinci
  --  anahtari olan acilis zamani eskitilir. Gonderim zamani zaten degistirilemez.)
  UPDATE public.proposals SET created_at = now() - interval '1 hour' WHERE id = v_t4;
  PERFORM pg_temp.dene(v_hesap, 'SELECT public.proposal_send(' || quote_literal(v_t5) || ', 14)');
  INSERT INTO sonuc VALUES (20, 'ayni talepte en son gonderilen teklif dosyasi', v_t5::text,
    pg_temp.sor(v_musteri, 'SELECT public.conversation_proposal_state(' || quote_literal(v_sohbet) || ')->''proposal''->>''id'''));

  -- T21 iptal: iletisim kapanir (ilk isin rezervasyonu; sohbette baska onayli rezervasyon yok)
  UPDATE public.bookings SET status = 'cancelled' WHERE id::text = v_rez;
  INSERT INTO sonuc VALUES (21, 'rezervasyon iptalinde iletisim kapanir', 'false|0|0',
    split_part(pg_temp.ozet(v_musteri, v_sohbet), '|', 6)
    || '|' || pg_temp.iletisim(v_musteri, v_hesap) || '|' || pg_temp.iletisim(v_hesap, v_musteri));

  -- T22 kisa teklif kolu eskisi gibi: sohbete bagli onayli rezervasyonu olan cift
  SELECT c.id, c.customer_id, c.professional_id INTO v_k_sohbet, v_k_musteri, v_k_pro
    FROM public.bookings b JOIN public.conversations c ON c.id = b.conversation_id
   WHERE b.status IN ('confirmed', 'completed') AND b.quote_id IS NOT NULL
   ORDER BY b.id LIMIT 1;
  IF v_k_sohbet IS NULL THEN
    RAISE EXCEPTION 'Fikstur bulunamadi: kisa teklif rezervasyonu yok';
  END IF;
  INSERT INTO sonuc VALUES (22, 'kisa teklif rezervasyonu iletisimi eskisi gibi acar', '1|1',
    pg_temp.iletisim(v_k_musteri, v_k_pro) || '|' || pg_temp.iletisim(v_k_pro, v_k_musteri));

  -- T23 etkinlik baglaninca talep numarasini alir; numara dogrudan yazilamaz
  --     (ikinci musterinin sohbeti: 1. talep)
  v_s := pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet2) || ')');
  v_s := v_s || '|' || COALESCE((SELECT source_request_no::text FROM public.events WHERE id = v_etkinlik), 'BOS');
  INSERT INTO sonuc VALUES (23, 'etkinlik talep numarasini baglamada alir, dogrudan yazilamaz', 'TAMAM|1|42501|42501|1',
    v_s
    || '|' || pg_temp.dene(v_hesap, 'UPDATE public.events SET source_request_no = 9 WHERE id = ' || quote_literal(v_etkinlik))
    || '|' || pg_temp.dene(v_hesap, 'INSERT INTO public.events (owner_user_id, organization_id, event_type, title, source_request_no) VALUES ('
         || quote_literal(v_hesap) || ', ' || quote_literal(v_org) || ', ''corporate'', ''Asama39 dogrudan'', 3)')
    || '|' || COALESCE((SELECT source_request_no::text FROM public.events WHERE id = v_etkinlik), 'BOS'));

  -- T24 etkinlikten acilan teklif dosyasi talebi yanitlar; yeni talep 2 numarayi alir;
  --     etkinligi ayni sohbete yeniden baglamak numarasini DEGISTIRMEZ
  v_t6 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 etkinlikli', v_sohbet2, true, v_etkinlik);
  v_s := COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_t6), 'BOS')
    || '|' || pg_temp.dene(v_baska, 'SELECT public.sistem_mesaji_ekle(' || quote_literal(v_sohbet2) || ', ''yeni_talep'', NULL, NULL)');
  v_s := v_s || '|' || (SELECT request_count::text FROM public.conversations WHERE id = v_sohbet2)
    || '|' || pg_temp.dene(v_hesap, 'SELECT public.event_link_conversation(' || quote_literal(v_etkinlik) || ', ' || quote_literal(v_sohbet2) || ')');
  INSERT INTO sonuc VALUES (24, 'yeniden baglama etkinligin talep numarasini degistirmez', '1|TAMAM|2|TAMAM|1',
    v_s || '|' || COALESCE((SELECT source_request_no::text FROM public.events WHERE id = v_etkinlik), 'BOS'));

  -- T25 talep ilerledikten sonra: ESKI etkinlikten acilan teklif etkinligin numarasini (1),
  --     etkinliksiz teklif sohbetin guncel numarasini (2) alir
  v_t2 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 eski etkinlikten', v_sohbet2, false, v_etkinlik);
  v_t3 := pg_temp.teklif_ac(v_hesap, v_org, 'Asama39 etkinliksiz', v_sohbet2, false);
  INSERT INTO sonuc VALUES (25, 'teklif dosyasi talep numarasini etkinliginden alir', '1|2',
    COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_t2), 'BOS')
    || '|' || COALESCE((SELECT source_request_no::text FROM public.proposals WHERE id = v_t3), 'BOS'));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '25 GECTI / 25',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
