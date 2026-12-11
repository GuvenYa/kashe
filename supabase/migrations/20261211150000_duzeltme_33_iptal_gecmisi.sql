-- =============================================================================
-- DUZELTME 33 - musterinin iptal gecmisi (Fahri satir 21 / 23; Sorular 1 = B,
-- Sorular 9 = A)
--
-- Istek: profesyonel teklif vermeden once musteri hakkinda bir sey gorsun.
--   Karar (Fahri): musteri puanlanmaz; yalniz profesyonele gorunen "iptal
--   gecmisi" rozeti: "Son 12 ayda N iptal" / "Iptal yok".
--
-- Cozum: fn_duz33_iptal_gecmisi(p_musteriler uuid[]) -> (musteri_id,
--   iptal_sayisi). SAYI disinda veri donmez (neden, karsi taraf, tarih yok).
--
--   KIM SORABILIR: yalniz musterinin KENDISININ talep gonderdigi saglayici
--   tarafi. Aydinlatma metnindeki cumle bunu soyler ("yalnizca talep
--   gonderdiginiz hizmet saglayicilara"); kapi o cumleyle AYNI olmali.
--     a) musterinin teklif topla talebinin alicisi
--        (quote_request_recipients; satiri yalniz talebin sahibi ekler), ya da
--     b) musteriyle sohbeti olan (sohbetin saglayicisi ya da atanan
--        profesyonel) VE o sohbette MUSTERI TARAFININ en az bir mesaji var.
--        Mesaj kosulu sart: "Professionals create conversations as
--        professional" politikasi profesyonelin herhangi bir musteri
--        kimligiyle sohbet satiri acmasina izin veriyor; satirin kendisi
--        iliski sayilsaydi kimligi bilen her profesyonel sayiyi okurdu.
--        Mesajda gonderen = oturum sahibi zorunlu (messages_insert_participant),
--        yani musteri mesaji taklit edilemez.
--   Izin yoksa o musteri icin SATIR DONMEZ (0 da donmez).
--
--   NE SAYILIR: musterinin alici oldugu, IPTAL edilmis, iptal zamani son 12
--   ayda olan ve iptali MUSTERI TARAFININ yaptigi rezervasyonlar
--   (cancelled_by = musteri, ya da musterinin kurulusunun uyesi). Saglayicinin
--   ya da yoneticinin iptali SAYILMAZ. cancelled_by alanini istemci
--   belirleyemez (fn_guv01_rezervasyon_gecis damgalar).
--
-- Girissiz cagiramaz (EXECUTE yalniz authenticated). Tek cagrida en cok 200
-- musteri.
--
-- Kontrol: docs/envanter/asama41-duzeltme33-kontrol.sql (yapi),
--   asama41b-duzeltme33-davranis.sql (davranis, YALNIZ dal).
-- Geri alma: DROP FUNCTION public.fn_duz33_iptal_gecmisi(uuid[]); indeks
--   kalabilir.
-- =============================================================================

-- Teklif talebi musteriye gore araniyor; indeks yoktu.
CREATE INDEX IF NOT EXISTS quote_requests_customer_id_idx
  ON public.quote_requests (customer_id);

CREATE OR REPLACE FUNCTION public.fn_duz33_iptal_gecmisi(p_musteriler uuid[])
RETURNS TABLE (musteri_id uuid, iptal_sayisi integer)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  WITH istenen AS (
    SELECT DISTINCT m AS id
      FROM unnest(p_musteriler[1:200]) AS m
     WHERE m IS NOT NULL
  ),
  izinli AS (
    SELECT i.id
      FROM istenen i
     WHERE auth.uid() IS NOT NULL
       AND (
         -- a) musterinin teklif topla talebinin alicisi
         EXISTS (
           SELECT 1
             FROM public.quote_requests q
             JOIN public.quote_request_recipients r ON r.request_id = q.id
            WHERE q.customer_id = i.id
              AND r.professional_id = auth.uid()
         )
         -- b) sohbetin saglayici tarafi + sohbette musteri tarafinin mesaji
         OR EXISTS (
           SELECT 1
             FROM public.conversations c
            WHERE c.customer_id = i.id
              AND (
                c.professional_id = auth.uid()
                OR EXISTS (
                  SELECT 1 FROM public.conversation_assignees ca
                   WHERE ca.conversation_id = c.id
                     AND ca.professional_id = auth.uid()
                )
              )
              AND EXISTS (
                SELECT 1
                  FROM public.messages ms
                 WHERE ms.conversation_id = c.id
                   AND ms.sender_id <> auth.uid()
                   AND ms.sender_id <> c.professional_id
                   AND (
                     ms.sender_id = c.customer_id
                     OR EXISTS (
                       SELECT 1
                         FROM public.organizations o
                         JOIN public.organization_memberships om ON om.organization_id = o.id
                        WHERE o.legacy_profile_id = c.customer_id
                          AND om.user_id = ms.sender_id
                          AND om.status = 'active'
                     )
                   )
              )
         )
       )
  )
  SELECT z.id,
         (
           SELECT count(*)::integer
             FROM public.bookings b
            WHERE b.status = 'cancelled'
              AND b.cancelled_by IS NOT NULL
              AND COALESCE(b.cancelled_at, b.created_at) >= now() - interval '12 months'
              -- musteri bu rezervasyonun alicisi
              AND (
                b.customer_id = z.id
                OR (
                  b.customer_id IS NULL
                  AND b.buyer_organization_id IN (
                    SELECT o.id FROM public.organizations o WHERE o.legacy_profile_id = z.id
                  )
                )
              )
              -- iptali saglayici tarafi yapmadi
              AND b.cancelled_by IS DISTINCT FROM b.professional_id
              AND b.cancelled_by IS DISTINCT FROM b.seller_provider_id
              -- iptali musteri tarafi yapti
              AND (
                b.cancelled_by = z.id
                OR EXISTS (
                  SELECT 1
                    FROM public.organizations o
                    JOIN public.organization_memberships om ON om.organization_id = o.id
                   WHERE o.legacy_profile_id = z.id
                     AND om.user_id = b.cancelled_by
                )
              )
         )
    FROM izinli z;
$$;

COMMENT ON FUNCTION public.fn_duz33_iptal_gecmisi(uuid[]) IS
  'Duzeltme 33: musterinin son 12 aydaki KENDI iptal sayisi. Yalniz musterinin talep gonderdigi saglayici tarafina satir doner; sayi disinda veri yok.';

REVOKE ALL ON FUNCTION public.fn_duz33_iptal_gecmisi(uuid[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.fn_duz33_iptal_gecmisi(uuid[]) FROM anon;
GRANT EXECUTE ON FUNCTION public.fn_duz33_iptal_gecmisi(uuid[]) TO authenticated;

-- Son kontrol
DO $$
BEGIN
  IF has_function_privilege('anon', 'public.fn_duz33_iptal_gecmisi(uuid[])', 'EXECUTE') THEN
    RAISE EXCEPTION 'Duzeltme 33: girissiz rol fonksiyonu cagirabiliyor';
  END IF;
  IF NOT has_function_privilege('authenticated', 'public.fn_duz33_iptal_gecmisi(uuid[])', 'EXECUTE') THEN
    RAISE EXCEPTION 'Duzeltme 33: uyeler fonksiyonu cagiramiyor';
  END IF;
END $$;
