-- =============================================================================
-- Revizyon R12.2 - kayit kaynagi (bizi nereden duydun + kampanya etiketi)
--
-- NEDEN
--   Hangi kanalin kayit ve is getirdigi olculemiyordu. Kayit sirasinda iki
--   bilgi saklanir:
--     (a) uyenin istege bagli beyani ("Kashe'yi nereden duydun?"),
--     (b) kayit sayfasinin adresindeki kampanya etiketleri
--         (utm_source, utm_medium, utm_campaign), varsa.
--   Cihazda ek bir sey SAKLANMAZ (cerez, yerel depolama yok); cerez bildirimi
--   degismez. Tam adres, yonlendiren sayfa, IP ya da cihaz bilgisi tutulmaz.
--
-- NASIL
--   Kayit formu bu alanlari kayit istegiyle birlikte gonderir
--   (auth.users.raw_user_meta_data). Profil olusurken tetikleyici alanlari
--   dogrular ve public.signup_sources tablosuna yazar. Alanlar uyenin
--   tarayicisindan geldigi icin GUVENILMEZ sayilir: beyan sabit listeden,
--   etiketler dar bir kalipla sinirlanir; uymayan deger yazilmaz.
--   Tetikleyicideki hicbir hata kaydi dusurmez.
--
-- OKUMA
--   Tablo dogrudan okunamaz. Yonetici kayit_kaynagi_raporu() ile toplu sayilari
--   gorur; test hesaplari ve yoneticiler rapora girmez.
--
-- Tekrar calistirilabilir.
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.signup_sources (
  profile_id    uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  self_reported text,
  utm_source    text,
  utm_medium    text,
  utm_campaign  text,
  created_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT signup_sources_beyan_check CHECK (
    self_reported IS NULL OR self_reported IN ('arama', 'sosyal_medya', 'tavsiye', 'etkinlik', 'haber', 'diger')),
  CONSTRAINT signup_sources_dolu_check CHECK (
    num_nonnulls(self_reported, utm_source, utm_medium, utm_campaign) > 0)
);

COMMENT ON TABLE public.signup_sources IS
  'Kayit kaynagi (R12.2): uyenin beyani ve kayit adresindeki kampanya etiketleri. Dogrudan okunmaz; kayit_kaynagi_raporu() kullanilir.';

ALTER TABLE public.signup_sources ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.signup_sources FROM PUBLIC, anon, authenticated;

-- ------------------------------------------------------------ dogrulama
-- Kampanya etiketi: kucuk harf, rakam, alt cizgi, nokta, tire; en cok 60 karakter.
CREATE OR REPLACE FUNCTION public.fn_r122_etiket(p text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$
  SELECT CASE WHEN lower(btrim(p)) ~ '^[a-z0-9][a-z0-9_.-]{0,59}$' THEN lower(btrim(p)) END
$$;

-- Beyan: yalniz sabit listedeki degerler.
CREATE OR REPLACE FUNCTION public.fn_r122_beyan(p text)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE
AS $$
  SELECT CASE WHEN btrim(p) IN ('arama', 'sosyal_medya', 'tavsiye', 'etkinlik', 'haber', 'diger') THEN btrim(p) END
$$;

-- ------------------------------------------------------------ tetikleyici
CREATE OR REPLACE FUNCTION public.fn_r122_kayit_kaynagi()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v jsonb;
  v_beyan text;
  v_kaynak text;
  v_ortam text;
  v_kampanya text;
BEGIN
  BEGIN
    SELECT u.raw_user_meta_data INTO v FROM auth.users u WHERE u.id = NEW.id;
    IF v IS NOT NULL THEN
      v_beyan    := public.fn_r122_beyan(v->>'signup_source');
      v_kaynak   := public.fn_r122_etiket(v->>'utm_source');
      v_ortam    := public.fn_r122_etiket(v->>'utm_medium');
      v_kampanya := public.fn_r122_etiket(v->>'utm_campaign');
      IF num_nonnulls(v_beyan, v_kaynak, v_ortam, v_kampanya) > 0 THEN
        INSERT INTO public.signup_sources (profile_id, self_reported, utm_source, utm_medium, utm_campaign)
        VALUES (NEW.id, v_beyan, v_kaynak, v_ortam, v_kampanya)
        ON CONFLICT (profile_id) DO NOTHING;
      END IF;
    END IF;
  EXCEPTION WHEN OTHERS THEN
    -- kaynak bilgisi yazilamasa da kayit tamamlanir
    RAISE WARNING 'kayit kaynagi yazilamadi: %', SQLERRM;
  END;
  RETURN NEW;
END;
$function$;

REVOKE ALL ON FUNCTION public.fn_r122_kayit_kaynagi() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_r122_kayit_kaynagi ON public.profiles;
CREATE TRIGGER trg_r122_kayit_kaynagi
  AFTER INSERT ON public.profiles
  FOR EACH ROW EXECUTE FUNCTION public.fn_r122_kayit_kaynagi();

-- ------------------------------------------------------------ rapor
CREATE OR REPLACE FUNCTION public.kayit_kaynagi_raporu()
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path TO 'public'
AS $function$
DECLARE
  v_beyan jsonb;
  v_utm jsonb;
  v_toplam integer;
  v_kaynakli integer;
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetkisiz erisim: kayit_kaynagi_raporu icin admin gerekir' USING ERRCODE = 'insufficient_privilege';
  END IF;

  WITH d AS (            -- disarida tutulanlar: test hesaplari + yoneticiler
    SELECT t.profile_id AS id FROM public.test_accounts t
    UNION
    SELECT p.id FROM public.profiles p WHERE COALESCE(p.is_admin, false)
  ),
  talep AS (             -- en az bir teklif talebi ya da gorusme acmis uyeler
    SELECT qr.customer_id AS id FROM public.quote_requests qr WHERE qr.customer_id IS NOT NULL
    UNION
    SELECT c.customer_id FROM public.conversations c WHERE c.customer_id IS NOT NULL
  ),
  k AS (
    SELECT p.id, p.role::text AS rol, (p.is_published IS TRUE) AS yayinda,
           s.self_reported, s.utm_source, s.utm_medium, s.utm_campaign,
           (s.profile_id IS NOT NULL) AS kaynakli,
           EXISTS (SELECT 1 FROM talep t WHERE t.id = p.id) AS talep_acti
      FROM public.profiles p
      LEFT JOIN public.signup_sources s ON s.profile_id = p.id
     WHERE p.id NOT IN (SELECT id FROM d)
  ),
  b AS (
    SELECT COALESCE(k.self_reported, 'belirtilmedi') AS kaynak,
           count(*) AS kayit,
           count(*) FILTER (WHERE k.rol IN ('professional', 'agency')) AS saglayici,
           count(*) FILTER (WHERE k.rol IN ('professional', 'agency') AND k.yayinda) AS yayinda_saglayici,
           count(*) FILTER (WHERE k.rol IN ('client', 'business')) AS musteri,
           count(*) FILTER (WHERE k.rol IN ('client', 'business') AND k.talep_acti) AS talep_acan_musteri
      FROM k
     GROUP BY 1
  ),
  u AS (
    SELECT k.utm_source AS kaynak, k.utm_medium AS ortam, k.utm_campaign AS kampanya,
           count(*) AS kayit,
           count(*) FILTER (WHERE k.rol IN ('professional', 'agency')) AS saglayici,
           count(*) FILTER (WHERE k.rol IN ('professional', 'agency') AND k.yayinda) AS yayinda_saglayici,
           count(*) FILTER (WHERE k.rol IN ('client', 'business')) AS musteri,
           count(*) FILTER (WHERE k.rol IN ('client', 'business') AND k.talep_acti) AS talep_acan_musteri
      FROM k
     WHERE num_nonnulls(k.utm_source, k.utm_medium, k.utm_campaign) > 0
     GROUP BY 1, 2, 3
  )
  SELECT (SELECT COALESCE(jsonb_agg(to_jsonb(b) ORDER BY (b.kaynak = 'belirtilmedi'), b.kayit DESC, b.kaynak), '[]'::jsonb) FROM b),
         (SELECT COALESCE(jsonb_agg(to_jsonb(x) ORDER BY x.kayit DESC, x.kaynak NULLS LAST, x.ortam NULLS LAST, x.kampanya NULLS LAST), '[]'::jsonb)
            FROM (SELECT * FROM u ORDER BY kayit DESC, kaynak NULLS LAST, ortam NULLS LAST, kampanya NULLS LAST LIMIT 50) x),
         (SELECT count(*) FROM k),
         (SELECT count(*) FROM k WHERE k.kaynakli)
    INTO v_beyan, v_utm, v_toplam, v_kaynakli;

  RETURN jsonb_build_object(
    'uretildi', now(),
    'toplam_kayit', v_toplam,
    'kaynagi_olan', v_kaynakli,
    'beyan', v_beyan,
    'utm', v_utm);
END;
$function$;

REVOKE ALL ON FUNCTION public.kayit_kaynagi_raporu() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.kayit_kaynagi_raporu() TO authenticated;
