-- =============================================================================
-- Duzeltme 32-E (ek) - talepten kurulan etkinlik de talep numarasi tasir
--
-- Onizleme turunda goruldu: teklif dosyasiyla yanitlanan talepten sonra musteri
-- yeni talep gonderince (artik "Yeni talep #2" aliyor) ajansin sohbetindeki
-- "Bu talep icin etkinlik kuruldu: ..." seridi ONCEKI talebin etkinligini ve
-- teklif dosyasini gostermeye devam ediyordu. Serit hangi talebe ait oldugunu
-- bilmiyordu.
--
-- Bu goc:
--   1. events.source_request_no: etkinlik sohbetin KACINCI talebinden kuruldu.
--      `event_link_conversation` ilk baglamada yazar (ayni sohbete yeniden
--      baglama numarayi DEGISTIRMEZ). Uyeler dogrudan yazamaz: mevcut koruma
--      tetikleyicisi bu kolonu da kapsar.
--   2. proposal_link_conversation: teklif dosyasi bu sohbete bagli bir
--      etkinlikten aciliyorsa talep numarasini ETKINLIKTEN alir (etkinlik
--      planlandiktan sonra sohbetin numarasi ilerlemis olabilir); etkinliksiz
--      ya da bagsiz etkinlikte sohbetin guncel numarasi.
--
-- Mevcut bagli etkinlikler: ayni sohbete bagli teklif dosyasi varsa onun
-- numarasi, yoksa sohbetin bugunku numarasi.
-- Geri alma: fonksiyonlarin onceki govdeleri 20261202120000 ve 20261203110000
-- dosyalarinda; kolon DROP edilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Etkinlik hangi talepten kuruldu
-- -----------------------------------------------------------------------------
ALTER TABLE public.events
  ADD COLUMN IF NOT EXISTS source_request_no integer;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.events'::regclass
                    AND conname = 'events_source_request_no_check') THEN
    ALTER TABLE public.events
      ADD CONSTRAINT events_source_request_no_check
      CHECK (source_request_no IS NULL OR source_request_no >= 1);
  END IF;
END $$;

COMMENT ON COLUMN public.events.source_request_no IS
  'Duzeltme 32-E: etkinlik kaynak sohbetin kacinci talebinden kuruldu (ilk baglandigi andaki conversations.request_count). Yalniz event_link_conversation yazar.';

UPDATE public.events e
   SET source_request_no = COALESCE(
         (SELECT min(p.source_request_no)
            FROM public.proposals p
           WHERE p.event_id = e.id
             AND p.source_conversation_id = e.source_conversation_id),
         (SELECT COALESCE(c.request_count, 1)
            FROM public.conversations c
           WHERE c.id = e.source_conversation_id))
 WHERE e.source_conversation_id IS NOT NULL
   AND e.source_request_no IS NULL;

-- Koruma: kaynak talep ve talep numarasi uyelerce dogrudan yazilamaz.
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
    IF NEW.source_conversation_id IS NOT NULL OR NEW.source_request_no IS NOT NULL THEN
      RAISE EXCEPTION 'Kaynak talep dogrudan yazilamaz' USING ERRCODE = '42501';
    END IF;
  ELSIF NEW.source_conversation_id IS DISTINCT FROM OLD.source_conversation_id
        OR NEW.source_request_no IS DISTINCT FROM OLD.source_request_no THEN
    RAISE EXCEPTION 'Kaynak talep dogrudan yazilamaz' USING ERRCODE = '42501';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_duz32_etkinlik_kaynak_korumasi() FROM PUBLIC, anon, authenticated;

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

  SELECT id, organization_id, source_conversation_id, source_request_no INTO e
    FROM public.events WHERE id = p_event_id;
  IF e.id IS NULL OR e.organization_id IS NULL THEN
    RAISE EXCEPTION 'etkinlik yok' USING ERRCODE = 'no_data_found';
  END IF;
  PERFORM internal.assert_org_permission(e.organization_id, 'events.manage', 'events', e.id);

  SELECT legacy_profile_id INTO v_profil FROM public.organizations WHERE id = e.organization_id;
  SELECT cv.id, cv.professional_id, COALESCE(cv.request_count, 1) AS talep_no INTO c
    FROM public.conversations cv WHERE cv.id = p_conversation_id;
  IF c.id IS NULL OR v_profil IS NULL OR c.professional_id IS DISTINCT FROM v_profil THEN
    RAISE EXCEPTION 'sohbet bu kurulusa gelen bir talep degil' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  IF e.source_conversation_id IS NOT NULL AND e.source_conversation_id <> c.id THEN
    RAISE EXCEPTION 'etkinlik baska bir talebe bagli' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  -- Ayni sohbete yeniden baglama numarayi degistirmez (etkinlik ilk talebinde kalir).
  UPDATE public.events
     SET source_conversation_id = c.id,
         source_request_no = COALESCE(e.source_request_no, c.talep_no)
   WHERE id = e.id;
END;
$$;

REVOKE ALL ON FUNCTION public.event_link_conversation(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.event_link_conversation(uuid, uuid) TO authenticated;

-- -----------------------------------------------------------------------------
-- 2. Teklif dosyasi talep numarasini etkinliginden alir
--    (govde 20261203110000 ile ayni; yalniz v_talep_no hesabi eklendi)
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

  -- Alici adi: kurulus hesabinda ticari unvan, kiside ad soyad.
  SELECT CASE WHEN pf.role::text IN ('business', 'agency') AND NULLIF(trim(pf.company_name), '') IS NOT NULL
              THEN trim(pf.company_name)
              ELSE NULLIF(trim(pf.full_name), '') END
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
END;
$$;

REVOKE ALL ON FUNCTION public.proposal_link_conversation(uuid, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.proposal_link_conversation(uuid, uuid) TO authenticated;

-- -----------------------------------------------------------------------------
-- 3. Son kontroller
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'events'
                    AND column_name = 'source_request_no') THEN
    RAISE EXCEPTION 'Duzeltme 32-E (ek): kolon eksik';
  END IF;
  IF EXISTS (SELECT 1 FROM public.events
              WHERE source_conversation_id IS NOT NULL AND source_request_no IS NULL) THEN
    RAISE EXCEPTION 'Duzeltme 32-E (ek): bagli etkinlikte talep numarasi bos';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger t JOIN pg_proc p ON p.oid = t.tgfoid
                  WHERE t.tgrelid = 'public.events'::regclass
                    AND t.tgname = 'trg_duz32_etkinlik_kaynak_korumasi' AND NOT t.tgisinternal
                    AND p.prosrc LIKE '%source_request_no%') THEN
    RAISE EXCEPTION 'Duzeltme 32-E (ek): koruma talep numarasini kapsamiyor';
  END IF;
  IF has_function_privilege('anon', 'public.event_link_conversation(uuid, uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.proposal_link_conversation(uuid, uuid)', 'EXECUTE')
     OR has_function_privilege('authenticated', 'public.fn_duz32_etkinlik_kaynak_korumasi()', 'EXECUTE') THEN
    RAISE EXCEPTION 'Duzeltme 32-E (ek): fonksiyon yetkisi beklenenden genis';
  END IF;
END $$;
