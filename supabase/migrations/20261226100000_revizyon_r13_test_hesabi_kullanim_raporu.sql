-- =============================================================================
-- Revizyon R13.1 + R13.2 - test hesabi isareti ve kullanim raporu
--
-- NEDEN
--   Uretimde gercek kullanicilarla test hesaplari ayni tablolarda duruyor;
--   "gercek kullanim" sayilari bu yuzden okunamiyor. Bu goc iki sey ekler:
--   (1) `test_accounts`: yoneticinin isaretledigi test hesaplari. Tabloya
--       dogrudan erisim YOK (RLS acik, politika yok, yetki yok); yalniz
--       asagidaki SECURITY DEFINER fonksiyonlar okur ve yazar.
--   (2) `kullanim_raporu(p_hafta)`: haftalik (Pazartesi baslangicli, Istanbul
--       saati) sayilar. Test hesaplari ve yonetici hesaplari DISARIDA tutulur.
--       Olculemeyen gosterge (tahsilat) NULL doner; ekran bunu "olculmedi"
--       diye yazar, sifirla karistirmaz.
--
-- KAPSAM DISI
--   `analytics_summary` ve `/admin/istatistikler` sorgulari bu gocte
--   DEGISMEZ; onlar test hesaplarini hala sayar.
--
-- Tekrar calistirilabilir (IF NOT EXISTS / CREATE OR REPLACE).
-- =============================================================================

-- ------------------------------------------------------------------ 1) tablo
CREATE TABLE IF NOT EXISTS public.test_accounts (
  profile_id uuid PRIMARY KEY REFERENCES public.profiles(id) ON DELETE CASCADE,
  note       text,
  created_by uuid REFERENCES public.profiles(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);

COMMENT ON TABLE public.test_accounts IS
  'Yoneticinin isaretledigi test hesaplari. Kullanim raporu bunlari disarida tutar. Dogrudan erisim yok; test_hesabi_* fonksiyonlari kullanilir.';

ALTER TABLE public.test_accounts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.test_accounts FROM PUBLIC, anon, authenticated;

-- ------------------------------------------------------------ 2) hafta basi
CREATE OR REPLACE FUNCTION public.fn_r13_hafta_basi(p timestamptz)
RETURNS date
LANGUAGE sql
STABLE
SET search_path = public
AS $$
  SELECT (date_trunc('week', p AT TIME ZONE 'Europe/Istanbul'))::date
$$;

REVOKE ALL ON FUNCTION public.fn_r13_hafta_basi(timestamptz) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_r13_hafta_basi(timestamptz) TO authenticated;

-- ------------------------------------------------------- 3) isaretle / kaldir
CREATE OR REPLACE FUNCTION public.test_hesabi_isaretle(p_eposta text, p_not text DEFAULT NULL)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_idler uuid[];
  v_id uuid;
  v_not text := NULLIF(btrim(COALESCE(p_not, '')), '');
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetkisiz erisim: test_hesabi_isaretle icin admin gerekir'
      USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NULLIF(btrim(COALESCE(p_eposta, '')), '') IS NULL THEN
    RAISE EXCEPTION 'e-posta gerekir' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  SELECT array_agg(p.id) INTO v_idler
    FROM public.profiles p
   WHERE lower(btrim(p.email)) = lower(btrim(p_eposta));

  IF v_idler IS NULL THEN
    RAISE EXCEPTION 'bu e-posta ile hesap yok' USING ERRCODE = 'no_data_found';
  END IF;
  IF array_length(v_idler, 1) > 1 THEN
    RAISE EXCEPTION 'bu e-posta birden cok hesapta var' USING ERRCODE = 'cardinality_violation';
  END IF;
  v_id := v_idler[1];

  INSERT INTO public.test_accounts (profile_id, note, created_by)
  VALUES (v_id, v_not, auth.uid())
  ON CONFLICT (profile_id) DO UPDATE SET note = EXCLUDED.note;

  INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
  VALUES (auth.uid(), 'test_account_mark', 'profile', v_id, v_not);

  RETURN v_id;
END $$;

CREATE OR REPLACE FUNCTION public.test_hesabi_kaldir(p_profile_id uuid)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_n integer;
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetkisiz erisim: test_hesabi_kaldir icin admin gerekir'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  DELETE FROM public.test_accounts WHERE profile_id = p_profile_id;
  GET DIAGNOSTICS v_n = ROW_COUNT;

  IF v_n > 0 THEN
    INSERT INTO public.admin_audit_log (admin_id, action, target_type, target_id, notes)
    VALUES (auth.uid(), 'test_account_unmark', 'profile', p_profile_id, NULL);
  END IF;

  RETURN v_n > 0;
END $$;

REVOKE ALL ON FUNCTION public.test_hesabi_isaretle(text, text) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.test_hesabi_kaldir(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.test_hesabi_isaretle(text, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.test_hesabi_kaldir(uuid) TO authenticated;

-- ------------------------------------------------------------- 4) rapor
CREATE OR REPLACE FUNCTION public.kullanim_raporu(p_hafta integer DEFAULT 8)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_hafta integer := LEAST(GREATEST(COALESCE(p_hafta, 8), 1), 52);
  v_bas date;
  v_satirlar jsonb;
  v_ozet jsonb;
  v_test jsonb;
BEGIN
  IF NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetkisiz erisim: kullanim_raporu icin admin gerekir'
      USING ERRCODE = 'insufficient_privilege';
  END IF;

  -- ilk haftanin Pazartesisi (Istanbul)
  v_bas := public.fn_r13_hafta_basi(now()) - (v_hafta - 1) * 7;

  WITH d AS (            -- disarida tutulanlar: test hesaplari + yoneticiler
    SELECT t.profile_id AS id FROM public.test_accounts t
    UNION
    SELECT p.id FROM public.profiles p WHERE COALESCE(p.is_admin, false)
  ),
  h AS (
    SELECT (v_bas + g * 7) AS bas FROM generate_series(0, v_hafta - 1) AS g
  ),
  pr AS (
    SELECT p.id, p.role::text AS rol, p.created_at, p.approved_at, p.approval_status::text AS onay
      FROM public.profiles p
     WHERE p.id NOT IN (SELECT id FROM d)
  ),
  tl AS (                -- teklif talepleri
    SELECT qr.created_at
      FROM public.quote_requests qr
     WHERE qr.customer_id NOT IN (SELECT id FROM d)
  ),
  gr AS (                -- gorusmeler (iki taraf da gercek)
    SELECT c.id, c.created_at
      FROM public.conversations c
     WHERE c.customer_id NOT IN (SELECT id FROM d)
       AND c.professional_id NOT IN (SELECT id FROM d)
  ),
  tk AS (                -- sohbet teklifleri
    SELECT q.created_at, q.responded_at, q.status::text AS durum
      FROM public.quotes q
      JOIN gr ON gr.id = q.conversation_id
  ),
  rz AS (                -- rezervasyonlar
    SELECT b.created_at, b.completed_at, b.cancelled_at, b.status::text AS durum
      FROM public.bookings b
     WHERE (b.customer_id IS NULL OR b.customer_id NOT IN (SELECT id FROM d))
       AND (b.professional_id IS NULL OR b.professional_id NOT IN (SELECT id FROM d))
       AND (b.seller_provider_id IS NULL OR b.seller_provider_id NOT IN (SELECT id FROM d))
  )
  SELECT jsonb_agg(jsonb_build_object(
           'hafta_basi', h.bas,
           'yeni_saglayici', (SELECT count(*) FROM pr WHERE pr.rol IN ('professional', 'agency')
                                AND public.fn_r13_hafta_basi(pr.created_at) = h.bas),
           'yeni_musteri',   (SELECT count(*) FROM pr WHERE pr.rol IN ('client', 'business')
                                AND public.fn_r13_hafta_basi(pr.created_at) = h.bas),
           'onaylanan_profil', (SELECT count(*) FROM pr WHERE pr.rol IN ('professional', 'agency')
                                AND pr.onay = 'approved' AND pr.approved_at IS NOT NULL
                                AND public.fn_r13_hafta_basi(pr.approved_at) = h.bas),
           'teklif_talebi',  (SELECT count(*) FROM tl WHERE public.fn_r13_hafta_basi(tl.created_at) = h.bas),
           'gorusme',        (SELECT count(*) FROM gr WHERE public.fn_r13_hafta_basi(gr.created_at) = h.bas),
           'teklif',         (SELECT count(*) FROM tk WHERE public.fn_r13_hafta_basi(tk.created_at) = h.bas),
           'kabul',          (SELECT count(*) FROM tk WHERE tk.durum = 'accepted' AND tk.responded_at IS NOT NULL
                                AND public.fn_r13_hafta_basi(tk.responded_at) = h.bas),
           'rezervasyon',    (SELECT count(*) FROM rz WHERE public.fn_r13_hafta_basi(rz.created_at) = h.bas),
           'tamamlanan',     (SELECT count(*) FROM rz WHERE rz.completed_at IS NOT NULL
                                AND public.fn_r13_hafta_basi(rz.completed_at) = h.bas),
           'iptal',          (SELECT count(*) FROM rz WHERE rz.cancelled_at IS NOT NULL
                                AND public.fn_r13_hafta_basi(rz.cancelled_at) = h.bas),
           'tahsilat',       NULL
         ) ORDER BY h.bas)
    INTO v_satirlar
    FROM h;

  SELECT jsonb_build_object(
           'gercek_saglayici', (SELECT count(*) FROM public.profiles p
                                 WHERE p.role::text IN ('professional', 'agency')
                                   AND NOT COALESCE(p.is_admin, false)
                                   AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id)),
           'yayinda_saglayici', (SELECT count(*) FROM public.profiles p
                                 WHERE p.role::text IN ('professional', 'agency')
                                   AND p.is_published IS TRUE
                                   AND NOT COALESCE(p.is_admin, false)
                                   AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id)),
           'gercek_musteri',   (SELECT count(*) FROM public.profiles p
                                 WHERE p.role::text IN ('client', 'business')
                                   AND NOT COALESCE(p.is_admin, false)
                                   AND NOT EXISTS (SELECT 1 FROM public.test_accounts t WHERE t.profile_id = p.id)),
           'test_hesabi',      (SELECT count(*) FROM public.test_accounts),
           'yonetici',         (SELECT count(*) FROM public.profiles p WHERE COALESCE(p.is_admin, false))
         )
    INTO v_ozet;

  SELECT COALESCE(jsonb_agg(jsonb_build_object(
           'id', t.profile_id,
           'ad', p.full_name,
           'rol', p.role::text,
           'not', t.note,
           'eklenme', t.created_at
         ) ORDER BY t.created_at DESC), '[]'::jsonb)
    INTO v_test
    FROM public.test_accounts t
    JOIN public.profiles p ON p.id = t.profile_id;

  RETURN jsonb_build_object(
    'hafta', v_hafta,
    'ilk_hafta', v_bas,
    'uretildi', now(),
    'olculmeyen', jsonb_build_array('tahsilat'),
    'ozet', v_ozet,
    'satirlar', COALESCE(v_satirlar, '[]'::jsonb),
    'test_hesaplari', v_test
  );
END $$;

REVOKE ALL ON FUNCTION public.kullanim_raporu(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.kullanim_raporu(integer) TO authenticated;
