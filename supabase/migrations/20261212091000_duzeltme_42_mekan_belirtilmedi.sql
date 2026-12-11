-- =============================================================================
-- DUZELTME 42 - Mekan "Belirtilmedi" ise oyle kalsin (bulgu 214)
--
-- Sorun: "Etkinligini planla"da mekan sorusu bos ("Belirtilmedi") birakilan
-- etkinlik, etkinlik sayfasinda "Mekan araniyor" gorunuyordu. `events.venue_status`
-- NOT NULL DEFAULT 'searching' idi ve `create_event_from_spec` bos degeri
-- 'searching'e ceviriyordu; "belirtilmedi"yi tutacak bir deger yoktu.
--
-- BU GOC
--   1. `events.venue_status` bos kalabilir; varsayilan kalkar. NULL = belirtilmedi.
--      Etkinlik sayfasi NULL icin zaten "Belirtilmedi" yaziyor (kod degismedi).
--   2. `create_event_from_spec`: surumde mekan durumu yoksa NULL yazar. Fonksiyonun
--      geri kalani FAZ 4c'deki ile AYNI (tek satir degisti).
--   3. Geri doldurma: surumunde (`event_spec_versions.spec_jsonb`) mekan durumu
--      OLMAYAN ve varsayilanla 'searching' yazilmis etkinlikler NULL'a cekilir.
--      Kullanicinin kendi sectigi "Mekan araniyor" (surumde yaziyor) DOKUNULMAZ;
--      surumu olmayan etkinlikler de DOKUNULMAZ. `updated_at` oynamaz.
--
-- Kontrol: docs/envanter/asama44 (yapi), asama44b (davranis, yalniz dal).
-- =============================================================================

-- -----------------------------------------------------------------------------
-- 1) Sutun: NULL = belirtilmedi
-- -----------------------------------------------------------------------------
ALTER TABLE public.events ALTER COLUMN venue_status DROP DEFAULT;
ALTER TABLE public.events ALTER COLUMN venue_status DROP NOT NULL;
COMMENT ON COLUMN public.events.venue_status IS
  'Mekan durumu: confirmed | searching | not_needed. NULL = belirtilmedi (Duzeltme 42).';

-- -----------------------------------------------------------------------------
-- 2) Onay RPC'si: bos mekan durumu NULL yazilir (tek satir degisti)
-- -----------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.create_event_from_spec(p_version_id uuid)
RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v        record;
  b        record;
  spec     jsonb;
  v_event  uuid;
  v_type   text;
  v_city   integer;
  v_slug   text;
  v_bad    text;
BEGIN
  SELECT id, brief_id, spec_jsonb, is_current, validation_status
    INTO v FROM public.event_spec_versions WHERE id = p_version_id;
  IF v.id IS NULL THEN
    RAISE EXCEPTION 'surum bulunamadi' USING ERRCODE = 'no_data_found';
  END IF;

  SELECT id, created_by_user_id, organization_id INTO b FROM public.event_briefs WHERE id = v.brief_id;
  IF NOT public.can_access_event_scope(b.created_by_user_id, b.organization_id, 'events.manage') THEN
    RAISE EXCEPTION 'yetkisiz erisim' USING ERRCODE = 'insufficient_privilege';
  END IF;
  IF NOT v.is_current THEN
    RAISE EXCEPTION 'yalniz gecerli (is_current) surum onaylanabilir' USING ERRCODE = 'invalid_parameter_value';
  END IF;
  IF v.validation_status <> 'valid' THEN
    RAISE EXCEPTION 'surum valid degil (%)', v.validation_status USING ERRCODE = 'invalid_parameter_value';
  END IF;
  IF EXISTS (SELECT 1 FROM public.events e WHERE e.spec_version_id = p_version_id) THEN
    RAISE EXCEPTION 'bu surumden zaten etkinlik olusturuldu' USING ERRCODE = 'unique_violation';
  END IF;

  spec   := v.spec_jsonb;
  v_type := spec->>'event_type';
  IF v_type IS NULL OR NOT EXISTS (SELECT 1 FROM public.event_types t WHERE t.key = v_type AND t.is_active) THEN
    RAISE EXCEPTION 'event_type eksik veya gecersiz: %', COALESCE(v_type, '(bos)') USING ERRCODE = 'invalid_parameter_value';
  END IF;
  v_city := NULLIF(spec->>'city_id', '')::integer;
  IF v_city IS NOT NULL AND NOT EXISTS (SELECT 1 FROM public.turkish_cities c WHERE c.id = v_city) THEN
    RAISE EXCEPTION 'city_id gecersiz: %', v_city USING ERRCODE = 'invalid_parameter_value';
  END IF;
  IF jsonb_typeof(COALESCE(spec->'suggested_roles', '[]'::jsonb)) <> 'array' THEN
    RAISE EXCEPTION 'suggested_roles dizi degil' USING ERRCODE = 'invalid_parameter_value';
  END IF;

  -- roller: hepsi aktif service_roles slug'i olmali (insert'ten ONCE; atomiklik zaten islemle saglanir, mesaj netligi icin)
  SELECT r->>'slug' INTO v_bad
    FROM jsonb_array_elements(COALESCE(spec->'suggested_roles', '[]'::jsonb)) AS r
   WHERE NOT EXISTS (SELECT 1 FROM public.service_roles sr WHERE sr.slug = r->>'slug' AND sr.is_active)
   LIMIT 1;
  IF v_bad IS NOT NULL THEN
    RAISE EXCEPTION 'rol slug gecersiz veya pasif: %', COALESCE(v_bad, '(bos)') USING ERRCODE = 'invalid_parameter_value';
  END IF;

  INSERT INTO public.events
    (brief_id, spec_version_id, organization_id, owner_user_id, title, event_type,
     start_date, end_date, start_time, end_time, is_date_flexible, city_id, district, venue_status,
     participant_count, budget_min, budget_max, urgency, extra, status, confirmed_at)
  VALUES
    (b.id, v.id, b.organization_id, auth.uid(), NULLIF(spec->>'title', ''), v_type,
     NULLIF(spec->>'start_date', '')::date, NULLIF(spec->>'end_date', '')::date,
     NULLIF(spec->>'start_time', '')::time, NULLIF(spec->>'end_time', '')::time,
     COALESCE((spec->>'is_date_flexible')::boolean, false), v_city, NULLIF(spec->>'district', ''),
     NULLIF(spec->>'venue_status', '')::public.event_venue_status,   -- Duzeltme 42: bos = belirtilmedi (NULL)
     NULLIF(spec->>'participant_count', '')::integer,
     NULLIF(spec->>'budget_min', '')::numeric, NULLIF(spec->>'budget_max', '')::numeric,
     COALESCE(NULLIF(spec->>'urgency', '')::public.event_urgency, 'normal'),
     COALESCE(spec->'extra', '{}'::jsonb), 'confirmed', now())
  RETURNING id INTO v_event;

  -- gereksinimler: ayni slug iki kez gelirse ilki alinir (UNIQUE event+rol)
  INSERT INTO public.event_requirements (event_id, role_id, quantity, is_required, sort_order)
  SELECT v_event, sr.id,
         GREATEST(COALESCE(NULLIF(t.r->>'quantity', '')::integer, 1), 1),
         COALESCE((t.r->>'is_required')::boolean, true),
         t.ord::integer
    FROM (
      SELECT DISTINCT ON (r->>'slug') r, ord
        FROM jsonb_array_elements(COALESCE(spec->'suggested_roles', '[]'::jsonb)) WITH ORDINALITY AS x(r, ord)
       ORDER BY r->>'slug', ord
    ) t
    JOIN public.service_roles sr ON sr.slug = t.r->>'slug'
   ORDER BY t.ord;

  RETURN v_event;
END;
$$;

REVOKE ALL ON FUNCTION public.create_event_from_spec(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_event_from_spec(uuid) TO authenticated, service_role;

-- -----------------------------------------------------------------------------
-- 3) Geri doldurma (updated_at oynamaz)
-- -----------------------------------------------------------------------------
DO $$
DECLARE
  n int;
BEGIN
  ALTER TABLE public.events DISABLE TRIGGER on_events_updated;
  UPDATE public.events e
     SET venue_status = NULL
    FROM public.event_spec_versions v
   WHERE v.id = e.spec_version_id
     AND e.venue_status = 'searching'
     AND NULLIF(v.spec_jsonb->>'venue_status', '') IS NULL;
  GET DIAGNOSTICS n = ROW_COUNT;
  ALTER TABLE public.events ENABLE TRIGGER on_events_updated;
  RAISE NOTICE 'Duzeltme 42: % etkinlikte mekan durumu "belirtilmedi" yapildi', n;
END $$;
