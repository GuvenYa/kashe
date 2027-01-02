-- =============================================================================
-- ASAMA 54 - Teklif ucreti Asama B (bakiye ve defter) KONTROL - dal ve uretim
--
-- Salt okuma; hicbir sey yazmaz. Goc
-- 20270102100000_teklif_ucreti_asama_b_bakiye.sql uygulandiktan sonra calisir.
--   K01 iki yeni tabloda RLS acik
--   K02 iki tabloda yalniz SELECT politikasi (yazma politikasi yok)
--   K03 girissiz (anon) icin tablo yetkisi yok
--   K04 uyeler icin yalniz SELECT yetkisi
--   K05 ayar tablosunda iki yeni sutun
--   K06 ucret kaydi durum kisiti alti durumu kapsar
--   K07 ucret kaydinda alti yeni sutun
--   K08 alti tutarlilik kisiti kurulu
--   K09 bes tetikleyici kurulu ve acik
--   K10 ic fonksiyonlari uyeler ve girissiz calistiramaz
--   K11 alti RPC: uyeler calistirir, girissiz calistiramaz
--   K12 taramayi yalniz servis rolu calistirir
--   K13 SECURITY DEFINER fonksiyonlarin hepsinde search_path = public
--   K14 defterde uc tekillik indeksi
--   K15 her cuzdan, defter degisimlerinin toplamina esit
--   K16 defter zinciri kopuk degil
--   K17 cuzdandaki ayrilan tutar, ayrilmis ucretlerin toplamina esit
--   K18 kesilmis her ucretin tam bir kesim satiri; cift kesim / iade yok
--   K19 para hareketi olan ucretlerin saglayicisinda cuzdan var
--   K20 - K25 BILGI
-- K01 - K19 ESIT olmali.
-- =============================================================================
WITH tablo(ad) AS (
  VALUES ('provider_wallets'), ('wallet_ledger')
),
ic AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('fn_tu_defter_degismez', 'fn_tu_defter_yaz', 'fn_tu_kullanilabilir', 'fn_tu_cuzdan_ozeti',
                       'fn_tu_ayir', 'fn_tu_is_acik', 'fn_tu_teklifin_kaydi', 'fn_tu_kes', 'fn_tu_serbest',
                       'fn_tu_iade', 'fn_tu_yeniden_ayir', 'fn_tu_teklif_durum', 'fn_tu_ucret_silinirken',
                       'fn_tu_cuzdan_silinirken', 'teklif_ucreti_serbest_tara')
),
rpc AS (
  SELECT p.oid, p.proname, p.prosecdef, p.proconfig
    FROM pg_proc p
   WHERE p.pronamespace = 'public'::regnamespace
     AND p.proname IN ('bakiyem', 'bakiye_yukle', 'bakiye_cek', 'bakiye_duzelt',
                       'teklif_ucreti_iade', 'teklif_talebi_iade')
),
zincir AS (
  SELECT l.*,
         lag(l.paid_after, 1, 0::numeric) OVER x AS op, lag(l.gift_after, 1, 0::numeric) OVER x AS og,
         lag(l.held_paid_after, 1, 0::numeric) OVER x AS ohp, lag(l.held_gift_after, 1, 0::numeric) OVER x AS ohg
    FROM public.wallet_ledger l
  WINDOW x AS (PARTITION BY l.provider_id ORDER BY l.id)
),
k(kontrol, deger, beklenen) AS (
  SELECT 'K01 iki tabloda RLS acik',
         (SELECT count(*)::text FROM pg_class c JOIN tablo t ON c.oid = ('public.' || t.ad)::regclass
           WHERE c.relrowsecurity), '2'
  UNION ALL
  SELECT 'K02 politikalar: toplam | SELECT disi',
         (SELECT count(*)::text || ' | ' || count(*) FILTER (WHERE pp.cmd <> 'SELECT')::text
            FROM pg_policies pp JOIN tablo t ON t.ad = pp.tablename WHERE pp.schemaname = 'public'), '2 | 0'
  UNION ALL
  SELECT 'K03 girissiz tablo yetkisi',
         (SELECT count(*)::text FROM information_schema.role_table_grants g JOIN tablo t ON t.ad = g.table_name
           WHERE g.table_schema = 'public' AND g.grantee IN ('anon', 'PUBLIC')), '0'
  UNION ALL
  SELECT 'K04 uye tablo yetkisi: SELECT | diger',
         (SELECT count(*) FILTER (WHERE g.privilege_type = 'SELECT')::text || ' | '
                 || count(*) FILTER (WHERE g.privilege_type <> 'SELECT')::text
            FROM information_schema.role_table_grants g JOIN tablo t ON t.ad = g.table_name
           WHERE g.table_schema = 'public' AND g.grantee = 'authenticated'), '2 | 0'
  UNION ALL
  SELECT 'K05 ayar: yeni sutun sayisi',
         (SELECT count(*)::text FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'offer_fee_settings'
             AND column_name IN ('charging_enabled', 'min_topup')), '2'
  UNION ALL
  SELECT 'K06 ucret kaydi durum kisitinin kapsadigi durum sayisi',
         (SELECT count(*)::text
            FROM pg_constraint c
            CROSS JOIN unnest(ARRAY['golge', 'ucretsiz', 'ayrildi', 'kesildi', 'serbest', 'iade']) d
           WHERE c.conrelid = 'public.offer_fees'::regclass AND c.conname = 'offer_fees_status_check'
             AND pg_get_constraintdef(c.oid) LIKE '%''' || d || '''%'), '6'
  UNION ALL
  SELECT 'K07 ucret kaydi: yeni sutun sayisi',
         (SELECT count(*)::text FROM information_schema.columns
           WHERE table_schema = 'public' AND table_name = 'offer_fees'
             AND column_name IN ('paid_part', 'gift_part', 'held_at', 'captured_at', 'released_at', 'refunded_at')), '6'
  UNION ALL
  SELECT 'K08 tutarlilik kisitlari',
         (SELECT string_agg(c.conname, ',' ORDER BY c.conname) FROM pg_constraint c
           WHERE c.contype = 'c'
             AND c.conname IN ('offer_fees_tahsilat_tutar', 'offer_fees_tahsilat_zaman',
                               'provider_wallets_ayrilan_odenmis', 'provider_wallets_ayrilan_hediye',
                               'wallet_ledger_bicim', 'wallet_ledger_sonrasi')),
         'offer_fees_tahsilat_tutar,offer_fees_tahsilat_zaman,provider_wallets_ayrilan_hediye,provider_wallets_ayrilan_odenmis,wallet_ledger_bicim,wallet_ledger_sonrasi'
  UNION ALL
  SELECT 'K09 tetikleyiciler (acik)',
         (SELECT string_agg(tg.tgname, ',' ORDER BY tg.tgname) FROM pg_trigger tg
           WHERE NOT tg.tgisinternal AND tg.tgenabled = 'O'
             AND tg.tgname IN ('trg_tu_teklif_durum', 'trg_tu_ucret_silinirken', 'trg_tu_cuzdan_silinirken',
                               'trg_tu_defter_degismez', 'trg_tu_defter_bosaltilamaz')),
         'trg_tu_cuzdan_silinirken,trg_tu_defter_bosaltilamaz,trg_tu_defter_degismez,trg_tu_teklif_durum,trg_tu_ucret_silinirken'
  UNION ALL
  SELECT 'K10 ic fonksiyon: sayi | uye ya da girissiz calistirabilen',
         (SELECT count(*)::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('authenticated', ic.oid, 'EXECUTE')
                                        OR has_function_privilege('anon', ic.oid, 'EXECUTE'))::text
            FROM ic), '15 | 0'
  UNION ALL
  SELECT 'K11 RPC: uye calistirir | girissiz calistirir',
         (SELECT count(*) FILTER (WHERE has_function_privilege('authenticated', rpc.oid, 'EXECUTE'))::text || ' | '
                 || count(*) FILTER (WHERE has_function_privilege('anon', rpc.oid, 'EXECUTE'))::text
            FROM rpc), '6 | 0'
  UNION ALL
  SELECT 'K12 tarama: servis rolu calistirir',
         has_function_privilege('service_role', 'public.teklif_ucreti_serbest_tara()', 'EXECUTE')::text, 'true'
  UNION ALL
  SELECT 'K13 SECURITY DEFINER ama search_path=public degil',
         (SELECT count(*)::text FROM (SELECT * FROM ic UNION ALL SELECT * FROM rpc) f
           WHERE f.prosecdef AND NOT COALESCE(f.proconfig @> ARRAY['search_path=public'], false)), '0'
  UNION ALL
  SELECT 'K14 defter tekillik indeksleri',
         (SELECT count(*)::text FROM pg_indexes
           WHERE schemaname = 'public' AND tablename = 'wallet_ledger' AND indexdef LIKE 'CREATE UNIQUE INDEX%'
             AND indexname IN ('wallet_ledger_yukleme_ref_uq', 'wallet_ledger_kesim_uq', 'wallet_ledger_iade_uq')), '3'
  UNION ALL
  SELECT 'K15 defter toplamina esit olmayan cuzdan',
         (SELECT count(*)::text FROM public.provider_wallets w
            LEFT JOIN (SELECT l.provider_id, sum(l.paid_delta) p, sum(l.gift_delta) g,
                              sum(l.held_paid_delta) hp, sum(l.held_gift_delta) hg
                         FROM public.wallet_ledger l GROUP BY 1) d ON d.provider_id = w.provider_id
           WHERE (w.paid_balance, w.gift_balance, w.held_paid, w.held_gift)
                 IS DISTINCT FROM (COALESCE(d.p, 0), COALESCE(d.g, 0), COALESCE(d.hp, 0), COALESCE(d.hg, 0))), '0'
  UNION ALL
  SELECT 'K16 zinciri kopuk defter satiri',
         (SELECT count(*)::text FROM zincir z
           WHERE EXISTS (SELECT 1 FROM public.provider_wallets w WHERE w.provider_id = z.provider_id)
             AND (z.paid_after, z.gift_after, z.held_paid_after, z.held_gift_after)
                 IS DISTINCT FROM (z.op + z.paid_delta, z.og + z.gift_delta,
                                   z.ohp + z.held_paid_delta, z.ohg + z.held_gift_delta)), '0'
  UNION ALL
  SELECT 'K17 ayrilani ayrilmis ucretlere esit olmayan cuzdan',
         (SELECT count(*)::text FROM public.provider_wallets w
            LEFT JOIN (SELECT f.provider_id, sum(f.paid_part) p, sum(f.gift_part) g
                         FROM public.offer_fees f WHERE f.status = 'ayrildi' GROUP BY 1) a
                   ON a.provider_id = w.provider_id
           WHERE (w.held_paid, w.held_gift) IS DISTINCT FROM (COALESCE(a.p, 0), COALESCE(a.g, 0))), '0'
  UNION ALL
  SELECT 'K18 kesim satiri tam bir olmayan kesilmis ucret | cift kesim ya da iade',
         (SELECT count(*)::text FROM public.offer_fees f
           WHERE f.status = 'kesildi'
             AND (SELECT count(*) FROM public.wallet_ledger l
                   WHERE l.offer_fee_id = f.id AND l.entry_type = 'kesim') <> 1)
         || ' | ' ||
         (SELECT count(*)::text FROM (SELECT 1 FROM public.wallet_ledger l
                                       WHERE l.entry_type IN ('kesim', 'iade') AND l.offer_fee_id IS NOT NULL
                                       GROUP BY l.offer_fee_id, l.entry_type HAVING count(*) > 1) x), '0 | 0'
  UNION ALL
  SELECT 'K19 para hareketi olan ama saglayicisinin cuzdani olmayan ucret',
         (SELECT count(*)::text FROM public.offer_fees f
           WHERE f.status IN ('ayrildi', 'kesildi', 'serbest', 'iade')
             AND NOT EXISTS (SELECT 1 FROM public.provider_wallets w WHERE w.provider_id = f.provider_id)), '0'
)
SELECT kontrol, deger, beklenen,
       CASE WHEN deger = beklenen THEN 'ESIT' ELSE 'FARKLI' END AS sonuc
  FROM k
UNION ALL
SELECT 'K20 BILGI: tahsilat acik mi (canliya cikista false olmali)', s.charging_enabled::text,
       s.charging_enabled::text, 'BILGI' FROM public.offer_fee_settings s
UNION ALL
SELECT 'K21 BILGI: en az yukleme (TL)', s.min_topup::text, s.min_topup::text, 'BILGI'
  FROM public.offer_fee_settings s
UNION ALL
SELECT 'K22 BILGI: cuzdan | odenmis | hediye | ayrilan', x.v, x.v, 'BILGI'
  FROM (SELECT count(*)::text || ' | ' || COALESCE(sum(w.paid_balance), 0)::text || ' | '
               || COALESCE(sum(w.gift_balance), 0)::text || ' | '
               || COALESCE(sum(w.held_paid + w.held_gift), 0)::text AS v
          FROM public.provider_wallets w) x
UNION ALL
SELECT 'K23 BILGI: defter satiri sayisi', count(*)::text, count(*)::text, 'BILGI' FROM public.wallet_ledger
UNION ALL
SELECT 'K24 BILGI: acik teklifi kalmamis ayirma (tarama birakir; 0 beklenir)', count(*)::text, count(*)::text, 'BILGI'
  FROM public.offer_fees f
 WHERE f.status = 'ayrildi'
   AND NOT EXISTS (SELECT 1 FROM public.quotes q
                    WHERE q.conversation_id = f.conversation_id AND q.request_no = f.request_no
                      AND q.status = 'pending' AND q.expires_at > now())
UNION ALL
SELECT 'K25 BILGI: zamanlanmis tarama kurulu mu (pg_cron)', x.v, x.v, 'BILGI'
  FROM (SELECT CASE WHEN to_regclass('cron.job') IS NULL THEN 'pg_cron yok'
                    ELSE (xpath('/row/c/text()', query_to_xml(
                           'SELECT count(*) AS c FROM cron.job WHERE jobname = ''teklif-ucreti-serbest-daily''',
                           false, true, '')))[1]::text END AS v) x
 ORDER BY 1;
