-- =============================================================================
-- GUVENLIK 12 - Hedef kontrolu: iliski kuran yazma yollari (bulgu 230 - 233)
--
-- Sorun: Guvenlik 04 (musteri profili) ve Guvenlik 10 (saglayici kaydi) okuma
-- kurallari "iliski" uzerine kurulu: sohbetin karsi tarafi, teklif talebinin
-- alicisi, ekip uyesi, RFP daveti... Bu satirlarin bir kismini TEK TARAF, karsi
-- tarafin onayi olmadan yazabiliyor ve yazarken HEDEF dogrulanmiyordu:
--
--   a) `conversations` (musteri tarafi): kosul yalniz "musteri benim". Hedef
--      (`professional_id`) herhangi bir kimlik olabiliyordu: yayinda olmayan
--      saglayici, musteri, kurum. Satir yazilinca hedefin profili yazana
--      gorunur oluyor, hedefe mesaj atilabiliyordu. (Guvenlik 10 "Kalan 1";
--      uygulama eylemi `startConversation` rol ve yayin kosulunu zaten ariyor,
--      veritabani aramiyordu.)
--   b) `quote_request_recipients`: talep sahibi kendi talebine herhangi bir
--      kimligi alici yazabiliyordu (Duzeltme 41 yalniz SAYIYI sinirladi). Alici
--      satiri hem gorunurluk hem de "yeni teklif talebi" bildirimi dogurur
--      (`notify_quote_request_recipients` alici satirina bakar).
--   c) `crew_members`: ekibi yoneten, `provider_id` alanina herhangi bir
--      saglayiciyi yazabiliyordu (havuz kaydi yolunda da: tetikleyici istemcinin
--      verdigi `provider_id`'yi oldugu gibi birakiyordu).
--   d) `rfp_invite`: kurum, yayinda olmayan bir ajansi kimligiyle davet
--      edebiliyordu.
--
-- Kimlikler listelenemedigi icin (Guvenlik 04 / 10) bu yollar kimligi BILEN
-- biri icindi; yine de okuma kurallarini tek istekle asiyordu.
--
-- KURAL (tek cumle): iliski kuran satir yalniz ZATEN ulasilabilen bir hedefe
-- yazilir - hedef yayinda ya da yazanla onceden iliskili
-- (`fn_guv10_saglayici_iliskili`). Uygulamanin bugunku akislari bu kuralin
-- icinde: Kesfet / profil sayfasi / Teklif Topla secimi yayindaki saglayicilari,
-- ekip ekranlari adaylari, havuzu ve ajansin kendi uyelerini kullanir;
-- "ajansim uzerinden" yonlendirmesi (`organization_team_public`) yalniz
-- yayindaki ajansi dondurur.
--
-- BU GOC
--   1. `fn_guv12_saglayici_ulasilir(hedef)`: hedef profesyonel / ajans MI ve
--      yayinda ya da cagiranla iliskili MI?
--   2. `fn_guv12_ekip_uyesi_uygun(havuz_kaydi, saglayici)`: ekip uyesindeki
--      saglayici bos mu, havuz kaydindan mi turedi, yayinda mi, iliskili mi?
--   3. Uc ekleme politikasi ayni kosullarina bu denetimi ekler (ALTER POLICY:
--      ad ve roller degismez).
--   4. `rfp_invite`: saglayici yayinda ya da iliskili degilse "saglayici yok".
--   5. `service_addons`: "herkes her satiri okur" kalkar; `services` ile ayni
--      kural (sahibi; yayindaki profilin etkin ek hizmetleri; yonetici).
--   6. `agency_members` (10a'dan beri salt okunur eski tablo; uygulama okumaz):
--      "herkese acik" okuma kalkar, yonetici okumasi kalir.
--
-- Uygulama kodu DEGISMEDI. Oturumsuz baglam (goc, servis) ve SECURITY DEFINER
-- fonksiyonlarin kendi yazimlari politikalara takilmaz.
--
-- Kontrol: docs/envanter/asama47 (yapi), asama47b (davranis, yalniz dal).
-- =============================================================================

-- ---------------------------------------------------------------------------
-- 1) Hedef saglayici ulasilabilir mi?
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_guv12_saglayici_ulasilir(p_hedef uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_rol text;
  v_yayinda boolean;
BEGIN
  IF p_hedef IS NULL OR auth.uid() IS NULL THEN
    RETURN false;
  END IF;

  SELECT p.role::text, p.is_published
    INTO v_rol, v_yayinda
    FROM public.profiles p
   WHERE p.id = p_hedef;

  IF NOT FOUND OR v_rol IS NULL OR v_rol NOT IN ('professional', 'agency') THEN
    RETURN false;
  END IF;

  IF v_yayinda IS TRUE THEN
    RETURN true;
  END IF;

  -- Yayinda degil: yalniz onceden kurulmus bir iliski varsa (ayni kurulus,
  -- havuz, rezervasyon, onceki talep, ekip, aday...).
  RETURN public.fn_guv10_saglayici_iliskili(p_hedef);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_guv12_saglayici_ulasilir(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_guv12_saglayici_ulasilir(uuid) TO authenticated;
COMMENT ON FUNCTION public.fn_guv12_saglayici_ulasilir(uuid) IS
  'Guvenlik 12: hedef profesyonel / ajans mi ve yayinda ya da cagiranla iliskili mi (sohbet ve teklif talebi alicisi ekleme politikalari icin).';

-- ---------------------------------------------------------------------------
-- 2) Ekip uyesindeki saglayici uygun mu?
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_guv12_ekip_uyesi_uygun(p_havuz_kaydi uuid, p_saglayici uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- Kashe hesabi olmayan havuz kaydi: saglayici yok, denetlenecek hedef yok.
  IF p_saglayici IS NULL THEN
    RETURN true;
  END IF;
  IF auth.uid() IS NULL THEN
    RETURN false;
  END IF;

  -- Havuz kaydindan tureyen saglayici. Kaydin ekibin kurulusuna ait oldugunu
  -- `fn_faz6_member_before_insert` dogrular (aksi halde ekleme hata verir).
  IF p_havuz_kaydi IS NOT NULL AND EXISTS (
       SELECT 1
         FROM public.organization_talent_records r
         JOIN public.providers pr ON pr.talent_id = r.talent_id
        WHERE r.id = p_havuz_kaydi
          AND pr.id = p_saglayici) THEN
    RETURN true;
  END IF;

  IF EXISTS (SELECT 1 FROM public.providers pr
              WHERE pr.id = p_saglayici AND pr.is_published) THEN
    RETURN true;
  END IF;

  RETURN public.fn_guv10_saglayici_iliskili(p_saglayici);
END;
$$;

REVOKE ALL ON FUNCTION public.fn_guv12_ekip_uyesi_uygun(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_guv12_ekip_uyesi_uygun(uuid, uuid) TO authenticated;
COMMENT ON FUNCTION public.fn_guv12_ekip_uyesi_uygun(uuid, uuid) IS
  'Guvenlik 12: ekip uyesine yazilan saglayici bos, havuz kaydindan turemis, yayinda ya da cagiranla iliskili mi (ekip uyesi ekleme politikasi icin).';

-- ---------------------------------------------------------------------------
-- 3) Ekleme politikalari (ad ve roller ayni; yalniz kosul genisler)
-- ---------------------------------------------------------------------------
ALTER POLICY conversations_insert_customer ON public.conversations
  WITH CHECK (
    ((auth.uid() = customer_id) OR public.has_business_role(customer_id, 'manager'::public.business_member_role))
    AND public.fn_guv12_saglayici_ulasilir(professional_id)
  );

ALTER POLICY "Customers add recipients to own requests" ON public.quote_request_recipients
  WITH CHECK (
    (public.owns_quote_request(request_id, auth.uid())
     OR public.has_business_role_on_request(request_id, 'manager'::public.business_member_role))
    AND public.fn_guv12_saglayici_ulasilir(professional_id)
  );

ALTER POLICY crew_members_insert ON public.crew_members
  WITH CHECK (
    public.can_access_crew(crew_id, 'crew.manage'::text)
    AND public.fn_guv12_ekip_uyesi_uygun(talent_record_id, provider_id)
  );

-- ---------------------------------------------------------------------------
-- 4) RFP daveti: yayinda olmayan, iliskisiz ajans davet edilemez
--    (govde `20261009120000_faz7b_01_rfp.sql` ile ayni; tek ek kosul)
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.rfp_invite(p_rfp_id uuid, p_provider_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'internal'
AS $function$
DECLARE r record; pr record; v_inv uuid;
BEGIN
  SELECT * INTO r FROM public.rfps WHERE id = p_rfp_id;
  IF r.id IS NULL THEN RAISE EXCEPTION 'teklif talebi yok' USING ERRCODE = 'no_data_found'; END IF;
  PERFORM internal.assert_org_permission(r.organization_id, 'events.manage', 'rfps', r.id);
  IF r.status NOT IN ('draft', 'sent', 'collecting') THEN RAISE EXCEPTION 'bu durumda davet eklenemez (%)', r.status USING ERRCODE = 'invalid_parameter_value'; END IF;
  SELECT id, provider_type, organization_id, is_published INTO pr FROM public.providers WHERE id = p_provider_id;
  IF pr.id IS NULL THEN RAISE EXCEPTION 'saglayici yok' USING ERRCODE = 'no_data_found'; END IF;
  -- Guvenlik 12: yayinda olmayan saglayici, cagiranla onceden iliskili degilse
  -- "yok" sayilir (varligi da sizmaz).
  IF NOT (COALESCE(pr.is_published, false) OR public.fn_guv10_saglayici_iliskili(pr.id)) THEN
    RAISE EXCEPTION 'saglayici yok' USING ERRCODE = 'no_data_found';
  END IF;
  IF pr.provider_type <> 'organization' OR pr.organization_id IS NULL THEN RAISE EXCEPTION 'yalniz ajans kuruluslari davet edilir' USING ERRCODE = 'invalid_parameter_value'; END IF;
  IF pr.organization_id = r.organization_id THEN RAISE EXCEPTION 'kurulus kendini davet edemez' USING ERRCODE = 'invalid_parameter_value'; END IF;
  SELECT id INTO v_inv FROM public.rfp_invites WHERE rfp_id = r.id AND provider_id = pr.id;
  IF v_inv IS NOT NULL THEN RETURN v_inv; END IF;   -- idempotan

  PERFORM set_config('kashe.faz7_rpc', '1', true);
  INSERT INTO public.rfp_invites (rfp_id, provider_id) VALUES (r.id, pr.id) RETURNING id INTO v_inv;
  IF r.status <> 'draft' THEN
    PERFORM public.fn_faz7b_notify_org(pr.organization_id, 'proposals.manage', '/ajans/rfp/' || r.id::text, 'Yeni teklif talebi: ' || r.title);
  END IF;
  PERFORM internal.log_access(r.organization_id, 'write', 'rfp_invites', v_inv, jsonb_build_object('op', 'rfp.invite', 'rfp_id', r.id, 'provider_id', pr.id));
  PERFORM set_config('kashe.faz7_rpc', '0', true);
  RETURN v_inv;
END $function$;

-- ---------------------------------------------------------------------------
-- 5) Ek hizmetler: `services` ile ayni okuma kurali
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS service_addons_read_all ON public.service_addons;

DROP POLICY IF EXISTS service_addons_read_own ON public.service_addons;
CREATE POLICY service_addons_read_own ON public.service_addons
  FOR SELECT TO authenticated
  USING (profile_id = auth.uid());

DROP POLICY IF EXISTS service_addons_read_published ON public.service_addons;
CREATE POLICY service_addons_read_published ON public.service_addons
  FOR SELECT TO public
  USING (
    is_active = true
    AND EXISTS (SELECT 1 FROM public.profiles
                 WHERE profiles.id = service_addons.profile_id
                   AND profiles.is_published = true)
  );

-- ---------------------------------------------------------------------------
-- 6) Eski uyelik tablosu: herkese acik okuma kalkar (yonetici okumasi kalir)
-- ---------------------------------------------------------------------------
DROP POLICY IF EXISTS "Agency members are public" ON public.agency_members;
