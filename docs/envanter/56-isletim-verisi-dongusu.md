# 56 - Isletim verisi dongusu

Tarih: 27 Aralik 2026
Revizyon plani: R6.4
Goc: `20261229100000_revizyon_r64_isletim_etiketleri.sql`
Test: `asama52-r64-kontrol.sql`, `asama52b-r64-davranis.sql` (26 test)

## Soru

Platformda biriken kayitlar hangi etikete donusur, bu etiketleri kim gorur,
egitim ve test icin nasil ayrilir?

## Kisa yanit

- Iki etiket turu var: eslestirmede gosterilen adayin SONUCU (cekirdek 3) ve
  modelin cikardigi alanlarin kullanici onayindan sonraki DURUMU (cekirdek 2).
- Yeni veri toplanmiyor. Etiketler, platformun zaten tuttugu iki kayittan
  (`analytics_events`, `event_spec_versions`) okunuyor.
- Etiket ciktilarinda kisi, saglayici, etkinlik ya da talep kimligi yok; ham
  talep metni ve alan degerleri de yok.
- Egitim / test ayrimi etkinlige (duzeltmede talebe) gore ve degismez bir
  kuralla yapiliyor; yaklasik %20 test.
- Sahne verisinde bugun 370 gosterim ve 28 tiklama var; teklif ve sonrasi
  asamaya bagli etiket 0 (asagida "Sinirlar").

## Sinyal -> etiket

| Sinyal | Kaynak | Etiket | Cekirdek |
|---|---|---|---|
| Aday gosterildi | `match_shown` | 0 | 3 |
| Aday tiklandi | `match_clicked` | 1 | 3 |
| Saglayici teklif verdi | `quote_created`, `proposal_sent` | 2 | 3 |
| Teklif kabul edildi | `quote_accepted`, `proposal_approved`, `booking_created` | 3 | 3 |
| Is tamamlandi | `booking_completed` | 4 | 3 |
| Teklif reddedildi | `quote_declined`, `proposal_declined` | isaret: `reddedildi` | 3 |
| Rezervasyon iptal edildi | `booking_cancelled` | isaret: `iptal_edildi` | 3 |
| Kullanici alani degistirmedi | model surumu = onayli surum | `onaylandi` | 2 |
| Kullanici alani degistirdi | model surumu <> onayli surum | `duzeltildi` | 2 |
| Kullanici alan ekledi | modelde yok, onayli surumde var | `eklendi` | 2 |
| Kullanici alani cikardi | modelde var, onayli surumde yok | `silindi` | 2 |
| Ekip secimi ve onayi | `crew_selected`, `crew_confirmed`, `crew_declined` | henuz etikete donusmuyor | 1 |

Etiket duzeyi en ileri asamadir: tamamlanan bir is 4 alir, arada tiklama
kaydi olmasa da. Ret ve iptal duzeyi dusurmez; ayri isaret olarak tasinir.

## Bag kurali

Siralama etiketi, gosterim ile sonucu **ayni etkinlik + ayni saglayici**
uzerinden baglar. Duzeltme etiketi, bir talepteki **son model surumunu**
(`model_id` dolu) **gecerli kullanici surumuyle** (`model_id` bos,
`is_current`) alan alan karsilastirir. Kullanici onayi olmayan talep etiket
uretmez.

## Sinirlar

1. Etkinlik disinda baslayan gorusmeler baglanamaz. Musteri saglayiciya
   Kesfet ya da profil sayfasindan ulasirsa gorusmede etkinlik kimligi olmaz;
   o teklifin sonucu hicbir gosterime yazilmaz. Etkinlik sayfasindaki aday
   panelinden baslayan gorusmeler etkinlik kimligini tasir.
2. Sahne verisinde 348 teklif olayinin hicbirinde etkinlik kimligi yok; bu
   yuzden Sahne'de teklif ve sonrasi etiket 0 cikiyor. Davranis testi bagi,
   test icinde ekledigi olaylarla sinar. Canli veride bu oranin ne oldugu
   canli acildiginda `isletim_etiket_ozeti()` ile okunacak.
3. Teklif Topla (toplu teklif talebi) eslestirme kosusuna bagli degil; o
   yoldan gelen sonuclar siralama etiketine girmez.
4. Ayni aday bir etkinlikte birden cok kosuda gosterildiyse sonuc her
   gosterime yazilir.
5. Etiket nedensellik degildir: musteri saglayiciyi eslestirme disinda da
   bulmus olabilir. Ogrenen siralama denenirken bu ayrica ele alinmali.
6. Duzeltme etiketi alan duzeyindedir ("city duzeltildi"). Degerin kendisi
   (hangi sehirden hangisine) ciktiya girmez; deger gerektiren bir egitim
   icin ayri bir karar ve hukuk gorusu gerekir.

## Anonimlik

- Ciktilarda `uuid` sutunu yok (asama52 K4). Kimliklerin yerine o sorguya ozgu
  sira numaralari gelir: `kosu_no`, `etkinlik_no`, `saglayici_no`, `talep_no`.
  Numaralar bir sonraki sorguda ayni kisiyi gostermez.
- Ham talep metni (`event_briefs.raw_text`) ve alan degerleri donmez
  (asama52b 19).
- Test hesaplarinin ve yoneticilerin baslattigi gosterimler ve talepler
  etikete girmez (asama52b 21, 22).
- Kalan risk: az sayida etkinlik varken rol, gun ve sira bilgisi birlikte bir
  etkinligi tanitabilir. Etiketler bu yuzden yalniz yoneticiye aciktir ve
  ucuncu kisilerle paylasilmadan once yeniden degerlendirilmelidir.

## Egitim / test ayrimi

- Birim etkinliktir (duzeltmede talep): bir etkinligin butun adaylari ayni
  bolume duser. Satir bazinda ayirmak ayni etkinligin adaylarini iki tarafa
  dagitir ve olcumu sisirir.
- Kural: kimligin md5 ozetinin ilk 32 biti 5'e tam bolunuyorsa `test`, degilse
  `egitim` (`fn_r64_bolum`). Kural kayda bagli degildir; yeni veri geldikce
  eski kayitlarin bolumu degismez.
- Test bolumu model ya da kural ayarlanirken KULLANILMAZ; yalniz son olcumde
  bakilir.

## Esikler

- Cekirdek 3 (sonuctan ogrenen siralama): devreye alma onerisi en az 500
  "etiketli sonuc". Tanim: etiketi 2 ve ustu olan gosterim (en az teklif
  asamasi). Sahne: 0. `isletim_etiket_ozeti()` bu sayiyi ve esigi birlikte
  dondurur.
- Cekirdek 2 (talepten ozellik cikarimi): alan bazinda duzeltme orani, R6.2'de
  elle etiketlenen kume ile birlikte okunur. Tek basina esik konmadi.

## Aydinlatma (hukuk gorusu bekler: Fahri)

1. Kimliksiz islem kayitlarinin siralama kurallarini iyilestirmek icin
   kullanilmasi, KVKK metnindeki "kullanici deneyiminin iyilestirilmesi ve
   hizmet kalitesinin artirilmasi" amacinin kapsaminda mi, ayri bir cumle
   gerekir mi?
2. Ileride ham talep metni ya da alan degerleri egitim icin kullanilmak
   istenirse (bugun KULLANILMIYOR) acik riza gerekir mi?

Kashe, hazir model saglayicisina egitim verisi olarak ayrica veri gondermez;
model cagrilari yalniz yanit uretmek icindir.

## Sorgular

Uygulama uzerinden yalniz yonetici cagirabilir. SQL Editor ve servis anahtari
da cagirabilir (bu iki yol alttaki tablolari zaten okuyabilir).

```sql
-- ozet: sayilar, esik, alan bazinda duzeltme
SELECT public.isletim_etiket_ozeti(180);

-- siralama etiketleri (satir basina bir gosterim)
SELECT * FROM public.isletim_siralama_etiketleri(180);

-- duzeltme etiketleri (satir basina bir talep alani)
SELECT * FROM public.isletim_duzeltme_etiketleri(180);
```

Uretimde bu uc sorgu salt okumadir ve calistirilabilir. `asama52b` uretimde
CALISTIRILMAZ.

## Yerel dogrulama (27 Aralik 2026)

- Goc `kashe_h31` uzerine iki kez uygulandi (cikis 0).
- asama52: K1-K7 ESIT. asama52b: 26/26.
- Mutasyon (18): yonetici kontrolu yok (2), tiklama bagi bozuk (6), duzey
  yanlis (7, 10), ayrim satira gore (11, 12), test hesabi suzgeci yok (21),
  bag yalniz saglayiciyla (7, 8, 9), duzeltme karsilastirmasi ters (15, 18),
  ilk model surumu kullanilir (18), gecerli surum model surumu olsa da
  sayilir (23), duzeltmede test hesabi suzgeci yok (22), etiketli sonuc tanimi
  genis (20), ret isareti yok (8), gun siniri yok (14), ayrim orani yanlis
  (12 + K5), onceki surum model olmasa da alinir (24), yetki fonksiyonu hep
  dogru (2, 3, 4, 25), uyeler yetkili sayilir (2, 3, 4, 25), dogrudan baglanti
  yolu yok (26). Hepsi yakalandi.
- 34 dosyalik regresyon tabanla ayni; asama45b-asama51b hepsi gecti.
- Kalinti yok: deneme talebi 0, surum 0, test hesabi 0, eklenen olay 0.

## Yayina alirken

1. Sahne: `npx supabase@3 db push --remote` (20261229100000), sonra asama52 ve
   asama52b.
2. Uretim: goc, sonra asama52 (salt okuma) ve `SELECT
   public.isletim_etiket_ozeti(180);` ile canlidaki etiket sayilari okunur.
