-- =============================================================================
-- ASAMA 39 - Duzeltme 32-E kontrolu (YAPI, salt okuma) - dal ve uretim
--
-- Migration 20261203110000_duzeltme_32e_teklif_dosyasi_sohbet_durumu.sql ve
-- 20261203120000_duzeltme_32e_etkinlik_talep_numarasi.sql sonrasi:
--   K1  proposals.source_request_no var: bos gecilebilir tamsayi + >= 1 kisiti
--   K2  uyeler bu kolonu dogrudan guncelleyemez (0 satir beklenir)
--   K3  sohbete bagli olup talep numarasi bos kalan teklif yok (0)
--   K4  conversation_proposal_state: SECURITY DEFINER + search_path, STABLE;
--       girissize kapali, uyelere acik; sohbeti okuma kuralini soruyor
--   K5  get_contact_info: girissize kapali; iki kol da var (sohbete bagli
--       rezervasyon + sohbete bagli teklif dosyasinin rezervasyonu)
--   K6  fn_duz12_talep_yanitlandi: teklif dosyasini da sayiyor, kapatilani
--       saymiyor; girissize kapali
--   K7  proposal_link_conversation talep numarasini yaziyor (etkinlikten
--       aciliyorsa etkinliginkini)
--   K8  booking_from_proposal bu pakette degismedi (rezervasyona sohbet yazmaz)
--   K9  events.source_request_no var: bos gecilebilir tamsayi + >= 1 kisiti
--   K10 etkinlik korumasi talep numarasini da kapsiyor (uyeler yazamaz)
--   K11 event_link_conversation talep numarasini yaziyor, yeniden baglamada
--       koruyor
--   K12 sohbete bagli olup talep numarasi bos kalan etkinlik yok (0)
--   K13 BILGI: talep numarasi tasiyan teklif dosyasi
--   K14 BILGI: sohbete bagli teklif dosyasindan dogan acik rezervasyon
--   K15 BILGI: talep numarasi tasiyan etkinlik
-- K1-K12 ESIT olmali. Davranis testi: asama39b (YALNIZ dal).
-- =============================================================================

WITH k AS (
  SELECT 'K1 talep numarasi kolonu (bos gecilebilir, >= 1)' AS kontrol,
         (SELECT count(*)
            FROM pg_attribute a
           WHERE a.attrelid = 'public.proposals'::regclass
             AND a.attname = 'source_request_no' AND NOT a.attisdropped
             AND NOT a.attnotnull AND a.atttypid = 'integer'::regtype
             AND EXISTS (SELECT 1 FROM pg_constraint c
                          WHERE c.conrelid = a.attrelid AND c.contype = 'c'
                            AND c.conname = 'proposals_source_request_no_check')) AS deger,
         1::bigint AS beklenen
  UNION ALL
  SELECT 'K2 uyeler talep numarasini guncelleyemez',
         (SELECT count(*) FROM (VALUES ('anon'), ('authenticated')) r(rol)
           WHERE has_column_privilege(r.rol, 'public.proposals', 'source_request_no', 'UPDATE')), 0
  UNION ALL
  SELECT 'K3 bagli teklifte talep numarasi bos degil',
         (SELECT count(*) FROM public.proposals
           WHERE source_conversation_id IS NOT NULL AND source_request_no IS NULL), 0
  UNION ALL
  SELECT 'K4 sohbet teklif ozeti (definer, stable, yetki)',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.conversation_proposal_state(uuid)')
             AND p.prosecdef AND p.provolatile = 's'
             AND p.proconfig::text LIKE '%search_path=public%'
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
             AND p.prosrc LIKE '%is_assignee%' AND p.prosrc LIKE '%is_business_member%'
             AND p.prosrc LIKE '%sent_at IS NOT NULL%'), 1
  UNION ALL
  SELECT 'K5 iletisim: iki kol, girissize kapali',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.get_contact_info(uuid)')
             AND p.prosecdef AND p.proconfig::text LIKE '%search_path=public%'
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
             AND p.prosrc LIKE '%c.id = b.conversation_id%'
             AND p.prosrc LIKE '%c.id = pr.source_conversation_id%'
             AND p.prosrc LIKE '%b.customer_id = c.customer_id%'), 1
  UNION ALL
  SELECT 'K6 talep yaniti: teklif dosyasi sayilir, kapatilan sayilmaz',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.fn_duz12_talep_yanitlandi(uuid)')
             AND p.prosecdef AND p.proconfig::text LIKE '%search_path=public%'
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND p.prosrc LIKE '%pr.source_request_no = c.request_count%'
             AND p.prosrc LIKE '%pr.status <> ''declined''%'
             AND p.prosrc LIKE '%q.status <> ''withdrawn''%'), 1
  UNION ALL
  SELECT 'K7 baglama talep numarasini yazar',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.proposal_link_conversation(uuid, uuid)')
             AND p.prosecdef
             AND p.prosrc LIKE '%source_request_no = v_talep_no%'
             AND p.prosrc LIKE '%ev.source_conversation_id = c.id%'
             AND p.prosrc LIKE '%source_request_no = NULL%'
             AND p.prosrc LIKE '%assert_org_permission%'), 1
  UNION ALL
  SELECT 'K8 booking_from_proposal degismedi',
         (SELECT count(*) FROM pg_proc p
           WHERE p.pronamespace = 'public'::regnamespace AND p.proname = 'booking_from_proposal'
             AND p.prosrc NOT LIKE '%conversation_id%'), 1
  UNION ALL
  SELECT 'K9 etkinlikte talep numarasi kolonu (bos gecilebilir, >= 1)',
         (SELECT count(*)
            FROM pg_attribute a
           WHERE a.attrelid = 'public.events'::regclass
             AND a.attname = 'source_request_no' AND NOT a.attisdropped
             AND NOT a.attnotnull AND a.atttypid = 'integer'::regtype
             AND EXISTS (SELECT 1 FROM pg_constraint c
                          WHERE c.conrelid = a.attrelid AND c.contype = 'c'
                            AND c.conname = 'events_source_request_no_check')), 1
  UNION ALL
  SELECT 'K10 etkinlik korumasi talep numarasini kapsar',
         (SELECT count(*) FROM pg_trigger t
            JOIN pg_proc p ON p.oid = t.tgfoid
           WHERE t.tgrelid = 'public.events'::regclass
             AND t.tgname = 'trg_duz32_etkinlik_kaynak_korumasi' AND NOT t.tgisinternal
             AND t.tgenabled = 'O'
             AND pg_get_triggerdef(t.oid) LIKE '%BEFORE INSERT OR UPDATE ON public.events FOR EACH ROW%'
             AND NOT p.prosecdef
             AND p.prosrc LIKE '%current_user NOT IN (''anon'', ''authenticated'')%'
             AND p.prosrc LIKE '%NEW.source_request_no IS DISTINCT FROM OLD.source_request_no%'
             AND p.prosrc LIKE '%NEW.source_request_no IS NOT NULL%'
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND NOT has_function_privilege('authenticated', p.oid, 'EXECUTE')), 1
  UNION ALL
  SELECT 'K11 etkinlik baglama talep numarasini yazar, yeniden baglamada korur',
         (SELECT count(*) FROM pg_proc p
           WHERE p.oid = to_regprocedure('public.event_link_conversation(uuid, uuid)')
             AND p.prosecdef
             AND NOT has_function_privilege('anon', p.oid, 'EXECUTE')
             AND has_function_privilege('authenticated', p.oid, 'EXECUTE')
             AND p.prosrc LIKE '%source_request_no = COALESCE(e.source_request_no, c.talep_no)%'
             AND p.prosrc LIKE '%assert_org_permission%'), 1
  UNION ALL
  SELECT 'K12 bagli etkinlikte talep numarasi bos degil',
         (SELECT count(*) FROM public.events
           WHERE source_conversation_id IS NOT NULL AND source_request_no IS NULL), 0
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K13 BILGI: talep numarasi tasiyan teklif dosyasi', count(*), count(*), 'BILGI'
  FROM public.proposals WHERE source_request_no IS NOT NULL
UNION ALL
SELECT 'K14 BILGI: sohbete bagli teklif dosyasinin acik rezervasyonu', count(*), count(*), 'BILGI'
  FROM public.bookings b
  JOIN public.proposal_versions pv ON pv.id = b.proposal_version_id
  JOIN public.proposals pr ON pr.id = pv.proposal_id
 WHERE pr.source_conversation_id IS NOT NULL AND b.status IN ('confirmed', 'completed')
UNION ALL
SELECT 'K15 BILGI: talep numarasi tasiyan etkinlik', count(*), count(*), 'BILGI'
  FROM public.events WHERE source_request_no IS NOT NULL;
