-- =============================================================================
-- GUVENLIK 11 - Sohbet acma kurali: profesyonel tarafi (bulgu 212)
--
-- Sorun: `conversations` uzerindeki "Professionals create conversations as
-- professional" ekleme politikasinin kosulu yalniz `professional_id = auth.uid()`
-- idi; profesyonel ya da ajans, kimligini bildigi HERHANGI bir kullaniciyla
-- sohbet satiri acabiliyordu. Sohbet satiri baska kurallarda "iliski" sayildigi
-- icin (Guvenlik 04 musteri profili, Guvenlik 10 saglayici kaydi) bu, tek
-- tarafli iliski kurmanin yoluydu. Duzeltme 33 kendi tarafini mesaj sartiyla
-- kapatmisti; politikanin kendisi burada daraltiliyor.
--
-- Uygulama bu yolu TEK yerde kullanir: profesyonelin / ajansin "teklif topla"
-- talebine yanit vermesi (`app/teklif-topla/actions.ts`, submitOffer). Diger
-- sohbet acilislari musteri tarafindandir (`conversations_insert_customer`,
-- DEGISMEDI).
--
-- BU GOC
--   1. `fn_guv11_teklif_topla_alicisi(musteri)`: cagiran, o musterinin ACIK bir
--      teklif topla talebinin henuz yanitlamamis alicisi mi? (talep `active`,
--      alici satiri `sent` ya da `viewed` - submitOffer'in aradigi durumla ayni)
--   2. Eski politika kalkar; yenisi ayni iki kosula bu ucuncusunu ekler.
--
-- Uygulama kodu DEGISMEDI. Musteri tarafinin sohbet acmasi bu gocun disinda
-- (bilinen kabul: docs/sahne/tur-5-plan.md, Guvenlik 10 "Kalan / bilinen" 1).
--
-- Kontrol: docs/envanter/asama44 (yapi), asama44b (davranis, yalniz dal).
-- =============================================================================

CREATE OR REPLACE FUNCTION public.fn_guv11_teklif_topla_alicisi(p_musteri uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT auth.uid() IS NOT NULL AND EXISTS (
    SELECT 1
      FROM public.quote_request_recipients r
      JOIN public.quote_requests q ON q.id = r.request_id
     WHERE r.professional_id = auth.uid()
       AND q.customer_id = p_musteri
       AND q.status = 'active'
       AND r.status IN ('sent', 'viewed')
  );
$$;

REVOKE ALL ON FUNCTION public.fn_guv11_teklif_topla_alicisi(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_guv11_teklif_topla_alicisi(uuid) TO authenticated;
COMMENT ON FUNCTION public.fn_guv11_teklif_topla_alicisi(uuid) IS
  'Guvenlik 11: cagiran, verilen musterinin acik teklif topla talebinin yanitlamamis alicisi mi (sohbet acma politikasi icin).';

DROP POLICY IF EXISTS "Professionals create conversations as professional" ON public.conversations;
DROP POLICY IF EXISTS conversations_insert_teklif_topla_alicisi ON public.conversations;
CREATE POLICY conversations_insert_teklif_topla_alicisi ON public.conversations
  FOR INSERT TO authenticated
  WITH CHECK (
    auth.uid() = professional_id
    AND public.is_professional_or_agency(auth.uid())
    AND public.fn_guv11_teklif_topla_alicisi(customer_id)
  );
