# 59 - Teklif ucreti: veritabani ve ekran tasarimi

Yazim: 1 Ocak 2027. Durum: TASARIM. Bu belgede kod ve goc yoktur; onaydan
sonra iki asamada yazilir. Is kurallarinin gerekcesi ve Armut karsilastirmasi
"Armut'un gelir modeli ve Kashe teklif ucreti onerisi" belgesindedir.

## 1. Kurallar

Kurucu karari (1 Ocak 2027):

- Islemden komisyon alinmaz; tahsilat platformdan gecmez.
- Saglayici teklif verebilmek icin ucret oder. Ilk teklif is tutarinin
  yaklasik binde 5'i; her sonraki teklif ilk ucretin %15'i kadar pahali.
- Bir talebe en cok 5 teklif verilir.
- Canliya cikistan sonra 3 ay ucret alinmaz. Sonrasinda yeni saglayicinin
  ilk 3 teklifi ucretsizdir.
- Musterinin profilden dogrudan yazdigi saglayicinin teklifi de ucretlidir.

Oneri olarak duran, bu tasarimin varsaydigi kurallar:

- Ucret teklif gonderilirken AYRILIR, musteri teklifi gordugunde KESILIR.
  Gorulmeyen teklifte ayrilan tutar serbest kalir.
- Kashe'nin sahte, yinelenen ya da deneme diye kaldirdigi talepte gorulmus
  tekliflerin ucreti de iade edilir.
- Odeme on odemeli bakiyeden; en az yukleme 250 TL; bakiyenin suresi yok;
  kullanilmayan odenmis bakiye karta iade edilir, hediye kredisi edilmez.
- Saglayicinin kendi musterisine gonderdigi teklif dosyasi ucretsizdir.
- Ayni talebe duzeltilmis teklif ek ucret dogurmaz.

### Ucret tablosu

| Is tutari (TL) | 1. | 2. | 3. | 4. | 5. |
| --- | --- | --- | --- | --- | --- |
| 10.000'e kadar | 50 | 60 | 65 | 75 | 80 |
| 10.001 - 25.000 | 100 | 115 | 130 | 145 | 160 |
| 25.001 - 50.000 | 200 | 230 | 260 | 290 | 320 |
| 50.001 - 100.000 | 400 | 460 | 520 | 580 | 640 |
| 100.001 - 250.000 | 750 | 865 | 975 | 1.090 | 1.200 |
| 250.000 uzeri | 1.000 | 1.150 | 1.300 | 1.450 | 1.600 |

Hesap: `ucret = round(round(ilk * (1 + 0,15 * (sira - 1)), 2) / 5) * 5`.
Icteki yuvarlama kayan nokta hatasini giderir (57,4999 -> 57,50 -> 60).

## 2. Bugunku kod (dayanak)

- Teklif, `app/mesajlar/quote-actions.ts` icinde `quotes` tablosuna DOGRUDAN
  eklenir (RPC degil); gonderen `conversations.professional_id`. Bu yuzden
  ucret kurali uygulamaya degil VERITABANINA yazilir; uygulama atlansa bile
  gecerli olur.
- Teklif Topla: `quote_requests` (`budget_min`, `budget_max`, `share_budget`,
  `response_deadline`) ve `quote_request_recipients` (`sent`, `viewed`,
  `quoted`, `declined`; `conversation_id`). Talep 5, 10, 20 ya da en cok 50
  aliciya gider. Bir talepteki teklif sayisi bugun `quoted` satirlariyla
  sayiliyor.
- Dogrudan: musteri profilden sohbet baslatir, saglayici sohbette teklif
  verir.
- Teklif dosyasi (`proposals`) ve kurumsal teklif cagrisi (`rfps`,
  `rfp_invites`, `rfp_items.budget_hint_min/max`) ayri tablolardadir.
  `proposals.source_type = 'marketplace_request'` uygulamada kullanilmiyor.
- Musteri teklif TUTARINI bes yerde gorur: `/teklif-taleplerim` (liste),
  `/teklif-taleplerim/[id]`, `/mesajlar/[id]`, `/etkinliklerim`,
  `/teklif-ozeti/[id]`. Teklifin musterice goruldugu bugun kaydedilmiyor.
- Bildirim e-postasi (`send-message-notification`) tutar icermiyor; boyle
  kalmali, yoksa musteri teklifi "gormeden" fiyati ogrenir.
- Mesaj suzgeci (`app/lib/message-validation.ts`) telefon, e-posta ve IBAN
  paylasimini her asamada engeller. Telefon yalniz onayli ya da tamamlanmis
  rezervasyonda gorunur (`app/mesajlar/[id]/page.tsx`, iletisim kapisi).
- Satici kimligi `providers.id` (FAZ 2 kurali: `profiles.id` ile ayni).
- Test hesaplari `test_accounts` tablosunda isaretli (R13).
- Odeme altyapisi yok. Kodda adi gecen kurulus iyzico.

## 3. Iki asama

| | Asama A: golge | Asama B: tahsilat |
| --- | --- | --- |
| Ne zaman | Canliya cikistan hemen sonra | Ucretsiz 3 ayin bitiminden once |
| Ucret | Hesaplanir, kaydedilir, ekranda "olacakti" diye gosterilir; para hareketi yok | Ayrilir, kesilir, iade edilir |
| Kontenjan (5 teklif) | Uygulanir | Uygulanir |
| Gorulme kaydi | Var | Var; kesimi tetikler |
| Bakiye ve odeme | Yok | Var |
| Iletisim kapisi | Degismez | Ucret kesilince acilir |

Asama A'nin amaci iki tanedir: saglayiciyi kurala alistirmak ve finansal
modelin olculmemis hucrelerini doldurmak (gorulme orani, talep basina
teklif, kabul orani, sira ve kademe dagilimi).

## 4. Veri modeli

Butun tablolarda RLS aciktir; yazma yalniz SECURITY DEFINER fonksiyonlarla
olur.

### Asama A

`offer_fee_settings` (tek satir)
: `step_pct` 0,15 - `max_offers` 5 - `free_until` (canliya cikis + 3 ay) -
  `welcome_free_offers` 3 - `unopened_release_days` 7 - `min_topup` 250.
  Girisli herkes okur; yalniz yonetici degistirir.

`offer_fee_bands`
: `min_amount`, `max_amount` (bos = ust sinir yok), `first_offer_fee`.
  Alti satir. Girisli herkes okur (tablo yayimlanir).

`category_reference_amounts`
: `category_id` -> `amount`. Musteri butce yazmadiysa ya da
  `share_budget = false` ise kullanilir. Girisli herkes okur.

`offer_fees` (saglayici x talep basina TEK satir)
: `provider_id`, `kind` (`teklif_topla`, `dogrudan`, `rfp`),
  `quote_request_id`, `conversation_id`, `quote_id` (ilk teklif), `rfp_id`,
  `ordinal`, `base_amount`, `base_source` (`butce`, `referans`), `fee`,
  `status`, `free_reason`, `created_at`, `viewed_at`, `captured_at`,
  `released_at`, `refunded_at`, `refund_reason`.
  Tekillik: (`provider_id`, `quote_request_id`) ve dogrudan sohbette
  (`provider_id`, `conversation_id`).
  Saglayici yalniz kendi satirlarini okur; musteri hic okumaz; yonetici
  hepsini okur.

`offer_fees.status` degerleri:

| Deger | Anlam |
| --- | --- |
| `golge` | Ucretsiz donem; tutar yalniz kayit icin |
| `ucretsiz` | `free_reason`: `ilk_teklifler` ya da `test_hesabi` |
| `ayrildi` | Bakiyede ayrildi, musteri henuz gormedi (Asama B) |
| `kesildi` | Musteri gordu, ucret kesildi (Asama B) |
| `serbest` | Gorulmedi; ayrilan tutar geri acildi |
| `iade` | Kesilmisti; talep kaldirildigi icin iade edildi |

`quotes.first_viewed_at`
: Musterinin teklifin tutarini uygulamada ilk gordugu an.

### Asama B (ek)

`provider_wallets`
: `provider_id`, `paid_balance`, `gift_balance`, `held`. Hicbiri eksi olamaz
  (CHECK). Armut'taki eksi bakiye YOKTUR.

`wallet_ledger` (yalniz ekleme; guncelleme ve silme yok)
: `provider_id`, `type` (`yukleme`, `hediye`, `ayirma`, `kesim`, `serbest`,
  `iade`, `cekim`), `amount`, `offer_fee_id`, `payment_ref`, `created_at`.
  Bakiye her zaman defterden yeniden hesaplanabilir; kontrol dosyasi bunu
  dogrular.

Harcama sirasi: once hediye kredisi, sonra odenmis bakiye.

## 5. Fonksiyonlar ve tetikleyiciler

`fn_tu_is_tutari(talep ya da sohbet)` -> (tutar, kaynak)
: Butce paylasildiysa: aralik verildiyse ortasi, tek rakam verildiyse o
  rakam. Yoksa kategorinin referans tutari. O da yoksa en alt kademe.

`fn_tu_ucret(ilk_ucret, sira)`
: Yukaridaki yuvarlama kurali.

`teklif_ucreti_onizle(sohbet)` -> json
: Saglayiciya teklif yazmadan once gosterilir: sira, ucret, ucretsizse
  nedeni, kalan kontenjan, bakiye yeter mi; musteri hakkinda kayit suresi ve
  tamamladigi is sayisi.

`trg_tu_teklif` (AFTER INSERT ON `quotes`)
: 1. Baglam: sohbet bir Teklif Topla alicisina bagliysa talep satiri
     `FOR UPDATE` ile kilitlenir (ayni anda gelen iki teklif ayni sirayi
     almasin); degilse `dogrudan`, sira 1.
  2. Saglayicinin bu talep icin `offer_fees` satiri varsa: duzeltilmis
     teklif, hicbir sey yapilmaz.
  3. Kontenjan: talepte `max_offers` kadar satir varsa hata ("teklif
     kontenjani doldu"); ekleme geri alinir.
  4. Sira = mevcut satir sayisi + 1; tutar ve ucret hesaplanir.
  5. Durum: test hesabi -> `ucretsiz`; `now() < free_until` -> `golge`;
     ucretsiz donemden sonra yayina girmis ve `welcome_free_offers`
     hakkini doldurmamis saglayici -> `ucretsiz`; aksi halde (Asama B)
     bakiye yeterliyse `ayrildi`, degilse hata ("bakiye yetersiz").

`teklif_goruldu(teklif_kimlikleri[])`
: Cagiran, sohbetin musterisi olmali. `first_viewed_at` bossa doldurur,
  `offer_fees.viewed_at` yazar; Asama B'de `ayrildi` -> `kesildi`. Ayni
  teklif icin ikinci cagri hicbir sey degistirmez. Tutarin gosterildigi bes
  sayfanin hepsi sunucu tarafinda bu fonksiyonu cagirir.

`tu_gorulmeyenleri_birak()`
: `ayrildi` durumunda olup gorulmemis satirlari `serbest` yapar: yanit
  suresi + `unopened_release_days` gecmis, teklif suresi dolmus ya da geri
  cekilmis, ya da talep gorulmeden iptal edilmis. Zamanlanmis is olarak
  calisir.

`tu_talep_iade(talep, neden)` (yonetici)
: Talebin `ayrildi` ve `kesildi` satirlarini iade eder.

Asama B ekleri: `bakiye_yukleme_kaydet` (yalniz odeme kurulusu geri cagrisi,
service_role), `bakiye_cekim_talebi`, `hediye_kredisi_ver` (yonetici).

### Sira ve kontenjan kurallari

- Sira bir kez verilir, yeniden kullanilmaz. Geri cekilen teklif kontenjani
  bosaltmaz; gorulmeden geri cekildiyse ayrilan tutar serbest kalir.
- "Yeni saglayici" = ucretsiz donem bittikten sonra yayina giren saglayici.
  Ucretsiz donemde katilanlar 3 ay ucretsiz teklif verdigi icin ayrica
  3 ucretsiz teklif almaz.
- Dogrudan sohbette kontenjan yoktur.

## 6. Iletisim kapisi (Asama B)

Odeme platform disinda yapilacagi icin taraflar bir noktada telefon ve odeme
bilgisi paylasabilmelidir. Bugun kapi yalniz onayli rezervasyonda aciliyor.
Asama B'de kapi, o sohbetteki ucret `kesildi` oldugunda da acilir: telefon
gorunur ve mesaj suzgeci o sohbette devre disi kalir. Ucret kesilmeden once
suzgec aynen calisir; boylece ucret odenmeden iletisim kurulamaz.

## 7. Ekranlar

Saglayici:

- Teklif ver penceresi: "Bu talebe 2 teklif verildi, seninki 3. olacak.
  Ucret 260 TL." Ucretsiz donemde: "Bu teklifin ucreti 260 TL olacakti;
  lansman doneminde ucretsiz." Altinda musteri hakkinda iki satir.
- `/teklif-talepleri` kartlari: "2/5 teklif verildi"; kontenjan dolduysa
  "Teklif kontenjani doldu".
- `/islerim`: teklifin yaninda "Musteri gordu" rozeti (Asama A'da da var).
- `/bakiye` (Asama B): bakiye, ayrilan tutar, hareketler, yukle, geri iste.

Musteri: ucretle ilgili hicbir sey gormez.

Yonetici `/admin/teklif-ucretleri`: golge ve gercek toplamlar, sira ve
kademe dagilimi, gorulme ve kabul orani, talep iadesi, ayarlar.

## 8. Test plani

`asama53-teklif-ucreti-kontrol.sql`: tablolar, RLS, yetkiler, alti kademe,
ayar satiri; Asama B'de defter toplami = bakiye.

`asama53b-teklif-ucreti-davranis.sql` (yalniz Sahne), en az su durumlar:

1. Ilk bes teklif 1-5 sirasini ve tablodaki ucretleri alir.
2. Altinci teklif reddedilir; teklif satiri yazilmaz.
3. Ayni saglayicinin ikinci teklifi yeni satir dogurmaz.
4. Butce araliginda orta deger; tek rakamda o rakam.
5. `share_budget = false` iken referans tutar kullanilir; ucretten butce
   okunamaz.
6. Referans tutari olmayan kategoride en alt kademe.
7. Ucretsiz donemde durum `golge`; para hareketi yok.
8. Ucretsiz donemden sonra yayina giren saglayicinin ilk 3 teklifi
   `ucretsiz`, dorduncusu ucretli.
9. Test hesabi `ucretsiz`.
10. `teklif_goruldu` yalniz sohbetin musterisi icin calisir; baskasi
    cagirirsa hicbir sey degismez.
11. `teklif_goruldu` iki kez cagrilinca tek kesim olur.
12. Dogrudan sohbette sira 1, kontenjan yok.
13. Saglayici baskasinin `offer_fees` satirini okuyamaz; musteri hic
    okuyamaz.
14. Kademe ve ayar tablolarina yonetici disinda yazilamaz.
15. (B) Bakiye yetersizse teklif reddedilir.
16. (B) Gorulmeyen teklif suresi dolunca `serbest`; bakiye eski haline
    doner.
17. (B) Talep iadesi: `kesildi` satirlar `iade`, odenmis bakiye artar.
18. (B) Defter satiri guncellenemez ve silinemez.
19. (B) Hediye kredisi once harcanir; cekim talebinde sayilmaz.
20. Es zamanlilik: ayni talebe ayni anda iki teklif farkli sira alir.

## 9. Acik sorular

| Soru | Kime |
| --- | --- |
| On odemeli bakiye 6493 sayili Kanun kapsamina girer mi | Fahri |
| Fatura bakiye yuklenirken mi, ucret kesilirken mi; tutarlar KDV dahil mi | Muhasebeci |
| Kullanim kosullarina teklif ucreti maddesi; "komisyon alma" hakkinin yerine | Fahri |
| Kategori referans tutarlari: kim belirler, fiyat kiyasi medyanindan mi | Guven, Fahri |
| "Herkese gonder" (50 alici) taleplerinde kontenjan 5 mi, 8 mi | Guven, Fahri |
| Odeme kurulusu ve sozlesmesi (kodda iyzico geciyor) | Fahri |
| Ajans, Teklif Topla talebine teklif dosyasiyla mi yanit verecek | Guven, Fahri |

## 10. Siradaki adimlar

1. Yerel test veritabani yeniden kurulur (onceki ortamla birlikte kayboldu).
2. Asama A gocu, `asama53` ve `asama53b` yazilir; degisim denemeleriyle
   sinanir.
3. Asama A ekranlari: teklif ver penceresi, talep kartlari, "Musteri gordu"
   rozeti, yonetici ozeti; bes sayfaya `teklif_goruldu` cagrisi.
4. Canliya cikistan sonra ilk ay sonunda olcumler finansal modele yazilir.
5. Asama B: acik sorular yanitlandiktan sonra.
