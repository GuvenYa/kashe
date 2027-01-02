# 55 - Revizyon plani: kod kaydi

Dal: `revizyon-a` (`tur5-f` uzerinden acildi). Bu dosya, revizyon planinin Kod
kalemlerinin kaydidir: ne eklendi, yerelde nasil dogrulandi, yayina alirken
hangi adimlar gerekir. Plan: Claude Docs "Kashe revizyon plani: TUBITAK karar
metnine gore".

## Sira

`tur5-f` ONCE canliya alinir (uc goc: 20261219100000, 20261222100000,
20261225100000). `revizyon-a` onun ustune gelir.

## R13.1 + R13.2 - test hesabi isareti ve kullanim raporu (25 Aralik 2026)

### Ne eklendi

- Goc `20261226100000_revizyon_r13_test_hesabi_kullanim_raporu.sql`
  - `test_accounts`: yoneticinin isaretledigi test hesaplari. RLS acik,
    politika yok, tablo yetkisi yok; yalniz fonksiyonlar erisir.
  - `test_hesabi_isaretle(p_eposta, p_not)`, `test_hesabi_kaldir(p_profile_id)`:
    yalniz yonetici; ikisi de `admin_audit_log` kaydi yazar
    (`test_account_mark`, `test_account_unmark`).
  - `kullanim_raporu(p_hafta)`: yalniz yonetici; haftalik sayilar (Pazartesi
    baslangicli, Istanbul saati). Test hesaplari ve yonetici hesaplari sayilmaz.
    Tahsilat `null` doner (olculmuyor).
  - `fn_r13_hafta_basi(timestamptz)`: hafta basi yardimcisi.
- Uygulama
  - `app/admin/kullanim/page.tsx`: rapor sayfasi (`/admin/kullanim`).
  - `app/admin/kullanim/actions.ts`, `test-hesabi-yonetimi.tsx`: e-posta ile
    isaretleme ve isareti kaldirma.
  - `app/lib/kullanim-raporu.ts`: tipler ve bicimleme.
  - `app/admin/layout.tsx`: Denetim menusune "Kullanim" baglantisi.
- Testler
  - `asama49-r13-kontrol.sql` (yapi, salt okuma; dal ve uretim): K1-K7 ESIT.
  - `asama49b-r13-davranis.sql` (yalniz dal): 24 test.

### Yerel dogrulama

- Goc iki kez uygulandi (tekrar calistirilabilir).
- asama49: K1-K7 ESIT. asama49b: 24 / 24.
- Bozma denemeleri (5): rapor yonetici denetimi yok -> test 2; rapor test
  hesaplarini sayiyor -> test 18; isaretleme yonetici denetimi yok -> 5, 17,
  18, 23, 24; isaretleme denetim kaydi yazmiyor -> 24; tablo dogrudan acik ->
  test 4 ve asama49 K2, K3. Hepsi yakalandi.
- Regresyon: 34 dosya goc oncesiyle ayni. asama45b 29, asama46b 22,
  asama47b 50, asama48b 72.
- Uygulama: tsc cikis 0; eslint (degisen dosyalar) cikis 0.

### Yayina alirken

1. Sahne: `npx supabase@3 db push --remote` (20261226100000), sonra asama49
   ve asama49b.
2. Onizleme turu: yonetici ile `/admin/kullanim` acilir; bir Sahne hesabi
   e-posta ile isaretlenir, sayilarin dustugu ve isaret kalkinca geri geldigi
   gorulur. (Yonetici hesabi Fahri'nin rehber hesabi oldugu icin bu adimi
   Guven ya da Fahri yapar.)
3. Uretim: goc, sonra asama49 (salt okuma).
4. Uretimdeki test hesaplari sayfadan e-posta ile isaretlenir. SQL ile
   isaretleme YAPILMAZ.

### Acik noktalar

- `analytics_summary` (`/admin/zeka`) ve `/admin/istatistikler` sorgulari test
  hesaplarini hala sayiyor. "Gercek kullanim" icin bakilacak yer simdilik
  yalniz `/admin/kullanim`.
- `app/lib/ai-actions.ts` icindeki `generateListingDescription` hicbir yerden
  cagrilmiyordu (ilan modulu kapandi); 26 Aralik 2026 turunda silindi.

## R8.3 - fiyat kiyasinda anonimlik kurali (26 Aralik 2026)

### Sorun

Bir fiyat kiyasi hucresi yalniz gozlem sayisina bakarak yayimlaniyordu (15).
15 gozlemin tamami bir iki saglayicidan gelirse yayimlanan aralik o
saglayicinin fiyatini ele verir. Sahne verisinde gozlemi yeten hucrelerde en
buyuk saglayicinin payi %95'e kadar cikiyordu.

### Karar (Claude, degistirilebilir)

Hucre ancak UC kosul birlikte saglaninca yayimlanir:

| Kosul | Deger | Nerede |
|---|---|---|
| En az gozlem | 15 | `fn_faz9b_yayin_esigi()` (degismedi) |
| En az farkli saglayici | 5 | `fn_r83_en_az_saglayici()` |
| En buyuk saglayicinin payi | en cok %50 | `fn_r83_en_cok_pay()` |

Degerler tek satirlik fonksiyonlarda durur; degistirmek icin yeni bir goc
yeter. Saglayicisi bilinmeyen gozlemler tek bir saglayici sayilir (temkinli
yon).

### Ne eklendi

- Goc `20261227100000_revizyon_r83_fiyat_kiyasi_anonimlik.sql`:
  `price_benchmarks.provider_count` ve `top_provider_share`;
  `fn_faz9b_gozlemler` donusune `provider_id` (teklif kaleminde teklifin
  saticisi, sohbet teklifinde gonderen); `price_benchmarks_compute` bench-v1;
  `price_benchmarks_summary` ciktisina `min_providers`, `max_top_share`,
  `cells_blocked_by_anonymity`, `blocked_by_anonymity`. "Esige yakin" listesi
  artik yalniz gozlemi eksik hucreleri gosterir. Eski algoritmayla
  hesaplanmis yayindaki hucreler yayindan cikar; siradaki gece hesabi kosulu
  saglayanlari yeniden yayimlar.
- `/admin/zeka` Blok 4: yayindaki hucrelerde "Saglayici" sutunu, "Anonimlik
  kuralina takilan" tablosu (kimlik yok: yalniz sayi ve en buyuk pay), kural
  metni RPC'den gelen degerlerle.
- `asama4` T32 yeni kurala gore guncellendi: T32 gozlemleri tek saticidan
  geldigi icin hesap bu hucreleri yayimlamaz; lookup kurallari icin hucreler
  test icinde elle yayina alinir.
- `asama50-r83-kontrol.sql` (K1-K8 + K9 bilgi), `asama50b-r83-davranis.sql`
  (20 test; yayin karari gozlemlerden bagimsiz yeniden turetilir).

### Etki

- Uretim: yayinda hucre zaten yoktu (13 gozlem); degisiklik gorunmez.
- Sahne: gozlemi yeten 17 hucreden 3'u yayinda kalir (yalniz rol duzeyi).
  Onizlemede "Pazar kiyasi" kutulari ve teklif kalemindeki pazar ipucu daha
  az yerde gorunur. Rehber belgesinde bu kutularin ekran goruntusu varsa
  yeniden bakilmali.
- Uygulama kodu esigi tekrar uygulamadigi icin musteri ve saglayici
  yuzeylerinde kod degisikligi yok; yalniz yayindaki hucre sayisi azalir.

### Yerel dogrulama

- Goc `kashe_h31` uzerine iki kez uygulandi (cikis 0).
- Yeniden hesapta 224 hucrenin gozlem sayisi, ceyrekleri ve ortalamasi eski
  algoritmayla ayni (0 fark): degisen yalniz yayin karari.
- asama50: K1-K8 ESIT. asama50b: 20/20. asama4: 44/44 (T32 dahil).
- Mutasyon (11): kosul yalniz gozlem (3, 6, 7 + T32), en az saglayici 2
  (3, 6, 14 + K2), pay siniri 1.00 (3, 7, 14 + K3), pay kosulu yok (3, 7),
  hesap uyelere acik (11 + K5), esige yakin suzgeci yok (17), ozette yonetici
  kontrolu yok (13), anonimlik listesi suzgeci yanlis (16), teklif gozleminde
  saglayici bos (19, 20), sohbet gozleminde saglayici bos (19, 20), saglayici
  yerine kalem kimligi (19). Hepsi yakalandi.

## R12.2 - kayit kaynagi (26 Aralik 2026)

### Karar (Claude, degistirilebilir)

Cihazda ek bir sey SAKLANMAZ. Sitede yalniz zorunlu cerez kullaniliyor ve
cerez bildirimi "kabul" tipinde; ilk dokunusu cerezle ya da yerel depolamayla
izlemek bildirimi "kabul / reddet" tipine cevirmeyi gerektirirdi. Bunun yerine
iki bilgi toplanir:

1. Uyenin istege bagli beyani: kayit formundaki "Kashe'yi nereden duydun?"
   secimi (arama, sosyal medya, tavsiye, etkinlik, haber, diger).
2. Kayit sayfasinin adresindeki kampanya etiketleri (`utm_source`,
   `utm_medium`, `utm_campaign`), varsa. Form gonderilirken o anki adresten
   okunur. Kampanya baglantilari dogrudan kayit sayfasina verilmelidir:
   `/uye-ol?utm_source=instagram&utm_medium=reklam&utm_campaign=ocak`.

Tam adres, yonlendiren sayfa, IP ya da cihaz bilgisi tutulmaz. Sinir: uye
once ana sayfaya gelip sonra kayit sayfasina gecerse etiket kaybolur; o
durumda yalniz beyan kalir.

### Ne eklendi

- Goc `20261228100000_revizyon_r122_kayit_kaynagi.sql`: `signup_sources`
  tablosu (satir guvenligi acik, politika yok, dogrudan okunmaz);
  `fn_r122_beyan`, `fn_r122_etiket` (dogrulama); profil tetikleyicisi
  `trg_r122_kayit_kaynagi` (kayit istegindeki alanlari dogrulayip yazar;
  hatasi kaydi dusurmez); `kayit_kaynagi_raporu()` (yalniz yonetici; test
  hesaplari ve yoneticiler sayilmaz; kisi bilgisi donmez).
- `app/lib/kayit-kaynagi.ts`; iki kayit formunda (`/uye-ol`, `/uye-ol/ajans`)
  istege bagli secim kutusu.
- `/admin/kullanim`: "Kayit kaynagi" karti (beyan tablosu + kampanya
  etiketleri tablosu: kayit, saglayici, yayinda saglayici, musteri, talep
  acan musteri).
- `/gizlilik` ve `/kvkk` metinlerine birer madde. **Bu iki metin hukuk onayi
  bekler (Fahri).**
- `asama51-r122-kontrol.sql` (K1-K8 + K9 bilgi), `asama51b-r122-davranis.sql`
  (21 test).

### Yerel dogrulama

- Goc iki kez uygulandi (cikis 0). asama51: K1-K8 ESIT. asama51b: 21/21.
- Mutasyon (10): beyan dogrulanmadan yazilir (5, 15, 16, 19), etiket
  duzeltilmez (1, 2, 15, 16 + K7), tablo uyelere acik (8, 10 + K3), raporda
  yonetici kontrolu yok (12), rapor test hesabini sayar (18), tetikleyici
  hatasi yutulmaz (6, 15, 21), tetikleyici yok (1, 5, 15, 16, 18, 19, 21 +
  K4), etiket listesinde musteri sayimi yanlis (16), tetikleyici
  guncellemede de calisir (19), beyan listesinde saglayici sayimi yanlis
  (21). Hepsi yakalandi. Davranisi degistirmeyen bir mutasyon (tetikleyicide
  catismada guncelle) sayilmadi: profil bir kez eklendigi icin catisma olusmaz.
- Kalinti yok: `signup_sources` 0 satir, deneme uyesi 0, test kisiti 0.

## R2.3 - desteklenmeyen iddialar: site taramasi (26 Aralik 2026)

`app/` altindaki metinlerde "Turkiye'nin ilki", "ilk ve tek", "lider",
"rakipsiz", "patentli", "en iyi" gibi ustunluk iddiasi YOK. "tek platformda"
ifadesi "tek bir yerde" anlamindadir. Yapay zeka anlatimi envanterle
tutarli: `/yakinda` "yapay zeka destekli pazaryeri", SSS "Kashe AI etkinlik
ihtiyacini yapilandirir, eksik bilgiyi sorar ve uygun profilleri gerekcesiyle
onerir". Sitede degisiklik gerekmedi. Sunum ve tanitim dosyalari depoda
olmadigi icin taranmadi; orada kullanilmamasi gereken cumleler literatur
taramasi belgesinde yazili.

## Tum tur icin regresyon (26 Aralik 2026)

- 34 dosyalik regresyonun 33'u tabanla ayni; farkli olan tek dosya eski
  `asama4` (T32 eski kurali bekliyordu). Guncel `asama4` 44/44.
- asama45b 29/29, asama46b 22/22, asama47b 50/50, asama48b 72/72, asama49
  K1-K7 ESIT, asama49b 24/24.
- `tsc` cikis 0; `eslint` (degisen dosyalar) cikis 0.
- Sayfalar tarayicida GORULMEDI (onizleme veritabani duraklatilmis).

## Yayina alirken (R8.3 + R12.2)

1. Sahne: `npx supabase@3 db push --remote` (20261227100000 ve
   20261228100000), sonra asama50, asama50b, asama51, asama51b ve asama4.
   asama51b bir "kayit kaynagi yazilamadi" uyarisi uretir: beklenen durumdur.
2. Onizleme turu: `/uye-ol?utm_source=deneme&utm_campaign=tur` adresinden bir
   deneme uyesi acilir, secim kutusundan bir kaynak secilir; yonetici ile
   `/admin/kullanim` "Kayit kaynagi" kartinda sayilarin arttigi gorulur.
   `/admin/zeka` Blok 4'te "Anonimlik kuralina takilan" tablosu gorulur.
3. Uretim: iki goc, sonra asama50 ve asama51 (salt okuma). Davranis testleri
   uretimde CALISTIRILMAZ.

## R9.3 - takvim dosyasi (27 Aralik 2026)

### Karar (Claude, degistirilebilir)

Ilk adim tek rezervasyonluk indirmedir: rezervasyon sayfasindaki "Takvime
ekle" baglantisi o rezervasyonun `.ics` dosyasini verir. Surekli esitlenen
takvim aboneligi (gizli anahtarli baglanti) bu turda YAPILMADI: herkese acik
bir adres ve anahtar yonetimi gerektirir; entegrasyon yol haritasinda (R9.2)
ele alinacak.

Dosyada yalniz etkinlik turu, gun, saat (varsa), yer ve rezervasyon sayfasinin
baglantisi vardir. Kisi adi, tutar ve iletisim bilgisi YAZILMAZ.

### Ne eklendi

- `app/lib/takvim-ics.ts`: saf fonksiyonlar (`icsMetni`, `icsKatla`,
  `icsKacis`). Istanbul saati sabit UTC+3 farkiyla UTC'ye cevrilir. Baslangic
  saati yoksa tum gun; bitis yoksa 1 saat; bitis baslangictan onceyse ertesi
  gune tasar; iptal edilmis rezervasyon `STATUS:CANCELLED`.
- `app/rezervasyon/[id]/takvim/route.ts`: GET. Okuma kullanicinin oturumuyla
  yapilir (RLS); girissiz istek girise, askidaki hesap aski sayfasina
  yonlenir; tarihsiz rezervasyon 404.
- `app/rezervasyon/[id]/page.tsx`: Etkinlik kartinda "Takvime ekle"
  baglantisi (tarihsiz ya da iptal edilmis rezervasyonda gosterilmez).
- Goc YOK.

### Yerel dogrulama

- Sekiz durum uretildi (saatli, tum gun, bitissiz, gece yarisini asan, gece
  erken saat, iptal, uzun ve ozel karakterli baslik, bozuk saat) ve bagimsiz
  bir kutuphaneyle (Python `icalendar`) cozuldu: satir sonlari CRLF, hicbir
  satir 75 okteti asmiyor, saatler Istanbul saatine geri cevrildiginde ayni,
  kacislar geri aciliyor. Sekiz olayli tek dosya da cozuldu.
- Gecersiz gun ve bos liste `null` doner (bos takvim dosyasi uretilmez).
- `tsc` cikis 0; `eslint` (yeni ve degisen dosyalar) cikis 0.
- Indirme yolu tarayicida DENENMEDI (onizleme veritabani duraklatilmis).

### Yayina alirken

Onizleme turunda onayli bir rezervasyon acilir, "Takvime ekle" tiklanir,
inen dosya bir takvim uygulamasinda acilir: gun, saat ve yer dogru olmali.
Baska bir uyenin rezervasyon adresine `/takvim` eklenerek denenir: dosya
inmemeli ("Rezervasyon bulunamadi").

## R6.4 - isletim verisi dongusu (27 Aralik 2026)

Ayrintili kayit: `56-isletim-verisi-dongusu.md`. Goc
`20261229100000_revizyon_r64_isletim_etiketleri.sql` uc fonksiyon ekler:
`isletim_siralama_etiketleri`, `isletim_duzeltme_etiketleri`,
`isletim_etiket_ozeti`. Yeni tablo ve yeni veri toplama YOK; uygulama kodu
degismedi. asama52 K1-K7 ESIT, asama52b 26/26, 18 mutasyonun hepsi yakalandi.
Yayina alirken: Sahne'de goc + asama52 + asama52b; uretimde goc + asama52.

## R3.2 - model secim deneyi: tasarim ve iki arac (27 Aralik 2026)

Ayrintili kayit: `57-model-secim-deneyi.md`. Eklenenler:
`app/lib/talep-kural-cozucu.ts` (kural tabanli taban cizgi),
`app/lib/talep-olcum.ts` (alan bazinda kesinlik, duyarlilik, F1),
`docs/envanter/araclar/talep-kural-deneme.mjs` (66 deneme). Ikisi de urune
bagli degildir; goc yok. Deneyin kendisi etiketli test kumesini (R6.2) ve
canli ortami bekler.

## Komisyon ve platform odemesi ifadeleri kaldirildi (1 Ocak 2027)

Kurucu kararlari (1 Ocak 2027): islemden komisyon alinmaz; musteri ile
saglayici arasindaki tahsilat platformdan gecmez; saglayici teklif
verebilmek icin ucret oder. Teklif ucretinin kurallari da ayni gun
kararlastirildi:

- ilk teklif is tutarinin yaklasik binde 5'i (en az 50 TL, en cok 1.000 TL),
- her sonraki teklif ilk ucretin %15'i kadar pahali,
- bir talebe en cok 5 teklif,
- canliya cikistan sonra 3 ay ucretsiz (ilk karar 6 aydi, ayni gun 3 aya
  indirildi); sonrasinda yeni saglayicinin ilk 3 teklifi ucretsiz,
- musterinin profilden dogrudan yazdigi saglayicinin teklifi ucretli.

Teklif ucretinin KODU henuz yazilmadi. Bu kalem yalniz eski komisyon ve
"platform ici odeme gelecek" ifadelerini kaldirir; goc yok.

Degisen dosyalar:

- `app/fiyatlandirma/page.tsx`: "%10 komisyon alinir" notu kalkti; yerine
  "komisyon almaz" ve lansman doneminde teklif vermenin ucretsiz oldugu yazildi.
- `app/components/sections/faq-section.tsx`: "Komisyon oduyor muyum?" ve
  "Odeme nasil guvende?" yanitlari.
- `app/components/sections/footer-cta.tsx`, `pro-cta-section.tsx`:
  "sonrasinda yalniz tamamlanan isten" vaadi kalkti.
- `app/yardim/page.tsx`: "Uyelik ucretli mi?" ve "Odeme nasil yapilir?".
- `app/odemelerim/page.tsx`, `app/ajans/page.tsx`: bilgi notlari.
- `app/lib/premium.ts`: `COMMISSION_RATE` ve `calcCommission` silindi.
- `app/kazanclarim/page.tsx`: Komisyon ve Net sutunlari ile kartlari kalkti;
  sayfa rezervasyon tutarini oldugu gibi gosterir (iki kart: toplam kazanc,
  tamamlanan is).
- `app/profil/page.tsx`: "Beklenen gelir" ve "Toplam kazanc" kutulari artik
  tutarin tamami (eskiden %10 dusulmus net); "net" ibaresi kalkti.

Bilerek dokunulmayanlar:

- `app/kullanim-kosullari/page.tsx`: "ilerleyen donemde ... komisyon almaya"
  hakki hukuk metnidir; teklif ucreti maddesiyle birlikte Fahri yazacak.
- Mesajlardaki telefon, e-posta ve IBAN suzgeci ile iletisim kapisi
  ("komisyon-kritik" yorumlari): teklif ucreti yazilirken ele alinacak.
- `app/premium/plan-secici.tsx`: premium satisi icin odeme altyapisi notu
  gecerli kaldi.

Kontrol: tsc 0 hata; eslint 0 hata (degisen 10 dosya). Sayfalar tarayicida
denenmedi (canli ve Sahne veritabani kapali). Yayina alirken onizleme
turunda `/fiyatlandirma`, `/yardim`, ana sayfa SSS, `/kazanclarim` ve
`/profil` kutularina bakilir.

## Premium lansman kampanyasi 3 aya indi (1 Ocak 2027)

Kurucu karari: premium kampanyasi da teklif ucretindeki ucretsiz donem gibi
3 aydir. `app/lib/premium.ts` icine `LANSMAN_UCRETSIZ_AY = 3` eklendi.

- `app/fiyatlandirma/page.tsx`: dort "6 ay ucretsiz" ifadesi "3 ay ucretsiz".
- `app/premium/plan-secici.tsx`: sure seciminde yalniz 1 ay ve 3 ay;
  varsayilan 3 ay; bilgi notu sabitten okur.
- `app/premium/actions.ts`: kullanicinin kendi baslattigi ucretsiz
  aktivasyon 3 aydan uzun sureyi reddeder. Yonetici atamasi 6 ay ve 1 yil
  verebilir (`PREMIUM_DURATIONS` degismedi).

Sinir: sure bitince kullanici yeniden ucretsiz aktivasyon yapabilir; odeme
altyapisi baglanana kadar bu acik kalir.

Kontrol: tsc 0 hata, eslint 0 hata. Goc yok. Canliya alma sirasi ayri
belgede: `58-canliya-alma-sirasi.md`.

## Teklif ucreti Asama A: goc ve testler (1 Ocak 2027)

Tasarim ve kurallar: `59-teklif-ucreti-tasarimi.md`. Bu turda yalniz
veritabani yazildi; uygulama kodu degismedi.

### Kararlar

- Kurucu (Guven, 1 Ocak 2027): "herkese gonder" taleplerinde ust sinir 8.
- Claude (Guven'in devri; degistirilebilir): kategori referans tutari
  tekliflerin medyanidir (15 is, 5 saglayici, tek saglayici payi en cok %50),
  yonetici elle yazabilir, ikisi de yoksa en alt kademe; "herkese gonder" =
  20'den cok alici; ajans Teklif Topla talebini sohbet ici teklifle yanitlar.

### Ne eklendi

- `supabase/migrations/20270101100000_teklif_ucreti_asama_a.sql`: dort
  tablo (`offer_fee_settings`, `offer_fee_bands`,
  `category_reference_amounts`, `offer_fees`), `quotes.quote_request_id` ve
  `quotes.first_viewed_at`, uc tetikleyici, sekiz ic fonksiyon, alti RPC.
- `asama53-teklif-ucreti-kontrol.sql` (15 kontrol) ve
  `asama53b-teklif-ucreti-davranis.sql` (101 test).

### Davranis degisikligi

- Kontenjani dolan talebe teklif eklenmez (`TU001`): 5 teklif; 20'den cok
  aliciya giden talepte 8.
- Alici satiri ancak o talebe bagli teklifle `quoted` olur.
- Para hareketi yoktur; her teklifin ucreti `offer_fees` tablosuna golge
  olarak yazilir.

### Yerel dogrulama

Yerel PostgreSQL 16 (130 goc + Sahne tohumlari): goc iki kez uygulandi;
`asama53` 15 ESIT; `asama53b` 101 GECTI / 101 (iki veritabaninda, ikiser
kez); onceki 28 davranis dosyasi goc oncesiyle ayni (742 GECTI); 49 degisim
denemesinin 49'u yakalandi; es zamanli dort teklif 1-4 sirasini aldi.
Ayrinti belge 59, bolum 8.

Sinir: Supabase uzerinde (Sahne, uretim) denenmedi; iki veritabani da
kapali. Yerel ortam `auth`, `storage`, `cron`, `net` semalarini taklit eder.

### Yazilmayanlar

Asama A ekranlari (`submitOffer` baglantisi, teklif ver penceresi, talep
kartlari, "Musteri gordu" rozeti, `/admin/teklif-ucretleri`, bes sayfada
`teklif_goruldu` cagrisi) ve Asama B (bakiye, tahsilat, iade).

## Teklif ucreti Asama A: ekranlar (2 Ocak 2027)

Ayrinti: `59-teklif-ucreti-tasarimi.md` bolum 7. Goc degismedi; bu turda
yalniz uygulama kodu yazildi.

### Ne eklendi

- `app/lib/teklif-ucreti.ts`, `teklif-ucreti-actions.ts`,
  `teklif-ucreti-ozeti.ts`: RPC sarmalayicilari, onizleme eylemi, yonetici
  ozeti tipleri. Ucret ve kontenjan hesabi veritabaninda; uygulamada hesap
  yok.
- `app/components/teklif/teklif-ucreti-kutusu.tsx`: teklif ver penceresinde
  ve sohbet ici teklif penceresinde ucret kutusu.
- `app/admin/teklif-ucretleri/` (sayfa, iki form, eylemler) ve menude
  "Teklif ucretleri".

### Ne degisti

- `submitOffer`: teklife talep bagi (`quote_request_id`) yazar; sohbeti
  acmadan once kontenjana bakar; kontenjan hatasi Turkce mesaj verir; sutun
  yoksa talep bagi olmadan yeniden dener.
- `/teklif-talepleri`: kartta "2/5 teklif verildi"; doluysa dugme kapali.
- "Musteri gordu": `/tekliflerim`, `/islerim`, sohbetteki teklif karti.
- Musteri tarafindaki bes yerde `teklif_goruldu` cagrisi (yalniz tutari
  cizilen teklifler).
- Sohbet ici teklifin e-postasindan ve anlik bildiriminden TUTAR kaldirildi
  (`newQuoteEmail`, `notifyNewQuote`). Gerekce: musteri tutari uygulamada
  gormeli; yoksa gorulme olcumu anlamsiz kalir. Belge 59'un ilk surumundeki
  "bildirim e-postasi tutar icermiyor" tespiti eksikti; duzeltildi.
- `/admin/kullanim`: ilk satira `yoneticiKapisi()` eklendi (Guvenlik 09
  kurali her admin sayfasinda bu cagriyi ister; sayfada yoktu).

### Yerel dogrulama

tsc 0 hata; eslint 0 hata (30 dosya; 3 uyari onceden vardi). Uygulamanin
okudugu RPC alanlari yerel veritabanindaki gercek ciktilarla karsilastirildi.

Sinir: sayfalar tarayicida DENENMEDI (iki veritabani da kapali). Onizleme
turunda denenecek maddeler `58-canliya-alma-sirasi.md` icinde.

## Teklif ucreti Asama B, 1. kisim: bakiye ve defter (2 Ocak 2027)

Ayrinti: `59-teklif-ucreti-tasarimi.md` bolum 4 ve 5b. Odeme kurulusuna
bagli olmayan cekirdek yazildi ve KAPALI gelir.

### Kararlar

Asama B kurallari hala ONERIDIR (kurucu onayi bekliyor): ucret teklif
gonderilirken ayrilir, musteri gorunce kesilir, gorulmeden sona eren
teklifte serbest kalir; en az yukleme 250 TL; once hediye kredisi harcanir;
eksi bakiye yok. Bu turda Claude'un verdigi ek kararlar:

- Musteri goruldu kaydi olmadan teklifi kabul / reddederse ucret yine
  kesilir (gormeden yanitlayamaz).
- Serbest kalan ise yeniden teklif gonderilirse ucret yeniden ayrilir
  (geri cekip yeniden gondermek ucretsiz teklif yolu olmasin).
- Yonetici iadesi talebi de kapatir; iade edilen ucret yeniden ayrilmaz.
- Odenmis bakiyesi olan saglayicinin hesabi silinemez; once geri odeme.
- Bakiye islemindeki beklenmedik hata teklifin kabulunu, reddini ya da
  geri cekilmesini durdurmaz; teklif eklemeyi durdurur.

### Ne eklendi

- Goc `20270102100000_teklif_ucreti_asama_b_bakiye.sql`: `provider_wallets`,
  `wallet_ledger` (yalniz ekleme), `offer_fee_settings.charging_enabled`
  (varsayilan kapali) ve `min_topup`, `offer_fees` icin dort yeni durum ve
  alti sutun; teklif durum tetikleyicisi; gunluk tarama; `bakiyem`,
  `bakiye_yukle`, `bakiye_cek`, `bakiye_duzelt`, `teklif_ucreti_iade`,
  `teklif_talebi_iade`.
- `asama54-teklif-ucreti-bakiye-kontrol.sql` (19 kontrol) ve
  `asama54b-teklif-ucreti-bakiye-davranis.sql` (80 test).
- Uygulama: `TU002` (bakiye yetersiz) icin Turkce mesaj; ucret kutusunda
  tahsilat ve bakiye satirlari; yonetici sayfasinda salt okunur "Bakiye ve
  tahsilat" karti. Tahsilat kapaliyken hicbiri gorunmez.

### Davranis degisikligi

Tahsilat kapaliyken YOK: Asama A testleri (101) ve onceki 28 davranis
dosyasi (742) goc oncesiyle ayni sonucu verir. Tek fark: talep satiri
kilitlendikten sonra talebin hala aktif oldugu yeniden denetlenir (kapanmakta
olan talebe ayni anda gelen teklif reddedilir).

### Yerel dogrulama

Goc iki kez hatasiz; `asama54` 19 ESIT (uc veritabaninda); `asama54b` 80 / 80
(iki kez, iz birakmadan; ucret kaydi olan veritabaninda da); 54 degisim
denemesinin 54'u yakalandi; bes es zamanlilik senaryosu (cift teklif, dort
saglayici, gorme ile geri cekme, ters sirali gorme, iade ile yeni teklif)
beklenen sonucu verdi, kilitlenme yok. tsc 0 hata; eslint 0 hata (8 dosya).

Sinir: Supabase uzerinde ve tarayicida DENENMEDI.

### Yazilmayanlar (Asama B, 2. kisim)

Odeme kurulusu ve bakiye yukleme, `/bakiye` sayfasi, yonetici bakiye ve
iade ekrani, tahsilat anahtarinin ekrani, fatura, iletisim kapisi,
saglayicinin teklif vermeden (dogrudan API ile) sohbet acip mesajla fiyat
vermesinin engellenmesi. Acik sorular belge 59 bolum 9'da.

## Teklif ucreti Asama B: bakiye ekranlari (2 Ocak 2027)

Ayrinti: `59-teklif-ucreti-tasarimi.md` bolum 7. Goc degismedi; bu turda
yalniz uygulama kodu yazildi. Tahsilat kapali kalir.

### Ne eklendi

- `app/lib/bakiye.ts`: bakiye ve defter satirlarinin tipleri, hareket
  metinleri, elle girilen tutarin okunmasi. Bakiye hesabi veritabaninda.
- `/bakiye` (saglayici): bakiye ozeti, bekleyen tekliflere ayrilan ucretler,
  hareketler. Tahsilat baslamadiysa yalniz bunu soyler. Menude baglantisi
  yok; tahsilat acilirken eklenecek.
- `/admin/bakiyeler` ve `/admin/bakiyeler/[id]`: bakiyesi olan saglayicilar,
  saglayici arama, yukleme / geri odeme / duzeltme, tek ucretin ya da talebin
  iadesi, defter, tahsilat anahtari ve en az yukleme. Menude "Bakiyeler".

### Kararlar (Claude)

Guven, Asama B kurallarini ve onceki turdaki ek kararlari 2 Ocak 2027'de
onayladi (serbest birakma teklifin gecerlilik suresine baglidir). Bu turun
kararlari:

- Yonetici para islemleri iki adimli: once ozet, sonra kayit. Defter satiri
  degistirilemedigi icin yanlis tutar ancak ters kayitla duzelir.
- Tutarda ondalik ayirici virgul; "1250.50" reddedilir.
- Tahsilat anahtari ekrana kondu; acmak ayri onay kutusu ister. Anahtar,
  yukleme yolu, sozlesme maddesi, fatura ve duyuru hazir olmadan acilmaz.
- Bakiye sayfasi yukleme icin gecici olarak `info@kashe.net` adresine
  yonlendirir (cevrim ici yukleme yok). Surec kurucu onayi bekliyor.
- Yoneticinin yazdigi aciklamayi saglayici gorur; sistem notlarini gormez.

### Yerel dogrulama

tsc 0 hata; eslint 0 hata, 0 uyari (8 yeni, 4 degisen dosya). Uygulamanin
gonderdigi arguman adlari ve okudugu alanlar yerel veritabaninda saglayici,
musteri ve yonetici kimligiyle gercek cagrilarla karsilastirildi. Tutar
okuyucu sinir degerleri ve 100.000 rastgele tutarla denendi.

Sinir: sayfalar tarayicida DENENMEDI. Sahne'deki tek yonetici Fahri'nin
rehber hesabi oldugu icin yonetici dugmeleri onizleme turunda da denenmez;
ilk gercek deneme Guven'in uretimdeki yonetici hesabiyla, kendi test
saglayicisi uzerinde olur.

## Teklifsiz yazisma kapisi (2 Ocak 2027)

Ayrinti: `59-teklif-ucreti-tasarimi.md` bolum 6b. Goc:
`20270103100000_teklif_ucreti_teklifsiz_yazisma.sql`. Tahsilat anahtarindan
bagimsizdir; uygulandigi anda yururluktedir.

### Neden

Teklif Topla alicisi olan saglayici, uygulamada musteriyle sohbeti ancak
teklif vererek acar; veritabani ise sohbeti teklif olmadan acmaya ve o sohbete
yazmaya izin veriyordu. Dogrudan API cagrisiyla fiyat ve iletisim bilgisi,
teklif ucreti dogmadan musteriye ulasabiliyordu (duz mesaj, dosya, sohbetin
serbest metin alanlari; ajanslar icin teklif dosyasi ve ekip atamasi).

### Ne eklendi

- `conversations.opened_by_provider`: satiri saglayici tarafi mi ekledi.
  Istemci secemez ve degistiremez.
- Kapali sohbet: saglayici acti, icinde teklif yok, musteri tarafi yazmadi.
  Kapali sohbete saglayici duz mesaj ve dosya yazamaz, teklif dosyasi
  baglayamaz, ekip uyesi atayamaz (`TU003`).
- Saglayici sohbetin tanitici alanlarini yalniz alicisi oldugu talebin
  degerleriyle yazabilir; kisi sayisi ve saati yalniz bosaltabilir (`TU004`).
- Saglayicinin actigi sohbetin olusturma ve son mesaj zamani sunucu saatidir
  (ileri tarihli acilip musterinin listesinin basina sabitlenemez).
- Bes tetikleyici (`conversations` iki, `messages`, `proposals`,
  `conversation_assignees`), iki yardimci fonksiyon.
- Uygulama: `TU003` ve `TU004` icin Turkce iletiler
  (`app/lib/teklif-ucreti.ts`, `app/mesajlar/actions.ts`,
  `app/teklif-topla/actions.ts`). Akis degismedi.
- `asama55-teklifsiz-yazisma-kontrol.sql` (10 kontrol),
  `asama55b-teklifsiz-yazisma-davranis.sql` (96 test).

### Kararlar (Claude)

- Kural yalniz bu gocten sonra saglayicinin actigi sohbetlere uygulanir
  (isaret sutunu). Uretimdeki hicbir sohbet etkilenmez; musterinin actigi
  sohbetlerde davranis aynidir.
- Sohbeti teklif ya da musteri tarafinin mesaji acar. Saglayicinin kendi
  mesajlari (sistem mesajlari dahil) acmaz. Teklif geri cekilse de sohbet acik
  kalir (bilinen sinir).
- Yer icin birebir esitlik yerine "talebin konum metninin parcasi" arandi;
  butce araligi bos ya da (butce paylasiliyorsa) `open` da olabilir.
  Uygulamanin kirpma ve yedek davranislari yuzunden mesru bir teklifin
  reddedilmemesi icin.
- Teklif verildikten sonra ucret kesilmeden icerigin musteriye ulastigi yollar
  (teklif notu ve e-posta onizlemesi, gorulmeden geri cekilen teklifin
  icerigi, eski sohbetten yazma) BILEREK kapatilmadi: saglayicinin bugun
  yapabildigi bir seyi kisitlar, kurucu karari gerekir. Liste ve oneri belge
  59 bolum 6b'de.

### Davranis degisikligi

Arayuzde gorunen tek degisiklik: yarim kalmis bir teklif denemesinden kalan
bos sohbette saglayici mesaj yazmak isterse "Bu sohbette yazabilmek icin once
teklif gondermen gerekiyor" iletisini gorur. Eski uygulama kodu yeni
veritabaniyla uyumludur.

### Yerel dogrulama

Goc iki kez ust uste hatasiz; `asama55` 10 ESIT; `asama55b` 96 GECTI / 96
(iz birakmadan); `asama53` 15 ESIT, `asama53b` 101 / 101, `asama54` 19 ESIT,
`asama54b` 80 / 80; onceki 28 davranis dosyasi ayni (742 GECTI); sifirdan
kurulan zincire tohumlar yuklendi; 63 degisim denemesinin 63'u yakalandi.
Uygulamanin sohbet yazimi tohumdaki 29 yanitlanmamis alici icin birebir
benzetildi (yer, butce, brief, etkinlik bagi cesitlendirilerek): 29'u da kabul
edildi. tsc 0 hata; eslint 0 hata (2 uyari bu turdan once de vardi).

Ilk denemede `asama35b` ve `asama36b` kaldi (butce araligini bosaltan
guncelleme reddediliyordu); kural duzeltildi, ikisi de gecti.

Sinir: tarayicida DENENMEDI. Uygulamanin yazdigi satirlarin kabul edildigi
yerelde benzetimle gosterildi; gercek akis onizleme turunda denenecek.

## Gorulmeden icerik ulasmaz (2 Ocak 2027)

Ayrinti: `59-teklif-ucreti-tasarimi.md` bolum 6c. Goc:
`20270104100000_teklif_ucreti_gorulmeden_icerik.sql`. Guven, onceki bolumun
"kalan yollar" listesindeki oneriyi 2 Ocak 2027'de onayladi: 1 - 3 kapatildi;
4, 5 ve 8 simdilik acik birakildi.

### Ne degisti

- Kapali sohbet tanimi sikilasti: teklif vermek sohbeti acmaz; musteri tarafi
  yazmali ya da saglayicinin bir teklifini gormeli (kabul / reddetmeli).
  Atanmis ekip uyeleri de saglayici tarafi sayilir.
- `quotes.note`: teklifin notu teklifin icinde. Teklif Topla yaniti notu ayri
  mesaj olarak yazmaz.
- Teklifin sohbetteki mesaj satirinin govdesi veritabaninda sabitlenir.
- Gorulmeden sona eren teklifi (geri cekildi, suresi doldu, suresi gecti) ve
  mesaj satirini musteri tarafi okuyamaz: `quotes` ve `messages` tablolarinda
  birer kisitlayici okuma politikasi. Bu gocten once olusturulmus teklifler
  gizlenmez.
- `sohbet_kapali(sohbet)`: saglayici ekranindaki aciklama icin.
- Suresi gecen teklifler saatte bir `expired` olur (`quotes-expire-hourly`;
  gunluk is yerinde).
- Uygulama: `submitOffer` (not teklifte), teklif karti ("Not"), sohbet sayfasi
  (saglayiciya kapali sohbet aciklamasi), teklif penceresi ("Teklif notun"),
  `TU003` iletileri. 6 dosya.
- `asama56-gorulmeden-icerik-kontrol.sql` (10 kontrol),
  `asama56b-gorulmeden-icerik-davranis.sql` (60 test). `asama55b` yeni kurala
  gore guncellendi (103 test).

### Kararlar (Claude)

- Gizleme, var olan okuma politikalarini degistirmeden EK (kisitlayici)
  politikayla yapildi: geri almasi iki `DROP POLICY`.
- Gizleme yalniz gocten sonra olusturulan tekliflere uygulanir. Gorulme
  isareti Asama A ile geldigi icin eski tekliflerin hicbirinde yoktur; kural
  hepsine uygulansaydi musterinin gecmisindeki butun suresi dolmus teklifler
  kaybolurdu.
- `teklif_goruldu` ve ucretin yasam dongusu degistirilmedi. Musteri sayfalari
  gizli teklifin kimligini alamadigi icin gizli teklif goruldu diye
  isaretlenemez.
- Oneri listesindeki "teklif notu ve aciklamasi icerik suzgecinden gecer"
  maddesi UYGULANMADI: icerik artik yalniz teklif gorulunce (ucretin kesildigi
  anda) okunuyor; ucret kesildikten sonra iletisim paylasimi iletisim kapisinin
  konusu. Suzgec, tutar ve sure iceren teklif metinlerinde yanlis alarm da
  verebilir.
- Ekip atamasi icin ayri (gevsek) bir kural yazilmadi: kapali sohbete saglayici
  tarafi teklif disinda hicbir sey koyamaz.

### Davranis degisikligi

Saglayici, Teklif Topla teklifinden sonra musteri teklifi gorene ya da yazana
kadar o sohbete mesaj ve dosya gonderemez; sayfanin ustunde bunu soyleyen bir
aciklama gorur. Musteri, gormeden sona eren teklifin tutarini ve aciklamasini
goremez; sohbette yalniz durum satirini gorur.

Goc uygulandiktan sonra yeni kod birlestirilene kadar eski kod Teklif Topla
notunu yazamaz (teklif gider). Canliya alma sirasinda birlestirme geciktirilmez.

### Yerel dogrulama

Goc iki kez ust uste hatasiz; `asama56` ve `asama55` 10'ar ESIT; `asama56b`
60 / 60; guncellenen `asama55b` 103 / 103; `asama53b` 101 / 101; `asama54b`
80 / 80; onceki 28 davranis dosyasi ayni (742 GECTI); dort ucret gocu
uygulanmis sifirdan kurulumda tohumlar yuklendi ve sonuclar ayni; 42 degisim
denemesinin 42'si yakalandi. Yeni teklif akisi tohumdaki 22 alici icin bastan
sona benzetildi. tsc 0 hata; eslint 0 hata (1 uyari bu turdan once de vardi).

Sinir: tarayicida DENENMEDI. Teklif karti, sohbet sayfasindaki aciklama ve
musteri ekranlarinin gizli teklifle davranisi onizleme turunda denenecek
(belge 58, adim 3).
