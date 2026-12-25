-- =============================================================================
-- ASAMA 48b - Teklif ve fiyat gizliligi ROL MATRISI davranis testi
-- YALNIZ DAL (Sahne verisi gerekir)
--
-- Tek islem, sonda ROLLBACK: hicbir sey kalici yazilmaz. URETIMDE
-- CALISTIRILMAZ (Sahne hesaplari yoksa ilk adimda durur).
-- Kimlik: istek basina `request.jwt.claims` + `SET LOCAL ROLE` (PostgREST gibi).
-- Matrisin kendisi: docs/envanter/54-teklif-gizliligi-rol-matrisi.md
--
-- Kurgu (hepsi Sahne kayitlari; yalniz RFP islem icinde kurulur)
--   S1 teklif talebi: talep ...0010, alici musteri ...040001, dort alici
--      saglayici. "sahip" ...010021 ve "rakip" ...010022 ayni talebi aldi ve
--      aliciyla ayri gorusmelerinde birer teklif verdi.
--   S2 kurum ekibi: Anadolu Ilac (kurum) ve yonetici uyesi.
--   S3 rezervasyon tutari: alicinin bir rezervasyonu.
--   S4 ajans teklif dosyasi: dosya ...0016, satici ajans ...020003, alici
--      Kaan Erol ...040002; dosyada bir gizli kalem var.
--   S5 RFP: kurum talebi, iki davetli ajans (Lumen ...020002 ve ...020003).
--   S6 fiyat kiyasi. S7 acik bilgi (liste fiyati). S8 yonetici ve ajans uye rolleri.
--   Bakanlar: alici, teklif sahibi, rakip saglayici, ilgisiz saglayici,
--   ilgisiz musteri, kurum uyesi, satici ajans uyeleri, rakip ajans, yonetici,
--   girissiz ziyaretci.
--
-- Sonuc tablosunda hepsi GECTI olmali (72 test).
-- =============================================================================

BEGIN;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.profiles WHERE id = '5a4e0000-0000-4000-8000-000000090001') THEN
    RAISE EXCEPTION 'Sahne verisi yok - bu test yalniz dalda calisir';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.quote_requests WHERE id = '5a4e0030-0000-4000-8000-000000000010')
     OR NOT EXISTS (SELECT 1 FROM public.proposals WHERE id = '5a4e0003-0000-4000-8000-000000000016') THEN
    RAISE EXCEPTION 'Sahne kurgusu eksik (talep ...0010 ya da teklif dosyasi ...0016 yok)';
  END IF;
END $$;

CREATE TEMP TABLE sonuc (sira int, test text, beklenen text, gercek text) ON COMMIT DROP;
GRANT ALL ON sonuc TO anon, authenticated;
CREATE TEMP TABLE fx (ad text PRIMARY KEY, id uuid, metin text) ON COMMIT DROP;
GRANT ALL ON fx TO anon, authenticated;

CREATE FUNCTION pg_temp.kimlik(p uuid) RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  IF p IS NULL THEN
    EXECUTE 'RESET ROLE';
    PERFORM set_config('request.jwt.claims', '', true);
    PERFORM set_config('request.jwt.claim.sub', '', true);
  ELSE
    PERFORM set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
    PERFORM set_config('request.jwt.claim.sub', p::text, true);
    EXECUTE 'SET LOCAL ROLE authenticated';
  END IF;
END $f$;

CREATE FUNCTION pg_temp.anonim() RETURNS void LANGUAGE plpgsql AS $f$
BEGIN
  PERFORM set_config('request.jwt.claims', json_build_object('role', 'anon')::text, true);
  PERFORM set_config('request.jwt.claim.sub', '', true);
  EXECUTE 'SET LOCAL ROLE anon';
END $f$;

CREATE FUNCTION pg_temp.fx(p text) RETURNS uuid LANGUAGE sql AS $f$ SELECT id FROM fx WHERE ad = p $f$;

-- Bakan (NULL = girissiz) verilen komutu calistirir: 'OK' ya da SQLSTATE.
CREATE FUNCTION pg_temp.dene(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql;
    v := 'OK';
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Bakan (NULL = girissiz) verilen sayim sorgusunun sonucunu okur.
CREATE FUNCTION pg_temp.sayi(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql INTO v;
  EXCEPTION WHEN OTHERS THEN
    v := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN v;
END $f$;

-- Matris hucresi: sayim sorgusu satir donduruyorsa 'gorur'; sifir satir ya da
-- yetki hatasi (42501) 'goremez'; baska hata SQLSTATE olarak doner (test kalir).
CREATE FUNCTION pg_temp.gor(p_bakan uuid, p_sql text) RETURNS text LANGUAGE plpgsql AS $f$
DECLARE
  v bigint; s text;
BEGIN
  IF p_bakan IS NULL THEN PERFORM pg_temp.anonim(); ELSE PERFORM pg_temp.kimlik(p_bakan); END IF;
  BEGIN
    EXECUTE p_sql INTO v;
    s := CASE WHEN v > 0 THEN 'gorur' ELSE 'goremez' END;
  EXCEPTION WHEN insufficient_privilege THEN
    s := 'goremez';
  WHEN OTHERS THEN
    s := SQLSTATE;
  END;
  PERFORM pg_temp.kimlik(NULL);
  RETURN s;
END $f$;

-- ================================================================ KURGU
DO $$
DECLARE
  v_e uuid; v_rfp uuid; v_tur text; v text;
BEGIN
  INSERT INTO fx VALUES
    ('talep',         '5a4e0030-0000-4000-8000-000000000010', NULL),
    ('alici',         '5a4e0000-0000-4000-8000-000000040001', NULL),
    ('sahip',         '5a4e0000-0000-4000-8000-000000010021', NULL),
    ('rakip',         '5a4e0000-0000-4000-8000-000000010022', NULL),
    ('ilgisiz_musteri', '5a4e0000-0000-4000-8000-000000040002', NULL),
    ('kurum',         '5a4e0000-0000-4000-8000-000000030003', NULL),
    ('kurum_uyesi',   '5a4e0000-0000-4000-8000-000000031003', NULL),
    ('dosya',         '5a4e0003-0000-4000-8000-000000000016', NULL),
    ('surum',         '5a4e0004-0000-4000-8000-000000000016', NULL),
    ('dosya_alici',   '5a4e0000-0000-4000-8000-000000040002', NULL),
    ('satici_sahip',  '5a4e0000-0000-4000-8000-000000020003', NULL),
    ('satici_satis',  '5a4e0000-0000-4000-8000-000000010047', NULL),
    ('satici_izleyici', '5a4e0000-0000-4000-8000-000000010087', NULL),
    ('rakip_ajans',   '5a4e0000-0000-4000-8000-000000020002', NULL),
    ('admin',         '5a4e0000-0000-4000-8000-000000090001', NULL);
  INSERT INTO fx SELECT 'kurum_org', o.id, NULL FROM public.organizations o WHERE o.legacy_profile_id = pg_temp.fx('kurum');
  INSERT INTO fx SELECT 'satici_org', p.seller_organization_id, NULL FROM public.proposals p WHERE p.id = pg_temp.fx('dosya');

  -- sahibin ve rakibin aliciyla ayri gorusmeleri (her birinde bir teklif var)
  INSERT INTO fx SELECT 'gorusme_sahip', c.id, NULL FROM public.conversations c
   WHERE c.customer_id = pg_temp.fx('alici') AND c.professional_id = pg_temp.fx('sahip')
     AND EXISTS (SELECT 1 FROM public.quotes q WHERE q.conversation_id = c.id) ORDER BY c.id LIMIT 1;
  INSERT INTO fx SELECT 'gorusme_rakip', c.id, NULL FROM public.conversations c
   WHERE c.customer_id = pg_temp.fx('alici') AND c.professional_id = pg_temp.fx('rakip')
     AND EXISTS (SELECT 1 FROM public.quotes q WHERE q.conversation_id = c.id) ORDER BY c.id LIMIT 1;

  -- ilgisiz saglayici: talebi almamis, alicilarla gorusmesi ve rezervasyonu
  -- olmayan, hicbir kurulusa uye olmayan yayindaki bir profesyonel
  INSERT INTO fx SELECT 'ilgisiz', p.id, NULL FROM public.profiles p
   WHERE p.role = 'professional' AND p.is_published
     AND NOT EXISTS (SELECT 1 FROM public.quote_request_recipients r WHERE r.professional_id = p.id AND r.request_id = pg_temp.fx('talep'))
     AND NOT EXISTS (SELECT 1 FROM public.conversations c WHERE c.professional_id = p.id
                        AND c.customer_id IN (pg_temp.fx('alici'), pg_temp.fx('kurum'), pg_temp.fx('dosya_alici')))
     AND NOT EXISTS (SELECT 1 FROM public.bookings b WHERE b.professional_id = p.id AND b.customer_id = pg_temp.fx('alici'))
     AND NOT EXISTS (SELECT 1 FROM public.organization_memberships m WHERE m.user_id = p.id AND m.status = 'active')
   ORDER BY p.id LIMIT 1;

  -- kurumun teklifli bir gorusmesi (sahip ve rakip disinda bir saglayiciyla)
  INSERT INTO fx SELECT 'gorusme_kurum', c.id, NULL FROM public.conversations c
   WHERE c.customer_id = pg_temp.fx('kurum')
     AND c.professional_id NOT IN (pg_temp.fx('sahip'), pg_temp.fx('rakip'))
     AND EXISTS (SELECT 1 FROM public.quotes q WHERE q.conversation_id = c.id) ORDER BY c.id LIMIT 1;

  -- alicinin bir rezervasyonu ve isi alan saglayici
  INSERT INTO fx SELECT 'rezervasyon', b.id, NULL FROM public.bookings b
   WHERE b.customer_id = pg_temp.fx('alici') AND b.professional_id IS NOT NULL ORDER BY b.id LIMIT 1;
  INSERT INTO fx SELECT 'rez_saglayici', b.professional_id, NULL FROM public.bookings b WHERE b.id = pg_temp.fx('rezervasyon');

  IF (SELECT count(*) FROM fx WHERE id IS NOT NULL) <> 23 THEN
    RAISE EXCEPTION 'kurgu eksik: % / 23 kayit bulundu', (SELECT count(*) FROM fx WHERE id IS NOT NULL);
  END IF;

  -- RFP: kurum uyesi acar, iki ajansi davet eder, gonderir
  SELECT e.event_type INTO v_tur FROM public.events e ORDER BY e.created_at LIMIT 1;
  INSERT INTO public.events (owner_user_id, organization_id, event_type, title)
  VALUES (pg_temp.fx('kurum'), pg_temp.fx('kurum_org'), v_tur, 'Asama 48b kurum etkinligi') RETURNING id INTO v_e;
  PERFORM pg_temp.kimlik(pg_temp.fx('kurum_uyesi'));
  BEGIN
    v_rfp := public.rfp_create(pg_temp.fx('kurum_org'), v_e, 'Asama 48b test talebi', NULL, now() + interval '14 days');
  EXCEPTION WHEN OTHERS THEN
    PERFORM pg_temp.kimlik(NULL);
    RAISE EXCEPTION 'RFP kurulamadi: %', SQLERRM;
  END;
  PERFORM pg_temp.kimlik(NULL);
  INSERT INTO fx VALUES ('rfp', v_rfp, NULL);
  INSERT INTO public.rfp_items (rfp_id, role_id, quantity, budget_hint_min, budget_hint_max)
  VALUES (v_rfp, (SELECT id FROM public.service_roles ORDER BY id LIMIT 1), 1, 10000, 20000);
  v := pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_invite(%L, %L)', v_rfp, pg_temp.fx('rakip_ajans')));
  IF v <> 'OK' THEN RAISE EXCEPTION 'RFP daveti (Lumen) basarisiz: %', v; END IF;
  v := pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_invite(%L, %L)', v_rfp, pg_temp.fx('satici_sahip')));
  IF v <> 'OK' THEN RAISE EXCEPTION 'RFP daveti (ikinci ajans) basarisiz: %', v; END IF;
  v := pg_temp.dene(pg_temp.fx('kurum_uyesi'), format('SELECT public.rfp_send(%L)', v_rfp));
  IF v <> 'OK' THEN RAISE EXCEPTION 'RFP gonderimi basarisiz: %', v; END IF;
END $$;

-- ================================================ S1 TEKLIF TALEBI VE ALICI LISTESI
DO $$
DECLARE
  q_talep text := format('SELECT count(*) FROM public.quote_requests WHERE id = %L', pg_temp.fx('talep'));
  q_liste text := format('SELECT count(*) FROM public.quote_request_recipients WHERE request_id = %L', pg_temp.fx('talep'));
  q_rakip_satiri text := format('SELECT count(*) FROM public.quote_request_recipients WHERE request_id = %L AND professional_id = %L', pg_temp.fx('talep'), pg_temp.fx('rakip'));
BEGIN
  INSERT INTO sonuc VALUES
    (1,  'talep: alici',                              'gorur',   pg_temp.gor(pg_temp.fx('alici'), q_talep)),
    (2,  'talep: teklif sahibi (kendisine gonderildi)', 'gorur', pg_temp.gor(pg_temp.fx('sahip'), q_talep)),
    (3,  'talep: rakip saglayici (kendisine gonderildi)', 'gorur', pg_temp.gor(pg_temp.fx('rakip'), q_talep)),
    (4,  'talep: ilgisiz saglayici',                  'goremez', pg_temp.gor(pg_temp.fx('ilgisiz'), q_talep)),
    (5,  'talep: ilgisiz musteri',                    'goremez', pg_temp.gor(pg_temp.fx('ilgisiz_musteri'), q_talep)),
    (6,  'talep: girissiz ziyaretci',                 'goremez', pg_temp.gor(NULL, q_talep)),
    (7,  'talep: yonetici',                           'gorur',   pg_temp.gor(pg_temp.fx('admin'), q_talep)),
    (8,  'alici listesi: alici dort saglayiciyi da gorur', '4',  pg_temp.sayi(pg_temp.fx('alici'), q_liste)),
    (9,  'alici listesi: teklif sahibi yalniz kendi satirini gorur', '1', pg_temp.sayi(pg_temp.fx('sahip'), q_liste)),
    (10, 'alici listesi: teklif sahibi rakibin satirini', 'goremez', pg_temp.gor(pg_temp.fx('sahip'), q_rakip_satiri)),
    (11, 'alici listesi: rakip yalniz kendi satirini gorur', '1', pg_temp.sayi(pg_temp.fx('rakip'), q_liste)),
    (12, 'alici listesi: ilgisiz saglayici',          'goremez', pg_temp.gor(pg_temp.fx('ilgisiz'), q_liste)),
    (13, 'alici listesi: girissiz ziyaretci',         'goremez', pg_temp.gor(NULL, q_liste)),
    (14, 'alici listesi: yonetici',                   '4',       pg_temp.sayi(pg_temp.fx('admin'), q_liste));
END $$;

-- ================================================ S1 SOHBET TEKLIFI, GORUSME, MESAJ
DO $$
DECLARE
  q_teklif text := format('SELECT count(*) FROM public.quotes WHERE conversation_id = %L', pg_temp.fx('gorusme_sahip'));
  q_teklif_rakip text := format('SELECT count(*) FROM public.quotes WHERE conversation_id = %L', pg_temp.fx('gorusme_rakip'));
  q_tutar text := format('SELECT count(*) FROM public.quotes WHERE conversation_id = %L AND total_amount IS NOT NULL', pg_temp.fx('gorusme_sahip'));
  q_gorusme text := format('SELECT count(*) FROM public.conversations WHERE id = %L', pg_temp.fx('gorusme_sahip'));
  q_mesaj text := format('SELECT count(*) FROM public.messages WHERE conversation_id = %L', pg_temp.fx('gorusme_sahip'));
BEGIN
  INSERT INTO sonuc VALUES
    (15, 'teklif: alici',                              'gorur',   pg_temp.gor(pg_temp.fx('alici'), q_teklif)),
    (16, 'teklif: teklif sahibi',                      'gorur',   pg_temp.gor(pg_temp.fx('sahip'), q_teklif)),
    (17, 'teklif: rakip saglayici sahibin teklifini',  'goremez', pg_temp.gor(pg_temp.fx('rakip'), q_teklif)),
    (18, 'teklif: rakip saglayici sahibin tutarini',   'goremez', pg_temp.gor(pg_temp.fx('rakip'), q_tutar)),
    (19, 'teklif: teklif sahibi rakibin teklifini',    'goremez', pg_temp.gor(pg_temp.fx('sahip'), q_teklif_rakip)),
    (20, 'teklif: ilgisiz saglayici',                  'goremez', pg_temp.gor(pg_temp.fx('ilgisiz'), q_teklif)),
    (21, 'teklif: ilgisiz musteri',                    'goremez', pg_temp.gor(pg_temp.fx('ilgisiz_musteri'), q_teklif)),
    (22, 'teklif: girissiz ziyaretci',                 'goremez', pg_temp.gor(NULL, q_teklif)),
    (23, 'teklif: yonetici (panelde teklif tutari yok)', 'goremez', pg_temp.gor(pg_temp.fx('admin'), q_teklif)),
    (24, 'gorusme: rakip saglayici',                   'goremez', pg_temp.gor(pg_temp.fx('rakip'), q_gorusme)),
    (25, 'gorusme: yonetici',                          'goremez', pg_temp.gor(pg_temp.fx('admin'), q_gorusme)),
    (26, 'kurgu: gorusmede mesaj var',                 'gorur',   pg_temp.gor(pg_temp.fx('alici'), q_mesaj)),
    (27, 'mesaj: rakip saglayici',                     'goremez', pg_temp.gor(pg_temp.fx('rakip'), q_mesaj)),
    (28, 'mesaj: girissiz ziyaretci',                  'goremez', pg_temp.gor(NULL, q_mesaj));
END $$;

-- ================================================ S2 KURUM EKIBI
DO $$
DECLARE
  q text := format('SELECT count(*) FROM public.quotes WHERE conversation_id = %L', pg_temp.fx('gorusme_kurum'));
BEGIN
  INSERT INTO sonuc VALUES
    (29, 'kurum teklifi: alici kurumun ekip uyesi',    'gorur',   pg_temp.gor(pg_temp.fx('kurum_uyesi'), q)),
    (30, 'kurum teklifi: gorusmede olmayan saglayici', 'goremez', pg_temp.gor(pg_temp.fx('sahip'), q)),
    (31, 'kurum teklifi: baska musteri',               'goremez', pg_temp.gor(pg_temp.fx('alici'), q));
END $$;

-- ================================================ S3 REZERVASYON TUTARI
DO $$
DECLARE
  q text := format('SELECT count(*) FROM public.bookings WHERE id = %L AND total_amount IS NOT NULL', pg_temp.fx('rezervasyon'));
BEGIN
  INSERT INTO sonuc VALUES
    (32, 'rezervasyon tutari: alici',                  'gorur',   pg_temp.gor(pg_temp.fx('alici'), q)),
    (33, 'rezervasyon tutari: isi alan saglayici',     'gorur',   pg_temp.gor(pg_temp.fx('rez_saglayici'), q)),
    (34, 'rezervasyon tutari: ilgisiz saglayici',      'goremez', pg_temp.gor(pg_temp.fx('ilgisiz'), q)),
    (35, 'rezervasyon tutari: ilgisiz musteri',        'goremez', pg_temp.gor(pg_temp.fx('ilgisiz_musteri'), q)),
    (36, 'rezervasyon tutari: girissiz ziyaretci',     'goremez', pg_temp.gor(NULL, q));
END $$;

-- ================================================ S4 AJANS TEKLIF DOSYASI
DO $$
DECLARE
  q_dosya text := format('SELECT count(*) FROM public.proposals WHERE id = %L', pg_temp.fx('dosya'));
  q_surum text := format('SELECT count(*) FROM public.proposal_versions WHERE id = %L AND total_amount IS NOT NULL', pg_temp.fx('surum'));
  q_kalem text := format('SELECT count(*) FROM public.proposal_items WHERE proposal_version_id = %L', pg_temp.fx('surum'));
  q_ic_tablo text := 'SELECT count(*) FROM internal.proposal_internal_items';
  q_ic_rpc text := format('SELECT public.internal_proposal_items_list(%L)', pg_temp.fx('surum'));
BEGIN
  INSERT INTO sonuc VALUES
    (37, 'teklif dosyasi: satici ajansin satis uyesi', 'gorur',   pg_temp.gor(pg_temp.fx('satici_satis'), q_dosya)),
    (38, 'teklif dosyasi: alici',                      'gorur',   pg_temp.gor(pg_temp.fx('dosya_alici'), q_dosya)),
    (39, 'teklif dosyasi: rakip ajans',                'goremez', pg_temp.gor(pg_temp.fx('rakip_ajans'), q_dosya)),
    (40, 'teklif dosyasi: ilgisiz musteri',            'goremez', pg_temp.gor(pg_temp.fx('alici'), q_dosya)),
    (41, 'teklif dosyasi: girissiz ziyaretci',         'goremez', pg_temp.gor(NULL, q_dosya)),
    (42, 'teklif dosyasi tutari: rakip ajans',         'goremez', pg_temp.gor(pg_temp.fx('rakip_ajans'), q_surum)),
    (43, 'teklif kalemleri: satici hepsini gorur',     '5',       pg_temp.sayi(pg_temp.fx('satici_satis'), q_kalem)),
    (44, 'teklif kalemleri: alici gizli kalemi goremez', '4',     pg_temp.sayi(pg_temp.fx('dosya_alici'), q_kalem)),
    (45, 'teklif kalemleri: rakip ajans',              'goremez', pg_temp.gor(pg_temp.fx('rakip_ajans'), q_kalem)),
    (46, 'ic maliyet tablosu: satici bile dogrudan okuyamaz', '42501', pg_temp.sayi(pg_temp.fx('satici_sahip'), q_ic_tablo)),
    (47, 'ic maliyet (yetkili yol): satici ajansin sahibi', 'OK', pg_temp.dene(pg_temp.fx('satici_sahip'), q_ic_rpc)),
    (48, 'ic maliyet (yetkili yol): alici',            '42501',   pg_temp.dene(pg_temp.fx('dosya_alici'), q_ic_rpc)),
    (49, 'ic maliyet (yetkili yol): rakip ajans',      '42501',   pg_temp.dene(pg_temp.fx('rakip_ajans'), q_ic_rpc)),
    (50, 'ic maliyet (yetkili yol): satici ajansin izleyici uyesi', '42501', pg_temp.dene(pg_temp.fx('satici_izleyici'), q_ic_rpc));
END $$;

-- ================================================ S5 RFP
DO $$
DECLARE
  q_davet text := format('SELECT count(*) FROM public.rfp_invites WHERE rfp_id = %L', pg_temp.fx('rfp'));
  q_diger text := format('SELECT count(*) FROM public.rfp_invites WHERE rfp_id = %L AND provider_id = %L', pg_temp.fx('rfp'), pg_temp.fx('satici_sahip'));
  q_kalem text := format('SELECT count(*) FROM public.rfp_items WHERE rfp_id = %L', pg_temp.fx('rfp'));
  q_ipucu text := format('SELECT max(budget_hint_max) FROM public.rfp_items WHERE rfp_id = %L', pg_temp.fx('rfp'));
BEGIN
  INSERT INTO sonuc VALUES
    (51, 'RFP davet listesi: alici kurumun uyesi ikisini de gorur', '2', pg_temp.sayi(pg_temp.fx('kurum_uyesi'), q_davet)),
    (52, 'RFP davet listesi: davetli ajans yalniz kendi davetini gorur', '1', pg_temp.sayi(pg_temp.fx('rakip_ajans'), q_davet)),
    (53, 'RFP davet listesi: davetli ajans diger davetliyi', 'goremez', pg_temp.gor(pg_temp.fx('rakip_ajans'), q_diger)),
    (54, 'RFP davet listesi: ilgisiz saglayici',       'goremez', pg_temp.gor(pg_temp.fx('ilgisiz'), q_davet)),
    (55, 'RFP kalemi: davetli ajans',                  'gorur',   pg_temp.gor(pg_temp.fx('rakip_ajans'), q_kalem)),
    (56, 'RFP butce ipucu: davetli ajans sutunu okuyamaz', '42501', pg_temp.sayi(pg_temp.fx('rakip_ajans'), q_ipucu));
END $$;

-- ================================================ S6 FIYAT KIYASI
DO $$
DECLARE
  q text := 'SELECT count(*) FROM public.price_benchmarks';
  q_ozet text := 'SELECT public.price_benchmarks_summary()';
BEGIN
  INSERT INTO sonuc VALUES
    (57, 'fiyat kiyasi tablosu: saglayici',            'goremez', pg_temp.gor(pg_temp.fx('sahip'), q)),
    (58, 'fiyat kiyasi tablosu: girissiz ziyaretci',   'goremez', pg_temp.gor(NULL, q)),
    (59, 'fiyat kiyasi tablosu: yonetici',             'gorur',   pg_temp.gor(pg_temp.fx('admin'), q)),
    (60, 'fiyat kiyasi ozeti: saglayici cagiramaz',    '42501',   pg_temp.dene(pg_temp.fx('sahip'), q_ozet)),
    (61, 'fiyat kiyasi: esigin altinda yayimlanan hucre yok', '0',
         (SELECT count(*)::text FROM public.price_benchmarks WHERE is_published AND sample_size < public.fn_faz9b_yayin_esigi()));
END $$;

-- ================================================ S7 ACIK BILGI
DO $$
BEGIN
  INSERT INTO sonuc VALUES
    (62, 'liste fiyati: girissiz ziyaretci yayindaki hizmetleri gorur (bilerek acik)', 'gorur',
         pg_temp.gor(NULL, 'SELECT count(*) FROM public.services'));
END $$;

-- ================================================ S8 YONETICI VE AJANS UYE ROLLERI
DO $$
DECLARE
  q_dosya text := format('SELECT count(*) FROM public.proposals WHERE id = %L', pg_temp.fx('dosya'));
  q_kalem text := format('SELECT count(*) FROM public.proposal_items WHERE proposal_version_id = %L', pg_temp.fx('surum'));
  q_ic_rpc text := format('SELECT public.internal_proposal_items_list(%L)', pg_temp.fx('surum'));
  q_rez text := format('SELECT count(*) FROM public.bookings WHERE id = %L AND total_amount IS NOT NULL', pg_temp.fx('rezervasyon'));
  q_mesaj text := format('SELECT count(*) FROM public.messages WHERE conversation_id = %L', pg_temp.fx('gorusme_sahip'));
  q_davet text := format('SELECT count(*) FROM public.rfp_invites WHERE rfp_id = %L', pg_temp.fx('rfp'));
  q_detay text := format('SELECT public.rfp_detail(%L)', pg_temp.fx('rfp'));
  q_detay_ipucu text := format('SELECT (public.rfp_detail(%L)::text ~ ''budget_hint'')::text', pg_temp.fx('rfp'));
BEGIN
  INSERT INTO sonuc VALUES
    (63, 'teklif dosyasi: yonetici',                    'gorur',   pg_temp.gor(pg_temp.fx('admin'), q_dosya)),
    (64, 'teklif kalemleri: yonetici gizli kalemi de gorur', '5',  pg_temp.sayi(pg_temp.fx('admin'), q_kalem)),
    (65, 'teklif dosyasi: satici ajansin izleyici uyesi', 'goremez', pg_temp.gor(pg_temp.fx('satici_izleyici'), q_dosya)),
    (66, 'ic maliyet (yetkili yol): satici ajansin satis uyesi', '42501', pg_temp.dene(pg_temp.fx('satici_satis'), q_ic_rpc)),
    (67, 'ic maliyet (yetkili yol): yonetici',          '42501',   pg_temp.dene(pg_temp.fx('admin'), q_ic_rpc)),
    (68, 'rezervasyon tutari: yonetici',                'gorur',   pg_temp.gor(pg_temp.fx('admin'), q_rez)),
    (69, 'mesaj: yonetici',                             'goremez', pg_temp.gor(pg_temp.fx('admin'), q_mesaj)),
    (70, 'RFP davet listesi: yonetici',                 '2',       pg_temp.sayi(pg_temp.fx('admin'), q_davet)),
    (71, 'RFP butce ipucu: alici kurumun uyesi yetkili yoldan okur', 'OK', pg_temp.dene(pg_temp.fx('kurum_uyesi'), q_detay)),
    (72, 'RFP butce ipucu: davetli ajansin yetkili yolunda ipucu yok', 'false', pg_temp.sayi(pg_temp.fx('rakip_ajans'), q_detay_ipucu));
END $$;

-- ---------------------------------------------------------------- sonuc
SELECT sira, test, beklenen, gercek,
       CASE WHEN gercek = beklenen THEN 'GECTI' ELSE 'KALDI' END AS durum
  FROM sonuc
UNION ALL
SELECT 99, 'OZET', '72 GECTI / 72',
       (SELECT count(*) FILTER (WHERE gercek = beklenen) || ' GECTI / ' || count(*) FROM sonuc), ''
 ORDER BY 1;

ROLLBACK;
