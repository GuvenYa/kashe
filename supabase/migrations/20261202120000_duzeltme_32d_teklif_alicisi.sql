-- =============================================================================
-- DUZELTME 32-D - ajans teklifinin alicisi: talepten acilan teklifte alici
-- otomatik, teklif musteriye sohbetten iletilir (Fahri satir 46; bulgu 169)
-- Plan: docs/sahne/duzeltme-32-plan.md
--
-- Bugun: gelen talep (sohbet) -> "Planla" -> etkinlik -> ekip -> teklif
-- zincirinde sohbet ile etkinlik / teklif arasinda BAG YOKTU; ajans alici adini
-- elle yaziyor, teklifi portal baglantisini kopyalayarak iletiyordu.
--
--   1) Kolonlar (hepsi bos gecilebilir; kaynak silinirse NULL olur):
--      events.source_conversation_id, proposals.source_conversation_id,
--      messages.proposal_id, portal_access_links.buyer_user_id.
--   2) Korumalar: `events.source_conversation_id` dogrudan yazilamaz (tabloda
--      genel INSERT / UPDATE yetkisi var; yalniz yetkili fonksiyon yazar);
--      kullanici `proposal_id` dolu mesaj ekleyemez. `proposals` yeni kolonu
--      zaten kolon yetkisi disinda (dogrudan yazilamaz).
--   3) event_link_conversation(etkinlik, sohbet): etkinligi yoneten kurulus
--      uyesi, kurulusun pazaryeri profiline gelmis bir talebi etkinlige baglar.
--   4) proposal_link_conversation(teklif, sohbet): `proposals.manage`; teklif
--      henuz gonderilmemis ve RFP yaniti degil; sohbetin saglayicisi satici
--      kurulus. Kaynak sohbeti, aliciyi (sohbetin musterisi) ve alici adini
--      yazar. Sohbet NULL ise bag kaldirilir.
--   5) Surum gonderilince (proposal_versions.sent_at): kaynak sohbeti olan
--      teklifte sohbete sistem satiri (proposal_id ile) ve musteriye bildirim.
--      `proposal_send` DEGISMEDI.
--   6) Teklifin durumu degisince (onay, revizyon istegi, kapatma, sure dolumu)
--      sohbete duz sistem satiri (proposal_id YOK: kart degil, bilgi satiri).
--   7) proposal_buyer_link(teklif): alici (ya da alici kurumun yoneticisi)
--      kendi oturumuyla 1 gun omurlu portal baglantisi uretir; jeton BIR KEZ
--      doner, hicbir yerde duz metin saklanmaz. Cagiranin eski uygulama ici
--      baglantilari silinir, sayaclari yeni satira tasinir (liste sismez).
--
-- Idempotan. Mevcut satirlara dokunmaz (yeni kolonlar NULL kalir).
-- Kontrol: docs/envanter/asama38-duzeltme32d-kontrol.sql (yapi; dal ve uretim),
-- asama38b-duzeltme32d-davranis.sql (davranis; YALNIZ dal).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) Kolonlar
-- -----------------------------------------------------------------------------
ALTER TABLE public.events
  ADD COLUMN IF NOT EXISTS source_conversation_id uuid
  REFERENCES public.conversations(id) ON DELETE SET NULL;

ALTER TABLE public.proposals
  ADD COLUMN IF NOT EXISTS source_conversation_id uuid
  REFERENCES public.conversations(id) ON DELETE SET NULL;

ALTER TABLE public.messages
  ADD COLUMN IF NOT EXISTS proposal_id uuid
  REFERENCES public.proposals(id) ON DELETE SET NULL;

ALTER TABLE public.portal_access_links
  ADD COLUMN IF NOT EXISTS buyer_user_id uuid
  REFERENCES public.profiles(id) ON DELETE SET NULL;

CREATE INDEX IF NOT EXISTS idx_events_source_conversation
  ON public.events (source_conversation_id) WHERE source_conversation_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_proposals_source_conversation
  ON public.proposals (source_conversation_id) WHERE source_conversation_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_messages_proposal
  ON public.messages (proposal_id) WHERE proposal_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_portal_links_buyer
  ON public.portal_access_links (resource_id, buyer_user_id) WHERE buyer_user_id IS NOT NULL;

COMMENT ON COLUMN public.events.source_conversation_id IS
  'Duzeltme 32-D: etkinligin kuruldugu gelen talep (sohbet). Yalniz event_link_conversation yazar.';
COMMENT ON COLUMN public.proposals.source_conversation_id IS
  'Duzeltme 32-D: teklifin iletilecegi sohbet (talepten acilan teklif). Yalniz proposal_link_conversation yazar.';
COMMENT ON COLUMN public.messages.proposal_id IS
  'Duzeltme 32-D: sohbete dusen teklif dosyasi satiri (sistem mesaji). Kullanici yazamaz.';
COMMENT ON COLUMN public.portal_access_links.buyer_user_id IS
  'Duzeltme 32-D: baglantiyi kendi oturumuyla ureten alici (uygulama ici). Ajansin urettigi baglantilarda NULL.';

-- Baglanti tablosu kolon yetkisiyle okunuyor (token_hash kapali); yeni kolon
-- teklif editorundeki baglanti listesinde etiket icin okunur.
GRANT SELECT (buyer_user_id) ON public.portal_access_links TO authenticated;

-- -----------------------------------------------------------------------------
-- 2) Korumalar
--    Cagiranin yetkisiyle calisir (SECURITY INVOKER): current_user dogrudan
--    istekte anon / authenticated, yetkili fonksiyonun icinde fonksiyon
--    sahibidir (Guvenlik 05 ile ayni kalip).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz32_etkinlik_kaynak_korumasi()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF current_user NOT IN ('anon', 'authenticated') THEN
    RETURN NEW;
  END IF;
  IF TG_OP = 'INSERT' THEN
    IF NEW.source_conversation_id IS NOT NULL THEN
      RAISE EXCEPTION 'Kaynak talep dogrudan yazilamaz' USING ERRCODE = '42501';
    END IF;
  ELSIF NEW.source_conversation_id IS DISTINCT FROM OLD.source_conversation_id THEN
    RAISE EXCEPTION 'Kaynak talep dogrudan yazilamaz' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_duz32_etkinlik_kaynak_korumasi ON public.events;
CREATE TRIGGER trg_duz32_etkinlik_kaynak_korumasi
  BEFORE INSERT OR UPDATE ON public.events
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz32_etkinlik_kaynak_korumasi();

CREATE OR REPLACE FUNCTION public.fn_duz32_mesaj_teklif_korumasi()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  IF current_user IN ('anon', 'authenticated') AND NEW.proposal_id IS NOT NULL THEN
    RAISE EXCEPTION 'Teklif satiri dogrudan eklenemez' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

-- Yalniz INSERT: uyelerin `messages` uzerinde UPDATE yetkisi tek kolonda
-- (`read_at`); UPDATE'te de calissaydi teklif satirini "okundu" isaretlemek
-- engellenirdi.
DROP TRIGGER IF EXISTS trg_duz32_mesaj_teklif_korumasi ON public.messages;
CREATE TRIGGER trg_duz32_mesaj_teklif_korumasi
  BEFORE INSERT ON public.messages
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz32_mesaj_teklif_korumasi();

REVOKE ALL ON FUNCTION public.fn_duz32_etkinlik_kaynak_korumasi() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fn_duz32_mesaj_teklif_korumasi() FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 3) Etkinligi gelen talebe bagla
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.event_link_conversation(p_event_id uuid, p_conversation_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, internal
AS $$
DECLARE
  e record;
  c record;
  v_profil uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Oturum gerekli' USING ERRCODE = '42501';
  END IF;

  SELECT id, organization_id, source_conversation_id INTO e
    FROM public.events WHERE id = p_event_id;
  IF e.id IS NULL OR e.organization_id IS NULL THEN
    RAISE EXCEPTION 'etkinlik yok' USING ERRCODE = 'no_data_found';
  END IF;
  PERFORM internal.assert_org_permission(e.organization_id, 'events.manage', 'events', e.id);

  SELECT legacy_profile_id INTO v_profil FROM public.organizations WHERE id = e.organization_id;
  SELECT cv.id, cv.professional_id INTO c FROM public.conversations cv WHERE cv.id = p_conversation_id;
  IF c.id IS NULL OR v_profil IS NULL OR c.professional_id IS DISTINCT FROM v_profil THEN
    RAISE EXCEPTION 'sohbet bu kurulusa gelen bir talep degil' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  IF e.source_conversation_id IS NOT NULL AND e.source_conversation_id <> c.id THEN
    RAISE EXCEPTION 'etkinlik baska bir talebe bagli' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  UPDATE public.events SET source_conversation_id = c.id WHERE id = e.id;
END;
$$;

REVOKE ALL ON FUNCTION public.event_link_conversation(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.event_link_conversation(uuid, uuid) TO authenticated;

COMMENT ON FUNCTION public.event_link_conversation(uuid, uuid) IS
  'Duzeltme 32-D: etkinligi, kurulusun pazaryeri profiline gelmis talebe (sohbete) baglar. events.manage gerekir.';

-- -----------------------------------------------------------------------------
-- 4) Teklifi talebe bagla: alici otomatik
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
BEGIN
  SELECT id, seller_organization_id, rfp_id, source_conversation_id INTO p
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
       SET source_conversation_id = NULL, buyer_user_id = NULL
     WHERE id = p.id;
    PERFORM internal.log_access(p.seller_organization_id, 'write', 'proposals', p.id,
      jsonb_build_object('op', 'proposal.unlink_conversation'));
    RETURN;
  END IF;

  SELECT legacy_profile_id INTO v_profil FROM public.organizations WHERE id = p.seller_organization_id;
  SELECT cv.id, cv.customer_id, cv.professional_id INTO c
    FROM public.conversations cv WHERE cv.id = p_conversation_id;
  IF c.id IS NULL OR v_profil IS NULL OR c.professional_id IS DISTINCT FROM v_profil THEN
    RAISE EXCEPTION 'sohbet bu kurulusa gelen bir talep degil' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  -- Alici adi: kurulus hesabinda ticari unvan, kiside ad soyad.
  SELECT CASE WHEN pf.role::text IN ('business', 'agency') AND NULLIF(trim(pf.company_name), '') IS NOT NULL
              THEN trim(pf.company_name)
              ELSE NULLIF(trim(pf.full_name), '') END
    INTO v_ad
    FROM public.profiles pf WHERE pf.id = c.customer_id;

  UPDATE public.proposals
     SET source_conversation_id = c.id,
         buyer_user_id = c.customer_id,
         client_name = COALESCE(v_ad, client_name)
   WHERE id = p.id;
  PERFORM internal.log_access(p.seller_organization_id, 'write', 'proposals', p.id,
    jsonb_build_object('op', 'proposal.link_conversation', 'conversation_id', c.id));
END;
$$;

REVOKE ALL ON FUNCTION public.proposal_link_conversation(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.proposal_link_conversation(uuid, uuid) TO authenticated;

COMMENT ON FUNCTION public.proposal_link_conversation(uuid, uuid) IS
  'Duzeltme 32-D: teklifi kurulusa gelen talebe baglar; alici sohbetin musterisi olur. Gonderilmemis teklifte, proposals.manage ile.';

-- -----------------------------------------------------------------------------
-- 5) Gonderilen teklif sohbete duser + musteriye bildirim
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz32_teklif_sohbete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  p record;
  c record;
  v_ad text;
  v_guncelleme boolean;
BEGIN
  IF NEW.sent_at IS NULL OR OLD.sent_at IS NOT NULL THEN
    RETURN NEW;
  END IF;

  SELECT id, title, source_conversation_id, buyer_user_id, seller_provider_id, rfp_id INTO p
    FROM public.proposals WHERE id = NEW.proposal_id;
  IF p.id IS NULL OR p.source_conversation_id IS NULL OR p.rfp_id IS NOT NULL THEN
    RETURN NEW;
  END IF;
  SELECT cv.id, cv.customer_id, cv.professional_id INTO c
    FROM public.conversations cv WHERE cv.id = p.source_conversation_id;
  IF c.id IS NULL THEN
    RETURN NEW;
  END IF;

  -- Gonderen: kurulusun pazaryeri profili (teklifi uye gonderse de satir
  -- kurulus adina; musteri icin okunmamis, kurulus icin kendi mesaji).
  v_guncelleme := NEW.version_no > 1;
  INSERT INTO public.messages (conversation_id, sender_id, body, message_type, proposal_id)
  VALUES (
    c.id,
    c.professional_id,
    left(CASE WHEN v_guncelleme
              THEN 'Teklif dosyası güncellendi (sürüm ' || NEW.version_no::text || '): '
              ELSE 'Teklif dosyası gönderildi: ' END || p.title, 300),
    'system',
    p.id
  );

  IF p.buyer_user_id IS NOT NULL THEN
    SELECT display_name INTO v_ad FROM public.providers WHERE id = p.seller_provider_id;
    INSERT INTO public.notifications (user_id, type, body, link)
    VALUES (
      p.buyer_user_id,
      'proposal',
      COALESCE(NULLIF(trim(v_ad), ''), 'Bir ajans')
        || CASE WHEN v_guncelleme THEN ' teklifini güncelledi: ' ELSE ' sana bir teklif gönderdi: ' END
        || left(p.title, 120),
      '/mesajlar/' || c.id::text
    );
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_duz32_teklif_sohbete ON public.proposal_versions;
CREATE TRIGGER trg_duz32_teklif_sohbete
  AFTER UPDATE OF sent_at ON public.proposal_versions
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz32_teklif_sohbete();

REVOKE ALL ON FUNCTION public.fn_duz32_teklif_sohbete() FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 6) Teklifin durumu sohbette gorunur (onay, revizyon istegi, kapatma, sure)
--    proposal_id YAZILMAZ: bu satirlar kart degil, bilgi satiridir.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz32_teklif_durum_sohbete()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  c record;
  v_govde text;
  v_gonderen uuid;
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status OR NEW.source_conversation_id IS NULL THEN
    RETURN NEW;
  END IF;
  SELECT cv.id, cv.customer_id, cv.professional_id INTO c
    FROM public.conversations cv WHERE cv.id = NEW.source_conversation_id;
  IF c.id IS NULL THEN
    RETURN NEW;
  END IF;

  -- Onay ve revizyon musteriden, kapatma ve sure dolumu kurulustan.
  CASE NEW.status::text
    WHEN 'approved' THEN
      v_govde := 'Teklif dosyası onaylandı: ';
      v_gonderen := c.customer_id;
    WHEN 'revision_requested' THEN
      v_govde := 'Teklif dosyası için revizyon istendi: ';
      v_gonderen := c.customer_id;
    WHEN 'declined' THEN
      v_govde := 'Teklif dosyası kapatıldı: ';
      v_gonderen := c.professional_id;
    WHEN 'expired' THEN
      v_govde := 'Teklif dosyasının süresi doldu: ';
      v_gonderen := c.professional_id;
    ELSE
      RETURN NEW;
  END CASE;

  INSERT INTO public.messages (conversation_id, sender_id, body, message_type)
  VALUES (c.id, v_gonderen, left(v_govde || NEW.title, 300), 'system');
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_duz32_teklif_durum_sohbete ON public.proposals;
CREATE TRIGGER trg_duz32_teklif_durum_sohbete
  AFTER UPDATE OF status ON public.proposals
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz32_teklif_durum_sohbete();

REVOKE ALL ON FUNCTION public.fn_duz32_teklif_durum_sohbete() FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 7) Alici, kendi oturumuyla portal baglantisi uretir
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.proposal_buyer_link(p_proposal_id uuid)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, internal, extensions
AS $$
DECLARE
  p record;
  v_ben uuid := auth.uid();
  v_token text;
  v_say integer;
  v_ilk timestamptz;
  v_son timestamptz;
BEGIN
  IF v_ben IS NULL THEN
    RAISE EXCEPTION 'Oturum gerekli' USING ERRCODE = '42501';
  END IF;

  SELECT id, seller_organization_id, buyer_user_id, status INTO p
    FROM public.proposals WHERE id = p_proposal_id;
  -- Alici degilse teklifin varligi da soylenmez.
  IF p.id IS NULL OR p.buyer_user_id IS NULL
     OR NOT (p.buyer_user_id = v_ben
             OR public.has_business_role(p.buyer_user_id, 'manager'::public.business_member_role)) THEN
    RAISE EXCEPTION 'teklif yok' USING ERRCODE = 'no_data_found';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.proposal_versions pv
                  WHERE pv.proposal_id = p.id AND pv.sent_at IS NOT NULL) THEN
    RAISE EXCEPTION 'teklif henuz gonderilmedi' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  -- Kurulus teklifi kapattiysa baglantilar da iptal edilmistir; yenisi acilmaz.
  IF p.status = 'declined' THEN
    RAISE EXCEPTION 'teklif kapatildi' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  PERFORM set_config('kashe.faz7_rpc', '1', true);
  -- Cagiranin eski uygulama ici baglantilari silinir; goruntuleme sayaclari
  -- yeni satira tasinir. Son 5 dakikada uretilen kalir: cift tiklamada ya da
  -- iki sekmede ilk acilan baglanti gecersiz kalmasin.
  WITH eski AS (
    DELETE FROM public.portal_access_links
     WHERE resource_type = 'proposal' AND resource_id = p.id
       AND buyer_user_id = v_ben
       AND created_at < now() - interval '5 minutes'
    RETURNING view_count, first_viewed_at, last_viewed_at
  )
  SELECT COALESCE(sum(view_count), 0)::integer, min(first_viewed_at), max(last_viewed_at)
    INTO v_say, v_ilk, v_son FROM eski;

  v_token := encode(extensions.gen_random_bytes(32), 'hex');
  INSERT INTO public.portal_access_links
    (organization_id, resource_type, resource_id, token_hash, buyer_user_id, expires_at,
     view_count, first_viewed_at, last_viewed_at)
  VALUES
    (p.seller_organization_id, 'proposal', p.id,
     encode(extensions.digest(v_token, 'sha256'), 'hex'), v_ben, now() + interval '1 day',
     v_say, v_ilk, v_son);
  PERFORM set_config('kashe.faz7_rpc', '0', true);
  RETURN v_token;
END;
$$;

REVOKE ALL ON FUNCTION public.proposal_buyer_link(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.proposal_buyer_link(uuid) TO authenticated;

COMMENT ON FUNCTION public.proposal_buyer_link(uuid) IS
  'Duzeltme 32-D: teklifin alicisi kendi oturumuyla 1 gun omurlu portal baglantisi uretir. Jeton bir kez doner; yalniz ozeti saklanir.';

-- -----------------------------------------------------------------------------
-- Son kontrol
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regprocedure('public.event_link_conversation(uuid, uuid)') IS NULL
     OR to_regprocedure('public.proposal_link_conversation(uuid, uuid)') IS NULL
     OR to_regprocedure('public.proposal_buyer_link(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 32-D: fonksiyon eksik';
  END IF;
  IF (SELECT count(*) FROM pg_trigger
       WHERE NOT tgisinternal
         AND tgname IN ('trg_duz32_etkinlik_kaynak_korumasi', 'trg_duz32_mesaj_teklif_korumasi',
                        'trg_duz32_teklif_sohbete', 'trg_duz32_teklif_durum_sohbete')) <> 4 THEN
    RAISE EXCEPTION 'Duzeltme 32-D: tetikleyici eksik';
  END IF;
  IF has_function_privilege('anon', 'public.proposal_buyer_link(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.proposal_link_conversation(uuid, uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.event_link_conversation(uuid, uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Duzeltme 32-D: fonksiyon anon''a acik';
  END IF;
END $$;
