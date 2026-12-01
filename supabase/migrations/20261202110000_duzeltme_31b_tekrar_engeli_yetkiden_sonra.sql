-- =============================================================================
-- DUZELTME 31-B - ekip uyesi tekrar engeli yetki kontrolunden SONRA calisir
-- (bulgu 189; Duzeltme 31'in duzeltmesi)
--
-- Duzeltme 31 tekrar engelini BEFORE INSERT tetikleyicisi olarak kurmustu.
-- BEFORE tetikleyicileri satir guvenliginin (RLS) ekleme kontrolunden ONCE
-- calisir; bu yuzden ekibe uye ekleme yetkisi OLMAYAN biri, ekipte zaten
-- bulunan bir kisiyi ayni role eklemeyi denediginde "yetkin yok" (42501)
-- yerine "ayni kisi bu rolde ekipte zaten var" (23505) hatasini aliyordu:
--   - yetkisiz cagirana "bu kisi bu ekipte bu rolde var" bilgisi siziyordu
--     (ekip kimligini bilmesi gerekir; yine de sizmamali),
--   - asama4 T20 "baskasi uye ekleyemez" adimi 42501 beklerken 23505 aldi ve
--     T20 ile ona bagli testler (10 / 44) kaldi.
--
-- Cozum: ayni kontrol AFTER INSERT tetikleyicisine tasinir. Sira artik:
-- BEFORE tetikleyicileri (provider_id turetilir) -> RLS ekleme kontrolu ->
-- satir eklenir -> tekrar kontrolu. Yetkisiz cagiran RLS'te durur; yetkili
-- cagiran ikinci kez eklerse komut 23505 ile geri alinir (davranis ayni).
--
-- Idempotan. Veriye dokunmaz.
-- Kontrol: docs/envanter/asama37-duzeltme31-kontrol.sql (K3, K4 guncellendi),
-- asama37b (22 / 22), asama4 (44 / 44; YALNIZ dal).
-- =============================================================================

CREATE OR REPLACE FUNCTION public.fn_duz31_uye_tekrar_engeli()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  -- Ayni ekibe es zamanli iki ekleme siraya girsin (islem sonuna kadar).
  PERFORM pg_advisory_xact_lock(hashtextextended(NEW.crew_id::text, 31));

  -- AFTER INSERT: yeni satir tabloda; kendisi disinda ayni kisi + rol aranir.
  IF EXISTS (
       SELECT 1
         FROM public.crew_members m
        WHERE m.crew_id = NEW.crew_id
          AND m.role_id = NEW.role_id
          AND m.id <> NEW.id
          AND ((NEW.provider_id IS NOT NULL AND m.provider_id = NEW.provider_id)
            OR (NEW.talent_record_id IS NOT NULL AND m.talent_record_id = NEW.talent_record_id))) THEN
    RAISE EXCEPTION 'ayni kisi bu rolde ekipte zaten var' USING ERRCODE = 'unique_violation';
  END IF;
  RETURN NULL;
END;
$$;

REVOKE ALL ON FUNCTION public.fn_duz31_uye_tekrar_engeli() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_faz6_member_z_tekrar_engeli ON public.crew_members;
DROP TRIGGER IF EXISTS trg_duz31_uye_tekrar_engeli ON public.crew_members;
CREATE TRIGGER trg_duz31_uye_tekrar_engeli
  AFTER INSERT ON public.crew_members
  FOR EACH ROW EXECUTE FUNCTION public.fn_duz31_uye_tekrar_engeli();

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_trigger
              WHERE tgrelid = 'public.crew_members'::regclass
                AND tgname = 'trg_faz6_member_z_tekrar_engeli' AND NOT tgisinternal) THEN
    RAISE EXCEPTION 'Duzeltme 31-B: eski BEFORE tetikleyicisi duruyor';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_trigger t
                  WHERE t.tgrelid = 'public.crew_members'::regclass
                    AND t.tgname = 'trg_duz31_uye_tekrar_engeli' AND NOT t.tgisinternal
                    AND pg_get_triggerdef(t.oid) LIKE '%AFTER INSERT ON public.crew_members FOR EACH ROW%') THEN
    RAISE EXCEPTION 'Duzeltme 31-B: AFTER INSERT tetikleyicisi yok';
  END IF;
END $$;
