-- =============================================================================
-- DUZELTME 40-B - Profil on degerlendirme notu (Tur 5 paket 40-B)
--
-- Kaynak: Fahri'nin tablosu satir 50 ve "Sorular" 7 (5 Aralik):
--   "Once yapay zeka yoneticiye on degerlendirme notu yazar, karar yine insanda
--   kalir." Olcutler: mustehcen sayilabilecek fotograf, argo ifade, profilde
--   iletisim bilgisi, ne is yaptigi anlasilmayan profil.
--
-- BU GOC
--   1. `profile_prechecks`: yoneticinin baslattigi on degerlendirmenin KAYDI
--      (olcut bazinda bulgular, ozet, model, incelenen icerigin ozeti).
--      Yalniz YONETICI okur ve ekler. Profil sahibi kendi kaydini GORMEZ (ic
--      denetim notu). Kayit degistirilemez (UPDATE yetkisi yok); yeniden
--      degerlendirme yeni satir acar, gecmis kalir.
--   2. `fn_duz40_yonetici_metin_tara(metin)`: Duzeltme 40'in tarama sozlugunu
--      (kufur / tehdit / iletisim) YONETICI icin calistirir. Asil tarama
--      fonksiyonu (`fn_duz40_metin_tara`) kimseye acik degil; bu sarmalayici
--      cagiranin yonetici oldugunu dogrular.
--
-- KARAR INSANDA: bu goc onay / ret / revizyon akisina DOKUNMAZ. Kayit yalniz
-- bilgi notudur; `profiles.approval_status` yine yalniz yoneticinin eylemiyle
-- degisir.
--
-- Kontrol: docs/envanter/asama43 (yapi), asama43b (davranis, yalniz dal).
-- =============================================================================

CREATE TABLE IF NOT EXISTS public.profile_prechecks (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  provider_id uuid NOT NULL,
  created_by uuid,
  created_at timestamp with time zone NOT NULL DEFAULT now(),
  model text NOT NULL,
  sonuc text NOT NULL,
  bulgular jsonb NOT NULL,
  girdi_ozeti text NOT NULL,
  gorsel_sayisi integer NOT NULL DEFAULT 0,
  CONSTRAINT profile_prechecks_provider_id_fkey
    FOREIGN KEY (provider_id) REFERENCES public.profiles(id) ON DELETE CASCADE,
  CONSTRAINT profile_prechecks_created_by_fkey
    FOREIGN KEY (created_by) REFERENCES public.profiles(id) ON DELETE SET NULL,
  CONSTRAINT profile_prechecks_sonuc_check
    CHECK (sonuc = ANY (ARRAY['sorun_yok'::text, 'dikkat'::text, 'ciddi'::text])),
  CONSTRAINT profile_prechecks_bulgular_check
    CHECK (jsonb_typeof(bulgular) = 'object'),
  CONSTRAINT profile_prechecks_gorsel_check
    CHECK (gorsel_sayisi BETWEEN 0 AND 20),
  CONSTRAINT profile_prechecks_model_check
    CHECK (length(model) BETWEEN 1 AND 80),
  CONSTRAINT profile_prechecks_ozet_check
    CHECK (length(girdi_ozeti) BETWEEN 8 AND 128)
);

CREATE INDEX IF NOT EXISTS profile_prechecks_provider_idx
  ON public.profile_prechecks (provider_id, created_at DESC);

COMMENT ON TABLE public.profile_prechecks IS
  'Yoneticinin baslattigi yapay zeka on degerlendirme notlari (Duzeltme 40-B). Yalniz yonetici okur; karar degil, bilgi notu.';

ALTER TABLE public.profile_prechecks ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON public.profile_prechecks FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, DELETE ON public.profile_prechecks TO authenticated;

DROP POLICY IF EXISTS "profile_prechecks_admin_select" ON public.profile_prechecks;
CREATE POLICY "profile_prechecks_admin_select"
  ON public.profile_prechecks
  FOR SELECT
  TO authenticated
  USING (public.is_admin(auth.uid()));

DROP POLICY IF EXISTS "profile_prechecks_admin_insert" ON public.profile_prechecks;
CREATE POLICY "profile_prechecks_admin_insert"
  ON public.profile_prechecks
  FOR INSERT
  TO authenticated
  WITH CHECK (public.is_admin(auth.uid()) AND created_by = auth.uid());

DROP POLICY IF EXISTS "profile_prechecks_admin_delete" ON public.profile_prechecks;
CREATE POLICY "profile_prechecks_admin_delete"
  ON public.profile_prechecks
  FOR DELETE
  TO authenticated
  USING (public.is_admin(auth.uid()));

-- ---------------------------------------------------------------------------
-- Tarama sozlugu, yonetici icin
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.fn_duz40_yonetici_metin_tara(p_metin text)
RETURNS TABLE (kategori text, terim text)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin(auth.uid()) THEN
    RAISE EXCEPTION 'yetki yok' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
    SELECT t.kategori, t.terim
      FROM public.fn_duz40_metin_tara(left(COALESCE(p_metin, ''), 20000)) t;
END $$;

REVOKE ALL ON FUNCTION public.fn_duz40_yonetici_metin_tara(text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.fn_duz40_yonetici_metin_tara(text) TO authenticated;
