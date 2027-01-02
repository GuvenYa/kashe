# 59 - Teklif ucreti: veritabani ve ekran tasarimi

Yazim: 1 Ocak 2027. Son guncelleme: 2 Ocak 2027 (Asama B: bakiye cekirdegi
ve bakiye ekranlari; teklifsiz yazisma kapisi; gorulmeden icerik ulasmaz).

Durum: Asama A'nin veritabani kismi ve ekranlari yazildi. Asama B'nin odeme
kurulusuna bagli OLMAYAN cekirdegi de yazildi: saglayici bakiyesi, degismez
defter, ucretin ayrilmasi / kesilmesi / serbest kalmasi / iadesi. Bu cekirdek
KAPALI gelir (tahsilat anahtari kapali); kapaliyken davranis Asama A ile
aynidir. Hepsi dalda; Sahne ve uretime uygulanmadi. Veritabani yerel test
veritabaninda sinandi; ekranlar tarayicida DENENMEDI (iki veritabani da
kapali). Saglayicinin bakiye sayfasi ile yoneticinin bakiye, iade ve tahsilat
anahtari ekrani da yazildi. Saglayicinin teklif vermeden musteriye yazabildigi
yollari kapatan goc de yazildi (bolum 6b). Teklif verildikten sonra icerigin
ucret kesilmeden musteriye ulastigi yollari kapatan goc ve uygulama degisikligi
de yazildi (bolum 6c). Asama B'nin kalani (odeme kurulusu
ve cevrim ici yukleme, fatura, iletisim kapisi) yazilmadi. Is kurallarinin
gerekcesi ve Armut
karsilastirmasi "Armut'un gelir modeli ve Kashe teklif ucreti onerisi"
belgesindedir.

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

Asama B kurallari (Guven 2 Ocak 2027'de onayladi; hukuk ve muhasebe yanitlari
bekleniyor). Veritabaninda uygulandi, tahsilat kapali oldugu icin yururlukte
degil:

- Ucret teklif gonderilirken bakiyeden AYRILIR; musteri teklifi gordugunde
  ya da suresi dolmamis teklifi kabul / reddettiginde KESILIR.
- Musteri gormeden sona eren teklifte (geri cekme, sure sonu) ayrilan tutar
  serbest kalir. Serbest kalan ise yeniden teklif gonderilirse ucret yeniden
  ayrilir: geri cekip yeniden gondermek ucretsiz teklif yolu degildir.
  Oneri belgesindeki iki satir YAZILMADI: "yanit suresinin bitiminden 7 gun
  sonra" ve "musteri talebi iptal edince hemen" serbest birakma. Yazilan
  kuralda ayirma teklifin kendi gecerlilik suresine baglidir. Gerekce: teklif
  hala gecerliyken tutar birakilirsa musterinin sonradan gordugu teklif
  ucretsiz kalir. Guven bu kurali 2 Ocak 2027'de onayladi.
- Kashe'nin sahte, yinelenen ya da deneme diye kaldirdigi talepte gorulmus
  tekliflerin ucreti de iade edilir (yonetici islemi). Iade edilen ucret
  yeniden ayrilmaz.
- Odeme on odemeli bakiyeden; en az yukleme 250 TL; bakiyenin suresi yok.
  Kullanilmayan ODENMIS bakiye saglayiciya geri odenir; hediye kredisi
  odenmez. Once hediye kredisi, sonra odenmis bakiye harcanir. Eksi bakiye
  yoktur: bakiye yetmiyorsa teklif gonderilemez.
- Ayni ise duzeltilmis teklif ek ucret dogurmaz (Asama A'da uygulandi).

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
| Iletisim kapisi | Degismez | Ucret kesilince acilir (2. kisim) |
| Durum | Veritabani ve ekranlar yazildi | Bakiye cekirdegi ve bakiye ekranlari yazildi, kapali; odeme kurulusu, fatura ve iletisim kapisi bekliyor |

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
| `golge` | (bos) | Ucretsiz donem bitmis, tahsilat kapali; tahsil edilecekti |
| `ucretsiz` | `ilk_teklifler` | Ucretsiz donemden sonra onaylanan saglayicinin ilk 3 teklifi |
| `ucretsiz` | `test_hesabi` | Saglayici ya da musteri test hesabi |
| `ayrildi` | (bos) | Tahsilat acik; ucret bakiyeden ayrildi, teklif bekliyor |
| `kesildi` | (bos) | Musteri gordu ya da yanitladi; ucret bakiyeden dustu |
| `serbest` | (bos) | Gorulmeden sona erdi; ayrilan tutar bakiyeye dondu |
| `iade` | (bos) | Yonetici iade etti; yeniden ayrilmaz |

Son dort durum Asama B'dir (asagida).

`quotes.quote_request_id`
: Teklifin yanitladigi Teklif Topla talebi. Uygulama yazar, veritabani
  dogrular. Bos = sohbet ici teklif.

`quotes.first_viewed_at`
: Musterinin teklifin tutarini uygulamada ilk gordugu an. Uyeler bu iki
  sutunu guncelleyemez; eklerken gorulme zamani yazilamaz.

### Asama B, 1. kisim (yazildi, kapali)

Goc: `supabase/migrations/20270102100000_teklif_ucreti_asama_b_bakiye.sql`.

`offer_fee_settings` (iki yeni sutun)
: `charging_enabled` (tahsilat anahtari; varsayilan `false`) ve `min_topup`
  (en az yukleme; 250 TL).

`offer_fees` (yeni sutunlar)
: `paid_part` ve `gift_part` (ucretin odenmis bakiyeden ve hediye
  kredisinden karsilanan kismi; ayirma aninda belirlenir), `held_at`,
  `captured_at`, `released_at`, `refunded_at`. Kisit: golge ve ucretsiz
  kayitta iki kova sifirdir; diger durumlarda toplamlari ucrete esittir.

`provider_wallets` (saglayici basina tek satir)
: `paid_balance` (odenmis; geri odenebilir), `gift_balance` (hediye kredisi;
  geri odenmez), `held_paid`, `held_gift` (bekleyen tekliflere ayrilan).
  Hicbiri eksi olamaz; ayrilan kendi kovasinin bakiyesini asamaz (CHECK).
  Armut'taki eksi bakiye YOKTUR. Saglayici yalniz kendi satirini, yonetici
  hepsini okur; yazma yalniz `fn_tu_defter_yaz` ile olur.

`wallet_ledger` (yalniz ekleme)
: `entry_type` (`yukleme`, `hediye`, `ayirma`, `serbest`, `kesim`, `iade`,
  `cekim`, `duzeltme`), dort degisim sutunu (`paid_delta`, `gift_delta`,
  `held_paid_delta`, `held_gift_delta`), degisimden sonraki dort deger
  (`*_after`), `offer_fee_id`, `reference`, `note`, `created_by`.
  UPDATE, DELETE ve TRUNCATE tetikleyiciyle engellidir (sistem icin de).
  Her turun hangi sutunlari degistirebilecegi kisitla sabittir (ornegin
  `kesim` bakiyeyi ve ayrilani ayni tutarda dusurur). Bakiye her zaman
  defterden yeniden hesaplanabilir. `provider_id` ve `offer_fee_id` bilerek
  yabanci anahtar degildir: hesap ya da ucret kaydi silinse de defter kalir.
  Tekillik: ayni referansla ikinci yukleme yazilamaz; bir ucret en cok bir
  kez kesilir ve en cok bir kez iade edilir.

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

## 5b. Asama B kurallarinin veritabanindaki karsiligi (yazildi, kapali)

### Kapali gelir

`charging_enabled = false` iken hicbir teklif bakiye istemez ve hicbir
ayirma yapilmaz; `fn_tu_hesap` son dalda `golge` dondurur (Asama A ile ayni).
Anahtar acik olsa da ucretsiz donem (`free_until` bos ya da gelmedi) surerken
ayirma baslamaz. Anahtar `teklif_ucreti_ayar_guncelle` ile degisir; ekrani
`/admin/bakiyeler` sayfasindaki "Tahsilat anahtari" kartidir. Acmak ayri bir
onay kutusu ister; kapatmak serbesttir.

Anahtari acmadan once saglayicinin bakiye yukleyebilecegi bir yol olmalidir.
Bugun tek yol yoneticinin elle yuklemesidir (`/admin/bakiyeler`); cevrim ici
yukleme yoktur. Yol hazir degilken anahtar acilirsa ucretsiz donem bitince
bakiyesi olmayan hicbir saglayici teklif veremez. Anahtar, kullanim kosullari
maddesi, fatura akisi ve saglayicilara duyuru tamamlanmadan ACILMAMALIDIR.

### Ucretin yasam dongusu

| Olay | Kosul | Sonuc |
| --- | --- | --- |
| Isin ilk teklifi eklenir | Tahsilat acik, ucretsiz donem bitmis, ucretsiz sayilan bir durum yok | `ayrildi`; bakiye yetmiyorsa teklif EKLENMEZ (`TU002`) |
| Musteri tarafi tutari gorur (`teklif_goruldu`) | Isin bekleyen, suresi dolmamis teklifi var | `kesildi` |
| Musteri tarafi teklifi kabul / reddeder | Teklifin suresi dolmamis | `kesildi` (goruldu kaydi olmasa da) |
| Teklif geri cekilir, suresi dolar, sistem ya da yonetici reddeder | Isin baska bekleyen, suresi dolmamis teklifi yok | `serbest` |
| Suresi gecmis teklif sonradan gorulur | - | `serbest` (kesilmez) |
| Serbest kalan ise yeni teklif eklenir | Tahsilat acik, test hesabi degil | Yeniden `ayrildi`; bakiye yetmiyorsa teklif eklenmez |
| Yonetici ucreti iade eder | `kesildi` | `iade`; para ciktigi kovalara doner |
| Yonetici ucreti iade eder | `ayrildi` | `iade`; ayrilan tutar birakilir |
| Ucret kaydi silinir (sohbet ya da hesap silinmesi) | `ayrildi` | Ayrilan tutar birakilir; defter satiri kalir |

Ayirma sirasi: once hediye kredisinin ayrilmamis kismi, kalani odenmis
bakiyeden. Kesim ve iade ayni kovalari kullanir.

Ekip uyesinin (atanan) gonderdigi teklifin ucreti, sohbetin sahibi olan
saglayicinin bakiyesinden ayrilir.

Teklifin durum degisiminde (geri cekme, kabul, ret, sure sonu) bakiye islemi
beklenmedik bir hata verirse durum degisimi ENGELLENMEZ; uyari yazilir ve
kalan ayirmayi gunluk tarama birakir. Gerekce: bakiye kaydindaki bir hata,
musterinin teklifi kabul etmesini ya da saglayicinin geri cekmesini
durdurmamalidir. Teklif eklerken ise hata eklemeyi durdurur (para ayrilmadan
ucretli teklif gitmez).

### Zamanlanmis tarama

`teklif_ucreti_serbest_tara()` her gun 00:40 UTC'de (pg_cron; teklif sure
sonu isinden 20 dakika sonra) acik teklifi kalmamis ayirmalari birakir. Olagan
yol tetikleyicidir; tarama guvenlik agidir. Yalniz servis rolu calistirir.

### Kilit sirasi

Butun para hareketleri cuzdan satirini kilitler (`FOR UPDATE`) ve kilit her
islemde EN SON alinir: talep satiri -> ucret kaydi -> cuzdan. Birden cok
saglayiciya dokunan islemler (gorulme, talep iadesi, tarama) cuzdanlari
saglayici kimligi sirasiyla kilitler. Serbest birakma, kayit kilitlendikten
sonra isin acik teklifini yeniden denetler; talebe teklif ekleme, talep
satiri kilitlendikten sonra talebin hala aktif oldugunu yeniden denetler
(iade ile ayni anda gelen teklif reddedilir).

### Hesap silme

Odenmis bakiyesi olan saglayicinin cuzdani, dolayisiyla hesabi SILINEMEZ
(`55000`); once bakiye geri odenmelidir (`bakiye_cek`). Yalniz hediye
kredisi olan cuzdan silinir. Defter satirlari her durumda kalir.

### Fonksiyonlar (Asama B)

| Fonksiyon | Kim | Ne yapar |
| --- | --- | --- |
| `bakiyem()` | Uye | Odenmis, hediye, ayrilan, kullanilabilir, cekilebilir; tahsilat acik mi, en az yukleme |
| `teklif_ucreti_onizle` (ek alanlar) | Saglayici | `tahsilat` (bu teklif ayirma yapacak mi) ve `bakiye` (yeterli mi; tutar yalniz hesap sahibine) |
| `bakiye_yukle(saglayici, tutar, hediye, referans, not)` | Yonetici | Odenmis bakiye (en az 250 TL) ya da hediye kredisi (aciklama zorunlu) |
| `bakiye_cek(saglayici, tutar, referans, not)` | Yonetici | Kullanilmayan odenmis bakiyenin geri odenmesini kaydeder; ayrilan tutar ve hediye cekilemez |
| `bakiye_duzelt(saglayici, odenmis, hediye, not)` | Yonetici | Isaretli duzeltme (defter degistirilemedigi icin ters kayit) |
| `teklif_ucreti_iade(ucret, not)` | Yonetici | Tek ucretin iadesi |
| `teklif_talebi_iade(talep, not)` | Yonetici | Talebi kapatir, butun ucretlerini iade eder |
| `teklif_ucreti_serbest_tara()` | Servis rolu | Gunluk tarama |

Yonetici fonksiyonlarinin hepsi `admin_audit_log`'a yazar. Odeme kurulusu
baglanana kadar odenmis bakiye yalniz `bakiye_yukle` ile (ornegin havale
dekontuyla) yuklenir.

Hata kodlari: `TU001` kontenjan doldu (Asama A), `TU002` bakiye yetersiz,
`TU003` kapali sohbete yazma / baglama, `TU004` sohbet alanlari talepten
farkli (son ikisi bolum 6b).

## 6. Iletisim kapisi (Asama B, 2. kisim)

Odeme platform disinda yapilacagi icin taraflar bir noktada telefon ve odeme
bilgisi paylasabilmelidir. Bugun kapi yalniz onayli rezervasyonda aciliyor.
Asama B'de kapi, o sohbetteki ucret `kesildi` oldugunda da acilir: telefon
gorunur ve mesaj suzgeci o sohbette devre disi kalir. Ucret kesilmeden once
suzgec aynen calisir; boylece ucret odenmeden iletisim kurulamaz.

Yazilmadi; mesaj suzgecinin kapanmasi KVKK acisindan Fahri'nin yanitini
bekliyor.

Teklif vermeden sohbet acip yazma yolu 2 Ocak 2027'de kapatildi (bolum 6b).
Iletisim kapisinin bundan sonraki kapsami, bolum 6b'nin sonundaki "Kalan
yollar" listesidir.

## 6b. Teklifsiz yazisma kapisi (yazildi)

Not: bu bolumdeki kural `20270104100000` gocuyle SIKILASTI (bolum 6c): teklif
vermek sohbeti artik acmaz; musteri yazmali ya da teklifi gormelidir. Asagidaki
metin ilk gocun (`20270103100000`) yazildigi haliyle durur.

Goc: `20270103100000_teklif_ucreti_teklifsiz_yazisma.sql`. Tahsilat
anahtarindan bagimsizdir; uygulandigi anda yururluktedir (ucretsiz donemde
de). Dalda; Sahne ve uretime uygulanmadi.

### Acik neydi

Teklif Topla talebinin alicisi olan saglayici, musteriyle sohbeti uygulamada
ancak teklif vererek acar. Veritabani ise sohbet satirini teklif olmadan
acmaya izin veriyordu (`conversations_insert_teklif_topla_alicisi`). Dogrudan
API cagrisi yapan saglayici, teklif ucreti dogmadan dort yoldan musteriye
icerik ulastirabiliyordu:

1. Actigi sohbete duz mesaj ya da dosya yazarak (musteriye bildirim ve
   200 karakterlik onizlemeli e-posta gider).
2. Sohbetin serbest metin alanlarina (yer, brief; sayi olarak kisi sayisi ve
   saat) yazarak. Bu alanlar musterinin sohbet sayfasinda gorunur; "Yeni
   talep" karti da yeri tasir.
3. Ajanssa: sohbete teklif dosyasi baglayip gondererek (baslik, sohbete sistem
   mesaji ve musteriye bildirim olarak gider; teklif dosyasi ucret dogurmaz).
4. Ajanssa: sohbete ekip uyesi atayarak (sohbete "... talebinizle ilgilenmek
   uzere eklendi" mesaji yazilir).

### Kural

Saglayicinin KENDI actigi sohbet, icinde saglayicinin bir teklifi ya da
musteri tarafinin bir mesaji olana kadar KAPALIDIR. Kapali sohbete saglayici
tarafi icerik koyamaz:

- duz mesaj ve dosya eklenemez (`TU003`),
- teklif dosyasi baglanamaz (`TU003`),
- ekip uyesi atanamaz (`TU003`).

Teklif her zaman eklenebilir; ucretini Asama A / B uygular. Uygulamanin
teklif akisi (sohbet -> teklif -> not mesaji -> teklif mesaji) kurala uyar.

Saglayici, sohbetin tanitici alanlarini yalniz alicisi oldugu bir talebin
degerleriyle yazabilir (`TU004`):

| Alan | Saglayici ne yazabilir |
| --- | --- |
| Tarih, etkinlik turu, brief, etkinlik bagi | Talepteki degerin aynisi |
| Yer | Talebin konum metninin bir parcasi ya da bos (uygulama metni kirpip 200 karaktere keser) |
| Butce araligi | Talebin butcesinden hesaplanan aralik, bos ya da (butce paylasiliyorsa) `open` |
| Kisi sayisi, baslangic ve bitis saati | Yalniz bosaltabilir |
| Talep turu | Yalniz `quote` |

Degisen alanlarin hepsi AYNI talepten gelmelidir. Musteri tarafi (musteri ve
kurumunun yoneticisi) alanlari eskisi gibi serbestce yazar.

Saglayicinin actigi sohbetin olusturma ve son mesaj zamani sunucu saatidir:
sohbet ileri tarihli acilip musterinin listesinin basina sabitlenemez.

Kapsam disi: musterinin actigi sohbetler, bu gocten once acilmis butun
sohbetler (isaret `false` dogar) ve oturumsuz islemler (sistem, zamanlanmis
isler, servis rolu).

### Veri modeli

`conversations.opened_by_provider` (boolean, varsayilan `false`): satiri
saglayici tarafi mi ekledi. Istemci secemez: ekleme tetikleyicisi degeri
oturumdan belirler; sutunun guncelleme yetkisi yoktur.

Isaret sutunu yerine "sohbette musteri mesaji ve teklif yok" olcutu tek basina
kullanilamadi: musterinin actigi ama icinde henuz mesaj olmayan sohbetler ve
tohum / test verisindeki bos sohbetler de kapali sayilirdi (onceki uc davranis
dosyasi, sistemin actigi bos sohbete teklif dosyasi baglar; o olcut bunlari
reddederdi). Isaret sayesinde kural yalniz bu gocten sonra saglayicinin actigi
sohbetlere uygulanir; uretimdeki hicbir sohbet etkilenmez.

| Nesne | Is |
| --- | --- |
| `fn_tu_sohbet_kapali(sohbet)` | Saglayici acti, teklif yok, gondereni saglayici olmayan mesaj yok |
| `fn_tu_butce_araligi(paylas, alt, ust)` | Talebin butcesinden aralik anahtari; uygulamadaki `budgetToRangeKey` ile ayni esikler |
| `trg_tu_sohbet_ekleme`, `trg_tu_sohbet_guncelleme` (conversations) | Isareti yazar; saglayicinin yazdigi alanlari talebe gore dogrular |
| `trg_tu_teklifsiz_mesaj` (messages) | Kapali sohbete saglayicinin duz mesaj ve dosyasini reddeder |
| `trg_tu_teklif_dosyasi_sohbeti` (proposals) | Kapali sohbete teklif dosyasi baglanmasini reddeder |
| `trg_tu_atama_sohbeti` (conversation_assignees) | Kapali sohbete ekip atamasini reddeder |

Sohbete yazilan butun sistem mesajlarinin gondereni saglayicidir (teklif
durumu, teklif dosyasi, atama); gondereni saglayici olmayan her mesaj musteri
tarafindandir. Bu yuzden saglayicinin kendi mesajlari sohbeti acmaz.

### Uygulama

Akis degismedi; eski uygulama koduyla da uyumludur (uygulamanin yazdigi
degerler kurala uyar). Eklenen yalniz hata iletileridir
(`app/lib/teklif-ucreti.ts`): mesaj ve dosya gonderiminde ve ekip atamasinda
`TU003`, sohbet acilirken `TU004`. Arayuzde `TU003` yalniz yarim kalmis bir
teklif denemesinden kalan bos sohbette gorulebilir.

### Kalan yollar ve karar (2 Ocak 2027)

Bu goc yalniz "hic teklif vermeden" icerik ulastirma yollarini kapatir.
Asagidaki yollar o gocten sonra acikti; cogu normal arayuzden yapilabiliyordu.
Guven 2 Ocak 2027'de oneriyi onayladi: 1, 2 ve 3 KAPATILDI (bolum 6c); 4, 5
ve 8 simdilik ACIK birakildi (mevcut iliskileri ve teklif oncesi sorulari da
keserdi; canlida olcumden sonra yeniden bakilacak); 6 ve 7 degismedi.

| No | Yol | Bugunku onlem |
| --- | --- | --- |
| 1 | Teklif verip (ucret ayrilir) notuna ya da sonraki mesaja iletisim bilgisi yazmak, musteri gormeden teklifi geri cekmek: ucret serbest kalir, mesaj musteride kalir | Mesajdaki iletisim bilgisi yoneticiye otomatik bildirilir (Duzeltme 40). Uygulamanin icerik suzgeci sohbet mesajlarini keser; teklif notu ve teklifin aciklamasi suzgecten GECMEZ |
| 2 | Teklif notu musteriye e-postada 200 karakterlik onizlemeyle gider; musteri Kashe'ye girmeden okur, gorulme kaydi olusmaz | Yok |
| 3 | Hic gorulmeden geri cekilen ya da suresi dolan teklifin tutari ve aciklamasi musteriye gorunmeye devam eder | Yok |
| 4 | Onceki isten sohbeti olan saglayici, yeni talebe teklif vermeden eski sohbetten yazabilir | Icerik suzgeci ve otomatik bildirim |
| 5 | Musterinin dogrudan actigi sohbette saglayici fiyati duz mesajla yazabilir (dogrudan teklif ucretlidir ama teklif vermek zorunlu degildir) | Icerik suzgeci ve otomatik bildirim |
| 6 | Saglayicinin actigi bos sohbet musterinin mesaj listesinde gorunur (icinde yalniz musterinin kendi talep bilgisi vardir). Musteri yazarsa sohbet acilir | Kapali sohbete icerik konamaz; bildirim ve e-posta gitmez; sohbet listenin basina sabitlenemez |
| 7 | Ajans, musterinin yazdigi sohbette teklif yerine ucretsiz teklif dosyasi gonderebilir (bolum 1, karar 3). `proposal_create` fonksiyonunun alici argumani dogrulanmiyor (uygulama hep bos gonderir; aliciya bildirim gitmez) | Karar 3; arguman kucuk bir sikilastirma adayi |
| 8 | Talep sahibi yayinda bir saglayiciysa (or. ajans), alici saglayici ona profil sayfasindan MUSTERI olarak yazabilir; ters yonde ayri bir sohbet acilir | Icerik suzgeci ve otomatik bildirim |

Oneri (Claude) - "saglayicinin yazdigi icerik, ucret kesilmeden musteriye
ulasmaz":

- Saglayici, musteri teklifi gorene ya da sohbete yazana kadar duz mesaj ve
  dosya gonderemez; teklif notu ayri mesaj olarak degil teklifin icinde
  tasinir (1 ve 2 kapanir).
- Hic gorulmeden geri cekilen ya da suresi dolan teklifin icerigi musteriye
  gosterilmez (3 kapanir).
- Teklif notu ve aciklamasi da icerik suzgecinden gecer. UYGULANMADI:
  teklifin icerigi artik yalniz teklif gorulunce (ucretin kesildigi anda)
  okunabiliyor; ucret kesildikten sonra iletisim paylasimi zaten iletisim
  kapisinin konusudur (bolum 6). Suzgec ayrica tutar ve sure iceren teklif
  metinlerinde yanlis alarm riski tasir.
- 4, 5 ve 8 urun kararidir: saglayici eski sohbetten, musterinin actigi
  sohbetten ya da talep sahibinin profilinden teklif vermeden yazabilsin mi.
  Armut'ta yazamaz.
- 6 icin: teklifle sohbetin tek islemde acilmasi (tek fonksiyon) ya da kapali
  sohbetin musteriden gizlenmesi. Riski dusuk; digerlerinden sonra.

Oneri, saglayicinin yapabildigi bir seyi (teklifin yanina serbest mesaj)
kisitladigi icin kurucu karari beklendi; onaydan sonra uygulandi (bolum 6c).

## 6c. Gorulmeden icerik ulasmaz (yazildi)

Goc: `20270104100000_teklif_ucreti_gorulmeden_icerik.sql`. Tahsilat
anahtarindan bagimsizdir. Dalda; Sahne ve uretime uygulanmadi.

### Kural

- Saglayicinin actigi sohbet, musteri tarafi yazana ya da saglayicinin bir
  teklifini GORENE (ya da kabul / reddedene) kadar kapalidir. Teklif vermek
  sohbeti acmaz. Kapali sohbete saglayici tarafi duz mesaj ve dosya yazamaz,
  teklif dosyasi baglayamaz, ekip uyesi atayamaz (`TU003`). Saglayici tarafi,
  sohbetin saglayicisi ve atanmis ekip uyeleridir.
- Teklifin notu teklifin icindedir (`quotes.note`, en cok 2.000 karakter);
  ayri mesaj degildir. Teklifle birlikte gorunur, teklifle birlikte gizlenir.
- Teklifin sohbetteki mesaj satirinin govdesi sabittir ("Teklif gonderildi");
  istemci serbest metin yazamaz.
- Hic gorulmeden sona eren teklifi (geri cekildi, suresi doldu ya da suresi
  gecti) musteri tarafi OKUYAMAZ; teklifin mesaj satirini ve sozlesme ekini
  de. Durum satiri ("Teklif geri cekildi", "Teklif suresi doldu") gorunur
  kalir. Saglayici tarafi kendi teklifini gormeye devam eder.
- Musterinin gordugu ya da yanitladigi teklif sonradan geri cekilse de
  gorunur kalir.

Bu gocten once olusturulmus teklifler gizlenmez (gecmis gorunur kalir;
`offer_fee_settings.unseen_hidden_from` gocun uygulandigi andir). Musterinin
actigi ve onceden acilmis sohbetlerde yazisma kurali degismedi.

### Neden boyle

"Ucret, musteri tutari gordugunde kesilir" kurali ancak gorulmeyen icerik
musteriye baska yoldan ulasmiyorsa anlamlidir. Uc yol vardi (bolum 6b, kalan
yollar 1 - 3): teklifin notu ayri bir duz mesajdi ve saglayici teklifi geri
cekince musteride kaliyordu; not e-postada onizlemeyle gidiyordu; gorulmeden
biten teklifin tutari ve aciklamasi okunabiliyordu. Incelemede bir yol daha
cikti: e-posta bildirimi (edge fonksiyonu) okunmamis BUTUN mesajlarin govdesini
onizleme olarak gonderiyor; teklif mesajinin govdesini uygulama sabit yazar ama
dogrudan API cagrisiyla serbest metin yazilabiliyordu. Govde artik veritabaninda
sabitlenir.

### Veri modeli

| Nesne | Is |
| --- | --- |
| `quotes.note` | Teklifin notu. Uyeler ekleyebilir, guncelleyemez |
| `offer_fee_settings.unseen_hidden_from` | Gizleme kuralinin baslangici (gocun uygulandigi an) |
| `quotes_gorulmeden_biten_gizli` (quotes, kisitlayici okuma politikasi) | Gorulmeden sona eren teklifi yalniz saglayici tarafi okur |
| `messages_gizli_teklif_mesaji` (messages, kisitlayici okuma politikasi) | Gizli teklifin mesaj satirini (ve ekini) yalniz saglayici tarafi okur |
| `fn_tu_saglayici_tarafi`, `fn_tu_teklif_gizli`, `fn_tu_gizleme_baslangici` | Politika yardimcilari (politikalar cagirdigi icin uyeler calistirabilir) |
| `fn_tu_sohbet_kapali` (yeniden tanimlandi) | Saglayici acti; gorulmus / yanitlanmis teklif yok; musteri tarafi yazmadi |
| `fn_tu_teklifsiz_mesaj` (yeniden tanimlandi) | Atanmis uye de saglayici tarafi; teklif mesajinin govdesi sabit |
| `sohbet_kapali(sohbet)` | Saglayici tarafinin ekrani icin: yazisma kapali mi |
| `quotes-expire-hourly` (pg_cron) | Suresi gecen teklifler saatte bir `expired` olur (gunluk is yerinde) |

Kisitlayici politika, var olan okuma politikalarina EK kosuldur; onlari
degistirmez. Geri almak icin iki `DROP POLICY` yeter (belge 58).

"Gorulme" tanimi degismedi: `teklif_goruldu` ve ucretin yasam dongusu (Asama
B) ayni. Musteri sayfalari teklifleri veritabanindan okudugu icin gizli bir
teklifin kimligini alamaz; bu yuzden gizli teklif goruldu diye isaretlenemez.
(Musteri saglayiciyla anlasip dogrudan API cagrisi yaparsa isaretleyebilir;
bu, ucretten kacma yolu degildir: o durumda taraflar zaten anlasmistir.)

### Uygulama

- Teklif Topla yaniti (`submitOffer`): not tekliften ayri mesaj olarak degil
  teklifin icinde (`note`) yazilir. Goc uygulanmamis veritabaninda eski yol
  (duz mesaj) kullanilir.
- Teklif karti (`quote-message.tsx`): not "Not" basligiyla gosterilir.
- Sohbet sayfasi (saglayici tarafi): yazisma kapaliysa ustte aciklama cikar.
- Teklif penceresi: alan adi "Teklif notun"; altinda kuralin aciklamasi.
- `TU003` iletileri yeni kurala gore yazildi.
- Musteri ekranlari degismedi: gizli teklif veritabanindan gelmedigi icin
  listelerde ve sohbette kendiliginden yer almaz (teklif detay sayfasi teklifi
  olmayan aliciyi zaten listelemiyordu).

### Davranis degisikligi

- Saglayici: Teklif Topla teklifinden sonra musteri teklifi gorene ya da
  yazana kadar o sohbete mesaj ve dosya gonderemez; notunu teklifin icine
  yazar. Teklifini guncelleyip yeniden gonderebilir.
- Musteri: gormeden suresi dolan ya da geri cekilen teklifin tutarini ve
  aciklamasini goremez; sohbette yalniz durum satirini gorur. Teklif icin
  saglayiciya yazabilir (yazinca sohbet acilir).
- Ajans: teklif dosyasi ve ekip atamasi da musteri teklifi gorene ya da yazana
  kadar bekler.

### Sinirlar

- Suresi gecen teklif hemen gizlenir; "Teklif suresi doldu" satiri ise durum
  `expired` olunca (en gec bir saat sonra) yazilir. Arada musteri sohbette
  teklife dair bir iz gormez.
- Goc uretime uygulandiktan sonra, yeni uygulama kodu birlestirilene kadar
  eski kod Teklif Topla notunu duz mesaj olarak yazmayi dener; yeni acilan
  sohbette veritabani reddeder ve not yazilmaz (eski kod bu hatayi yok sayar,
  teklif gider). Canliya alma sirasinda bu aralik kisadir (belge 58).
- Bolum 6b'deki kalan yollar 4, 5, 6, 7 ve 8 aciktir.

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
Asama B ekranlari (yazildi, tarayicida denenmedi). Ortak parca:
`app/lib/bakiye.ts` (okunan satirlarin tipleri, hareket metinleri, elle
girilen tutarin okunmasi; hesap yok).

- `/bakiye` (saglayici): kullanilabilir, odenmis, hediye ve ayrilan tutar;
  bekleyen tekliflere ayrilan ucretler; son 100 hareket (ucretin sohbetine
  baglanti). Tahsilat hic baslamamis ve hareket yoksa yalniz "tahsilat henuz
  baslamadi" der. Yukleme dugmesi YOK: cevrim ici yukleme gelene kadar
  `info@kashe.net` adresine yonlendirir (gecici surec; kurucu onayi bekliyor).
  MENUDE BAGLANTISI YOK: tahsilat acilirken satici ve ajans menusune
  eklenecek. Bugun yalniz ucret kutusundaki "Bakiye sayfasi" baglantisindan
  (tahsilat acikken) ve adresinden acilir.
- `/admin/bakiyeler`: tahsilat durumu ve toplamlar; bakiyesi olan
  saglayicilar; ad, firma ya da e-postayla saglayici arama (ilk yukleme
  icin); "Tahsilat anahtari" karti (anahtar ve en az yukleme).
- `/admin/bakiyeler/[id]`: saglayicinin bakiyesi; yukleme (odenmis ya da
  hediye), geri odeme ve duzeltme formu; para hareketi olan teklif ucretleri
  ve iade dugmeleri (tek ucret ya da talebin tamami); defter.
- Yonetici islemleri iki adimlidir: form once islemin ozetini gosterir, ikinci
  dugme kaydeder. Gerekce: defter satiri degistirilemez. Tutarda ondalik
  ayirici virguldur; "1250.50" gibi belirsiz yazim reddedilir (nokta binlik
  sayilsaydi 125.050 TL okunurdu).
- Yoneticinin yazdigi aciklama saglayicinin bakiye sayfasinda gorunur;
  sistemin yazdigi notlar gorunmez.

Teklif akisindaki baglantilar (tahsilat kapaliyken hicbiri gorunmez):

- Ucret kutusu: tahsilat aciksa "Teklifi gonderdiginde bu tutar bakiyenden
  ayrilir; musteri teklifini gordugunde kesilir..." ve kullanilabilir bakiye
  satiri. Bakiye yetmiyorsa uyari cikar ve gonder dugmesi kapanir (iki teklif
  penceresinde de). Ekip uyesi bakiyenin tutarini gormez.
- Onceki teklifi gorulmeden sona eren iste kutu, yeni teklifin ucreti
  yeniden ayiracagini soyler.
- `submitOffer` ve sohbet ici teklif: `TU002` icin Turkce mesaj; `submitOffer`
  sohbeti acmadan once bakiyeye de bakar.
- `/admin/teklif-ucretleri`: salt okunur "Bakiye ve tahsilat" karti
  (tahsilat acik mi; toplam odenmis bakiye, hediye kredisi, ayrilan) ve
  Bakiyeler sayfasina baglanti. Durum dagiliminda yeni dort durumun Turkce
  adi.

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

### Asama B, 1. kisim

`asama54-teklif-ucreti-bakiye-kontrol.sql` (dal ve uretim, salt okuma): 19
kontrol (RLS, politikalar, yetkiler, sutunlar, kisitlar, tetikleyiciler,
fonksiyon yetkileri, search_path, tekillik indeksleri; dort tutarlilik
denetimi: cuzdan = defter toplami, defter zinciri, ayrilan = ayrilmis
ucretler, tek kesim / tek iade) ve 6 bilgi satiri. Hepsi ESIT.

`asama54b-teklif-ucreti-bakiye-davranis.sql` (YALNIZ Sahne; tek islem, sonda
ROLLBACK): 80 test. Son satir `999|OZET|80 GECTI / 80`. Bolumler: kapali
gelir, yukleme ve erisim, ayirma, kesim, serbest birakma, iade, cekim ve
duzeltme, degismezler ve koruma.

2 Ocak 2027'de yerel test veritabaninda alinan sonuclar:

| Denetim | Sonuc |
| --- | --- |
| Goc iki kez ust uste uygulandi | Hatasiz |
| `asama54` (bos, ucret kaydi olan ve gercek cuzdan / defter satiri olan uc veritabaninda) | 19 ESIT |
| `asama54b` (iki kez ust uste; sonrasinda iz yok) | 80 GECTI / 80 |
| `asama54b`, ucret kaydi olan veritabaninda | 80 GECTI / 80 |
| `asama53` ve `asama53b`, Asama B gocunden sonra (tahsilat kapali) | 15 ESIT; 101 GECTI / 101 |
| Onceki 28 davranis dosyasi, Asama B gocunden sonra | Ayni: 742 GECTI; `asama26b` 12 / 26 (beklenen) |
| Goc zinciri ve iki ucret gocu uygulanmis bos veritabanina Sahne tohumlari | Yuklendi; `asama53`, `asama53b`, `asama54`, `asama54b` ayni sonucu verdi |
| Degisim denemesi: goc 54 ayri bicimde bozuldu | 54'u de yakalandi |
| Es zamanlilik: ayni saglayicidan ayni anda iki teklif, bakiye birine yetiyor | Biri kabul, digeri `TU002`; ayrilan tutar tek |
| Es zamanlilik: dort saglayici ayni talebe | Siralar 1-4, dort ayirma, kilitlenme yok |
| Es zamanlilik: musteri gorurken saglayici geri cekiyor | Hangisi once gelirse o gecerli; cift hareket yok |
| Es zamanlilik: iki musteri ayni bes saglayicinin tekliflerini ters sirayla goruyor (8 kez) | 10 kesim, kilitlenme yok |
| Es zamanlilik: yonetici talebi iade ederken yeni teklif geliyor | Teklif reddedildi; denetim kaldirilinca kapanan talebe ayirma yapildigi goruldu |

Degisim denemelerinde katmanli korumalar birlikte kaldirildi: bakiye
yeterliligi uc katmanda (ayirma, yazici, tablo kisiti), cift yukleme ve cift
kesim iki katmanda (fonksiyon ve tekillik indeksi) denetlenir.

Uygulama (2 Ocak 2027): tsc 0 hata; eslint 0 hata (8 dosya; 2 uyari bu
turdan once de vardi). Sayfalar TARAYICIDA DENENMEDI.

Bakiye ekranlari (2 Ocak 2027): tsc 0 hata; eslint 0 hata, 0 uyari (8 yeni,
4 degisen dosya). Uygulamanin gonderdigi fonksiyon arguman adlari ve okudugu
sutun ve alanlar, yerel veritabaninda saglayici, musteri ve yonetici
kimligiyle yapilan gercek cagrilarla karsilastirildi: hepsi tutuyor. Tutar
okuyucu sinir degerleriyle ve 100.000 rastgele tutarla denendi. Sayfalar
TARAYICIDA DENENMEDI.

### Teklifsiz yazisma kapisi

`asama55-teklifsiz-yazisma-kontrol.sql` (dal ve uretim, salt okuma): 10
kontrol (isaret sutunu ve yetkisi, bes tetikleyici, izlenen on sutun, fonksiyon
yetkileri, search_path; uc tutarlilik denetimi: kapali sohbette duz mesaj,
teklif dosyasi bagi ve ekip atamasi yok) ve 2 bilgi satiri. Hepsi ESIT.

`asama55b-teklifsiz-yazisma-davranis.sql` (YALNIZ Sahne; tek islem, sonda
ROLLBACK): 103 test. Son satir `999|OZET|103 GECTI / 103`. Bolumler: kapi
(mesaj ve dosya), alanlar sohbet acarken, alanlar var olan sohbette, ajans
(teklif dosyasi ve ekip atamasi), yardimcilar. Dosya, bolum 6c'nin kuralina
gore guncellendi (teklif vermek sohbeti acmaz); iki goc de uygulanmis
veritabaninda calisir.

2 Ocak 2027'de, yalniz ilk goc uygulanmisken alinan sonuclar (`asama55b` o
sirada 96 testti):

| Denetim | Sonuc |
| --- | --- |
| Goc iki kez ust uste uygulandi | Hatasiz |
| `asama55` (iki veritabaninda) | 10 ESIT |
| `asama55b` (iki veritabaninda; sonrasinda iz yok) | 96 GECTI / 96 |
| `asama53`, `asama53b`, `asama54`, `asama54b`, bu gocten sonra | 15 ESIT; 101 GECTI / 101; 19 ESIT; 80 GECTI / 80 |
| Onceki 28 davranis dosyasi, bu gocten sonra | Ayni: 742 GECTI; `asama26b` 12 / 26 (beklenen) |
| Goc zinciri ve uc ucret gocu uygulanmis bos veritabanina Sahne tohumlari | Yuklendi; butun dosyalar ayni sonucu verdi |
| Degisim denemesi: goc 63 ayri bicimde bozuldu | 63'u de yakalandi |
| Uygulamanin sohbet yazimi (submitOffer) tohumdaki 29 yanitlanmamis alici icin birebir benzetildi; yer, butce, brief ve etkinlik bagi cesitlendirildi | 29'u da kabul edildi (22 yeni sohbet, 7 guncelleme) |

Ilk denemede onceki iki davranis dosyasi (`asama35b`, `asama36b`) kaldi: butce
paylasilan talepte sohbetin butce araligini bosaltiyorlardi ve kural bunu
reddediyordu. Kural, araligin bosaltilmasina izin verecek bicimde duzeltildi
(bos deger bilgi tasimaz). Bu iki dosya uygulamanin guncelleme satirini
yazdigi icin, kuralin uygulamayla uyumunun da kanitidir.

Uygulama (2 Ocak 2027): tsc 0 hata; eslint 0 hata (3 dosya; 2 uyari bu turdan
once de vardi). Tarayicida DENENMEDI.

### Gorulmeden icerik ulasmaz

`asama56-gorulmeden-icerik-kontrol.sql` (dal ve uretim, salt okuma): 10
kontrol (not sutunu ve yetkisi, gizleme baslangici, iki kisitlayici politika,
fonksiyon yetkileri, search_path; iki tutarlilik denetimi: kapali sohbette
saglayici tarafinin duz mesaji, teklif dosyasi bagi ve ekip atamasi yok) ve 5
bilgi satiri. Hepsi ESIT.

`asama56b-gorulmeden-icerik-davranis.sql` (YALNIZ Sahne; tek islem, sonda
ROLLBACK): 60 test. Son satir `999|OZET|60 GECTI / 60`. Bolumler: not ve
teklif mesaji, gizleme, kapali sohbet ve saglayici tarafi.

2 Ocak 2027'de yerel test veritabaninda alinan sonuclar:

| Denetim | Sonuc |
| --- | --- |
| Goc iki kez ust uste uygulandi | Hatasiz |
| `asama56` ve `asama55` (uc veritabaninda) | 10 ESIT; 10 ESIT |
| `asama56b`; guncellenen `asama55b` (sonrasinda iz yok) | 60 GECTI / 60; 103 GECTI / 103 |
| `asama53`, `asama53b`, `asama54`, `asama54b`, bu gocten sonra | 15 ESIT; 101 GECTI / 101; 19 ESIT; 80 GECTI / 80 |
| Onceki 28 davranis dosyasi, bu gocten sonra | Ayni: 742 GECTI; `asama26b` 12 / 26 (beklenen) |
| Sifirdan kurulum: goc zinciri, dort ucret gocu, sonra Sahne tohumlari | Yuklendi; butun dosyalar ayni sonucu verdi. Tohumdaki 45 gorulmeden bitmis teklifin hicbiri gizlenmedi (hepsi baslangictan once olusturulmus) |
| Degisim denemesi: goc 42 ayri bicimde bozuldu | 42'si de yakalandi |
| Yeni teklif akisi tohumdaki 22 alici icin bastan sona benzetildi (sohbet, notlu teklif, teklif mesaji, alici satiri; gorulmeden mesaj; musteri okur ve gorur; gorulunce mesaj) | 22'sinde de beklenen sonuc |
| Saatlik sure sonu isinin komutlari yerel zamanlayici taklidinde calistirildi | Is bir kez kuruldu (yinelenince cogalmadi) |

Uygulama (2 Ocak 2027): tsc 0 hata; eslint 0 hata (6 dosya; 1 uyari bu turdan
once de vardi). Tarayicida DENENMEDI.

## 9. Acik sorular

| Soru | Kime |
| --- | --- |
| On odemeli bakiye 6493 sayili Kanun kapsamina girer mi | Fahri |
| Fatura bakiye yuklenirken mi, ucret kesilirken mi; tutarlar KDV dahil mi | Muhasebeci |
| Kullanim kosullarina teklif ucreti maddesi; "komisyon alma" hakkinin yerine | Fahri |
| Odeme kurulusu ve sozlesmesi (kodda iyzico geciyor) | Fahri |
| Mesaj suzgecinin ucret kesilen sohbette kapanmasi KVKK acisindan uygun mu | Fahri |
| Odenmis bakiyesi olan saglayici hesabini sildirmek isterse surec (once geri odeme) | Fahri |
| Cevrim ici yukleme gelene kadar bakiye nasil yuklenecek (bakiye sayfasi gecici olarak info@kashe.net adresine yonlendiriyor) | Guven, Fahri |
| Eski sohbetten, musterinin actigi sohbetten ve talep sahibinin profilinden teklifsiz yazma (bolum 6b, kalan yollar 4, 5 ve 8): simdilik acik; canlida olcumden sonra yeniden bakilacak | Guven, Fahri |

Kapanan sorular (1 Ocak 2027): kategori referans tutari, "herkese gonder"
ust siniri, ajansin yanit bicimi - bkz. bolum 1.

Kapanan sorular (2 Ocak 2027, Guven): Asama B kurallari yazildigi haliyle
onaylandi. Ayrilan tutar teklifin gecerlilik suresi dolunca ya da teklif geri
cekilince serbest kalir; "yanit suresinden 7 gun sonra" ve "talep iptalinde
hemen" serbest birakma uygulanmaz.

Kapanan sorular (2 Ocak 2027, Claude): saglayicinin teklif vermeden sohbet
acip yazmasi veritabaninda kapatildi (bolum 6b).

Kapanan sorular (2 Ocak 2027, Guven): teklif verildikten sonra icerigin ucret
kesilmeden musteriye ulasmasi icin onerilen kural onaylandi ve uygulandi
(bolum 6c). Kalan yollar 4, 5 ve 8 simdilik acik birakildi.

## 10. Siradaki adimlar

1. Canliya cikista: goc diger yedi gocle birlikte uygulanir; ekranlar
   onizleme turunda denenir (`58-canliya-alma-sirasi.md`). Ucretsiz donemin
   son gunu (canliya cikis + 3 ay) `/admin/teklif-ucretleri` sayfasindan
   yazilir; yazilana kadar ucretsiz donem acik sayilir.
2. Canliya cikistan sonra ilk ay sonunda olcumler finansal modele yazilir.
3. Asama B, 1. kisim: goc diger gocle birlikte uygulanir; tahsilat kapali
   kalir. Uretimde `asama54` K20 satiri `false` gostermelidir.
4. Teklifsiz yazisma kapisi ve gorulmeden icerik ulasmaz: iki goc digerleriyle
   birlikte uygulanir. Sahne'de `asama55`, `asama55b`, `asama56`, `asama56b`;
   uretimde `asama55` ve `asama56` kosulur (K01 - K10 ESIT).
5. Asama B'nin kalani (acik sorular yanitlandiktan sonra): odeme kurulusu ve
   cevrim ici yukleme, fatura, iletisim kapisi (bolum 6b'deki kalan yollar),
   `/bakiye` icin menu baglantisi, tahsilat baslangicinin saglayicilara
   duyurulmasi. Hepsi ucretsiz 3 ay bitmeden hazir olmalidir; tahsilat
   anahtari en son acilir.
