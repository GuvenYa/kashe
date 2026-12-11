-- =============================================================================
-- GUVENLIK 10 - yayinda olmayan saglayici kaydi yabanciya kapanir (bulgu 199)
--
-- Bulgu (11 Aralik 2026; Guvenlik 09 - /admin kapisi - dogrulanirken, yerel
-- test veritabaninda politika + sutun yetkisi taramasi):
--   Girissiz ziyaretci dahil herkes YAYINDA OLMAYAN (onay bekleyen, reddedilen,
--   kendi istegiyle yayindan cikan, askiya alinan) profesyonel / ajans
--   kayitlarini PostgREST uzerinden okuyabiliyordu:
--     providers             -> "providers_select_all" (USING true): gorunen ad,
--                              adres parcasi (slug), sehir, onay durumu,
--                              askiya alinma zamani, guven puani
--     professional_profiles -> "..._select_all" (USING true): baslik, tanitim
--                              yazisi, deneyim, fiyat araligi
--     organization_profiles -> "..._select_all" (USING true): hakkinda, ekip
--                              buyuklugu, asgari butce
--     profiles              -> "profiles_okuma_guv04": rolu profesyonel / ajans
--                              olan HER satir (ad, fotograf, is_admin, askiya
--                              alinma / onay durumu, premium, son gorulme)
--   Guvenlik 04 (6 Kasim) bu rolleri "bugunku gibi herkese acik" birakmisti;
--   yayin durumu kosulu yoktu. /admin/kullanicilar ve /admin/profiller
--   sayfalarinin girissiz ziyaretciye gosterdigi liste bu kurallardan geliyordu.
--
-- Cozum: bir saglayici kaydi yalniz su kisilere gorunur
--   1. YAYINDAYSA herkese (is_published; Kesfet ve /p/[id] ile ayni kosul),
--   2. sahibine,
--   3. yoneticiye,
--   4. ILISKISI OLANA (fn_guv10_saglayici_iliskili): ayni kurulus, kurulus
--      daveti, yetenek havuzu kaydi, sohbet (karsi taraf / atanan / mesaj
--      yazari), rezervasyon, teklif talebi, ilan basvurusu / daveti, teklif
--      dosyasi, ekip, aday listesi, RFP daveti, yorum.
--   professional_profiles ve organization_profiles kendi kurali yerine
--   providers satirinin gorunurlugune baglanir (tek kaynak).
--   profiles icin iki eski politika tek politikada, ucuzdan pahaliya SIRALI
--   birlesir: yayinda -> kendi satiri -> Guvenlik 04 iliskisi (musteri / kurum
--   + kamu dallari: ilan sahibi, yorum yazari) -> Guvenlik 10 iliskisi.
--
-- DEGISMEYEN: yayindaki profil, Kesfet, kamu profil sayfasi, sahibin ve
--   yoneticinin gordukleri; musteri / kurum profili kurali (Guvenlik 04).
--   Sutun yetkileri (is_admin, suspended_at ... okunabilirligi) bu dosyada
--   DEGISMEZ: yayinda olmayan satir gizlenince yabancinin okuyabildigi satirda
--   askiya alinma bos, onay "approved" olur. is_admin sutunu ayri pakettir.
--
-- BILINEN SINIR: sohbet ve teklif talebi musteri tarafindan tek tarafli
--   acilabildigi icin, kimligini (uuid) bilen biri yayinda olmayan bir
--   saglayiciya sohbet acip adini gorebilir. Kimlikler artik listelenemiyor;
--   Guvenlik 04'teki musteri kuraliyla ayni kabul. Favori, kisa liste ve
--   tedarikci baglantisi (tek tarafli) iliski SAYILMAZ.
--
-- Kontrol: docs/envanter/asama40-guvenlik10-kontrol.sql (yapi),
--   asama40b-guvenlik10-davranis.sql (davranis, YALNIZ dal).
-- Geri alma: uc "..._select_all" politikasi (USING true) ve
--   profiles_okuma_guv04 + profiles_read_published yeniden kurulur
--   (20261106130000_guvenlik_04_okuma.sql, initial_schema); fonksiyon kalabilir.
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 0) On kosul: profiles.is_published, providers.is_published'in aynasidir
--    (FAZ 10c). Kayma varsa profiles politikasi yanlis satiri acar / kapatir.
-- -----------------------------------------------------------------------------
DO $$
DECLARE n bigint;
BEGIN
  IF to_regprocedure('public.fn_faz10c_ayna_kaymasi()') IS NOT NULL THEN
    SELECT COALESCE(sum(satir), 0) INTO n FROM public.fn_faz10c_ayna_kaymasi();
    IF n <> 0 THEN
      RAISE EXCEPTION 'Guvenlik 10: profiles ile providers arasinda kayma var (%) - once esitlenmeli', n;
    END IF;
  END IF;
  SELECT count(*) INTO n
    FROM public.providers pr JOIN public.profiles p ON p.id = pr.id
   WHERE p.is_published IS DISTINCT FROM pr.is_published;
  IF n <> 0 THEN
    RAISE EXCEPTION 'Guvenlik 10: is_published aynasi % satirda farkli', n;
  END IF;
END $$;

-- -----------------------------------------------------------------------------
-- 1) Iliski fonksiyonu: bakan, hedef saglayiciyla gercek bir is iliskisinde mi?
--    SECURITY DEFINER: iliski tablolarini satir guvenliginden bagimsiz okur
--    (politika icinden cagrildigi icin ozyineleme olmamali). Yalniz boolean
--    doner; hangi iliskinin tuttugunu sizdirmaz.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_guv10_saglayici_iliskili(p_hedef uuid)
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
  IF p_hedef IS NULL OR v_ben IS NULL THEN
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
  -- dahil) olan kurulusun sahibi / profil kimligi  [Guvenlik 04 ile ayni]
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

  -- Kurulus daveti: bakanin kurulusunun davet ettigi kisi; ya da bakani davet
  -- eden kurulusun profili / sahibi / davet eden kisi
  IF EXISTS (SELECT 1 FROM public.organization_invitations i
              WHERE i.invited_user_id = p_hedef
                AND public.is_org_member(i.organization_id)) THEN
    RETURN true;
  END IF;
  IF EXISTS (SELECT 1
               FROM public.organization_invitations i
               JOIN public.organizations o ON o.id = i.organization_id
              WHERE i.invited_user_id = v_ben
                AND (o.legacy_profile_id = p_hedef OR o.owner_user_id = p_hedef
                     OR i.invited_by_id = p_hedef)) THEN
    RETURN true;
  END IF;

  -- Yetenek havuzu: bakanin kurulusunun havuz kaydina bagli hesap
  IF EXISTS (SELECT 1
               FROM public.organization_talent_records t
               JOIN public.talents ta ON ta.id = t.talent_id
              WHERE ta.user_id = p_hedef
                AND public.is_org_member(t.organization_id)) THEN
    RETURN true;
  END IF;

  -- Sohbet: hedef satici taraf, bakan musteri taraf (kimlik uzerinden)
  IF EXISTS (SELECT 1 FROM public.conversations c
              WHERE c.professional_id = p_hedef AND c.customer_id = ANY (v_kimlik)) THEN
    RETURN true;
  END IF;
  -- Sohbete atanan uye: bakan o sohbetin tarafi
  IF EXISTS (SELECT 1
               FROM public.conversation_assignees ca
               JOIN public.conversations c ON c.id = ca.conversation_id
              WHERE ca.professional_id = p_hedef
                AND (c.customer_id = ANY (v_kimlik) OR c.professional_id = ANY (v_kimlik))) THEN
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

  -- Rezervasyon: hedef satici, bakan alici (kisi ya da alici kurulusun uyesi)
  IF EXISTS (SELECT 1 FROM public.bookings b
              WHERE (b.professional_id = p_hedef OR b.seller_provider_id = p_hedef)
                AND (b.customer_id = ANY (v_kimlik)
                     OR (b.buyer_organization_id IS NOT NULL
                         AND public.is_org_member(b.buyer_organization_id)))) THEN
    RETURN true;
  END IF;

  -- Teklif talebi: hedef alici profesyonel, bakan talep sahibi / olusturan
  IF EXISTS (SELECT 1
               FROM public.quote_request_recipients r
               JOIN public.quote_requests q ON q.id = r.request_id
              WHERE r.professional_id = p_hedef
                AND (q.customer_id = ANY (v_kimlik) OR q.created_by = v_ben)) THEN
    RETURN true;
  END IF;

  -- Ilan: hedef basvuran / davet edilen, bakan ilan sahibi; ya da hedef ilan
  -- sahibi / davet eden, bakan basvuran / davet edilen
  IF EXISTS (SELECT 1
               FROM public.applications a
               JOIN public.listings l ON l.id = a.listing_id
              WHERE a.applicant_id = p_hedef
                AND (l.creator_id = ANY (v_kimlik) OR l.created_by = v_ben)) THEN
    RETURN true;
  END IF;
  IF EXISTS (SELECT 1
               FROM public.listing_invitations i
               JOIN public.listings l ON l.id = i.listing_id
              WHERE i.professional_id = p_hedef
                AND (i.inviter_id = v_ben OR l.creator_id = ANY (v_kimlik) OR l.created_by = v_ben)) THEN
    RETURN true;
  END IF;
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

  -- Teklif dosyasi (proposals): hedef satici, bakan alici (kisi ya da alici
  -- kurulusun uyesi). Taslak sayilmaz: alici taslagi gormez.
  IF EXISTS (SELECT 1 FROM public.proposals p
              WHERE p.seller_provider_id = p_hedef
                AND p.status <> 'draft'
                AND (p.buyer_user_id = v_ben
                     OR (p.buyer_organization_id IS NOT NULL
                         AND public.is_org_member(p.buyer_organization_id)))) THEN
    RETURN true;
  END IF;

  -- Ekip: hedef ekip uyesi, bakan o ekibi gorebilen kurulus uyesi
  IF EXISTS (SELECT 1 FROM public.crew_members cm
              WHERE cm.provider_id = p_hedef
                AND public.can_access_crew(cm.crew_id, 'crew.view')) THEN
    RETURN true;
  END IF;

  -- Aday listesi: hedef bir eslestirme kosusunun adayi, bakan o etkinligi gorur
  IF EXISTS (SELECT 1
               FROM public.match_candidates mc
               JOIN public.match_runs r ON r.id = mc.match_run_id
               JOIN public.events e ON e.id = r.event_id
              WHERE mc.provider_id = p_hedef
                AND public.can_access_event_scope(e.owner_user_id, e.organization_id, 'events.view')) THEN
    RETURN true;
  END IF;

  -- RFP daveti: hedef davet edilen saglayici, bakan RFP'yi acan kurulusta
  IF EXISTS (SELECT 1
               FROM public.rfp_invites ri
               JOIN public.rfps r ON r.id = ri.rfp_id
              WHERE ri.provider_id = p_hedef
                AND public.has_org_permission(r.organization_id, 'events.view')) THEN
    RETURN true;
  END IF;

  -- Yorum: bakan hedef hakkinda yorum yazmis
  IF EXISTS (SELECT 1 FROM public.reviews rv
              WHERE (rv.professional_id = p_hedef OR rv.provider_id = p_hedef)
                AND (rv.customer_id = ANY (v_kimlik) OR rv.created_by = v_ben)) THEN
    RETURN true;
  END IF;

  RETURN false;
END;
$$;

COMMENT ON FUNCTION public.fn_guv10_saglayici_iliskili(uuid) IS
  'Guvenlik 10: yayinda olmayan saglayici kaydi bakana gorunur mu (providers / profiles okuma politikasi).';

-- Politika ifadesi cagiranin yetkisiyle calisir: anon + authenticated EXECUTE ister.
REVOKE ALL ON FUNCTION public.fn_guv10_saglayici_iliskili(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.fn_guv10_saglayici_iliskili(uuid) TO anon, authenticated;

-- Iliski sorgulari satir basina calisir; eksik uc indeks
CREATE INDEX IF NOT EXISTS quote_request_recipients_professional_id_idx
  ON public.quote_request_recipients (professional_id);
CREATE INDEX IF NOT EXISTS proposals_seller_provider_id_idx
  ON public.proposals (seller_provider_id);
CREATE INDEX IF NOT EXISTS organization_talent_records_talent_id_idx
  ON public.organization_talent_records (talent_id) WHERE talent_id IS NOT NULL;

-- -----------------------------------------------------------------------------
-- 2) providers: herkese acik kural kalkar
-- -----------------------------------------------------------------------------
DROP POLICY IF EXISTS providers_select_all ON public.providers;
DROP POLICY IF EXISTS providers_okuma_guv10 ON public.providers;
CREATE POLICY providers_okuma_guv10 ON public.providers
  FOR SELECT
  USING (
    is_published
    OR id = auth.uid()
    OR public.fn_guv10_saglayici_iliskili(id)
  );

-- -----------------------------------------------------------------------------
-- 3) professional_profiles / organization_profiles: providers satirina baglanir
--    (alt sorgu bakanin yetkisiyle calisir; providers politikasi karar verir)
-- -----------------------------------------------------------------------------
DROP POLICY IF EXISTS professional_profiles_select_all ON public.professional_profiles;
DROP POLICY IF EXISTS professional_profiles_okuma_guv10 ON public.professional_profiles;
CREATE POLICY professional_profiles_okuma_guv10 ON public.professional_profiles
  FOR SELECT
  USING (EXISTS (SELECT 1 FROM public.providers pr WHERE pr.id = professional_profiles.provider_id));

DROP POLICY IF EXISTS organization_profiles_select_all ON public.organization_profiles;
DROP POLICY IF EXISTS organization_profiles_okuma_guv10 ON public.organization_profiles;
CREATE POLICY organization_profiles_okuma_guv10 ON public.organization_profiles
  FOR SELECT
  USING (EXISTS (SELECT 1 FROM public.providers pr WHERE pr.id = organization_profiles.provider_id));

-- -----------------------------------------------------------------------------
-- 4) profiles: iki politika tek politikada, ucuzdan pahaliya sirali
--    (ayri politikalar ad sirasina gore OR'lanir; iliski fonksiyonu yayindaki
--    satirlarda da calisirdi)
-- -----------------------------------------------------------------------------
DROP POLICY IF EXISTS profiles_okuma_guv04 ON public.profiles;
DROP POLICY IF EXISTS profiles_read_published ON public.profiles;
DROP POLICY IF EXISTS profiles_okuma_guv10 ON public.profiles;
CREATE POLICY profiles_okuma_guv10 ON public.profiles
  FOR SELECT
  USING (
    is_published = true
    OR id = auth.uid()
    OR public.fn_guv04_profil_gorunur(id)
    OR public.fn_guv10_saglayici_iliskili(id)
  );

-- -----------------------------------------------------------------------------
-- 5) Son kontrol
-- -----------------------------------------------------------------------------
DO $$
DECLARE n int;
BEGIN
  SELECT count(*) INTO n FROM pg_policies
   WHERE schemaname = 'public' AND cmd = 'SELECT' AND qual = 'true'
     AND tablename IN ('providers', 'professional_profiles', 'organization_profiles', 'profiles');
  IF n <> 0 THEN
    RAISE EXCEPTION 'Guvenlik 10: herkese acik (USING true) okuma politikasi kaldi (%)', n;
  END IF;
  SELECT count(*) INTO n FROM pg_policies
   WHERE schemaname = 'public' AND cmd = 'SELECT'
     AND tablename IN ('providers', 'professional_profiles', 'organization_profiles', 'profiles');
  IF n <> 4 THEN
    RAISE EXCEPTION 'Guvenlik 10: dort tabloda dort okuma politikasi beklenirdi, % var', n;
  END IF;
END $$;
