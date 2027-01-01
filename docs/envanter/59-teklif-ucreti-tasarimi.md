# 59 - Teklif ucreti: veritabani ve ekran tasarimi

Yazim: 1 Ocak 2027. Son guncelleme: 2 Ocak 2027 (Asama A ekranlari).

Durum: Asama A'nin veritabani kismi ve ekranlari yazildi (dalda; Sahne ve
uretime uygulanmadi). Veritabani yerel test veritabaninda sinandi; ekranlar
tarayicida DENENMEDI (iki veritabani da kapali). Asama B yazilmadi. Is kurallarinin gerekcesi ve Armut karsilastirmasi "Armut'un gelir
modeli ve Kashe teklif ucreti onerisi" belgesindedir.

## 1. Kurallar

Kurucu kararlari (1 Ocak 2027):

- Islemden komisyon alinmaz; tahsilat platformdan gecmez.
- Saglayici teklif verebilmek icin ucret oder. Ilk teklif is tutarinin
  yaklasik binde 5'i; her sonraki teklif ilk ucretin %15'i kadar pahali.
- Bir talebe en cok 5 teklif verilir; "herkese gonder" taleplerinde 8.
- Canliya cikistan sonra 3 ay ucret alinmaz. Sonrasinda yeni saglayicinin
  ilk 3 teklifi ucretsizdir.
- Musterinin profilden dogrudan yazdigi saglayicinin teklifi de ucretlidir.

Guven'in Claude'a biraktigi uc karar (1 Ocak 2027; degistirilebilir):

1. Kategori referans tutari. Musteri butce yazmadiysa ya da butceyi
   paylasmadiysa ucret kademesini kategorinin referans tutari belirler.
   Referans, Kashe'de o kategoride verilmis tekliflerin medyanidir; fiyat
   kiyasindaki anonimlik esikleri aranir (en az 15 is, en az 5 saglayici, tek
   saglayicinin payi en cok %50). Yonetici bir kategoriye elle tutar
   yazabilir; yazdiysa o gecerlidir. Ikisi de yoksa en alt kademe (50 TL).
2. "Herkese gonder" taleplerinin taninmasi. Veritabaninda boyle bir isaret
   yok (yalniz 50 alicilik ust sinir var). Kural: 20'den COK aliciya giden
   talepte ust sinir 8, digerlerinde 5. Tam 20 alicida 5'tir.
3. Ajanslar. Ajans, Teklif Topla talebini diger saglayicilar gibi sohbet
   ici teklifle (`quotes`) yanitlar ve ayni ucrete tabidir. Teklif dosyasi
   (`proposals`) ve kurumsal teklif cagrisi (`rfps`) ucret dogurmaz.

Oneri olarak duran, Asama B'nin varsaydigi kurallar:

- Ucret teklif gonderilirken AYRILIR, musteri teklifi gordugunde KESILIR.
  Gorulmeyen teklifte ayrilan tutar serbest kalir.
- Kashe'nin sahte, yinelenen ya da deneme diye kaldirdigi talepte gorulmus
  tekliflerin ucreti de iade edilir.
- Odeme on odemeli bakiyeden; en az yukleme 250 TL; bakiyenin suresi yok;
  kullanilmayan odenmis bakiye karta iade edilir, hediye kredisi edilmez.
- Ayni talebe duzeltilmis teklif ek ucret dogurmaz (Asama A'da uygulandi).

### Ucret tablosu

| Is tutari (TL) | 1. | 2. | 3. | 4. | 5. | 6. | 7. | 8. |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 10.000'e kadar | 50 | 60 | 65 | 75 | 80 | 90 | 95 | 105 |
| 10.001 - 25.000 | 100 | 115 | 130 | 145 | 160 | 175 | 190 | 205 |
| 25.001 - 50.000 | 200 | 230 | 260 | 290 | 320 | 350 | 380 | 410 |
| 50.001 - 100.000 | 400 | 460 | 520 | 580 | 640 | 700 | 760 | 820 |
| 100.001 - 250.000 | 750 | 865 | 975 | 1.090 | 1.200 | 1.315 | 1.425 | 1.540 |
| 250.000 uzeri | 1.000 | 1.150 | 1.300 | 1.450 | 1.600 | 1.750 | 1.900 | 2.050 |

6 - 8. sutunlar yalniz 20'den cok aliciya giden taleplerde kullanilir.

Hesap: `ucret = round(round(ilk * (1 + 0,15 * (sira - 1)), 2) / 5) * 5`.
Icteki yuvarlama kusurat hatasini giderir (57,4999 -> 57,50 -> 60).

## 2. Bugunku kod (dayanak)

- Teklif, `quotes` tablosuna uygulamadan DOGRUDAN eklenir (RPC degil). Iki
  yer var: `app/teklif-topla/actions.ts` (`submitOffer`, Teklif Topla yaniti)
  ve `app/mesajlar/quote-actions.ts` (sohbet ici teklif). Veritabani
  fonksiyonlarindan hicbiri teklif eklemez. Bu yuzden ucret kurali
  uygulamaya degil VERITABANINA yazildi; uygulama atlansa bile gecerlidir.
- `submitOffer` sirasi: sohbeti bulur ya da acar, teklifi ekler, mesajlari
  yazar, EN SON alici satirini `quoted` yapar. Yani teklif eklenirken alici
  satiri henuz sohbete bagli degildir.
- Bir sohbetteki her is `conversations.request_count` ile numaralanir;
  teklif bu numarayi `quotes.request_no` olarak tasir (Duzeltme 12).
- Saglayici bir musteriyle sohbeti ancak o musteriden acik bir Teklif Topla
  talebi varsa acabilir (`conversations_insert_teklif_topla_alicisi`).
- Musteri teklif TUTARINI bes yerde gorur: `/teklif-taleplerim` (liste),
  `/teklif-taleplerim/[id]`, `/mesajlar/[id]`, `/etkinliklerim`,
  `/teklif-ozeti/[id]`.
- Bildirimler ve tutar. Mesaj bildirimi e-postasi
  (`send-message-notification`) ve uygulama ici bildirim tutar icermez.
  DUZELTME (2 Ocak 2027): bu belgenin ilk surumu "bildirim e-postasi tutar
  icermiyor" diyordu; eksikti. Sohbet ici teklifin musteriye giden e-postasi
  (`newQuoteEmail`) ve anlik bildirimi tutari YAZIYORDU. Ikisinden de tutar
  kaldirildi: musteri tutari uygulamada gorur, yoksa teklifi "gormeden"
  fiyati ogrenirdi ve gorulme olcumu anlamsiz kalirdi.
- Mesaj suzgeci (`app/lib/message-validation.ts`) telefon, e-posta ve IBAN
  paylasimini her asamada engeller. Telefon yalniz onayli ya da tamamlanmis
  rezervasyonda gorunur (`app/mesajlar/[id]/page.tsx`, iletisim kapisi).
- Test hesaplari `test_accounts` tablosunda isaretli (R13).
- Odeme altyapisi yok. Kodda adi gecen kurulus iyzico.

## 3. Iki asama

| | Asama A: golge | Asama B: tahsilat |
| --- | --- | --- |
| Ne zaman | Canliya cikistan hemen sonra | Ucretsiz 3 ayin bitiminden once |
| Ucret | Hesaplanir, kaydedilir, ekranda "olacakti" diye gosterilir; para hareketi yok | Ayrilir, kesilir, iade edilir |
| Kontenjan (5 / 8 teklif) | Uygulanir | Uygulanir |
| Gorulme kaydi | Var | Var; kesimi tetikler |
| Bakiye ve odeme | Yok | Var |
| Iletisim kapisi | Degismez | Ucret kesilince acilir |

Asama A'nin amaci iki tanedir: saglayiciyi kurala alistirmak ve finansal
modelin olculmemis hucrelerini doldurmak (gorulme orani, talep basina
teklif, kabul orani, sira ve kademe dagilimi).

## 4. Veri modeli (Asama A - yazildi)

Goc: `supabase/migrations/20270101100000_teklif_ucreti_asama_a.sql`.
Dort tabloda RLS aciktir; uyelerin yalniz SELECT yetkisi vardir, yazma
yalniz SECURITY DEFINER fonksiyonlarla olur.

`offer_fee_settings` (tek satir)
: `step_pct` 0,15 - `max_offers` 5 - `max_offers_wide` 8 -
  `wide_recipient_threshold` 20 - `free_until` (bos = ucretsiz donem
  suruyor) - `welcome_free_offers` 3. Girisli herkes okur; yonetici
  `teklif_ucreti_ayar_guncelle` ile degistirir (denetim kaydi yazilir).

`offer_fee_bands`
: `upper_amount` (dahil; bos = ust sinir yok) ve `first_offer_fee`. Alti
  satir. Girisli herkes okur. Fiyat degisikligi goc ile yapilir.

`category_reference_amounts`
: Yalniz yoneticinin elle yazdigi tutarlar (`kategori_referans_tutari_yaz`).
  Medyan tabloda tutulmaz; `fn_tu_referans_tutar` her hesapta son 12 ayin
  tekliflerinden hesaplar. Yalniz yonetici okur.

`offer_fees` (saglayici x is basina TEK satir)
: `provider_id`, `kind` (`teklif_topla`, `dogrudan`), `quote_request_id`,
  `conversation_id`, `request_no`, `quote_id` (isin ilk teklifi), `ordinal`,
  `offer_cap` (kayit anindaki ust sinir), `base_amount`, `base_source`
  (`butce`, `referans`, `taban`), `first_fee`, `fee`, `status`,
  `free_reason`, `created_at`, `viewed_at`.
  Tekillik: (`provider_id`, `quote_request_id`); (`quote_request_id`,
  `ordinal`); dogrudan teklifte (`conversation_id`, `request_no`).
  Saglayici yalniz kendi satirlarini okur; musteri hic okumaz; yonetici
  hepsini okur.

`offer_fees.status` ve `free_reason` (Asama A):

| status | free_reason | Anlam |
| --- | --- | --- |
| `golge` | `lansman` | Ucretsiz donem; tutar yalniz kayit icin |
| `golge` | (bos) | Ucretsiz donem bitmis; tahsil edilecekti (Asama B'de `ayrildi`) |
| `ucretsiz` | `ilk_teklifler` | Ucretsiz donemden sonra onaylanan saglayicinin ilk 3 teklifi |
| `ucretsiz` | `test_hesabi` | Saglayici ya da musteri test hesabi |

Asama B `ayrildi`, `kesildi`, `serbest`, `iade` degerlerini ekleyecek.

`quotes.quote_request_id`
: Teklifin yanitladigi Teklif Topla talebi. Uygulama yazar, veritabani
  dogrular. Bos = sohbet ici teklif.

`quotes.first_viewed_at`
: Musterinin teklifin tutarini uygulamada ilk gordugu an. Uyeler bu iki
  sutunu guncelleyemez; eklerken gorulme zamani yazilamaz.

### Asama B (ek, yazilmadi)

`provider_wallets`
: `provider_id`, `paid_balance`, `gift_balance`, `held`. Hicbiri eksi olamaz
  (CHECK). Armut'taki eksi bakiye YOKTUR.

`wallet_ledger` (yalniz ekleme; guncelleme ve silme yok)
: `provider_id`, `type` (`yukleme`, `hediye`, `ayirma`, `kesim`, `serbest`,
  `iade`, `cekim`), `amount`, `offer_fee_id`, `payment_ref`, `created_at`.
  Bakiye her zaman defterden yeniden hesaplanabilir.

Harcama sirasi: once hediye kredisi, sonra odenmis bakiye.

## 5. Kurallarin veritabanindaki karsiligi (Asama A - yazildi)

### Ucret ne zaman dogar

Ucret, bir isin (sohbet x talep numarasi) ILK teklifinde dogar
(`trg_tu_teklif`, AFTER INSERT ON `quotes`). Ayni isin sonraki teklifleri
duzeltilmis tekliftir; yeni kayit dogurmaz. Goc oncesinde teklif verilmis
islere ve goc oncesinde `quoted` olmus alicilarin yeni tekliflerine de kayit
yazilmaz.

### Teklif hangi talebe yanittir

1. Uygulama `quotes.quote_request_id` yazdiysa o talep. Veritabani
   dogrular: gonderen talebin alicisi olmali, sohbet talep sahibiyle olmali,
   alici talebi reddetmemis ve talep aktif olmali. Degilse teklif eklenmez.
2. Yazmadiysa: gonderenin o musteriden acik (`sent`, `viewed`) ve henuz
   yanitlamadigi bir talebi varsa VE musteri talepten sonra o sohbete
   yazmadiysa, en yeni acik talep. Bu yol, talep bagini yazmayan eski
   uygulama kodunun ve dogrudan API cagrisinin da kurala uymasini saglar.
3. Ikisi de degilse teklif DOGRUDAN tekliftir: sira 1, kontenjan yok.

Ikinci maddedeki "musteri yazmadiysa" kosulu su durumu ayirir: musteri hem
talep gonderip hem o saglayiciya dogrudan yazdiysa, saglayicinin sohbetteki
teklifi dogrudan sayilir ve talebin kontenjani dolu diye reddedilmez.

### Sira ve kontenjan

- Verilen teklif = talebin ucret kayitlari + goc oncesinde `quoted` olmus
  alicilar. Ust sinir: alici sayisi 20'den coksa 8, degilse 5.
- Kontenjan doluysa teklif EKLENMEZ; hata kodu `TU001`.
- Sira bir kez verilir, yeniden kullanilmaz. Geri cekilen ya da silinen
  teklif kontenjani bosaltmaz. Hesabi silinen saglayicinin kaydi silinir;
  siradaki teklif yine en buyuk siranin bir fazlasini alir.
- Ayni talebe ayni anda gelen teklifler talep satiri kilitlenerek siraya
  sokulur (`FOR NO KEY UPDATE`; `FOR UPDATE`, yabanci anahtar denetiminin
  kilidiyle catisip kilitlenme dogururdu - denendi).
- Dogrudan sohbette kontenjan yoktur.

### Is tutari

- Talep: butce paylasildiysa aralik verildiyse ortasi, tek rakam verildiyse
  o rakam. Paylasilmadiysa butce HIC okunmaz (ucret butceyi ele vermez).
- Dogrudan teklif: sohbetin butce araliginin ortasi (5 bin alti 2.500;
  5-15 bin 10.000; 15-30 bin 22.500; 30-50 bin 40.000; 50 bin ustu 50.001).
- Yoksa kategorinin referans tutari (talepte talebin kategorisi, dogrudan
  teklifte saglayicinin birincil kategorisi); o da yoksa en alt kademe.

### Alici satiri korumasi

`trg_tu_alici_teklif`: bir alici satiri ancak o talebe ucret kaydi olan
teklifle `quoted` olur. Eski bir teklifi gosterip talebi yanitlanmis saymak
kontenjani dolanmanin yoluydu; kapatildi. Yonetici ve sistem muaftir.

### Gorulme

`teklif_goruldu(teklif_kimlikleri[])`: yalniz sohbetin musteri tarafi
(musteri ya da kurum ekibi uyesi) icin calisir. `first_viewed_at` bossa
doldurur, isin ucret kaydina `viewed_at` yazar. Ikinci cagri hicbir sey
degistirmez. Mesaj, bildirim ya da rezervasyon dogurmaz. Tek cagrida en cok
200 teklif.

### Uygulamanin cagiracagi fonksiyonlar

| Fonksiyon | Kim | Ne verir |
| --- | --- | --- |
| `teklif_ucreti_onizle(p_alici, p_sohbet)` | Saglayici | Sira, ucret, is tutari ve kaynagi, durum, verilen / ust sinir / kalan, dolu mu; musterinin uyelik tarihi ve tamamladigi is sayisi |
| `teklif_kontenjanlari(talepler[])` | Saglayici | Alicisi oldugu taleplerde verilen / ust sinir, kendi teklifi var mi |
| `teklif_goruldu(teklifler[])` | Musteri tarafi | Isaretlenen teklif sayisi |
| `teklif_ucreti_ozeti(gun)` | Yonetici | Toplamlar, durum, tur, sira, kademe ve kaynak dagilimi, gorulme, kabul, dolan talep |
| `teklif_ucreti_ayar_guncelle(json)` | Yonetici | Ayar degisikligi (denetim kaydi) |
| `kategori_referans_tutari_yaz(kategori, tutar, not)` | Yonetici | Referans tutar yazar ya da kaldirir (denetim kaydi) |

`fn_tu_*` ic fonksiyonlarini uyeler cagiramaz.

### Dayaniklilik

Ayar satiri ya da kademeler eksikse varsayilanlar kullanilir (50 TL, %15,
ust sinir 5). Gerekce: ucret kaydi yazilamadigi icin teklifin reddedilmesi,
golge asamasinda yanlis bir kayittan daha zararlidir.

### Eski uygulama koduyla uyum

Goc, talep bagini yazmayan bugunku `submitOffer` koduyla da dogru calisir
(yukaridaki ikinci yol). Goc ile kod birlestirmesi arasindaki surede
Teklif Topla yanitlari dogru siralanir ve kontenjan uygulanir; kontenjan
doluysa eski kod "Teklif olusturulamadi" hatasini veritabani mesajiyla
gosterir.

## 6. Iletisim kapisi (Asama B)

Odeme platform disinda yapilacagi icin taraflar bir noktada telefon ve odeme
bilgisi paylasabilmelidir. Bugun kapi yalniz onayli rezervasyonda aciliyor.
Asama B'de kapi, o sohbetteki ucret `kesildi` oldugunda da acilir: telefon
gorunur ve mesaj suzgeci o sohbette devre disi kalir. Ucret kesilmeden once
suzgec aynen calisir; boylece ucret odenmeden iletisim kurulamaz.

## 7. Ekranlar (Asama A - yazildi, tarayicida denenmedi)

Ortak parcalar: `app/lib/teklif-ucreti.ts` (uc RPC'nin sarmalayicisi; hesap
yok), `app/lib/teklif-ucreti-actions.ts` (onizleme icin sunucu eylemi),
`app/components/teklif/teklif-ucreti-kutusu.tsx` (ucret kutusu). RPC hata
verirse kutu cizilmez ve teklif akisi etkilenmez.

Saglayici:

- `submitOffer` (`app/teklif-topla/actions.ts`): teklife `quote_request_id`
  yazar; sohbeti acmadan once kontenjana bakar; `TU001` icin Turkce mesaj.
  Sutun yoksa (goc uygulanmamis ortam, `PGRST204`) talep bagi olmadan
  yeniden dener.
- Teklif ver penceresi ve sohbet ici teklif penceresi: ucret kutusu. Ornek:
  "Bu talebe 2 teklif verildi; seninki 3. olacak. En cok 5 teklif kabul
  edilir. Bu teklifin ucreti 260 TL olacakti. Lansman doneminde teklif vermek
  ucretsiz." Altinda ucretin dayanagi ve musteri hakkinda bir satir.
  Kontenjan doluysa gonder dugmesi kapanir.
- `/teklif-talepleri` kartlari: "2/5 teklif verildi"; doluysa "Teklif
  kontenjani doldu (5/5)" ve dugme "Kontenjan doldu".
- "Musteri gordu": `/tekliflerim` (bekleyen teklifte rozet), `/islerim`
  (durum satirinda), sohbetteki teklif karti (saglayici tarafi).
- `/bakiye` (Asama B, yazilmadi).

Musteri: ucretle ilgili hicbir sey gormez. `teklif_goruldu` su bes yerde
sunucu tarafinda cagrilir ve yalniz TUTARI CIZILEN teklifleri isaretler:

| Sayfa | Isaretlenen teklifler |
| --- | --- |
| `/teklif-taleplerim` | "Sohbetlerden gelen teklifler" listesindekiler |
| `/teklif-taleplerim/[id]` | Karsilastirma sayfasindaki teklifler |
| `/mesajlar/[id]` | Sohbetteki teklif kartlari (musteri tarafi acinca) |
| `/etkinliklerim` | Secili sekmede cizilen kartlardaki teklifler |
| `/teklif-ozeti/[id]` | Ozet belgesinin teklifi (musteri tarafi acinca) |

`/etkinliklerim/[id]` teklif tutari gostermez (yalniz rezervasyon ve teklif
dosyasi); orada cagri yoktur.

Kisit: bu sayfalara `prefetch={true}` ile baglanti verilmemeli. Tam on
yukleme sayfayi calistirir ve teklif acilmadan goruldu sayilir. Varsayilan
on yukleme kok `app/loading.tsx` sinirinda durur, sayfayi calistirmaz.

Yonetici `/admin/teklif-ucretleri`: ozet (`teklif_ucreti_ozeti`, son 30
gun), ucretsiz donemin son gunu ve diger ayarlar, kademeler (salt okunur),
elle yazilan kategori referans tutarlari. Menude "Teklif ucretleri".

## 8. Testler (Asama A)

`asama53-teklif-ucreti-kontrol.sql` (dal ve uretim, salt okuma): 15 kontrol
(RLS, politikalar, yetkiler, ayar, kademeler, ucret tablosu, kademe
sinirlari, sutun yetkileri, tetikleyiciler, fonksiyon yetkileri, search_path,
tekillik indeksleri, tutarlilik) ve 3 bilgi satiri. Hepsi ESIT.

`asama53b-teklif-ucreti-davranis.sql` (YALNIZ Sahne; tek islem, sonda
ROLLBACK): 101 test. Son satir `999|OZET|101 GECTI / 101`.

1 Ocak 2027'de yerel test veritabaninda (PostgreSQL 16, 130 goc + Sahne
tohumlari) alinan sonuclar:

| Denetim | Sonuc |
| --- | --- |
| Goc iki kez ust uste uygulandi | Hatasiz |
| `asama53` | 15 ESIT |
| `asama53b` (iki kez ust uste; sonrasinda iz yok) | 101 GECTI / 101 |
| `asama53b`, ucret kaydi olan veritabaninda (goc sonrasi tohumlanmis) | 101 GECTI / 101 |
| Onceki 28 davranis dosyasi (`asama4`, `asama25b` - `asama52b`) | Goc oncesiyle ayni: 742 GECTI; `asama26b` 12 / 26 (beklenen) |
| Degisim denemesi: goc 49 ayri bicimde bozuldu | 49'u da yakalandi |
| Es zamanlilik: ayni talebe ayni anda 4 teklif | Siralar 1-4, kilitlenme yok; ust sinir 2 iken 2 kabul, 2 `TU001` |
| Kilit kaldirilinca / `FOR UPDATE` yapilinca | Sira cakismasi / kilitlenme (testin ayirt ettigi dogrulandi) |
| Goc uygulanmis bos veritabanina Sahne tohumlari | Yuklendi |

Sinir: Sahne ve uretim veritabanlari kapali oldugu icin goc Supabase
uzerinde denenmedi; yerel ortam Supabase'in `auth`, `storage`, `cron` ve
`net` semalarini taklit eder.

Ekranlar (2 Ocak 2027): tsc 0 hata; eslint 0 hata (degisen ve yeni 30
dosya; 3 uyari bu turdan once de vardi). Uygulamanin okudugu RPC alanlari
yerel veritabanindaki gercek ciktilarla karsilastirildi (onizleme, kontenjan,
ozet, ayar): alan adlari ve tipleri ayni. Sayfalar TARAYICIDA DENENMEDI;
onizleme turunda denenecek (belge 58).

Asama B icin test plani (yazilacak): bakiye yetersizse teklif reddedilir;
gorulmeyen teklif suresi dolunca `serbest`; talep iadesi; defter satiri
degistirilemez; hediye kredisi once harcanir.

## 9. Acik sorular

| Soru | Kime |
| --- | --- |
| On odemeli bakiye 6493 sayili Kanun kapsamina girer mi | Fahri |
| Fatura bakiye yuklenirken mi, ucret kesilirken mi; tutarlar KDV dahil mi | Muhasebeci |
| Kullanim kosullarina teklif ucreti maddesi; "komisyon alma" hakkinin yerine | Fahri |
| Odeme kurulusu ve sozlesmesi (kodda iyzico geciyor) | Fahri |
| Mesaj suzgecinin ucret kesilen sohbette kapanmasi KVKK acisindan uygun mu | Fahri |

Kapanan sorular (1 Ocak 2027): kategori referans tutari, "herkese gonder"
ust siniri, ajansin yanit bicimi - bkz. bolum 1.

## 10. Siradaki adimlar

1. Canliya cikista: goc diger yedi gocle birlikte uygulanir; ekranlar
   onizleme turunda denenir (`58-canliya-alma-sirasi.md`). Ucretsiz donemin
   son gunu (canliya cikis + 3 ay) `/admin/teklif-ucretleri` sayfasindan
   yazilir; yazilana kadar ucretsiz donem acik sayilir.
2. Canliya cikistan sonra ilk ay sonunda olcumler finansal modele yazilir.
3. Asama B: acik sorular yanitlandiktan sonra.
