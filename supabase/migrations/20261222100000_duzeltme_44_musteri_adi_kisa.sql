-- =============================================================================
-- DUZELTME 44 - Musteri ve kurum yetkilisi adi "Ad S." (bildirim metinleri)
--
-- Kaynak: Fahri, "Sorular" 17 = "A Evet": kurumsal hesapta sirket adi aynen
-- kalir, sirket adina yazan KISININ adi "Ad S." bicimde gorunur; onayli
-- rezervasyondan sonra tam ad acilir (profesyoneldeki kuralin aynisi). Bireysel
-- musterinin adi da ayni kurala girer.
--
-- Ekranlardaki kural uygulama kodunda (`app/lib/kamu-adi.ts`). BU GOC yalniz
-- VERITABANININ YAZDIGI metinleri ayni kurala baglar; tablo, sutun, politika ve
-- yetki DEGISMEZ:
--   1. fn_duz44_kamu_adi(ad): "Ayse Nur Kaya" -> "Ayse K." (ilk kelime + son
--      kelimenin ilk harfi; uygulamadaki `kamuAdi` ile AYNI kural).
--   2. fn_duz44_taraf_adi(rol, ad, unvan): ajans / kurumsal hesapta unvan
--      (varsa) aynen; ajansin kisi adi oldugu gibi; digerlerinde kamu adi.
--   3. on_quote_responded_notify_professional: "<musteri> teklifini onayladi /
--      reddetti" bildirimi musterinin tam adini yaziyordu (kurumsalda yetkilinin
--      adini, unvani degil).
--   4. on_quote_insert_notify_customer: "<profesyonel> sana bir teklif gonderdi"
--      bildirimi profesyonelin tam adini yaziyordu (Duzeltme 05-E ekranlarda
--      kisaltmisti, bildirim metni kalmisti).
--   5. proposal_link_conversation: ajansin teklif dosyasi bir talebe baglaninca
--      alici adi profilden TAM ad olarak doluyordu; artik kamu adi.
-- Uc fonksiyonun geri kalani oncekiyle AYNI (yalniz ad ifadesi degisti).
--
-- Bildirim metinleri rezervasyondan ONCE de yazilir ve alicida saklanir; bu
-- yuzden rezervasyon durumuna bakilmadan kisaltilmis ad yazilir.
--
-- Kontrol: docs/envanter/asama46 (yapi), asama46b (davranis, yalniz dal).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) Kamu adi
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz44_kamu_adi(p_ad text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
           WHEN n IS NULL OR n = 0 THEN NULL
           WHEN n = 1 THEN p[1]
           -- Bas harf: Turkce harfler yerel ayardan bagimsiz buyutulur.
           ELSE p[1] || ' ' || upper(translate(left(p[n], 1), 'iıçğöşü', 'İIÇĞÖŞÜ')) || '.'
         END
    FROM (SELECT parcalar AS p, array_length(parcalar, 1) AS n
            FROM (SELECT CASE WHEN btrim(COALESCE(p_ad, '')) = '' THEN NULL
                              ELSE regexp_split_to_array(btrim(regexp_replace(p_ad, '\s+', ' ', 'g')), ' ')
                         END AS parcalar) s) t;
$$;
COMMENT ON FUNCTION public.fn_duz44_kamu_adi(text) IS
  'Duzeltme 44: kamu adi ("Ad S."): ilk kelime + son kelimenin ilk harfi. Uygulamadaki kamuAdi ile ayni kural.';
REVOKE ALL ON FUNCTION public.fn_duz44_kamu_adi(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_duz44_kamu_adi(text) TO authenticated;

-- -----------------------------------------------------------------------------
-- 2) Taraf adi: unvan ya da kamu adi
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz44_taraf_adi(p_rol text, p_ad text, p_unvan text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
           WHEN p_rol IN ('business', 'agency') AND NULLIF(btrim(COALESCE(p_unvan, '')), '') IS NOT NULL
             THEN btrim(p_unvan)
           -- Ajans hesabinin kisi adi kuralin disinda (karar: profesyonel, musteri, kurumsal).
           WHEN p_rol = 'agency' THEN NULLIF(btrim(COALESCE(p_ad, '')), '')
           ELSE public.fn_duz44_kamu_adi(p_ad)
         END;
$$;
COMMENT ON FUNCTION public.fn_duz44_taraf_adi(text, text, text) IS
  'Duzeltme 44: bildirim metnindeki taraf adi: ajans / kurumsalda ticari unvan, kiside kamu adi.';
REVOKE ALL ON FUNCTION public.fn_duz44_taraf_adi(text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_duz44_taraf_adi(text, text, text) TO authenticated;

-- -----------------------------------------------------------------------------
-- 3) Teklif yaniti bildirimi (profesyonele): musteri adi
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.on_quote_responded_notify_professional()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  customer_name TEXT;
  notif_body TEXT;
BEGIN
  -- Sadece müşteri onaylar/reddederse profesyonele bildir
  IF NEW.status NOT IN ('accepted', 'declined') THEN
    RETURN NEW;
  END IF;
  IF OLD.status != 'pending' THEN
    RETURN NEW;
  END IF;

  -- Duzeltme 44: kisi adi "Ad S.", kurulusta ticari unvan (kamu ad kurali).
  SELECT public.fn_duz44_taraf_adi(p.role::text, p.full_name, p.company_name)
    INTO customer_name
  FROM conversations c
  JOIN profiles p ON p.id = c.customer_id
  WHERE c.id = NEW.conversation_id;

  notif_body := COALESCE(customer_name, 'Müşteri') || ' teklifini ' ||
    CASE NEW.status
      WHEN 'accepted' THEN 'onayladı 🎉'
      WHEN 'declined' THEN 'reddetti'
    END;

  INSERT INTO notifications (user_id, type, body, link)
  VALUES (
    NEW.sender_id,
    'message',
    notif_body,
    '/mesajlar/' || NEW.conversation_id
  );

  RETURN NEW;
END;$$;

-- -----------------------------------------------------------------------------
-- 4) Yeni teklif bildirimi (musteriye): profesyonel adi
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.on_quote_insert_notify_customer()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  customer UUID;
  professional_name TEXT;
BEGIN
  -- Duzeltme 44: kisi adi "Ad S.", kurulusta ticari unvan (kamu ad kurali).
  SELECT c.customer_id,
         public.fn_duz44_taraf_adi(p.role::text, p.full_name, p.company_name)
  INTO customer, professional_name
  FROM conversations c
  JOIN profiles p ON p.id = NEW.sender_id
  WHERE c.id = NEW.conversation_id;

  INSERT INTO notifications (user_id, type, body, link)
  VALUES (
    customer,
    'message',
    COALESCE(professional_name, 'Profesyonel') || ' sana bir teklif gönderdi',
    '/mesajlar/' || NEW.conversation_id
  );

  RETURN NEW;
END;$$;

-- -----------------------------------------------------------------------------
-- 5) Teklif dosyasini talebe baglama: alici adi
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.proposal_link_conversation(p_proposal_id uuid, p_conversation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, internal
AS $$
DECLARE
  p record;
  c record;
  v_profil uuid;
  v_ad text;
  v_talep_no integer;
BEGIN
  SELECT id, seller_organization_id, rfp_id, source_conversation_id, event_id INTO p
    FROM public.proposals WHERE id = p_proposal_id;
  IF p.id IS NULL THEN
    RAISE EXCEPTION 'teklif yok' USING ERRCODE = 'no_data_found';
  END IF;
  PERFORM internal.assert_org_permission(p.seller_organization_id, 'proposals.manage', 'proposals', p.id);

  IF p.rfp_id IS NOT NULL THEN
    RAISE EXCEPTION 'RFP yanitinin alicisi degistirilemez' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  -- Gonderilmis teklifin alicisi degismez: mesaj ve bildirim eski aliciya gitti.
  IF EXISTS (SELECT 1 FROM public.proposal_versions pv
              WHERE pv.proposal_id = p.id AND pv.sent_at IS NOT NULL) THEN
    RAISE EXCEPTION 'alici, teklif gonderildikten sonra degismez' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  IF p_conversation_id IS NULL THEN
    -- Alici yalniz sohbetten geldiyse silinir (baska yoldan baglanan kalir).
    IF p.source_conversation_id IS NULL THEN
      RETURN;
    END IF;
    UPDATE public.proposals
       SET source_conversation_id = NULL, source_request_no = NULL, buyer_user_id = NULL
     WHERE id = p.id;
    PERFORM internal.log_access(p.seller_organization_id, 'write', 'proposals', p.id,
      jsonb_build_object('op', 'proposal.unlink_conversation'));
    RETURN;
  END IF;

  SELECT legacy_profile_id INTO v_profil FROM public.organizations WHERE id = p.seller_organization_id;
  SELECT cv.id, cv.customer_id, cv.professional_id, COALESCE(cv.request_count, 1) AS talep_no INTO c
    FROM public.conversations cv WHERE cv.id = p_conversation_id;
  IF c.id IS NULL OR v_profil IS NULL OR c.professional_id IS DISTINCT FROM v_profil THEN
    RAISE EXCEPTION 'sohbet bu kurulusa gelen bir talep degil' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  -- Talep numarasi: teklif bu sohbetten kurulan bir etkinlikten aciliyorsa
  -- etkinliginki; degilse sohbetin guncel numarasi.
  IF p.event_id IS NOT NULL THEN
    SELECT ev.source_request_no INTO v_talep_no
      FROM public.events ev
     WHERE ev.id = p.event_id AND ev.source_conversation_id = c.id;
  END IF;
  v_talep_no := COALESCE(v_talep_no, c.talep_no);

  -- Alici adi: kurulus hesabinda ticari unvan, kiside "Ad S." (Duzeltme 44:
  -- teklif gonderilmeden once ajans musterinin tam adini gormez; ajans alani
  -- sonradan elle duzeltebilir).
  SELECT public.fn_duz44_taraf_adi(pf.role::text, pf.full_name, pf.company_name)
    INTO v_ad
    FROM public.profiles pf WHERE pf.id = c.customer_id;

  UPDATE public.proposals
     SET source_conversation_id = c.id,
         source_request_no = v_talep_no,
         buyer_user_id = c.customer_id,
         client_name = COALESCE(v_ad, client_name)
   WHERE id = p.id;
  PERFORM internal.log_access(p.seller_organization_id, 'write', 'proposals', p.id,
    jsonb_build_object('op', 'proposal.link_conversation', 'conversation_id', c.id));
END;$$;
