-- =============================================================================
-- DUZELTME 41 - Ilanlar bolumu kapanir; Teklif Topla "herkese gonder" ust siniri
--
-- Kaynak: Fahri'nin Word karari (madde 4) ve "Sorular" sekmesi:
--   12 = B  "Modul tamamen kapansin; mevcut ilanlarin sahiplerine haber verilip
--            ilanlar kapatilsin."
--   13 = A  "Herkese gonder": rolu VE sehri tutan herkes; tek talep en cok 50 kisi.
--   14 = A  Kurumsal icin de ayni esik ve ayni ust sinir.
--
-- BU GOC
--   1. HABER: acik ilani (yayinda / onay bekleyen / revizyonda) olan her sahibe ve
--      bu ilanlarda yanit bekleyen basvurusu olan her profesyonele BIR uygulama
--      ici bildirim. Tur 'message': e-posta kuyruguna GIRMEZ (kuyruk yalniz
--      rfp / proposal / task / crm turlerini tarar). Baglanti /ilanlar (kapanis
--      notu sayfasi).
--   2. Acik ilanlar 'closed' olur. Dolu / iptal / reddedilmis / taslak ilanlara
--      ve basvuru satirlarina DOKUNULMAZ (gecmis kayit).
--   3. Yanit bekleyen ilan davetleri 'cancelled' olur.
--   4. KAPI (fn_duz41_ilanlar_kapali): oturumlu hic kimse (yonetici dahil) yeni
--      ilan, yeni basvuru, yeni ilan daveti ekleyemez; ilan yeniden yayina /
--      onaya alinamaz. Oturumsuz baglam (goc, servis) serbest. Diger gecisler
--      (iptal, taslaga geri alma, basvuruyu geri cekme) Guvenlik 01 / 02
--      kurallariyla oldugu gibi kalir.
--   5. UST SINIR (fn_duz41_alici_ust_siniri): bir teklif topla talebine en cok
--      50 alici satiri eklenir. Uygulama "herkese gonder"de 50 ile keser; bu
--      tetikleyici ayni siniri dogrudan istekte de tutar (oncesinde sinir yoktu).
--
--   6. GORUNURLUK (fn_guv04_profil_gorunur): "yayindaki / sonuclanmis ilanin
--      sahibi herkese acik" kurali kalkar. Ilan sayfasi kalmadi; kapanan ilanin
--      sahibi (musteri / kurum profili) girissiz ziyaretciye ve iliskisi olmayan
--      uyeye artik gorunmez. Fonksiyonun geri kalani Guvenlik 04'teki ile AYNI:
--      basvuran / davet edilen profesyonel, sohbet, rezervasyon, teklif talebi,
--      yorum yazari kurallari oldugu gibi durur.
--
-- Tablolar, sutunlar, ilan / basvuru okuma politikalari ve diger iliski
-- fonksiyonlari (fn_guv03 / fn_guv10) DEGISMEZ: eski basvurudan dogan sohbet ve
-- iliski aynen surer.
--
-- Kontrol: docs/envanter/asama45 (yapi), asama45b (davranis, yalniz dal).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) Haber: acik ilan sahipleri ve yanit bekleyen basvuru sahipleri
-- -----------------------------------------------------------------------------
WITH acik AS (
  SELECT l.id, l.creator_id
    FROM public.listings l
   WHERE l.status IN ('published', 'pending_approval', 'revision')
),
sahip AS (
  SELECT a.creator_id AS kisi, count(*) AS n
    FROM acik a
   GROUP BY a.creator_id
),
basvuran AS (
  SELECT b.applicant_id AS kisi, count(*) AS n
    FROM public.applications b
    JOIN acik a ON a.id = b.listing_id
   WHERE b.status IN ('pending', 'shortlisted')
   GROUP BY b.applicant_id
),
haber AS (
  SELECT s.kisi,
         CASE WHEN s.n = 1
              THEN 'İlanlar bölümü kapandı; açık ilanın kapatıldı. Aynı ihtiyaç için Teklif Topla''yı kullanabilirsin.'
              ELSE format('İlanlar bölümü kapandı; açık %s ilanın kapatıldı. Aynı ihtiyaç için Teklif Topla''yı kullanabilirsin.', s.n)
         END AS metin
    FROM sahip s
  UNION ALL
  SELECT b.kisi,
         CASE WHEN b.n = 1
              THEN 'İlanlar bölümü kapandı; yanıt bekleyen başvurun kapandı. Yeni işler teklif talebi olarak İşlerim''e düşer.'
              ELSE format('İlanlar bölümü kapandı; yanıt bekleyen %s başvurun kapandı. Yeni işler teklif talebi olarak İşlerim''e düşer.', b.n)
         END
    FROM basvuran b
)
INSERT INTO public.notifications (user_id, type, link, body)
SELECT h.kisi, 'message', '/ilanlar', h.metin
  FROM haber h
 WHERE EXISTS (SELECT 1 FROM auth.users u WHERE u.id = h.kisi);

-- -----------------------------------------------------------------------------
-- 2) Acik ilanlar kapanir
-- -----------------------------------------------------------------------------
UPDATE public.listings
   SET status = 'closed'
 WHERE status IN ('published', 'pending_approval', 'revision');

-- -----------------------------------------------------------------------------
-- 3) Yanit bekleyen ilan davetleri iptal olur
-- -----------------------------------------------------------------------------
UPDATE public.listing_invitations
   SET status = 'cancelled',
       responded_at = now()
 WHERE status = 'pending';

-- -----------------------------------------------------------------------------
-- 4) Kapi: yeni ilan / yeniden yayin / yeni basvuru / yeni ilan daveti yok
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz41_ilanlar_kapali()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
  -- Oturumsuz baglam (goc, servis) serbest; oturumlu herkes icin kapali.
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'listings' AND TG_OP = 'UPDATE' THEN
    IF NEW.status IS DISTINCT FROM OLD.status
       AND NEW.status IN ('published', 'pending_approval') THEN
      RAISE EXCEPTION 'Ilanlar bolumu kapandi; ilan yeniden yayina alinamaz.'
        USING ERRCODE = '42501';
    END IF;
    RETURN NEW;
  END IF;

  RAISE EXCEPTION 'Ilanlar bolumu kapandi.' USING ERRCODE = '42501';
END;
$$;
COMMENT ON FUNCTION public.fn_duz41_ilanlar_kapali() IS
  'Duzeltme 41: ilanlar bolumu kapali. Oturumlu kullanici yeni ilan / basvuru / ilan daveti ekleyemez, ilani yeniden yayina alamaz.';
REVOKE ALL ON FUNCTION public.fn_duz41_ilanlar_kapali() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_duz41_ilan_kapali ON public.listings;
CREATE TRIGGER trg_duz41_ilan_kapali
  BEFORE INSERT OR UPDATE ON public.listings
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz41_ilanlar_kapali();

DROP TRIGGER IF EXISTS trg_duz41_basvuru_kapali ON public.applications;
CREATE TRIGGER trg_duz41_basvuru_kapali
  BEFORE INSERT ON public.applications
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz41_ilanlar_kapali();

DROP TRIGGER IF EXISTS trg_duz41_davet_kapali ON public.listing_invitations;
CREATE TRIGGER trg_duz41_davet_kapali
  BEFORE INSERT ON public.listing_invitations
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz41_ilanlar_kapali();

-- -----------------------------------------------------------------------------
-- 5) Teklif Topla: bir talep en cok 50 aliciya gider
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz41_alici_ust_siniri()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_sayi integer;
BEGIN
  IF auth.uid() IS NULL THEN
    RETURN NEW;
  END IF;

  -- Ayni talebe eszamanli eklemeler siraya girer (sayim yarisi olmasin).
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.request_id::text, 41));

  SELECT count(*) INTO v_sayi
    FROM public.quote_request_recipients r
   WHERE r.request_id = NEW.request_id;

  IF v_sayi >= 50 THEN
    RAISE EXCEPTION 'Bir talep en cok 50 aliciya gonderilir.' USING ERRCODE = '23514';
  END IF;

  RETURN NEW;
END;
$$;
COMMENT ON FUNCTION public.fn_duz41_alici_ust_siniri() IS
  'Duzeltme 41: teklif topla talebinin alici ust siniri (50). Sayim RLS''ten bagimsiz olsun diye SECURITY DEFINER.';
REVOKE ALL ON FUNCTION public.fn_duz41_alici_ust_siniri() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_duz41_alici_ust_siniri ON public.quote_request_recipients;
CREATE TRIGGER trg_duz41_alici_ust_siniri
  BEFORE INSERT ON public.quote_request_recipients
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz41_alici_ust_siniri();

-- -----------------------------------------------------------------------------
-- 6) Profil gorunurlugu: "ilan sahibi herkese acik" kurali kalkar
--    (Guvenlik 04'teki fonksiyonun AYNISI; yalniz ilk kural cikarildi.)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_guv04_profil_gorunur(p_hedef uuid)
RETURNS boolean
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ben uuid := auth.uid();
  v_kimlik uuid[];
BEGIN
  IF p_hedef IS NULL THEN
    RETURN false;
  END IF;

  -- Duzeltme 41: "ilan sahibi herkese acik" kurali KALKTI (ilanlar bolumu kapandi;
  -- ilan sahibini gosteren kamusal sayfa yok). Basvuran / davet edilen profesyonel
  -- sahibi asagidaki iliski kuraliyla gormeye devam eder.

  -- Herkese acik: yorum yazari (kamu profilindeki yorumlar)
  IF EXISTS (SELECT 1 FROM public.reviews r WHERE r.customer_id = p_hedef)
     OR EXISTS (SELECT 1 FROM public.reviews r WHERE r.created_by = p_hedef) THEN
    RETURN true;
  END IF;

  IF v_ben IS NULL THEN
    RETURN false;
  END IF;

  IF public.is_admin(v_ben) THEN
    RETURN true;
  END IF;

  -- Bakanin kimlikleri: kendisi + aktif uyesi oldugu kuruluslarin profil kimligi
  SELECT array_agg(DISTINCT k.x) INTO v_kimlik
    FROM (
      SELECT v_ben AS x
      UNION ALL
      SELECT o.legacy_profile_id
        FROM public.organization_memberships om
        JOIN public.organizations o ON o.id = om.organization_id
       WHERE om.user_id = v_ben
         AND om.status = 'active'
         AND o.legacy_profile_id IS NOT NULL
    ) k;

  -- Kurulus: ayni kurulusun uyesi (bakan aktif); ya da bakanin uyeligi (davet
  -- dahil) olan kurulusun sahibi / profil kimligi
  IF EXISTS (SELECT 1
               FROM public.organization_memberships b
               JOIN public.organization_memberships h ON h.organization_id = b.organization_id
              WHERE b.user_id = v_ben AND b.status = 'active' AND h.user_id = p_hedef) THEN
    RETURN true;
  END IF;
  IF EXISTS (SELECT 1
               FROM public.organization_memberships b
               JOIN public.organizations o ON o.id = b.organization_id
              WHERE b.user_id = v_ben
                AND (o.legacy_profile_id = p_hedef OR o.owner_user_id = p_hedef)) THEN
    RETURN true;
  END IF;

  -- Sohbet: karsi taraf (kimlik uzerinden) ya da atanan uye
  IF EXISTS (SELECT 1 FROM public.conversations c
              WHERE c.customer_id = p_hedef AND c.professional_id = ANY (v_kimlik))
     OR EXISTS (SELECT 1 FROM public.conversations c
              WHERE c.professional_id = p_hedef AND c.customer_id = ANY (v_kimlik))
     OR EXISTS (SELECT 1 FROM public.conversations c
                  JOIN public.conversation_assignees ca ON ca.conversation_id = c.id
              WHERE c.customer_id = p_hedef AND ca.professional_id = v_ben) THEN
    RETURN true;
  END IF;

  -- Mesaj yazari: bakanin taraf ya da atanan oldugu sohbette yazan
  IF EXISTS (SELECT 1
               FROM public.messages m
               JOIN public.conversations c ON c.id = m.conversation_id
              WHERE m.sender_id = p_hedef
                AND (c.customer_id = ANY (v_kimlik)
                     OR c.professional_id = ANY (v_kimlik)
                     OR EXISTS (SELECT 1 FROM public.conversation_assignees ca
                                 WHERE ca.conversation_id = c.id AND ca.professional_id = v_ben))) THEN
    RETURN true;
  END IF;

  -- Rezervasyon: musteri (bakan satici tarafinda)
  IF EXISTS (SELECT 1 FROM public.bookings b
              WHERE b.customer_id = p_hedef
                AND (b.professional_id = ANY (v_kimlik) OR b.seller_provider_id = ANY (v_kimlik))) THEN
    RETURN true;
  END IF;

  -- Teklif talebi: talep sahibi / olusturan (bakan alici)
  IF EXISTS (SELECT 1
               FROM public.quote_requests q
               JOIN public.quote_request_recipients r ON r.request_id = q.id
              WHERE (q.customer_id = p_hedef OR q.created_by = p_hedef)
                AND r.professional_id = ANY (v_kimlik)) THEN
    RETURN true;
  END IF;

  -- Ilan: basvurdugu ya da davet edildigi ilanin sahibi / davet eden
  IF EXISTS (SELECT 1
               FROM public.applications a
               JOIN public.listings l ON l.id = a.listing_id
              WHERE (l.creator_id = p_hedef OR l.created_by = p_hedef)
                AND a.applicant_id = ANY (v_kimlik)) THEN
    RETURN true;
  END IF;
  IF EXISTS (SELECT 1
               FROM public.listing_invitations i
               JOIN public.listings l ON l.id = i.listing_id
              WHERE (i.inviter_id = p_hedef OR l.creator_id = p_hedef)
                AND i.professional_id = ANY (v_kimlik)) THEN
    RETURN true;
  END IF;

  -- Teklif (proposals): alici kullanici; bakan satici kurulusta teklif gorebilir
  IF EXISTS (SELECT 1 FROM public.proposals p
              WHERE p.buyer_user_id = p_hedef
                AND public.has_org_permission(p.seller_organization_id, 'proposals.view')) THEN
    RETURN true;
  END IF;

  RETURN false;
END;$$;

COMMENT ON FUNCTION public.fn_guv04_profil_gorunur(uuid) IS
  'Guvenlik 04 + Duzeltme 41: musteri / kurum profili bakana gorunur mu (profiles okuma politikasi). Herkese acik tek iliski: yorum yazari.';
