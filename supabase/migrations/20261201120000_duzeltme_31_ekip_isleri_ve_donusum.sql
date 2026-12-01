-- =============================================================================
-- DUZELTME 31 - ekipteki profesyonelin gorunumu + yonetici donusum oranlari
-- (Fahri satir 45 ve 48; bulgu 171; Duzeltme 28-A'nin veritabani sigortasi)
-- Plan: docs/sahne/duzeltme-31-plan.md
--
--   1) fn_duz31_kisa_ad(text): "Ad Soyad" -> "Ad S." (ic yardimci; istemciye
--      kapali). Ekipteki DIGER kisilerin adi bu bicimde doner.
--   2) my_crew_jobs(p_member): cagiranin ekip uyelikleri (salt okuma).
--      Donen: etkinlik adi / turu / tarihi / saati / sehri, kendi rolu ve
--      durumu, ekibi kuran (ajans adi ya da kisinin kisa adi), ekip ve
--      etkinlik durumu, is kesinlesti mi (ekibe bagli teklifin iptal edilmemis
--      rezervasyonu var mi), yeri ONAYLANMIS diger uyelerin kisa adi ve rolu,
--      henuz netlesmemis diger uye sayisi.
--      DONMEYEN: fiyat, ic maliyet, musteri adi / iletisimi, uye notlari,
--      diger uyelerin iletisimi, onaylanmamis uyelerin adlari.
--      Kural: yalniz `provider_id = auth.uid()` olan, durumu proposed /
--      contacted / confirmed uyelikler; cagiranin KENDI kurdugu ekipler haric.
--   3) Ayni kisi ayni ekipte ayni ROLDE ikinci kez eklenemez (tetikleyici).
--      Uygulama bunu Duzeltme 28-A'dan beri engelliyor; bu, es zamanli iki
--      istek ve dogrudan API yazimi icin veritabani sigortasi. Mevcut satirlara
--      dokunmaz (eski mukerrer kayit varsa kalir; kontrol dosyasi sayar).
--   4) Ekip bildirimlerinin baglantisi `/profil` yerine is ozeti sayfasi
--      (`/islerim/ekip/<uye id>`): "seni ekibine ekledi" ve "is kesinlesti".
--      Metinler degismedi.
--   5) admin_conversion_summary(p_days): yonetici dashboard'i icin uc oran
--      (24 saatte teklif alan talep, teklif alan talebin anlasmaya donusumu,
--      talebin anlasmaya donusumu). Yonetici sohbetleri / teklifleri RLS geregi
--      dogrudan okuyamaz; bu fonksiyon yalniz SAYI doner.
--
-- Idempotan. Veri degisikligi YOK (yalniz fonksiyon ve tetikleyici).
-- Kontrol: docs/envanter/asama37-duzeltme31-kontrol.sql (yapi; dal ve uretim),
-- asama37b-duzeltme31-davranis.sql (davranis; YALNIZ dal).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) Kisa ad: "Ilker Sezer" -> "Ilker S."
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz31_kisa_ad(p_ad text)
RETURNS text
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
           WHEN n IS NULL OR n = 0 THEN NULL
           WHEN n = 1 THEN p[1]
           ELSE array_to_string(p[1:n - 1], ' ') || ' '
                || CASE WHEN left(p[n], 1) = 'i' THEN 'İ' ELSE upper(left(p[n], 1)) END
                || '.'
         END
    FROM (SELECT parcalar AS p, array_length(parcalar, 1) AS n
            FROM (SELECT CASE WHEN btrim(COALESCE(p_ad, '')) = '' THEN NULL
                              ELSE regexp_split_to_array(btrim(regexp_replace(p_ad, '\s+', ' ', 'g')), ' ')
                         END AS parcalar) s) t;
$$;

REVOKE ALL ON FUNCTION public.fn_duz31_kisa_ad(text) FROM PUBLIC, anon, authenticated;

-- -----------------------------------------------------------------------------
-- 2) Cagiranin ekip isleri (salt okuma)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.my_crew_jobs(p_member uuid DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_ben uuid := auth.uid();
  v_sonuc jsonb;
BEGIN
  IF v_ben IS NULL THEN
    RAISE EXCEPTION 'giris gerekir' USING ERRCODE = 'insufficient_privilege';
  END IF;

  SELECT COALESCE(jsonb_agg(x.satir ORDER BY x.tarih NULLS LAST, x.eklendi DESC), '[]'::jsonb)
    INTO v_sonuc
    FROM (
      SELECT e.start_date AS tarih,
             cm.created_at AS eklendi,
             jsonb_build_object(
               'member_id',      cm.id,
               'member_status',  cm.status,
               'crew_status',    cr.status,
               'event_status',   e.status,
               'event_title',    NULLIF(btrim(e.title), ''),
               'event_type',     et.name_tr,
               'start_date',     e.start_date,
               'end_date',       e.end_date,
               'start_time',     e.start_time,
               'end_time',       e.end_time,
               'city',           tc.name,
               'role',           sr.name_tr,
               'builder_kind',   CASE WHEN cr.organization_id IS NOT NULL THEN 'organization' ELSE 'person' END,
               'builder_name',   CASE WHEN cr.organization_id IS NOT NULL
                                      THEN NULLIF(btrim(o.display_name), '')
                                      ELSE public.fn_duz31_kisa_ad(pf.full_name) END,
               -- Ekibi kuran ajansin ACIK profili (yayinda + onayli + askida degil); yoksa NULL.
               'builder_provider_id', (SELECT op.id FROM public.providers op
                                        WHERE op.organization_id = cr.organization_id
                                          AND op.is_published
                                          AND op.approval_status = 'approved'
                                          AND op.suspended_at IS NULL),
               'booked',         EXISTS (SELECT 1
                                           FROM public.proposals pr
                                           JOIN public.proposal_versions pv ON pv.proposal_id = pr.id
                                           JOIN public.bookings b ON b.proposal_version_id = pv.id
                                          WHERE pr.crew_id = cr.id
                                            AND b.status <> 'cancelled'),
               'added_at',       cm.created_at,
               'others',         COALESCE((
                                   SELECT jsonb_agg(jsonb_build_object(
                                            'name', CASE WHEN dp.provider_type = 'organization'
                                                         THEN NULLIF(btrim(dp.display_name), '')
                                                         ELSE public.fn_duz31_kisa_ad(COALESCE(NULLIF(btrim(dp.display_name), ''), tr.name)) END,
                                            'role', dr.name_tr)
                                          ORDER BY d.sort_order, d.created_at)
                                     FROM public.crew_members d
                                     LEFT JOIN public.providers dp ON dp.id = d.provider_id
                                     LEFT JOIN public.organization_talent_records tr ON tr.id = d.talent_record_id
                                     LEFT JOIN public.service_roles dr ON dr.id = d.role_id
                                    WHERE d.crew_id = cr.id
                                      AND d.id <> cm.id
                                      AND d.provider_id IS DISTINCT FROM v_ben
                                      AND d.status = 'confirmed'), '[]'::jsonb),
               'others_pending', (SELECT count(*)
                                    FROM public.crew_members d
                                   WHERE d.crew_id = cr.id
                                     AND d.id <> cm.id
                                     AND d.provider_id IS DISTINCT FROM v_ben
                                     AND d.status IN ('proposed', 'contacted'))
             ) AS satir
        FROM public.crew_members cm
        JOIN public.crews cr ON cr.id = cm.crew_id
        JOIN public.events e ON e.id = cr.event_id
        LEFT JOIN public.organizations o ON o.id = cr.organization_id
        LEFT JOIN public.profiles pf ON pf.id = cr.created_by
        LEFT JOIN public.event_types et ON et.key = e.event_type
        LEFT JOIN public.turkish_cities tc ON tc.id = e.city_id
        LEFT JOIN public.service_roles sr ON sr.id = cm.role_id
       WHERE cm.provider_id = v_ben
         AND cm.status IN ('proposed', 'contacted', 'confirmed')
         AND (p_member IS NULL OR cm.id = p_member)
         -- Kendi kurdugun ekip "alindigin is" degildir (bildirim kuraliyla ayni).
         AND cr.created_by IS DISTINCT FROM v_ben
         AND o.legacy_profile_id IS DISTINCT FROM v_ben
    ) x;

  RETURN v_sonuc;
END;
$$;

REVOKE ALL ON FUNCTION public.my_crew_jobs(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.my_crew_jobs(uuid) TO authenticated;

COMMENT ON FUNCTION public.my_crew_jobs(uuid) IS
  'Duzeltme 31: cagiranin ekip uyelikleri (etkinlik, rol, ekibi kuran, durum, onayli diger uyeler). Fiyat, musteri ve not DONMEZ.';

-- -----------------------------------------------------------------------------
-- 3) Ayni kisi ayni ekipte ayni rolde ikinci kez eklenemez
--    Ad sirasi onemli: trg_faz6_member_before_insert `provider_id`yi havuz
--    kaydindan turetir; bu tetikleyici ONDAN SONRA calismali (ad sirasi).
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz31_uye_tekrar_engeli()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- Ayni ekibe es zamanli iki ekleme siraya girsin (islem sonuna kadar).
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.crew_id::text, 31));

  IF EXISTS (
       SELECT 1
         FROM public.crew_members m
        WHERE m.crew_id = NEW.crew_id
          AND m.role_id = NEW.role_id
          AND ((NEW.provider_id IS NOT NULL AND m.provider_id = NEW.provider_id)
            OR (NEW.talent_record_id IS NOT NULL AND m.talent_record_id = NEW.talent_record_id))) THEN
    RAISE EXCEPTION 'ayni kisi bu rolde ekipte zaten var' USING ERRCODE = 'unique_violation';
  END IF;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_duz31_uye_tekrar_engeli() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_faz6_member_z_tekrar_engeli ON public.crew_members;
CREATE TRIGGER trg_faz6_member_z_tekrar_engeli
  BEFORE INSERT ON public.crew_members
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz31_uye_tekrar_engeli();

-- -----------------------------------------------------------------------------
-- 4) Ekip bildirimleri is ozeti sayfasina gider (metin ayni, baglanti yeni)
--    Govdeler 20261030120000_duzeltme_01_sahne_bulgulari.sql'den; degisen
--    yalniz `link`.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz_crew_member_notify()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE c record; v_ad text; v_etkinlik text;
BEGIN
  IF NEW.provider_id IS NULL OR NEW.status NOT IN ('proposed', 'contacted', 'confirmed') THEN RETURN NEW; END IF;
  -- kurulus ekibi: kurulus adi; bireysel ekip (organization_id NULL, FAZ 6 musteri ekibi): ekibi acan kisinin adi
  SELECT cr.organization_id, cr.created_by, o.display_name, o.legacy_profile_id, e.title, pf.full_name AS acan_ad
    INTO c
    FROM public.crews cr
    LEFT JOIN public.organizations o ON o.id = cr.organization_id
    LEFT JOIN public.events e ON e.id = cr.event_id
    LEFT JOIN public.profiles pf ON pf.id = cr.created_by
   WHERE cr.id = NEW.crew_id;
  IF c.created_by IS NULL AND c.organization_id IS NULL THEN RETURN NEW; END IF;
  IF c.legacy_profile_id = NEW.provider_id OR c.created_by = NEW.provider_id THEN RETURN NEW; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = NEW.provider_id) THEN RETURN NEW; END IF;
  v_ad := COALESCE(NULLIF(c.display_name, ''), NULLIF(c.acan_ad, ''), 'Bir müşteri');
  v_etkinlik := COALESCE(NULLIF(c.title, ''), 'bir etkinlik');
  INSERT INTO public.notifications (user_id, type, body, link)
  VALUES (NEW.provider_id, 'team', v_ad || ' seni "' || v_etkinlik || '" ekibine ekledi',
          '/islerim/ekip/' || NEW.id::text);
  RETURN NEW;
END $$;

CREATE OR REPLACE FUNCTION public.fn_duz_booking_crew_notify()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO 'public' AS $$
DECLARE p record; m record; v_etkinlik text; v_tarih text;
BEGIN
  IF NEW.proposal_version_id IS NULL THEN RETURN NEW; END IF;
  SELECT pr.crew_id, pr.seller_provider_id, o.display_name, e.title
    INTO p
    FROM public.proposal_versions v
    JOIN public.proposals pr ON pr.id = v.proposal_id
    LEFT JOIN public.organizations o ON o.id = pr.seller_organization_id
    LEFT JOIN public.events e ON e.id = pr.event_id
   WHERE v.id = NEW.proposal_version_id;
  IF p.crew_id IS NULL THEN RETURN NEW; END IF;
  v_etkinlik := COALESCE(NULLIF(p.title, ''), 'Etkinlik');
  v_tarih := CASE WHEN NEW.event_date IS NOT NULL THEN ' (' || to_char(NEW.event_date, 'DD.MM.YYYY') || ')' ELSE '' END;
  -- Kisi basina tek bildirim; baglanti o kisinin ekipteki ilk satirina gider.
  FOR m IN SELECT cm.provider_id,
                  (array_agg(cm.id ORDER BY cm.sort_order, cm.created_at))[1] AS uye_id
             FROM public.crew_members cm
            WHERE cm.crew_id = p.crew_id AND cm.provider_id IS NOT NULL
              AND cm.status IN ('proposed', 'contacted', 'confirmed')
              AND cm.provider_id IS DISTINCT FROM p.seller_provider_id
              AND EXISTS (SELECT 1 FROM public.profiles pf WHERE pf.id = cm.provider_id)
            GROUP BY cm.provider_id LOOP
    INSERT INTO public.notifications (user_id, type, body, link)
    VALUES (m.provider_id, 'team', '"' || v_etkinlik || '" için iş kesinleşti' || v_tarih
              || COALESCE(' — ' || NULLIF(p.display_name, ''), ''),
            '/islerim/ekip/' || m.uye_id::text);
  END LOOP;
  RETURN NEW;
END $$;

-- -----------------------------------------------------------------------------
-- 5) Yonetici dashboard'i: talep -> teklif -> anlasma oranlari (yalniz sayi)
--
--    TALEP iki kaynaktan sayilir:
--      direct         dogrudan talep = musterinin bir saglayiciyla actigi
--                     sohbet (teklif topla yanitiyla acilan sohbetler haric).
--                     Ayni sohbetteki sonraki talepler ayri sayilmaz.
--      quote_request  teklif topla talebi (kac kisiye gittiginden bagimsiz,
--                     bir talep).
--    TEKLIF ALDI: talebe en az bir teklif geldi (geri cekilen de yanit
--      sayilir). 24 SAAT: ilk teklif talepten sonraki 24 saat icinde; payda
--      yalniz 24 saatini doldurmus talepler.
--    ANLASMA: musterinin kabul ettigi teklif (quotes.status = accepted).
--    Ajans teklif dosyalari ve kurumsal RFP bu sayima GIRMEZ.
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.admin_conversion_summary(p_days integer DEFAULT 30)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_gun integer := LEAST(GREATEST(COALESCE(p_days, 30), 1), 365);
  v_bas timestamptz;
  v_sonuc jsonb;
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetkisiz erisim: admin_conversion_summary icin admin gerekir'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  v_bas := now() - make_interval(days => v_gun);

  WITH talepler AS (
    SELECT 'direct'::text AS kanal,
           c.created_at AS basladi,
           (SELECT min(q.created_at) FROM public.quotes q
             WHERE q.conversation_id = c.id) AS ilk_teklif,
           EXISTS (SELECT 1 FROM public.quotes q
                    WHERE q.conversation_id = c.id AND q.status = 'accepted') AS anlasma
      FROM public.conversations c
     WHERE c.created_at >= v_bas
       AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r
                        WHERE r.conversation_id = c.id)
    UNION ALL
    SELECT 'quote_request'::text,
           qr.created_at,
           (SELECT min(q.created_at)
              FROM public.quote_request_recipients r
              JOIN public.quotes q ON q.conversation_id = r.conversation_id
             WHERE r.request_id = qr.id AND q.created_at >= qr.created_at),
           EXISTS (SELECT 1
                     FROM public.quote_request_recipients r
                     JOIN public.quotes q ON q.conversation_id = r.conversation_id
                    WHERE r.request_id = qr.id AND q.created_at >= qr.created_at
                      AND q.status = 'accepted')
      FROM public.quote_requests qr
     WHERE qr.created_at >= v_bas
  ), sayim AS (
    SELECT kanal,
           count(*) AS requests,
           count(*) FILTER (WHERE basladi <= now() - interval '24 hours') AS base_24h,
           count(*) FILTER (WHERE basladi <= now() - interval '24 hours'
                              AND ilk_teklif IS NOT NULL
                              AND ilk_teklif <= basladi + interval '24 hours') AS quoted_24h,
           count(*) FILTER (WHERE ilk_teklif IS NOT NULL) AS quoted,
           count(*) FILTER (WHERE ilk_teklif IS NOT NULL AND anlasma) AS deals
      FROM talepler
     GROUP BY kanal
  )
  SELECT jsonb_build_object(
           'window_days', v_gun,
           'requests',    COALESCE(sum(requests), 0),
           'base_24h',    COALESCE(sum(base_24h), 0),
           'quoted_24h',  COALESCE(sum(quoted_24h), 0),
           'quoted',      COALESCE(sum(quoted), 0),
           'deals',       COALESCE(sum(deals), 0),
           'by_channel',  COALESCE(jsonb_object_agg(kanal, jsonb_build_object(
                            'requests', requests, 'base_24h', base_24h, 'quoted_24h', quoted_24h,
                            'quoted', quoted, 'deals', deals)), '{}'::jsonb))
    INTO v_sonuc
    FROM sayim;

  RETURN v_sonuc;
END;
$$;

REVOKE ALL ON FUNCTION public.admin_conversion_summary(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_conversion_summary(integer) TO authenticated;

COMMENT ON FUNCTION public.admin_conversion_summary(integer) IS
  'Duzeltme 31 (34-D): yonetici icin talep -> teklif -> anlasma sayilari (dogrudan talep + teklif topla). Yalniz sayi doner; yonetici degilse 42501.';

-- -----------------------------------------------------------------------------
-- Son kontrol
-- -----------------------------------------------------------------------------
DO $$
BEGIN
  IF to_regprocedure('public.my_crew_jobs(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 31: my_crew_jobs yok';
  END IF;
  IF to_regprocedure('public.admin_conversion_summary(integer)') IS NULL THEN
    RAISE EXCEPTION 'Duzeltme 31: admin_conversion_summary yok';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger
                  WHERE tgrelid = 'public.crew_members'::regclass
                    AND tgname = 'trg_faz6_member_z_tekrar_engeli' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Duzeltme 31: tekrar engeli tetikleyicisi yok';
  END IF;
END $$;
