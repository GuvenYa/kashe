-- =============================================================================
-- Duzeltme 32-E - teklif dosyasi sohbetin "Isin durumu"na ve iletisim kilidine
-- katilir (bulgu 191)
--
-- 32-D ile ajansin teklif dosyasi musteriye sohbetten gidiyor; ama sohbet
-- sayfasi yalniz kisa teklife (quotes) ve `conversation_id` tasiyan
-- rezervasyona bakiyordu. Teklif dosyasi onaylanip rezervasyon dogsa da:
--   - "Isin durumu" karti degismiyordu,
--   - iletisim kilidi kapali kaliyordu (`get_contact_info` da ayni kurali
--     veritabaninda uyguluyor),
--   - ayni sohbetten gelen YENI talep numara almiyordu (talep "yanitlanmamis"
--     sayiliyordu).
--
-- Bu goc:
--   1. proposals.source_request_no: teklif dosyasi sohbetin KACINCI talebine
--      yanit. `proposal_link_conversation` baglarken yazar, bagi kaldirirken
--      siler. Uyeler dogrudan yazamaz (kolon yetkisi yok).
--   2. fn_duz12_talep_yanitlandi: guncel talebe gonderilmis (ve kurulusun
--      kapatmadigi) teklif dosyasi da "yanit" sayilir.
--   3. get_contact_info: sohbete bagli teklif dosyasindan dogan onayli /
--      tamamlanmis rezervasyon da iletisimi acar (ayni iki taraf, ayni kural).
--   4. conversation_proposal_state(sohbet): sohbeti gorebilen kisiye guncel
--      talebin teklif dosyasinin OZETI (durum, son GONDERILEN surumun tutari,
--      rezervasyon) ve iletisim kilidinin durumu. Taslak tutari, ic maliyet,
--      kalem donmez.
--
-- booking_from_proposal DEGISMEDI: rezervasyona `conversation_id` yazilmaz
-- (rezervasyon akislari "sohbetli = kisa teklif" ayrimina dayaniyor).
-- Geri alma: fonksiyonlarin onceki govdeleri 20260915100000 (get_contact_info),
-- 20261106160000 (fn_duz12_talep_yanitlandi) ve 20261202120000
-- (proposal_link_conversation) dosyalarinda; kolon ve yeni fonksiyon DROP edilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1. Teklif dosyasi hangi talebe yanit
-- -----------------------------------------------------------------------------
ALTER TABLE public.proposals
  ADD COLUMN IF NOT EXISTS source_request_no integer;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint
                  WHERE conrelid = 'public.proposals'::regclass
                    AND conname = 'proposals_source_request_no_check') THEN
    ALTER TABLE public.proposals
      ADD CONSTRAINT proposals_source_request_no_check
      CHECK (source_request_no IS NULL OR source_request_no >= 1);
  END IF;
END $$;

COMMENT ON COLUMN public.proposals.source_request_no IS
  'Duzeltme 32-E: teklif dosyasi kaynak sohbetin kacinci talebine yanit (conversations.request_count, baglandigi andaki deger). Yalniz proposal_link_conversation yazar.';

-- Mevcut bagli teklifler: sohbetin bugunku talep numarasi.
UPDATE public.proposals p
   SET source_request_no = COALESCE(c.request_count, 1)
  FROM public.conversations c
 WHERE c.id = p.source_conversation_id
   AND p.source_request_no IS NULL;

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

  -- Alici adi: kurulus hesabinda ticari unvan, kiside ad soyad.
  SELECT CASE WHEN pf.role::text IN ('business', 'agency') AND NULLIF(trim(pf.company_name), '') IS NOT NULL
              THEN trim(pf.company_name)
              ELSE NULLIF(trim(pf.full_name), '') END
    INTO v_ad
    FROM public.profiles pf WHERE pf.id = c.customer_id;

  UPDATE public.proposals
     SET source_conversation_id = c.id,
         source_request_no = c.talep_no,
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
-- 2. Guncel talep yanitlandi mi: kisa teklif YA DA gonderilmis teklif dosyasi
--    (geri cekilen kisa teklif ve kurulusun kapattigi teklif dosyasi sayilmaz)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz12_talep_yanitlandi(p_sohbet uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.quotes q
    JOIN public.conversations c ON c.id = q.conversation_id
   WHERE q.conversation_id = p_sohbet
     AND q.request_no = c.request_count
     AND q.status <> 'withdrawn')
  OR EXISTS (
    SELECT 1 FROM public.proposals pr
    JOIN public.conversations c ON c.id = pr.source_conversation_id
   WHERE pr.source_conversation_id = p_sohbet
     AND pr.source_request_no = c.request_count
     AND pr.status <> 'declined'
     AND EXISTS (SELECT 1 FROM public.proposal_versions pv
                  WHERE pv.proposal_id = pr.id AND pv.sent_at IS NOT NULL));
$$;

REVOKE ALL ON FUNCTION public.fn_duz12_talep_yanitlandi(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_duz12_talep_yanitlandi(uuid) TO authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 3. Iletisim kilidi: sohbete bagli teklif dosyasinin rezervasyonu da acar
--    (ilk kol 20260915100000 ile ayni; ikinci kol yeni)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.get_contact_info(p_profile_id uuid)
RETURNS TABLE (email text, phone text)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  select p.email, p.phone
  from public.profiles p
  where p.id = p_profile_id
    and (
      p_profile_id = auth.uid()
      or public.is_admin(auth.uid())
      or exists (
        select 1 from public.bookings b
        join public.conversations c on c.id = b.conversation_id
        where b.status in ('confirmed', 'completed')
          and (c.customer_id = p_profile_id or c.professional_id = p_profile_id)
          and (
            c.customer_id = auth.uid()
            or c.professional_id = auth.uid()
            or public.is_assignee(c.id, auth.uid())
            or public.is_business_member(c.customer_id)
          )
      )
      or exists (
        select 1 from public.bookings b
        join public.proposal_versions pv on pv.id = b.proposal_version_id
        join public.proposals pr on pr.id = pv.proposal_id
        join public.conversations c on c.id = pr.source_conversation_id
        where b.status in ('confirmed', 'completed')
          and b.customer_id = c.customer_id
          and (c.customer_id = p_profile_id or c.professional_id = p_profile_id)
          and (
            c.customer_id = auth.uid()
            or c.professional_id = auth.uid()
            or public.is_assignee(c.id, auth.uid())
            or public.is_business_member(c.customer_id)
          )
      )
    );
$$;

REVOKE ALL ON FUNCTION public.get_contact_info(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_contact_info(uuid) TO authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 4. Sohbetin teklif dosyasi ozeti (sohbet sayfasi: "Isin durumu", iletisim)
--    Donus: NULL (oturum yok / sohbet yok / sohbeti goremez) ya da
--    { contact_open, proposal: null | { id, title, status, updating, version_no,
--      total_amount, currency, sent_at, valid_until, approved_at,
--      booking: null | { id, status, completion_requested_at, event_date, created_at } } }
--    - proposal: sohbetin GUNCEL talebine bagli, en son gonderilen teklif dosyasi.
--      Hic gonderilmemis taslak yok sayilir.
--    - tutar ve tarih son GONDERILEN surumden (taslak surum disariya cikmaz).
--    - tutar: musteri tarafina ve kurulusta teklif gorebilene; atanan ekip uyesi
--      teklif yetkisi yoksa tutari almaz.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.conversation_proposal_state(p_conversation_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ben uuid := auth.uid();
  c record;
  p record;
  v record;
  b record;
  v_acik boolean;
  v_tutar_gorur boolean;
  v_rez jsonb := NULL;
BEGIN
  IF v_ben IS NULL OR p_conversation_id IS NULL THEN
    RETURN NULL;
  END IF;
  SELECT cv.id, cv.customer_id, cv.professional_id, COALESCE(cv.request_count, 1) AS talep_no INTO c
    FROM public.conversations cv WHERE cv.id = p_conversation_id;
  IF c.id IS NULL THEN
    RETURN NULL;
  END IF;
  -- Sohbeti okuma kuraliyla ayni: taraflar, atanan ekip uyesi, musteri kurumunun uyesi.
  IF NOT (c.customer_id = v_ben
          OR c.professional_id = v_ben
          OR public.is_assignee(c.id, v_ben)
          OR public.is_business_member(c.customer_id)) THEN
    RETURN NULL;
  END IF;

  -- Iletisim: sohbete bagli HERHANGI bir teklif dosyasinin onayli / tamamlanmis
  -- rezervasyonu (get_contact_info'nun ikinci koluyla ayni kural).
  SELECT EXISTS (
    SELECT 1 FROM public.bookings bk
      JOIN public.proposal_versions pv ON pv.id = bk.proposal_version_id
      JOIN public.proposals pr ON pr.id = pv.proposal_id
     WHERE pr.source_conversation_id = c.id
       AND bk.customer_id = c.customer_id
       AND bk.status IN ('confirmed', 'completed')) INTO v_acik;

  -- Guncel talebin teklif dosyasi: en son gonderilen.
  SELECT pr.id, pr.title, pr.status::text AS status, pr.seller_organization_id INTO p
    FROM public.proposals pr
   WHERE pr.source_conversation_id = c.id
     AND pr.source_request_no = c.talep_no
     AND EXISTS (SELECT 1 FROM public.proposal_versions pv
                  WHERE pv.proposal_id = pr.id AND pv.sent_at IS NOT NULL)
   ORDER BY (SELECT max(pv.sent_at) FROM public.proposal_versions pv
              WHERE pv.proposal_id = pr.id AND pv.sent_at IS NOT NULL) DESC, pr.created_at DESC
   LIMIT 1;
  IF p.id IS NULL THEN
    RETURN jsonb_build_object('contact_open', v_acik, 'proposal', NULL);
  END IF;

  SELECT pv.version_no, pv.total_amount, trim(pv.currency::text) AS currency,
         pv.sent_at, pv.valid_until, pv.approved_at INTO v
    FROM public.proposal_versions pv
   WHERE pv.proposal_id = p.id AND pv.sent_at IS NOT NULL
   ORDER BY pv.version_no DESC
   LIMIT 1;

  SELECT bk.id, bk.status::text AS status, bk.completion_requested_at, bk.event_date, bk.created_at INTO b
    FROM public.bookings bk
    JOIN public.proposal_versions pv ON pv.id = bk.proposal_version_id
   WHERE pv.proposal_id = p.id
   ORDER BY bk.created_at DESC
   LIMIT 1;
  IF b.id IS NOT NULL THEN
    v_rez := jsonb_build_object(
      'id', b.id, 'status', b.status, 'completion_requested_at', b.completion_requested_at,
      'event_date', b.event_date, 'created_at', b.created_at);
  END IF;

  v_tutar_gorur := c.customer_id = v_ben
                   OR public.is_business_member(c.customer_id)
                   OR public.has_org_permission(p.seller_organization_id, 'proposals.view');

  RETURN jsonb_build_object(
    'contact_open', v_acik,
    'proposal', jsonb_build_object(
      'id', p.id,
      'title', p.title,
      'status', p.status,
      'updating', p.status = 'draft',
      'version_no', v.version_no,
      'total_amount', CASE WHEN v_tutar_gorur THEN v.total_amount END,
      'currency', v.currency,
      'sent_at', v.sent_at,
      'valid_until', v.valid_until,
      'approved_at', v.approved_at,
      'booking', v_rez));
END;
$$;

REVOKE ALL ON FUNCTION public.conversation_proposal_state(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.conversation_proposal_state(uuid) TO authenticated;

COMMENT ON FUNCTION public.conversation_proposal_state(uuid) IS
  'Duzeltme 32-E: sohbeti gorebilen kisiye guncel talebin teklif dosyasi ozeti (durum, son gonderilen surumun tutari, rezervasyon) ve iletisim kilidi. Taslak tutari / kalem / ic maliyet donmez.';

-- -----------------------------------------------------------------------------
-- 5. Son kontroller
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns
                  WHERE table_schema = 'public' AND table_name = 'proposals'
                    AND column_name = 'source_request_no') THEN
    RAISE EXCEPTION 'Duzeltme 32-E: kolon eksik';
  END IF;
  IF has_column_privilege('authenticated', 'public.proposals', 'source_request_no', 'UPDATE')
     OR has_column_privilege('anon', 'public.proposals', 'source_request_no', 'UPDATE') THEN
    RAISE EXCEPTION 'Duzeltme 32-E: source_request_no uyelere yazilabilir';
  END IF;
  IF EXISTS (SELECT 1 FROM public.proposals
              WHERE source_conversation_id IS NOT NULL AND source_request_no IS NULL) THEN
    RAISE EXCEPTION 'Duzeltme 32-E: bagli teklifte talep numarasi bos';
  END IF;
  IF to_regprocedure('public.conversation_proposal_state(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 32-E: fonksiyon eksik';
  END IF;
  IF has_function_privilege('anon', 'public.conversation_proposal_state(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.get_contact_info(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.fn_duz12_talep_yanitlandi(uuid)', 'EXECUTE')
     OR has_function_privilege('anon', 'public.proposal_link_conversation(uuid, uuid)', 'EXECUTE') THEN
    RAISE EXCEPTION 'Duzeltme 32-E: fonksiyon girissize acik';
  END IF;
END $$;
