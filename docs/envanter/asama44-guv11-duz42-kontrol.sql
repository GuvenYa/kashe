-- =============================================================================
-- ASAMA 44 - Guvenlik 11 + Duzeltme 42 kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261212090000_guvenlik_11_sohbet_acma_kurali.sql ve
--           20261212091000_duzeltme_42_mekan_belirtilmedi.sql sonrasi:
--   K1  eski "Professionals create conversations as professional" politikasi yok
--   K2  yeni ekleme politikasi: yalniz uyeler; kosulda uc parca (kendi kimligi,
--       profesyonel / ajans rolu, teklif topla alicisi)
--   K3  `conversations` ekleme politikasi sayisi 2 (musteri tarafi + yenisi);
--       musteri tarafi degismedi
--   K4  fn_guv11_teklif_topla_alicisi: SECURITY DEFINER + search_path, STABLE;
--       acik talep (`active`) ve yanitlanmamis alici (`sent` / `viewed`) arar;
--       uyeler cagirir, girissiz ve PUBLIC cagiramaz
--   K5  events.venue_status bos kalabilir, varsayilani yok
--   K6  create_event_from_spec bos mekani 'searching'e cevirmiyor; yetkileri ayni
--   K7  events uzerindeki updated_at tetikleyicisi ACIK (geri doldurma sonrasi)
--   K8  geri doldurma tamam: surumunde mekan durumu olmayip 'searching' kalan yok
--   K9  BILGI: mekan durumu bos (belirtilmedi) etkinlik
--   K10 BILGI: "mekan araniyor" etkinlik
--   K11 BILGI: surumu olmayan "mekan araniyor" etkinlik (dokunulmadi)
-- K1-K8 ESIT olmali. Davranis testi: asama44b (YALNIZ dal).
-- =============================================================================

WITH pol AS (
  SELECT po.*,
         pg_get_expr(po.polqual, po.polrelid) AS kullan,
         pg_get_expr(po.polwithcheck, po.polrelid) AS kosul
    FROM pg_policy po
   WHERE po.polrelid = to_regclass('public.conversations')
),
fa AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.fn_guv11_teklif_topla_alicisi(uuid)')
),
fe AS (
  SELECT p.* FROM pg_proc p
   WHERE p.oid = to_regprocedure('public.create_event_from_spec(uuid)')
),
k AS (
  SELECT 'K1 eski profesyonel ekleme politikasi yok' AS kontrol,
         (SELECT count(*) FROM pol
           WHERE pol.polname = 'Professionals create conversations as professional') AS deger,
         0::bigint AS beklenen
  UNION ALL
  SELECT 'K2 yeni politika: uye + kendi kimligi + rol + teklif topla alicisi',
         (SELECT count(*) FROM pol
           WHERE pol.polname = 'conversations_insert_teklif_topla_alicisi'
             AND pol.polcmd = 'a'
             AND pol.polroles = ARRAY['authenticated'::regrole::oid]
             AND pol.kosul LIKE '%auth.uid() = professional_id%'
             AND pol.kosul LIKE '%is_professional_or_agency(auth.uid())%'
             AND pol.kosul LIKE '%fn_guv11_teklif_topla_alicisi(customer_id)%'), 1
  UNION ALL
  SELECT 'K3 ekleme politikasi 2; musteri tarafi degismedi',
         (SELECT count(*) FROM pol WHERE pol.polcmd IN ('a', '*'))
         + (SELECT count(*) FROM pol
             WHERE pol.polname = 'conversations_insert_customer' AND pol.polcmd = 'a'
               AND pol.kosul LIKE '%auth.uid() = customer_id%'
               AND pol.kosul LIKE '%has_business_role(customer_id%') * 10, 12
  UNION ALL
  SELECT 'K4 alici fonksiyonu: definer, search_path, stable, yalniz uyeler',
         (SELECT count(*) FROM fa
           WHERE fa.prosecdef
             AND fa.provolatile = 's'
             AND EXISTS (SELECT 1 FROM unnest(fa.proconfig) c WHERE c LIKE 'search_path=%')
             AND fa.prosrc LIKE '%r.professional_id = auth.uid()%'
             AND fa.prosrc LIKE '%q.customer_id = p_musteri%'
             AND fa.prosrc LIKE '%q.status = ''active''%'
             AND fa.prosrc LIKE '%r.status IN (''sent'', ''viewed'')%'
             AND has_function_privilege('authenticated', fa.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fa.oid, 'EXECUTE')
             AND NOT EXISTS (SELECT 1 FROM aclexplode(COALESCE(fa.proacl, acldefault('f', fa.proowner))) a
                              WHERE a.grantee = 0 AND a.privilege_type = 'EXECUTE')), 1
  UNION ALL
  SELECT 'K5 venue_status bos kalabilir, varsayilan yok',
         (SELECT count(*) FROM information_schema.columns c
           WHERE c.table_schema = 'public' AND c.table_name = 'events'
             AND c.column_name = 'venue_status'
             AND c.is_nullable = 'YES' AND c.column_default IS NULL), 1
  UNION ALL
  SELECT 'K6 onay fonksiyonu bos mekani cevirmiyor; yetkiler ayni',
         (SELECT count(*) FROM fe
           WHERE fe.prosecdef
             AND fe.prosrc NOT LIKE '%''searching''%'
             AND fe.prosrc LIKE '%NULLIF(spec->>''venue_status'', '''')::public.event_venue_status,%'
             AND has_function_privilege('authenticated', fe.oid, 'EXECUTE')
             AND NOT has_function_privilege('anon', fe.oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K7 events updated_at tetikleyicisi acik',
         (SELECT count(*) FROM pg_trigger tg
           WHERE tg.tgrelid = to_regclass('public.events')
             AND tg.tgname = 'on_events_updated' AND tg.tgenabled = 'O'), 1
  UNION ALL
  SELECT 'K8 geri doldurma tamam (surumde yok ama araniyor)',
         (SELECT count(*) FROM public.events e
            JOIN public.event_spec_versions v ON v.id = e.spec_version_id
           WHERE e.venue_status = 'searching'
             AND NULLIF(v.spec_jsonb->>'venue_status', '') IS NULL), 0
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K9 BILGI: mekan belirtilmemis etkinlik', count(*), count(*), 'BILGI'
  FROM public.events WHERE venue_status IS NULL
UNION ALL
SELECT 'K10 BILGI: mekan araniyor etkinlik', count(*), count(*), 'BILGI'
  FROM public.events WHERE venue_status = 'searching'
UNION ALL
SELECT 'K11 BILGI: surumsuz mekan araniyor etkinlik', count(*), count(*), 'BILGI'
  FROM public.events WHERE venue_status = 'searching' AND spec_version_id IS NULL;
