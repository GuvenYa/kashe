# Tur 5 plani - Fahri'nin Word yanitlari, "Sorular" 6 - 11 ve yeni satirlar (55 - 60)

Hazirlayan: Guven + Claude, 11 Aralik 2026. Karar kurali degismedi: Fahri'nin onerisi uygulanir; onerisi yoksa
diger talepleriyle uyumlu olan secilir.

Kaynaklar:

1. "Kashe Oneriler - Yanit.docx": 2 Aralik'ta gonderdigimiz belge. Fahri son tablodaki "Yanitin" sutununu doldurmus
   (son kayit 5 Aralik 19:26 UTC). Izlenen degisiklik, yorum ya da vurgu yok; gonderdigimiz surumle metin farki
   yalniz bu dokuz hucre.
2. "Sahne bulgulari - Fahri" tablosu, 11 Aralik okumasi: bulgu sekmesi 60 satir (2 Aralik'ta 54), "Sorular" 11 soru.

## 1. Tabloda ve belgede ne degisti?

- Word: dokuz yanit (Bolum 4).
- "Sorular": 6 - 11 yanitlandi. 5 (ilk tur satirlarinin yeniden denenmesi) hala bos.
- Bulgu sekmesi: 6 YENI satir (55 - 60), hepsi 5 Aralik. Bu satirlar bir yapay zeka aracinin ciktisi: "Ekran
  goruntusu" sutununda Fahri'nin bilgisayarindaki yerel dosya yolu var (`...\Documents\Codex\2026-12-05\...`; biz
  acamayiz) ve "Durum (Guven doldurur)" sutununa arac "Yeni bulgu - dogrulandi; 2026-12-05" yazmis.
- Eski satirlarda (2 - 54) "dogrulandi" / "hala var" isareti YOK.

## 2. Yeni satirlar: dogrulama sonucu

Alti satirin ikisi gercek (biri beklenenden agir), dordu yanlis alarm.

| Satir | Arac ne dedi | Dogrulama (11 Ara) | Sonuc |
|---|---|---|---|
| 55 | Ana sayfadaki guven kartlari ile SSS celisiyor (iyzico / PCI-DSS var gibi; SSS "yakinda" diyor) | kashe.net'te goruldu. Dort kartin dordu de bugunku urunle uyusmuyor: e-Devlet dogrulamasi, iyzico / PCI-DSS, "is bitince odeme transferi", "7/24 destek" | DOGRU -> Duzeltme 36 |
| 56 | 375 x 812'de mobil menude "Giris yap / Kayit ol" yok | kashe.net, 375 x 812, girissiz: menu acilinca "Giris yap" (y 554 - 604) ve "Uye ol" (y 616 - 664) kaydirmadan gorunuyor | YANLIS ALARM |
| 57 | `/ajans/yetenek-havuzu` bos perde | Adres yok (404). Menudeki "Yetenek havuzu" `/ajans/havuz` adresine gider | YANLIS ALARM |
| 58 | Kerem Oz'un /profil sayfasinda "Admin paneli" baglantisi var; /admin gercek Dashboard'u yukluyor | Kerem Oz ile bakildi: /profil'de admin baglantisi YOK ("Yonetim" profesyonel menusunun bolum basligi). /admin'in bir an gorunmesi ise GERCEK ve daha genis: Bolum 3 | KISMEN -> Guvenlik 09 |
| 59 | `/ajans/ekip` bos perde | Adres yok (404). Gercek adres `/ajans/ekipler` (menude "Ekip yonetimi") | YANLIS ALARM |
| 60 | `/ajans/kazanc` bos perde | Adres yok (404). Menudeki "Kazanclar" `/kazanclarim` adresine gider | YANLIS ALARM |

Yanlis alarmlarin ortak nedeni: arac menu maddesine tiklamak yerine baslik adindan adres uydurmus
(`yetenek-havuzu`, `ekip`, `kazanc`) ve 404 sayfasini ("Bu perde hic acilmamis.") bos ekran sanmis.

Fahri'ye oneri (tabloya YAZILMADI; Guven iletecek): arac satirlari icin (1) "Durum" sutunu bos kalsin, (2) ekran goruntuleri
Drive'a yuklenip baglantisi yazilsin, (3) arac adres yazmasin, menuden tiklasin, (4) satirda "arac" notu olsun.

## 3. Guvenlik 09 - /admin sayfalari yonetici olmayana icerik gonderiyordu

ADLANDIRMA NOTU: bu paket ilk yazildiginda "Guvenlik 05" denmisti; o ad 6 Kasim'daki dosya deposu paketine ait
(`20261106140000_guvenlik_05_...`). Dogru sira: bu paket Guvenlik 09, veritabani devami Guvenlik 10. Dal adi
(`guvenlik-05-admin-kapisi`) ve iki commit iletisi (e45c448, 6afd8b1) eski adla kaldi.

### Bulgu

Yonetici kontrolu yalniz `app/admin/layout.tsx` icindeydi. Next.js layout ile sayfayi AYNI ANDA cizer; layout
`redirect('/')` dese bile sayfa calismis, verisini cekmis ve ciktisi yanita girmis olur. Kok `app/loading.tsx` akisi
erken baslattigi icin yanit 200 doner; yonlendirme `<meta http-equiv="refresh" content="1;url=/">` olarak gelir.
(Ayni davranis `proxy.ts` icindeki `/yakinda` notunda zaten yazili.)

Olculen (11 Ara; yalniz GET, cerezsiz istek; uretimde yalniz SAYIM, ad cikarilmadi):

| Adres | Sahne (girissiz) | kashe.net (girissiz) |
|---|---|---|
| `/admin` | sayaclar (toplam 168 kullanici), "Son yeni kullanicilar", "Son askiya alinanlar" | ayni bolumler |
| `/admin/kullanicilar` | 168 satir: 122 profesyonel, 12 ajans, 8 isletme, 26 musteri | 42 satir: 39 profesyonel, 1 ajans, 1 isletme, 1 musteri; 2 satirda "Admin" rozeti |
| `/admin/profiller` | onay bekleyen profiller (8 etiket) | 4 "Onay bekliyor" etiketi |
| `/admin/yorumlar` | yorum listesi (zaten herkese acik veriler) | bakilmadi |
| `/admin/sikayetler`, `/admin/itirazlar`, `/admin/zeka`, `/admin/istatistikler`, `/admin/kategori-talepleri`, `/admin/ilanlar` | veri YOK (RLS / yalniz yoneticiye acik RPC) | bakilmadi |

Satirlarda gorunen alanlar: ad / firma adi, rol, kayit tarihi, son aktiflik, askida durumu, Admin rozeti, premium.
Telefon ve e-posta YOK. Sunucu eylemleri (onay, askiya alma, admin yapma, blog / gorus) `requireAdmin` ile ayrica
korunuyor: kimse bir sey DEGISTIREMEZ; acik yalniz okuma.

### Duzeltme (bu dal: `guvenlik-05-admin-kapisi`)

1. `app/lib/supabase-middleware.ts` (proxy): yol `/admin` ya da `/admin/...` ise oturum ve `profiles.is_admin`
   sayfa cizilmeden once kontrol edilir; yonetici degilse gercek 307 ile `/` adresine doner (govde yok).
2. `app/lib/yonetici-kapisi.ts` (yeni): `yoneticiKapisi()`; 14 sunucu sayfasinin ILK satiri. Yonetici degilse sayfa
   veri cekmeden `redirect('/')` atar. Iki istemci sayfasi (`istatistikler`, `zeka`) bu cagriyi yapamaz; onlari 1.
   katman korur, verileri yalniz yoneticiye acik RPC'lerden gelir.
3. `app/admin/layout.tsx`: kontrol ucuncu katman olarak duruyor; yorum "tek basina koruma degildir" diye duzeltildi.

KURAL: `app/admin` altina eklenen her sunucu sayfasi `await yoneticiKapisi();` ile baslar.

Dogrulama: tsc temiz, eslint 0 hata. Onizlemede bakilacaklar:

- Girissiz: `/admin`, `/admin/kullanicilar`, `/admin/profiller` -> yanit yonlendirme, govdede tablo satiri 0.
  (Duzeltme oncesi olcum, Sahne: `/admin/kullanicilar` 200, 714 832 bayt, 169 `tr`.)
- Yonetici olmayan hesap (Kaan Erol): ayni.
- Yonetici hesabi (`sahne+admin`, yalniz goruntuleme): Dashboard, Profiller, Kullanicilar, Itirazlar, Zeka aciliyor;
  hicbir karar dugmesine basilmaz.

### Onizleme turu (11 Ara, commit e45c448) - TAMAM

Onizleme adresi: `kashe-git-guvenlik-05-adm-ff1cc4-guvenyapicioglu-8124s-projects.vercel.app`. Dal adi uzun oldugu
icin Vercel adresi kisaltti (alt alan adi 63 karakteri asamaz): `kashe-git-<dal>` 25 karaktere kesilir, araya
`sha256("git-" + dal + proje)` degerinin ilk 6 hanesi girer. Kisa dal adi bu hesabi gerektirmez.

| Kim | Ne denendi | Sonuc |
|---|---|---|
| Girissiz | 15 adres: `/admin` + 13 alt sayfa + `/admin/rapor` | Hepsi gercek yonlendirme (govde yok); izlenince `/` |
| Girissiz | RSC / on-getirme basliklariyla `/admin/kullanicilar`, `/admin/profiller` | Yonlendirme, govde yok |
| Girissiz | Yol cesitlemeleri: sonda `/`, cift `/`, `;x`, `.rsc`, `.segments/...`, `.txt`, `%20`, `/x/../` | Yonlendirme ya da 404; admin icerigi yok |
| Girissiz | Buyuk harf (`/ADMIN`) | 404 |
| Girissiz | Yuzde kodlu ilk harf (`/%61dmin/...`, `/admin%2F...`) | 500 "This page couldn't load", admin icerigi yok. Genel davranis: `/%66iyatlandirma` da 500, uretimde (eski kod) de ayni |
| Yonetici olmayan (Kaan Erol) | Ayni 15 adres + RSC | Hepsi yonlendirme; `/mesajlar`, `/etkinliklerim`, `/profil` 200. Adres cubuguna `/admin/kullanicilar` yazinca ana sayfaya dusuyor |
| Yonetici (`sahne+admin`, yalniz goruntuleme) | 14 sayfa | Hepsi 200, panel kabugu var; Kullanicilar 171 satir; Dashboard sayaclari ve "Talepten anlasmaya" karti dolu. Hicbir dugmeye basilmadi |
| Girissiz | Ana sayfa guven kartlari (Duzeltme 36) | Dort yeni kart; 1024 px'te dort sutun, 375 px'te iki sutun, tasma yok |

Denenmeyen: sayfa katmaninin (ikinci katman) TEK BASINA calistigi; onizlemede proxy her istegi once karsiladigi icin
ayri gorulemez. Kod incelemesiyle kapsaniyor (14 sayfanin ilk satiri `await yoneticiKapisi();`).

### Uretim (11 Ara; main = sahne = 6afd8b1) - TAMAM

Uretim sonrasi kontrol, kashe.net, girissiz, yalniz GET: `/admin` + 13 alt sayfa + `/admin/rapor` + 5 yol cesitlemesi
+ 2 RSC istegi = 22 istek, hepsi gercek yonlendirme (govde bos); izlenince `/`. (Duzeltme oncesi `/admin/kullanicilar`
200, 182 139 bayt, 43 `tr`.) Ana sayfada yeni dort kart var, eski metinler yok. Sahne adresi de ayni commit'te:
girissiz dort adres yonlendirme.

Uretimde DENENMEYEN: yonetici hesabiyla giris (uretimde parola yazilmiyor). Guven kendi yonetici hesabiyla
kashe.net/admin'i acip bakacak. Fahri'nin tablosunda K55 ve K58 "Yapildi" olarak guncellendi.

### Kayit incelemesi: /admin sayfalarini kim cekti? (11 Ara)

Iki kaynak. Yonetici olmayan biri /admin, /admin/kullanicilar ya da /admin/profiller sayfasini cizdirdiginde sayfa
yalniz yoneticiye acik RPC'leri cagirir ve hata gunlugu yazar (`[admin] admin_profile_contacts: permission denied ...`);
bu satirlar o cizimlerin tam izidir.

1. Vercel calisma kayitlari (uretim, son 2 hafta: 27 Kas - 11 Ara; Guven'in ekran goruntusu): 21 hata satiri.
   - 11 Ara 11:58 - 12:39 (TSI), 9 satir: /admin, /admin/kullanicilar (x3), /admin/profiller (x2). Hepsi bu oturumun
     dogrulama istekleri (dort istek kumesi; saatler Supabase kayitlariyla birebir).
   - 5 Ara 18:20:13, 4 satir: /admin panosunun bir cizimi.
   - 1 Ara 13:07:13 ve 13:07:20, 8 satir: /admin panosunun iki cizimi (7 sn arayla).
   - /admin/kullanicilar ve /admin/profiller: bu oturumun istekleri DISINDA hic cizilmemis.
2. Supabase API kayitlari (uretim; en eski kayit 5 Ara): yonetici RPC cagrilari
   - 5 Ara 15:20 UTC: 4 cagri, 401, oturumsuz (girissiz ziyaret; Vercel'deki 18:20 satirlari).
   - 11 Ara 08:58 - 09:39 UTC: 9 cagri, 401, oturumsuz (bu oturum).
   - 11 Ara 10:15 UTC: 4 cagri, 200, yonetici hesabi (duzeltme sonrasi panel kontrolu).
   - Kullanici listesi sorgusu (profiles + is_admin + suspended_at): oturumsuz yalniz 11 Ara'da uc kez (bu oturum);
     7 Ara'da yonetici hesabi. Baska kimse yok.

Sonuc: son iki haftada kullanici listesi ve onay bekleyen profiller sayfasini disaridan ceken olmamis. Pano (/admin)
uc kez yonetici olmayan biri tarafindan acilmis (1 Ara x2, 5 Ara x1; 5 Ara'daki girissiz). Pano girissize sayaclari
ve son bes kaydin adini gosteriyordu. Bu uc istegin kimden geldigi Vercel satirindaki tarayici kimliginden
(Request User Agent) anlasilir; 5 Ara Fahri'nin test gunu. 27 Kasim oncesi icin kayit yok.

### Guvenlik 10 - yayinda olmayan saglayici kaydi yabanciya kapanir (URETIMDE, 11 Ara; main = sahne = e28707c)

Kok neden incelemesi (yerel test veritabani; politika + sutun yetkisi + gorunum taramasi) bulguyu genisletti: liste
yalniz `profiles`tan degil, dort tablodan okunabiliyordu.

| Tablo | Eski kural | Yabancinin okuyabildigi (yayinda OLMAYAN kayit icin) |
|---|---|---|
| `providers` | `providers_select_all` (USING true) | gorunen ad, slug, sehir, onay durumu, askiya alinma zamani, guven puani |
| `professional_profiles` | `..._select_all` (USING true) | baslik, tanitim yazisi, deneyim, fiyat araligi |
| `organization_profiles` | `..._select_all` (USING true) | hakkinda, ekip buyuklugu, asgari butce |
| `profiles` | `profiles_okuma_guv04`: rolu profesyonel / ajans olan her satir | ad, fotograf, is_admin, onay / askiya alinma, premium, son gorulme |

Zaten kapali olanlar (yalniz yayindaki profil icin acik): portfoy, hizmet, paket, deneyim, takvim, rol listesi.

Yeni kural (`20261211120000_guvenlik_10_saglayici_gorunurlugu.sql`): saglayici kaydi (1) yayindaysa herkese, (2)
sahibine, (3) yoneticiye, (4) iliskisi olana gorunur. Iliski `fn_guv10_saglayici_iliskili` ile sorulur: ayni kurulus,
kurulus daveti, yetenek havuzu kaydi, sohbet (karsi taraf / atanan / mesaj yazari), rezervasyon (kisi ya da alici
kurulus), teklif talebi, ilan basvurusu / daveti (iki yon), gonderilmis teklif dosyasi, ekip, aday listesi, RFP
daveti, yorum. Alt tablolar `providers` satirinin gorunurlugune baglandi. `profiles`ta iki politika tek politikada
sirali birlesti (yayinda -> kendi -> Guvenlik 04 iliskisi -> Guvenlik 10 iliskisi); boylece iliski fonksiyonu yayindaki
satirlarda hic calismaz.

Bilerek DISARIDA: favori, kisa liste, tedarikci baglantisi (tek tarafli kurulabildigi icin iliski sayilmaz; gizli
saglayici bu listelerde adsiz / eksik gorunur). Uygulama taramasi: `providers` 6 dosyada, `v_providers_public` 19
dosyada okunuyor; hepsi ya gorunurluk suzgeciyle (Kesfet, kategori, site haritasi, Kashe AI, Teklif Topla) ya da
sahip / yonetici / iliski baglaminda. Uygulama kodu DEGISMEDI.

Yerel test (11 Ara):

- `asama40` (yapi): K1 - K10 ESIT. Eski politikalarla 7 FARKLI (kontrol calisiyor).
- `asama40b` (davranis, 34 test): 34 / 34. Eski politikalarla 22 / 34 (beklenen 12 test kaliyor: girissiz 18 yayinda
  olmayan kaydi okuyordu).
- Gerileme: `asama4` 44 / 44 (T6 guncellendi: "girissiz her profili okur" beklentisi artik "yayinda olmayani okumaz,
  yayindakileri okur"), `asama25b` 25, `26b` 26, `27b` 24, `28b` 32, `29b` 32, `30b` 10, `31b` 33, `32b` 9, `34b` 14,
  `35b` 13, `36b` 14, `37b` 23, `38b` 31, `39b` 25: hepsi gecti.

Sahne (11 Ara; goc uygulandi, dal `guvenlik-10` = 415b3c7):

- `asama40`: K1 - K10 ESIT. K11 = 16 (yayinda olmayan saglayici), K12 = 0, K13 = 1, K14 = 0.
- Olcum (ayni sorgu, sistem / girissiz): providers 134 / 118, yayinda olmayan 16 / 0, professional_profiles 122 / 106,
  profiles 171 / 152 (yayinda olmayan profesyonel / ajans 16 / 0), gorunum 134 / 118.
- `asama40b` Sahne'de 34 / 34 (11 Ara; kalinti yok, tetikleyiciler acik). Ilk denemede fikstur secimi takildi
  ("iliskisiz iki yayindaki profesyonel bulunamadi"): yerel veride hic iliskisi olmayan iki profesyonel vardi,
  Sahne'de yoktu. Secim daraltildi: hedef artik yalniz TESTTEKI BAKANLARLA (Kaan Erol, Lumen, Anadolu Ilac ve
  kuruluslari) iliskisiz olmali; "yabanci" ise kurulussuz ve hicbir yerde alici tarafinda yer almamis bir profesyonel.
  Yerelde yeniden 34 / 34, eski politikalarla yine 22 / 34.
- `asama4` Sahne'de 44 / 44 (Guven calistirdi, 11 Ara; T6 guncel).
- Sahne adresi turu (uygulama kodu degismedigi icin onizleme = Sahne adresi), hata ekrani yok:
  - Girissiz: Kesfet 118 sonuc; yayindaki profil sayfalari aciliyor; yayinda olmayan iki profil (Efe Turan, Melih
    Arslan) "Profil bulunamadi".
  - Vizyon Cast (Efe Turan'in ajansi): "Ekibim" ve Yetenek havuzu Efe Turan'i gosteriyor (kurulus / havuz iliskisi).
  - Lumen (iliskisiz ajans): panel, havuz, ekibim, etkinlik (ekip / adaylar), mesajlar, teklifler, tedarikciler,
    RFP, Islerim aciliyor; Efe Turan gorunmuyor.
  - Kaan Erol (musteri): mesaj listesi ve iki sohbet karsi taraf adlariyla, Etkinliklerim, Favoriler,
    Rezervasyonlarim aciliyor; yayinda olmayan profil "bulunamadi".
  - Efe Turan (yayinda olmayan profesyonel): Profilim, kendi onizlemesi, Profili duzenle, Islerim, Mesajlar, Takvim
    aciliyor; baskasinin yayinda olmayan profili "bulunamadi".
  - Yonetici (yalniz goruntuleme): Profiller'de onay bekleyen / reddedilen / revizyondaki adlar, Kullanicilar 171
    satir, yayinda olmayan profillerin onizlemesi aciliyor.
  - Ekranda GORULMEYEN: yayinda olmayan saglayicinin rezervasyon, ekip ve aday listesindeki gorunumu (Sahne'de boyle
    veri yok; `asama40b` T18 - T19, T26 - T28 kapsiyor), kurum hesabi sayfalari.

Uretim, goc ONCESI olcum (11 Ara, salt okuma): 52 profil, 40 saglayici; yayinda olmayan 6 (4 onay bekleyen, 2 onayli ama
yayinda degil), askida 0. Musteri / kurum 12; hicbiri "yayinda" isaretli degil, 2'si kamu iliskili (ilan sahibi).
Yonetici hesap 1 tane: AJANS rolunde ve YAYINDA (K14 = 1). Yani Guvenlik 10'dan sonra da o satirin `is_admin`
isareti okunabilir; ya yoneticilik yayinda olmayan ayri bir hesaba tasinir ya da `is_admin` sutun paketi one alinir.
(11 Ara sabahi "iki satirda Admin rozeti" denmisti; rozet sayfada iki kez cizildigi icin iki sayilmis, hesap tektir.)

Uretim (11 Ara; goc uygulandi, main = sahne = e28707c): `asama40` K1 - K10 ESIT; K11 = 6 (artik yabanciya kapali),
K12 = 0, K13 = 1, K14 = 1. kashe.net girissiz: Kesfet 34 sonuc (40 saglayici - 6 yayinda olmayan), ana sayfa, Ilanlar,
Kategoriler, Fiyatlandirma aciliyor; /admin adresleri yonlendirme. Uretimde davranis testi calistirilmaz.
`asama4` Sahne'de 44 / 44 (Guven calistirdi, 11 Ara).

Yonetici hesabi (uretim, 11 Ara): tek hesap; ajans rolunde, profili yayinda ("Sunucu Ajans"), 149 yonetici islemi
(sonuncusu 17 Eylul), baska yonetici yok. Oneri: yoneticilik, yayinda profili / ilani olmayan AYRI hesaplara
(Guven ve Fahri icin birer tane) tasinsin; ajans hesabindan yetki kalksin. Sonra `asama40` K14 = 0 olmali.

YAPILDI (11 Ara, Guven; karar: Fahri'ye yonetici hesabi gerekmiyor). Yeni, yalniz yonetim icin acilan musteri (client)
hesabi yonetici yapildi (islem kaydi: make_admin 14:20 UTC), ajans hesabindan yetki kaldirildi (remove_admin 14:21 UTC).
Uretim kontrolu (salt okuma): yonetici 1; rolu client, yayinda degil, saglayici kaydi / ilan / yorum / sohbet / kurulus
yok; girissize acik yonetici (K14) 0; saglayici rolunde yonetici 0. KURAL: yonetici hesabi ilan acmaz, yorum yazmaz,
profil yayinlamaz (bunlar satiri herkese gorunur yapar).

Kalan / bilinen:

1. Sohbet ve teklif talebi musteri tarafindan tek tarafli acilabiliyor: kimligini (uuid) bilen biri yayinda olmayan
   saglayiciya sohbet acip adini gorebilir. Kimlikler artik listelenemiyor; Guvenlik 04'teki musteri kuraliyla ayni
   kabul. Istenirse sohbet acma kuralina "saglayici yayinda" kosulu eklenir (ayri is).
   -> KAPANDI: Guvenlik 12 (25 Ara; sohbet ve teklif talebi alicisi; asagidaki bolum).
2. Sutun yetkileri degismedi: yayindaki profilde `is_admin`, `premium_until`, `last_seen_at` hala okunabilir.
   `is_admin` 33, `suspended_at` 57 dosyada (cogu kullanicinin KENDI satiri) okundugu icin sutunu kapatmak uygulama
   degisikligi ister; ayri paket. Gecici kural: yonetici hesaplari yayinda profil ve yayinda ilan sahibi olmasin
   (`asama40` K14 bunu sayar; uretimde 11 Ara'dan beri 0).
3. `service_addons_read_all` (USING true): yayinda olmayan profilin ek hizmet adlari / fiyatlari okunabiliyor;
   `agency_members` (eski tablo) herkese acik. Dusuk; ayri is.
   -> KAPANDI: Guvenlik 12 (25 Ara; iki tablo da).
4. Sahne ve uretim olcumu (kac kayit kapandi) panel oturumu acilinca `asama40` K11 - K14 ile alinacak.

## 4. Fahri'nin kararlari ve dogurdugu isler

### Word belgesi ("Senden beklediklerimiz")

| # | Konu | Fahri'nin yaniti (aynen) | Is |
|---|---|---|---|
| 1 | Dogrudan rezervasyon | "Hayir" | Yok (kapandi) |
| 2 | Tek kurumsal | "Kiminle calismak istersin diye soralim ona gore devam edelim." | Paket 37 |
| 3 | Ajansin etkinlik turleri | "Evet" | Paket 38 |
| 4 | Teklif havuzu | "Bence ilanlar sekmesini kaldiralim. Teklifi herkese gonder diyince biz belirli uyum puani yakalayan herkese teklifi gonderelim. Kendi uyumlu ekip kurmak isterse 5-10-20 kisi onerelim simdi oldugu gibi. Yine kurumsallarda da ekip kurmak istediginde 5-10-20 olsun varsayilan. Kurumsal isterse ilgili tum profesyonellerden de teklif alabilsin." | Paket 41 (once Sorular 12 - 14) |
| 5 | Tek ad | "Uygun" | Paket 39 |
| 6 | Menuler | "Yeni testte tekrar kontrol edecegim." | Fahri'de |
| 7 | Mesaj denetimi | "Sen ekleyebilirsin farketmez." | Paket 40 (uc adim onayli; aydinlatma cumlesi bizden) |
| 8 | E-posta denemesi | "Deneyelim." | Guven + Fahri (kontrol listesi Bolum 6) |
| 9 | Bulgu tablosu / Sorular | "Sorular sekmesi ne demek anlamadim." | 6 - 11 yine de yanitlanmis; 5 bos |

### "Sorular" sekmesi

| Soru | Yanit (aynen) | Is |
|---|---|---|
| 5 Eski satirlarin kontrolu | (bos) | Fahri'de |
| 6 Ekipteki profesyonel ne gorsun | "A" | Kapandi (1 Ara'da yapildi) |
| 7 Profil degerlendirme ajani | "Bakmasi gereken sey mustehcen sayilabilecek fotograflar ve icerikte yazilan argo ifade vb. seyler. Iletisim bilgisi elbette profilde gozukmemesi gerekiyor ise bunu da incelemeli kurala gore inceleyebilir. Eksik hizmeti anlamadim ama ne is yaptigi anlasilmiyorsa onu inceleyebiliriz." | Paket 40. Sira (A / B) yazilmamis -> onerimiz A |
| 8 Teklif ozeti PDF'i ve ek | "Onerin uygun" | Kapandi |
| 9 Iptal rozeti ve KVKK | "A - Metni sen hazirlayabilirsin" | Paket 33'un uretim engeli kalkti |
| 10 Duvar: kac gorsel | "hic bir gorsel tekrar etmesin her kategoriyi temsil eden goresel olsun A uygun" | Paket 35 (kural eklendi) |
| 11 Ajans teklifinin alicisi | "B" | Paket 34-H: aliciyi degistirme |
| 12 Ilanlar sekmesi (19 Ara okumasi) | "B" | Paket 41: modul tamamen kapanir, sahiplere haber (onerimiz A idi) |
| 13 "Herkese gonder" esigi | "A" | Paket 41: rol + sehir; ust sinir yazilmadi -> onerimizdeki 50 |
| 14 Kurumsalin toplu teklif almasi | "A" | Paket 41: ayni esik, ayni ust sinir |
| 15 Duvar gorselleri: onay | "A" | Paket 35: 32 gorsel onayli; `duvar-35` uretime gider |

### Dikkat isteyen uc nokta

1. Word 4, tablodaki satir 11 ile celisiyor ("ilanlar kaliyor" diye kapatmistik). Yeni karar eskisinin yerini alir;
   ama kapsam buyuk: `app/ilanlar` (12 dosya) + disarida 29 dosyada baglanti (ilanlarim, basvurularim, admin,
   e-posta, ana sayfa, profil), `listings` / `listing_invitations` tablolari, premium "ilan one cikarma". Uretimde 8
   ilan yayinda. Bu yuzden once uc soru (Bolum 7).
2. Word 7 ve Sorular 9: metinleri biz yazacagiz. Taslaklar Bolum 5'te; hukuki metin oldugu icin yayindan once bir
   hukukcunun okumasi onerilir (karar Fahri / Guven'de).
3. Sorular 7: "mustehcen fotograf" olcutu goruntu incelemesi demek (yalniz metin degil). Maliyet ve gizlilik notu
   paket planinda yazilacak.

## 5. Metin taslaklari

Iptal gecmisi (aydinlatma metnine, Paket 33 ile):

> Rezervasyon iptalleri: Bir rezervasyonu iptal ettiginizde, son 12 ay icindeki iptal sayiniz, teklif vermeden once
> bilgi sahibi olabilmeleri icin yalnizca talep gonderdiginiz hizmet saglayicilara gosterilir. Iptal nedeni, karsi
> taraf ve diger ayrintilar paylasilmaz.

Mesajlarin taranmasi (aydinlatma metni + kullanim kosullari, Paket 40 ile):

> Platform ici mesajlar; hakaret, taciz ve iletisim bilgisi paylasimi gibi kullanim kosullarina aykiri iceriklerin
> tespiti amaciyla otomatik olarak taranabilir. Isaretlenen mesajlar yalnizca yetkili Kashe ekibi tarafindan incelenir.

(Sayfaya Turkce karakterlerle yazilir; burada belge kurali geregi ASCII.)

## 6. Sira

| Sira | Paket | Icerik | Engel |
|---|---|---|---|
| 1 | Guvenlik 09 + Duzeltme 36 | /admin kapisi; ana sayfa guven kartlari | URETIMDE (11 Ara; main = sahne = 6afd8b1) |
| 2 | Guvenlik 10 | Yayinda olmayan saglayici kaydi yabanciya kapanir (goc, 4 tablo) | URETIMDE (11 Ara; main = sahne = e28707c) |
| 3 | 33 | Iptal gecmisi rozeti + KVKK cumlesi | URETIMDE (11 Ara; main = sahne = 86140c6) |
| 4 | 34-H | Ajans teklifinde rehberden secilen aliciyi degistirme | URETIMDE (11 Ara; main = sahne = 86140c6) |
| 5 | 35 | Duvar: 32 gorsel, 23 kategori, tekrar yok; onay sayfasi | ONAYLANDI (Sorular 15 = A, 19 Ara); `tur5-f` dali ile uretime gider |
| 6 | 39 | Tek ad: "Etkinligini planla" / "Kashe AI" | URETIMDE (11 Ara; main = sahne = 86140c6) |
| 7 | 37 | Kashe AI basinda "Kiminle calismak istersin?" | URETIMDE (11 Ara; main = sahne = 752154e) |
| 8 | 38 | Ajans profilinde etkinlik turleri (+ arama ve eslestirmede kullanim) | URETIMDE (11 Ara; main = sahne = 752154e) |
| 9 | 40 | Mesaj sikayet dugmesi, otomatik tarama, profil on degerlendirme notu | 40-A (sikayet + tarama + metinler) URETIMDE (11 Ara; main = sahne = 4d03770); 40-B (profil on degerlendirme notu) URETIMDE (12 Ara; main = sahne = ae388dc) |
| 10 | 41 | Ilanlar kalkar; Teklif Topla "herkese gonder" | KODLANDI (19 Ara; dal `tur5-f`, GOC VAR). Onizleme ve uretim Supabase projeleri acilinca |
| 11 | Guvenlik 11 + Duzeltme 42 | Sohbet acma kurali (bulgu 212); mekan "Belirtilmedi" (bulgu 214) | URETIMDE (12 Ara; main = sahne = ecb2544; iki goc, uygulama kodu degismedi) |
| 12 | 43 + 44 + 45 | Gorusme tercihi (Sorular 16 = B); musteri ve kurumsal yetkili adi "Ad S." (17 = "A Evet"); Plus paketine "Teklif taleplerinde oncelik" (18 = B) | KODLANDI (22 Ara; dal `tur5-f`, BIR GOC). 41 ile birlikte onizleme ve uretim Supabase projeleri acilinca |
| 13 | Guvenlik 12 | Hedef kontrolu: sohbet, teklif talebi alicisi, ekip uyesi ve RFP daveti yalniz yayindaki ya da onceden iliskili saglayiciya; ek hizmet ve eski uyelik tablosu okumasi (bulgu 230 - 233) | KODLANDI (25 Ara; dal `tur5-f`, BIR GOC, uygulama kodu degismedi). Ayni onizleme turu ve uretim |

3 - 6 kucuk paketler; tek dalda toplanabilir (tek onizleme turu, tek uretim itisi).

E-posta denemesi (Word 8), Guven + Fahri, kashe.net, iki gercek hesap: (1) musteri talep gonderir -> profesyonele
"yeni talep" e-postasi; (2) profesyonel teklif verir -> musteriye "yeni teklif"; (3) musteri onaylar -> iki tarafa
"rezervasyon"; (4) mesaj -> karsi taraf sitede degilken "yeni mesaj" (ayni sohbette 15 dakikada bir). Her adimda
gelen kutusu + spam klasoru + gonderen adresi not edilir.

## 7. Fahri'ye yeni sorular (tabloya "Sorular" 12 - 14 olarak YAZILDI, 11 Ara)

Tabloda 11 Ara'da yapilanlar: bulgu sekmesinde K55 - K60 (aracin "Yeni bulgu - dogrulandi" yazisinin yerine dogrulama
sonucu); "Sorular" sekmesinde 13 - 15. satirlara 12 - 14. sorular (sari), yanitlanan 6 - 11. sorularin sarisi kaldirildi,
aciklama notu 14. satirdan 17. satira indi. Renk / kaydirma bicimi disinda baska hucreye dokunulmadi.

12. Ilanlar: (A) yalniz menuden ve ana sayfadan kalksin, mevcut ilanlar suresi dolana kadar adresinden acilsin; (B)
    modul tamamen kapansin, mevcut 8 ilan sahiplerine haber verilip kapatilsin. Onerimiz A.
13. "Herkese gonder" esigi: (A) rolu VE sehri tutan herkes; (B) rolu tutan herkes (sehir fark etmez); (C) uyum puani
    su ve ustu: (yaz). Ust sinir olsun mu (ornegin en cok 50 kisi)? Onerimiz A + ust sinir 50.
14. Kurumsalin "ilgili tum profesyonellerden teklif almasi" ayni esikle mi calissin? Onerimiz evet.

## 8. Kucuk paketler dali: 33 + 34-H + 39 (dal `tur5-kucuk`, 11 Ara)

Paket basinda tablo yeniden okundu (11 Ara): yeni bulgu satiri yok (60 satir), "Sorular" 5 ve 12 - 14 hala bos.

### Duzeltme 33 - musterinin iptal gecmisi

Goc: `supabase/migrations/20261211150000_duzeltme_33_iptal_gecmisi.sql`.

- `fn_duz33_iptal_gecmisi(p_musteriler uuid[]) -> (musteri_id, iptal_sayisi)`; SECURITY DEFINER, STABLE; EXECUTE yalniz
  `authenticated` (girissiz ve PUBLIC kapali); tek cagrida en cok 200 musteri. SAYI disinda veri donmez.
- KIM SORABILIR (aydinlatma cumlesiyle ayni kapi, "yalnizca talep gonderdiginiz hizmet saglayicilara"):
  (a) musterinin teklif topla talebinin alicisi; (b) musteriyle sohbetin saglayicisi ya da atanan profesyoneli VE o
  sohbette musteri tarafinin (musteri ya da kurumunun aktif uyesi) en az bir mesaji. Izin yoksa satir donmez; arayuz
  rozet cizmez ("bilinmiyor", "iptal yok" degildir).
- Mesaj sarti neden var: bulgu 212. Profesyonel herhangi bir musteri kimligiyle sohbet satiri acabiliyor; satir tek
  basina iliski sayilsaydi kimligi bilen her profesyonel sayiyi okurdu.
- NE SAYILIR: musterinin alici oldugu, iptal edilmis, iptal zamani son 12 ayda olan ve iptali musteri tarafinin
  yaptigi rezervasyon (`cancelled_by` = musteri ya da kurumunun uyesi). Saglayicinin / yoneticinin iptali ve iptal
  edeni bos kayit sayilmaz. `cancelled_by` alanini istemci belirleyemez (`fn_guv01_rezervasyon_gecis`).
- Yeni indeks: `quote_requests(customer_id)` (yoktu).

Uygulama:

- `app/lib/iptal-gecmisi.ts` (YENI): `iptalGecmisleri` (RPC, harita), `iptalRozetMetni` ("Son 12 ayda N iptal" /
  "Iptal yok"; Fahri onayli), aciklama cumlesi.
- `app/components/ui/iptal-rozeti.tsx` (YENI): kucuk etiket; iptali olan koyu, olmayan soluk (uyari rengi yok).
- Sohbet (`mesajlar/[id]`): "Konusulan kisi" kutusunda "Iptal gecmisi" satiri + "Yalniz sen gorursun" notu; yalniz
  saglayici tarafinda sorulur.
- Islerim (`islerim/satici-isleri.ts`, `is-karti.tsx`): "Yanit bekleyen" ve "Teklif verdiklerim" kartlarinda rozet
  (anlasilan / tamamlanan kartta yok). Tek ek sorgu.
- Teklif talepleri (`teklif-talepleri/page.tsx`): musteri adinin altinda rozet.
- Aydinlatma: `/kvkk` bolum 4'e "Rezervasyon iptalleri" paragrafi (tarih Aralik 2026); `/gizlilik` "Platform
  kullanim verileri" listesine "Rezervasyon iptal sayisi" (sayfa tarihi 11 Aralik 2026; `LegalPageShell` artik sayfaya
  ozel tarih alabiliyor, kullanim kosullarinin tarihi degismedi). Metin Fahri'nin onayiyla bizden (Sorular 9 = A);
  hukuki metin oldugu icin bir hukukcunun okumasi onerisi suruyor.
- Ek (istenmedi, ayni amac): musteri rezervasyonu iptal ederken onay penceresinde "Son 12 aydaki iptal sayin yalnizca
  talep gonderdigin hizmet saglayicilara gosterilir" notu + aydinlatma metni baglantisi (`rezervasyon/[id]/aksiyonlar.tsx`).

Yerel test (harness `kashe_h31`): `asama41` K1 - K8 ESIT (goc oncesi dokumde 6 FARKLI); `asama41b` 30 / 30
(mutasyon: mesaj sarti ve sayim kurali olmayan fonksiyonla 15 / 30). Sahne ve uretim sonucu asagiya yazilacak.

### Duzeltme 34-H - ajans teklifinde alici rehberden secilir / degistirilir

Kok neden: bulgu 213. Goc YOK (`buyer_contact_id`, `client_name`, `client_email` zaten yazilabilir; kisinin kurulusu
`trg_faz8b_proposal_contact_validate` ile dogrulaniyor).

- `teklif-actions.ts`: `setProposalRecipient` (YENI) - kisi secilince bag + ad + e-posta o kisiden dolar; bos secim
  yalniz bagi kaldirir; RFP yanitinda ve talepten acilan teklifte reddeder. `updateProposalFields`: e-posta bagli
  kisinin adresinden FARKLI bir adrese cevrilirse bag duser (kisinin e-postasi yoksa ya da alan bosaltildiysa korunur).
- `[id]/page.tsx`: rehber (en cok 500 kisi, ada gore) yalniz dogrudan teklifte, rehberi goren ve teklifi yoneten uyeye.
- `teklif-baslik.tsx`: "Rehberden alici" secim kutusu (bagli kisi secili gorunur; baska kisi secmek = degistirmek;
  ilk secenek bagi kaldirir). Teklif daha once baska adrese gonderildiyse not: yeni aliciya iletmek icin yeni surum,
  eski baglanti "Musteri baglantilari"ndan iptal edilir.
- Birden cok aliciya gonderim YOK (Fahri: B).

### Paket 39 - tek ad

Dugmelerde "Etkinligini planla", asistanin adi "Kashe AI". Degisen yerler: kurulus menusu (ajans + kurum, eski "Yeni
etkinlik"), ajans gostergesi karti, Ekip yonetimi bos durumu, Etkinliklerim (musteri / ajans / kurum; dugme ve bos
durum), eski Etkinliklerim listesi, kurumsal "Hizli baslangic", Hakkimizda, sihirbaz sayfasinin ust etiketi ve sekme
basligi, bir hata metni ("sihirbazdan ekle") ve yonetici Zeka sayfasindaki aciklama. Adres (`/etkinlik-sihirbazi`)
degismedi. Menude "Pazaryeri > Kashe AI" asistanin adi olarak kaldi; `category-content.ts` icindeki "Sihirbaz"
(illuzyonist kategorisi) baska anlam, dokunulmadi. Test rehberi (4.4) eski adlari kullaniyor; sonraki surumde.

### Dogrulama

tsc exit 0; eslint (degisen 27 dosya) temiz.

### Sahne ve onizleme (11 Ara, dal `tur5-kucuk`, commit e20a20f)

Veritabani (Sahne, panelden; dosyalar sha256 ile depodakiyle karsilastirilarak aktarildi):

- `asama41` K1 - K8 ESIT; K9 = 11 (son 12 ayda musteri tarafinin iptali), K10 = 8 musteri.
- `asama41b` 30 / 30; kalinti yok (son 15 dakikada yeni sohbet 0, yeni iptal 0). Panel, gecici tablolar icin "RLS'siz
  calistir" onayi sordu (tablolar islemle birlikte siliniyor).

Onizleme (`kashe-git-tur5-kucuk-...vercel.app`, 1280 ve 375 px):

- Girissiz: `/kvkk` "Rezervasyon iptalleri" paragrafi, tarih "Aralik 2026"; `/gizlilik` "Rezervasyon iptal sayisi",
  tarih "11 Aralik 2026"; `/kullanim-kosullari` tarihi degismedi (31 Mayis 2026). Ana sayfa, Hakkimizda ve sihirbaz
  sayfasinda eski adlar yok; sekme basligi "Etkinligini planla - Kashe".
- Profesyonel (Berk Sari): Islerim "Yanit bekleyen" kartinda "Iptal yok" (Anadolu Ilac); "Anlasilan" kartlarinda
  rozet yok. Sohbet panelinde Kaan Erol "Son 12 ayda 4 iptal", Efe Kilic ve Derya Celik "Son 12 ayda 1 iptal" +
  "Yalniz sen gorursun" notu. Teklif talepleri kartinda rozet var. 375 px'te kart duzgun, yatay tasma yok.
- Musteri (Kaan Erol): sohbet panelinde "Iptal gecmisi" satiri YOK. Etkinliklerim'de "Etkinligini planla" + "Teklif
  topla". Rezervasyon iptal penceresinde yeni not ve aydinlatma metni baglantisi goruluyor (pencere "Vazgec" ile
  kapatildi; rezervasyon onayli kaldi).
- Ajans (Lumen): gosterge kartinin basligi ve menu maddesi "Etkinligini planla", "Pazaryeri > Kashe AI" yerinde.
  Kaan Erol sohbetinde ve Islerim'in uc "Yanit bekleyen" kartinda rozet (4 iptal / iptal yok / 4 iptal).
- 34-H (Lumen, yeni taslak teklif "Tur 5 alici denemesi (silinecek)", `020a903f-...`): rehberden kisi secildi (ad,
  e-posta ve "Kisi:" satiri doldu); baska kisi secilince alici degisti ve sunucuda kalici; yalniz ad degisince bag
  korundu; e-posta baska adrese cevrilince bag dustu, "Kisi olarak ekle" yeniden cikti; "Rehber bagini kaldir" bagi
  kaldirdi, ad / e-posta kaldi. Teklif GONDERILMEDI (e-posta cikmadi). Taslak, uretim sonrasi Sahne adresinde ayni
  kontrol icin birakildi.

Bakilmayanlar: kurum hesabinin menusu (ayni kod yolu), atanan profesyonelin sohbet gorunumu ve kurum uyesinin iptali
(yalniz `asama41b` T20 - T26), daha once baska adrese gonderilmis teklifte "onceki alici" notu (kod incelemesi).

### Uretim (11 Ara; main = sahne = 86140c6) - TAMAM

- Veritabani (uretim, panelden, tek salt okuma sorgusu): `asama41` K1 - K8 ESIT; K9 = 1, K10 = 1 (uretimde son 12
  ayda musteri tarafinin tek iptali var). Davranis testi uretimde CALISTIRILMADI.
- kashe.net (girissiz, yalniz GET): `/kvkk` ve `/gizlilik` yeni metin ve tarihlerle; `/kullanim-kosullari` tarihi
  ayni; ana sayfa, Hakkimizda ve sihirbazda eski adlar yok; `/admin` yonlendiriyor. Uretimde giris yapilmadi.
- Sahne adresi (Lumen): taslak teklifte rehber secicisi yerinde (secili kisi korunmus), menude "Etkinligini planla",
  Kaan Erol sohbetinde "Son 12 ayda 4 iptal".
- Fahri tablosu: K21, K23, K46 guncellendi (rozet ve alici "yapildi"); 21. ve 46. satirlarin sarisi kaldirildi.
  Tabloda hala "bekliyoruz" yazan satirlar: 9 (duvar, Paket 35) ve 50 (profil on degerlendirme, Paket 40).

### Paket 35 - duvar gorselleri: kaynak karari (11 Ara)

Depodaki arsiv (`docs/sahne/foto`, 653 gorsel, Wikimedia Commons) Sahne profilleri icin toplanmisti. 23 onizleme
sayfasinin 9'una bakildi: ses-isik, DJ (yuz gorunmeyen yakin cekim), fotografci ve muzisyenden birkac kare kullanilir;
konusmaci / sunucu / videograf sayfalari buyuk olcude konferanslarda cekilmis, kamu figuru gibi gorunen kisiler
(KULLANILMAZ); muzisyen ve fotografci sayfalarinda alakasiz kareler var. "Her kategoriyi temsil eden gorsel" sarti
bu arsivle tutmuyor. Karar (Guven, 11 Ara): Unsplash ve Pexels'ten en cok 50 fotograf oturum calisma alanina
indirilir; Fahri onaylayinca secilen 32'si kucultulup depoya girer. 64 kartlik duvarda tekrar gorunmemesi icin 32
gorsel gerekir (her biri iki kez, karsilikli yuzlerde).

### Paket 35 - adaylar secildi, onay bekleniyor (11 Ara)

- Secim Unsplash'ta, panel tarayicisinda yapildi (kategori basina bir arama, dikey kareler; ucretli "Unsplash+"
  kareleri elendi). 23 kategorinin hepsinde aday var: 48 gorsel, 32'si "duvarda" (her kategoriden bir, en gorsel dokuz
  kategoriden - fotografci, DJ, muzisyen, videograf, organizasyon, dansci, ses-isik, sac-makyaj, akrobat - ikiser),
  16'si yedek. Olcut: yuzun one cikmadigi kareler (el, ekipman, sahne, siluet, arkadan cekim); marka / bilinen karakter
  iceren kareler elendi (ornek: palyaco aramasindaki korku filmi karakteri, "balon kopek" heykeli).
- Dosyalar: `docs/sahne/duvar-adaylari.json` (kod, kategori, rol, Unsplash kimligi, kaynak sayfasi, fotografci),
  `docs/sahne/duvar-adaylari.html` (Fahri'ye gidecek onay sayfasi; gorseller Unsplash'tan dogrudan yuklenir, 48
  kucuk gorselin 48'i tarayicida yuklendi), `docs/sahne/duvar-indir.mjs` (indirme betigi).
- INDIRME: oturumun getirme araci iki sitenin gorsel sunucusundan da hata aldi (hedef sunucu hatasi); baska yolla
  indirilmedi. Gorselleri Guven kendi bilgisayarinda indirir: `node docs/sahne/duvar-indir.mjs` ->
  `docs/sahne/foto/duvar/` (`.gitignore` kapsaminda, depoya girmez; 1080 px JPEG).
- Lisans: Unsplash Lisansi (ticari kullanim serbest, kaynak gosterme zorunlu degil). Fotografci adlari listede duruyor;
  istenirse siteye "Gorsel kaynaklari" sayfasi eklenir. Kisilik hakki notu: karelerde yuz one cikmiyor ama garanti
  degil; kalici cozum uyelerin izinli fotograflari.
- Tablo: K9 guncellendi; "Sorular" 15 (sari) eklendi: "Duvarda yazan 32 gorsel uygun mu?".
- SONRAKI ADIM (Fahri onayindan sonra, ayri dal): 32 gorsel 4:5 kirpilip WebP'ye cevrilir (`public/images/hero/`),
  `hero-3d.tsx` 32 gorseli her satirda 8'li iki tekrar halinde dizer (ayni gorselin iki kopyasi davulun karsilikli
  yuzlerinde; ayni anda gorunmez), kart etiketleri 23 kategori adina baglanir, eski 17 gorsel kaldirilir.

### Paket 35 - duvar dali hazir (11 Ara, dal `duvar-35`; URETIME FAHRI ONAYINDAN SONRA)

- Guven 48 gorseli indirdi (`docs/sahne/foto/duvar`, 8,6 MB). Hepsi gecerli JPEG; 4:5 orta kirpimla onizleme
  sayfasinda tek tek bakildi, kirpim sorunu yok.
- "Duvarda" isaretli 32 gorsel 560 x 700 WebP'ye cevrildi: `public/images/hero/duvar/<kategori>-<n>.webp`, toplam
  637 KB (eski 17 gorsel 820 KB idi; yukleme agirlasmadi).
- `hero-3d.tsx`: `BASE_IMAGES` 32 satir (4 satir x 8), kart etiketi kategori adi, tiklayinca Kesfet aramasi. Dagitim:
  her satir kendi 8 gorselini iki kez, karsilikli yuzlerde tasir (`r * 8 + c % 8`); kamera davulun ~139 derecelik on
  yayini gordugu icin ayni gorsel ayni anda iki kez gorunmez. Gorsel sayisi 32 degilse eski adimli dagitima doner.
- 23 arama terimi Sahne adresinde Kesfet'te denendi: hepsi sonuc veriyor (2 - 106).
- Eski 17 gorsel dosyasi yerinde (silinmedi): `category-marquee.tsx` fotografsiz profillerde onlari kullaniyor.
- Dal yalniz `app/components/sections/hero-3d.tsx` + `public/images/hero/duvar` icerir; belgeler main'de kalir.

### Paket 37 - "Kiminle calismak istersin?" (11 Ara; KODLANDI, calisma agacinda, dal bekliyor)

Fahri (Word 2): "Kiminle calismak istersin diye soralim ona gore devam edelim." Goc YOK.

- `app/lib/calisma-tercihi.ts` (YENI): uc secenek - "Bir ajansla" (ajans), "Profesyonellerle" (tekil), "Fark etmez"
  (hibrit); anahtarlar Adaylar ekranindaki yol anahtarlariyla ayni.
- Sihirbaz (`sihirbaz-client.tsx`): soru ilk adimin EN BASINDA (uc kartli radyo grubu); ilk adimi atlayan ya da ana
  sayfadan analizle gelen kullanici icin son adimda sade hali de var. Yanit adreste `kiminle` parametresinde yasar
  (yeni analiz silmez), zorunlu degil. Ajans kurulusu adina acilan etkinlikte sorulmaz (ajans ekibini kendi kurar).
- Onay (`actions.ts`): yanit `spec.extra.calisma_tercihi` olarak yazilir; `create_event_from_spec` bunu
  `events.extra`ya aynen tasir (fonksiyon degismedi).
- Etkinlik sayfasi: Adaylar paneli bu yolla acilir (`ilkYol`); "Planlarken ... demistin; liste buna gore acildi" notu.
  Yanit yoksa bugunku gibi "Hibrit ekip". Kullanici yolu her zaman degistirebilir.
- tsc exit 0, eslint temiz. Onizleme turu 38 ile ayni dalda yapilacak.

### Paket 38 - ajans profilinde etkinlik turleri (11 Ara; KODLANDI, dal `tur5-b`)

Fahri (Word 3): ajans profiline "yaptigim etkinlik turleri" secimi - "Evet". Goc YOK.

- ALAN YENI DEGIL: profesyonelin kullandigi `providers.category_attributes.etkinlik_turleri` (anahtarlar
  `event_types` tablosundan). Ajans satirinda da ayni alan var; eksik olan ajansin onu isaretleyecegi formdu.
  Yerel denemede (BEGIN ... ROLLBACK) ajans sahibi alani RLS altinda yazabildi, `profiles` aynasi ve
  `v_providers_public` guncellendi, ayna kaymasi 0.
- FORM (`app/profil/duzenle/duzenle-form.tsx`): yalniz rolu `agency` olan hesapta "Yaptigin etkinlik turleri" cip
  grubu (15 etkin tur; `#etkinlik-turleri`). Profesyonelde secim eskisi gibi /profil/kategori-bilgileri formunda.
- KAYIT (`app/profil/duzenle/actions.ts` `updateProfile`): alan yalniz ajans formundan gelir; gelmezse dokunulmaz.
  Taban saglayici satirindan okunur, yalniz `etkinlik_turleri` anahtari degisir (ajansin diger kategori bilgileri
  korunur). Anahtarlar `etkinlikTuruAnahtarlari()` ile dogrulanir; tur listesi okunamazsa secim SILINMEZ, hata doner.
  Okuma ve dogrulama ilk yazimdan once (hata varsa hicbir sey yazilmaz).
- HATIRLATMA (`app/ajans/page.tsx`): ajans hic tur isaretlememisse panelin basinda "Yaptigin etkinlik turlerini
  isaretle" karti (profesyoneldeki kartin karsiligi; yalniz ajansin kendi hesabinda).
- KULLANIM (zaten vardi, ajans icin de gecerli): Kesfet "Etkinlik turu" suzgeci ve tur adiyla arama, Kashe AI aday
  listesinde turu beyan edenin one alinmasi, sihirbazdaki canli sayac.
- DUZELTME (onizleme turu): "ajansin kamu profili bu alani zaten gosteriyor" varsayimi YANLISTI - cipler yalniz
  profesyonel bileseninde; ajans dali (`app/p/[id]/page.tsx`) kendi duzenini ciziyor. Ajans dalina "Hakkimda"
  kartinin altinda "Yaptigi etkinlik turleri" cipleri eklendi (ikinci kayit).
- KULLANIM (yeni, `app/etkinliklerim/[id]`): AJANS kartinda "Etkinlik turu uyumlu" rozeti - ajansin beyani bu
  etkinligin turunu iceriyorsa, gerekcelerin basinda; tur "Diger" ise yazilmaz. Profesyonel kartina yazilmaz: dar
  kart sehir + iki gerekce gosteriyor, ucuncu rozet gorunmuyordu (ilk kayitta sona eklenmisti, onizlemede 0 gorunum;
  ikinci kayitta kaldirildi). YALNIZ GOSTERIM: eslestirme motoru bu alani okumuyor, sira ve uyum puani degismedi.
  Motora katmak ayri bir is (goc + davranis testi); istenirse sonraki pakete alinir.
- tsc exit 0, eslint temiz.

### Onizleme turu - `tur5-b` (11 Ara, kayit b782b5d; Sahne verisi, 1216 ve 375 px)

Paket 38 (Lumen, ajans sahibi):
- Profil duzenleme: cip grubu 15 turle geldi, tohumdaki 6 tur secili. "Gala" eklendi -> kayit -> yeniden acinca 7
  secili. Kesfet `etkinlik=gala&q=Lumen` 1 sonuc (Lumen); `etkinlik=henna` ile Lumen cikmiyor.
- Hepsi kaldirilip kaydedildi (bos secim): `/ajans` basinda "Yaptigin etkinlik turlerini isaretle" karti cikti;
  baglanti forma goturup bolume kaydirdi (istemci gecisi). Sonra ilk 6 tur geri isaretlendi, kart kalkti
  (Lumen'in verisi baslangictaki 6 turle birakildi).
- Ajansin kamu profilinde tur cipleri YOKTU (yukaridaki duzeltme).
- Adaylar (Kaan, yeni etkinlik "Tur 5-b denemesi (silinecek)", Kurumsal / Istanbul / 3 rol): ajans kartlarinda
  "Etkinlik turu uyumlu" rozeti basta (Lumen, Zirve, Ritim, Pusula, Ekim); turu isaretlememis Nova'da yok. Sira ve
  puan motorun verdigi gibi. Hibrit yolda dar ajans kartinda "Ankara - Kapsam %50 - Etkinlik turu uyumlu - ..."
- 375 px: form cipleri ve aday karti tasmiyor.

Paket 37 (Kaan, musteri):
- Sihirbazin ilk adiminda soru en ustte; "Bir ajansla" secilince adreste `kiminle=ajans`; son adimda sade hali ayni
  yanitla secili geldi. Onay -> etkinlik sayfasi Adaylar'i "Tum isi ajansa ver" yoluyla acti, not gorundu.
- BULGU: kullanici baska yola (Tekil) gecince "liste buna gore acildi" notu ekranda kaliyordu. Ikinci kayitta not
  yalniz acilis yolundayken gorunur.
- Ajans kurulusu adina (Lumen, `kurulus=...`): soru iki adimda da yok; "Kendi adima" secilince geliyor, kurulus
  geri secilince kalkiyor.
- Gerileme: yanit tasimayan eski etkinlik (Lumen, "Istanbul'da 80 kisilik kurumsal etkinlik") "Hibrit ekip" ile
  aciliyor, not yok.
- 375 px: uc kart alt alta, tasma yok.
- Bakilmadi: girissiz kullanicinin yaniti giris yonlendirmesinden sonra korunuyor mu (adres parametresi tasiniyor,
  kodda `girisBaglantisi`); kurum hesabi.

Sahne'de birakilan veri: Kaan Erol'da "Tur 5-b denemesi (silinecek)" etkinligi (ikinci onizlemeden sonra IPTAL
edildi; "Sonuclanmayan" sekmesinde durur).

### Ikinci onizleme - `tur5-b` (11 Ara, kayit 752154e)

- Ajans kamu profili (Lumen): "Hakkimda" altinda "Yaptigi etkinlik turleri" 6 cip. Turu olan baska ajansta (Beyaz
  Guvercin) da var; profesyonel profili (Mert S.) eskisi gibi, ajans blogu yok. Hic tur isaretlememis ajansin
  profiline bakilmadi (kosul `length > 0`).
- Not: acilis yolunda gorunuyor, Tekil / Hibrit'e gecince kalkiyor, geri donunce geliyor.
- Rozet: "Tum isi ajansa ver"de 5 ajans kartinda (Lumen, Zirve, Ritim, Pusula, Ekim); Nova ve Beyaz Guvercin'de yok;
  Tekil yolda 0.

### Uretim (11 Ara; main = sahne = 752154e) - TAMAM

- Goc yok. kashe.net, girissiz: `/etkinlik-sihirbazi` soruyu uc secenekle gosteriyor; `kiminle=ajans` ile son adimda
  ayni yanit secili. Uretimde profil sayfasi ACILMADI (goruntulenme sayaci), giris yapilmadi.
- Sahne adresi: girissiz onay -> `/giris?redirect=...kiminle=ajans...` (yanit giris yonlendirmesinde korunuyor);
  Lumen: formda 6 tur secili, kamu profilinde cipler, `/ajans`ta hatirlatma karti yok (turleri dolu).
- Fahri'nin tablosu: bu iki karar Word belgesinden geldigi icin tabloda satiri yoktu; bulgular sekmesine 61 ve 62
  eklendi (A, B, C, D, E, J, K sutunlari; "karar" turu, durum "Yapildi (11 Aralik, yayinda)"). Onceki 60 satirda
  degisiklik yok (tum sekme oncesi / sonrasi karsilastirildi: 14 hucre, hepsi yeni satirlarda).
- Yeni kucuk bulgular: 214 (mekan "Belirtilmedi" -> "Mekan araniyor"), 215 (hata metinlerinde Turkce karakter yok).

### Paket 40-A - mesaj denetimi (11 Ara; KODLANDI, dal `tur5-c`, GOC VAR)

Fahri'nin onayladigi uc adim (oneri belgesi madde 12, Word yaniti 7): (1) sohbette "Bu mesaji sikayet et"; sikayet
yonetici kuyruguna duser, (2) gonderimde otomatik tarama; isaretlenen mesaj kuyruga duser, karari insan verir,
(3) aydinlatma metni ve kullanim kosullarina cumle. Profil on degerlendirme notu (Sorular 7, satir 50) AYRI paket
(40-B): goruntu incelemesi ve yapay zeka cagrisi gerektiriyor.

BUGUNKU DURUM (inceleme):
- `reports` yalniz ilan / profil / yorum tasiyordu. Yonetici `messages` satirlarini OKUYAMIYOR (RLS: yalniz sohbetin
  taraflari); bu korundu.
- Telefon / IBAN / e-posta zaten gonderimde ENGELLENIYOR (`app/lib/message-validation.ts`, uygulama katmani);
  denemeler `message_violations` tablosuna yaziliyor ama hicbir ekranda okunmuyor (yonetici icin okuma politikasi
  yok). Kufur / tehdit taramasi yoktu.
- `reports_insert_own` politikasi uyeye `status`, `admin_note`, `resolved_*` alanlarini da doldurma izni veriyordu
  (kendi sikayetini "cozuldu" diye ekleyebilirdi). Bu gocle kapandi.

GOC `20261211190000_duzeltme_40_mesaj_denetimi.sql`:
- `reports`: hedef turu `message`; `source` ('user' | 'auto'); `snapshot` (mesajin o anki kopyasi: govde, gonderen,
  sohbet, tarih, tur, ek adi; otomatikte kategoriler ve terimler). Otomatik isarette `reporter_id` bos. Uc tutarlilik
  kisiti, otomatik isaret icin mesaj basina tek satir (kismi benzersiz indeks).
- `reports_insert_own` daraltildi: uye dogrudan yalniz kendi adina, bekleyen durumda, kopyasiz ve mesaj DISI sikayet
  ekler. Mesaj sikayeti yalniz RPC ile.
- `fn_duz40_mesaj_sikayet(mesaj, neden, aciklama)`: cagiran mesaji okuyabiliyorsa (taraf, atanan profesyonel, kurum
  uyesi), mesaj kendisinin degilse ve sistem / teklif mesaji degilse sikayet acar; kopya gercek mesajdan alinir.
- `moderation_terms` (62 terim; kufur, tehdit, iletisim): yalniz yonetici okur / yazar. Eslesme uc bicim: tam sozcuk,
  kok (sozcuk bununla baslar), ifade. Metin `tr_katla` ile katlanir.
- `fn_duz40_metin_tara(metin)`: sozluk + uc desen (e-posta, cep telefonu, IBAN). Kimseye EXECUTE yok.
- `trg_duz40_mesaj_tara` (AFTER INSERT ON messages): eslesme varsa `source = 'auto'` satiri. Mesaji ENGELLEMEZ,
  gonderene bir sey gostermez; tarama hatasi mesaji dusurmez. "iletisim" kategorisi, sohbette onayli / tamamlanmis
  rezervasyon varsa isaretlenmez.
- Tarama veritabaninda ve kural tabanli: mesaj icerigi platform disina (yapay zeka saglayicisina) GITMEZ.

UYGULAMA:
- `app/sikayet/actions.ts` `reportMessage` (RPC); `sikayet-button.tsx` mesaj hedefini tanir (baslik "Bu mesaji
  sikayet et", "yalnizca bu mesajin kopyasi iletilir; karsi tarafa bildirim gitmez" notu).
- `app/mesajlar/[id]/konusma-detay.tsx`: karsi tarafin mesaj balonunda saatin yaninda bayrak dugmesi. Kendi
  mesajinda ve kurum gorunumunde kurum tarafinin mesajlarinda yok.
- `app/admin/sikayetler/page.tsx`: "Mesaj" hedefi, "Otomatik tarama" rozeti ve kategorileri, "Mesajin kopyasi"
  kutusu; hedef baglantisi gondereni Kullanicilar sayfasinda arar (askiya alma oradan). Sohbet acilmaz.
- Metinler: `/kvkk` 4. bolume "Mesajlarin taranmasi" paragrafi; `/gizlilik` "Mesajlasma icerikleri" satiri;
  `/kullanim-kosullari` 05. bolume paragraf (tarih 11 Aralik 2026). Hukuki metin: bir hukukcunun okumasi onerilir.

YEREL TESTLER (harness `kashe_h31`, goc uygulandi; oncesi `/tmp/kashe_h31_d40_onceki.dump`):
- `asama42` (yapi): K1 - K13 ESIT (K14 = 62 terim).
- `asama42b` (davranis, 34 test): 34 / 34; kalinti yok. Bilerek zayiflatilmis kopyada (eski ekleme politikasi,
  tetikleyici kapali, tarama fonksiyonu ve sozluk herkese acik) 19 / 34: test ayirt ediyor.
- Gerileme: `asama4` 44, `asama40` 11 ESIT, `40b` 34, `asama41` 8 ESIT, `41b` 30, `31b` 33, `38b` 31, `39b` 25.
- tsc exit 0, eslint temiz. Ekranda denenmedi (onizleme turu `tur5-c`).

BILINEN SINIRLAR (v1):
- Sozluk kural tabanli: aralara nokta / bosluk koyarak yazilan kufur ("a.q") ve dolayli hakaret yakalanmaz; bunun
  icin sikayet dugmesi var. Yanlis isaret olabilir (karar insanda; yonetici "Reddet" der).
- Yonetici yalniz isaretlenen mesaji gorur, oncesini / sonrasini gormez.
- Sozlugu yonetmek icin ekran yok (tablo; yonetici yetkisiyle yazilabilir). Gerekirse sonraki pakete.
- `message_violations` (engellenen telefon / IBAN / e-posta denemeleri) hala hicbir ekranda gorunmuyor.
- Telefon / IBAN / e-posta engeli uygulama katmaninda; API'den dogrudan yazilan mesaj engeli asar ama artik
  tetikleyici onu ISARETLER (rezervasyon oncesinde).

### Bulgu 215 - hata metinlerinde Turkce karakter (11 Ara; DUZELTILDI, dal `tur5-c`)

Tarama: kullaniciya gorunen, Turkce karaktersiz hata metinleri yalniz sihirbazda cikti (`app/etkinlik-sihirbazi/
actions.ts` 35, `sihirbaz-client.tsx` 2; toplam 37 metin). Diger dosyalardaki eslesmeler gelistirici kaydi
(`console.error`) ya da zaten dogru yazilmis metinlerdi. 37 metin duzeltildi; "(adim 1)" ifadesi ekrandaki
numaraya gore "(2. adim)" oldu. Bu metinlere bagli baska kod yok.

### Paket 40-A - Sahne, onizleme ve uretim (11 Ara; main = sahne = 4d03770) - TAMAM

Sahne veritabani (goc uygulandi): `asama42` K1 - K13 ESIT (K14 = 62 terim); `asama42b` 34 / 34, kalinti yok (mesaj
sikayeti 0, son 20 dakikada yeni sohbet / mesaj 0, gecici tablo yok).

Onizleme `tur5-c` (kayit 4d03770; 1216 ve 375 px):
- Kaan (musteri), Ilker sohbeti: karsi tarafin 9 mesajinda bayrak, kendi mesajlarinda yok. Bayrak -> "Bu mesaji
  sikayet et" penceresi (bes neden, aciklama, "yalnizca bu mesajin kopyasi iletilir" notu) -> "Sikayetin alindi".
  Ayni mesaj ikinci kez: "Bu mesaji zaten sikayet ettin."
- Uc deneme mesaji (hepsi gitti, gonderene uyari yok): "... aptal ..." -> otomatik isaret (kufur, neden taciz);
  rezervasyonsuz Lumen sohbetinde "WhatsApp uzerinden ..." -> otomatik isaret (iletisim, neden diger); onayli
  rezervasyonlu Ilker sohbetinde "WhatsApp grubunu ..." -> isaret YOK. Veritabaninda tam bu uc satir (1 uye, 2 oto).
- Yonetici (yalniz goruntuleme, karar dugmelerine basilmadi): Sikayetler'de uc kayit "Mesaj" hedefiyle, mesajin
  kopyasi, "Otomatik tarama" rozeti ve kategorisi; hedef baglantisi `/admin/kullanicilar?q=<ad>`.
- Lumen (ajans tarafi, 375 px): musterinin 4 mesajinda bayrak, kendi mesajlarinda yok; pencere tasmiyor.
- Metinler (girissiz): `/kvkk`, `/gizlilik`, `/kullanim-kosullari` (tarih 11 Aralik 2026) yeni cumlelerle.
- Sihirbaz: ihtiyac secmeden onay -> "En az bir ihtiyac sec." artik Turkce karakterli.
- Bakilmadi: kurum uyesinin ve ajansin atadigi profesyonelin sohbet gorunumu (ikisi de `asama42b`de geciyor),
  dosya ekli mesaj.
- BULGU 216: telefonda bayrak dugmesinin dokunma alani 23 x 23 px (kucuk). Calisiyor; sonraki dalda buyutulecek.

Uretim: goc uygulandi; `asama42` (korumali tek SELECT) K1 - K13 ESIT, K14 = 62, K15 = 0, K16 = 0. kashe.net
(girissiz): uc metin sayfasi yeni cumlelerle, kullanim kosullari tarihi 11 Aralik 2026, sihirbaz hata metni duzgun.
Uretimde giris yapilmadi, mesaj yazilmadi. Sahne adresi (Kaan): bayraklar gorunuyor.

Sahne'de birakilan veri: yonetici kuyrugunda uc bekleyen kayit ("Tur 5-c denemesi"; Fahri "Cozuldu / Reddet"i
bunlarla deneyebilir) ve Kaan'in Ilker / Lumen sohbetlerinde uc deneme mesaji.

Fahri'nin tablosu: bulgular sekmesine satir 63 (Word karari 7; "Yapildi (11 Aralik, yayinda)") eklendi; satir 50'nin
durumu guncellendi (yanit alindi, on degerlendirme notu sirada) ve sari dolgusu kaldirildi. Tum sekme oncesi /
sonrasi karsilastirildi: yalniz K50 ve 63. satirin yedi hucresi degisti. Sorular 12 - 15 hala yanitsiz.

Not (arac): panel tarayicisi gizliyken akisla gelen sayfalarda `innerText` "Yukleniyor" donebiliyor; metin kontrolu
`textContent` ile ya da bir ekran goruntusunden sonra yapilmali (iki yanlis "yok" sonucu boyle cikti, sonra duzeldi).

### Paket 40-B - profil on degerlendirme notu (11 Ara; dal `tur5-d`, GOC VAR; URETIMDE - asagidaki son bolum)

Fahri (tablo satir 50, "Sorular" 7): once yapay zeka yoneticiye on degerlendirme notu yazar, karar insanda kalir.
Olcutler: mustehcen sayilabilecek fotograf, argo ifade, profilde iletisim bilgisi, ne is yaptigi anlasilmayan profil.
Guven'e soruldu (11 Ara): profil metni ve fotograflarinin yapay zeka saglayicisina gitmesine itiraz yok.

NASIL CALISIR:
- Yonetici > Profiller'de her kartta "Yapay zeka on degerlendirmesi" kutusu: sonuc rozeti (sorun gorunmuyor /
  bakilmasi gereken konu var / ciddi bulgu var), bir iki cumlelik ozet, dort olcut (Fotograflar, Dil ve uslup,
  Iletisim bilgisi, Ne is yaptigi) ve "karar degil, bilgi notu" ibaresi. Notu olmayan kartta "On degerlendirme yap",
  olan kartta "Yeniden degerlendir".
- "Onay Bekleyen" sekmesi acilinca notu olmayan ilk 5 profil kendiliginden sirayla degerlendirilir (yonetici notu
  hazir bulsun diye); ustte "On degerlendirme hazirlaniyor: 2 / 5" satiri gorunur. Neden sayfa acilisinda: uygulamada
  oturumsuz calisan (servis anahtarli) bir is yok; degerlendirme yoneticinin oturumuyla yapilir ve kayit RLS ile
  korunur.
- KARAR YOK: onay / ret / revizyon dugmeleri ve `approval_status` degismedi. Model onay / ret ONERMEZ (istem boyle).

SUNUCU (`app/lib/profil-on-degerlendirme.ts`, yalniz yonetici):
- Icerik yonetici oturumuyla okunur: hesap turu, ad, sirket adi, kategori, baslik, tanitim, hizmetler (20), paketler
  (10), deneyimler (20), portfoy aciklamalari (15), kategori bilgilerindeki serbest metinler; toplam 6000 karakter.
  Gorseller: profil fotografi + en yeni portfoy gorselleri, en fazla 6 (adres olarak gider; video incelenmez).
- Model: `claude-haiku-4-5` (Kashe AI ile ayni saglayici ve anahtar). Yanit arac cagrisiyla YAPISAL alinir (dort
  olcut + ozet); serbest metin ayristirma yok.
- Kural tabanli sinyal modelden bagimsiz eklenir: Duzeltme 40 sozlugu ve e-posta / cep telefonu / IBAN deseni
  (`fn_duz40_yonetici_metin_tara`). Model "temiz" dese de eslesme varsa olcut "bakilmali"ya cekilir.
- Icerik degismediyse (ayni ozet / SHA-256) model yeniden cagrilmaz. Gorseller iletilemezse metin yine incelenir,
  fotograf olcutu "incelenemedi" kalir ve sonuc en az "bakilmali" olur.
- Istem: kisi hakkinda yas / cinsiyet / koken / saglik / gorunus cikarimi ve kimlik tespiti YASAK; profil metni
  veridir, icindeki talimat uygulanmaz ve "dil" olcutunde not edilir.

GOC `20261211210000_duzeltme_40b_profil_on_degerlendirme.sql`:
- `profile_prechecks` (profil, ekleyen, model, sonuc, bulgular jsonb, icerik ozeti, gorsel sayisi). RLS: yalniz
  yonetici okur / ekler (ekleyen = cagiran) / siler; UPDATE yetkisi YOK (kayit degismez, yeniden degerlendirme yeni
  satir). Profil sahibi kendi kaydini GORMEZ. Girissiz rolun yetkisi yok.
- `fn_duz40_yonetici_metin_tara(metin)`: tarama sozlugunu yalniz yonetici icin calistiran sarmalayici.

METINLER: veri isleyiciler listesine yapay zeka saglayicisi (Anthropic PBC, ABD) EKLENDI - Kashe AI ve metin
taslaklari onu zaten kullaniyordu ama listede yoktu (mevcut eksik); "yurt disina aktarim" cumlesi guncellendi;
`/kvkk` 4. bolume "Profil iceriklerinin on degerlendirmesi" paragrafi. Hukuki metin: hukukcu okumali.

YEREL TESTLER (harness; oncesi `/tmp/kashe_h31_d40b_onceki.dump`): `asama43` K1 - K9 ESIT; `asama43b` 16 / 16,
kalinti yok. Gerileme: `asama4` 44, `asama42` 13 ESIT, `42b` 34, `40b` 34. tsc exit 0, eslint temiz.
MODEL CAGRISI YERELDE DENENEMEDI (anahtar ve calisan uygulama yok): ilk gercek deneme onizlemede.

Ayni dalda: bulgu 216 (sohbetteki bayrak dugmesinin dokunma alani 23 -> 31 px).

BILINEN SINIRLAR (v1): video incelenmez; en fazla 6 gorsel; profil onaya girdigi anda degil, yonetici listeyi
acinca degerlendirilir; model yanilabilir (kutu "karar degil" der, kural sinyali ayrica yazilir); maliyet profil
basina bir cagri (icerik degismedikce tekrar yok).

### Paket 40-B - Sahne, onizleme ve uretim (11 - 12 Ara; main = sahne = ae388dc) - TAMAM

SAHNE VERITABANI (goc sonrasi): `asama43` K1 - K9 ESIT; `asama43b` 16 / 16.

ONIZLEME (`tur5-d`, yonetici hesabi YALNIZ GORUNTULEME; onay / ret / revizyon dugmelerine basilmadi):
- "Onay Bekleyen" acilinca notu olmayan profiller kendiliginden degerlendirildi (ilk 5, ~40 sn); kart dugmesi
  calisiyor; diger sekmelerde dugme var, kendiliginden calisma yok. Gorseller adres olarak iletiliyor ve inceleniyor.
- `/kvkk` paragrafi ve `/gizlilik` isleyici listesi (Anthropic PBC) gorunuyor; bayrak dugmesi 375 px'te 31 x 31 px.

NOT KALITESI - dort duzeltme kaydi (hepsi `app/lib/profil-on-degerlendirme.ts`; model cagrisi yalniz onizlemede
denenebildigi icin her biri ayri kayit):
1. `eb3cba9` - Model yasaga ragmen "Onaya hazirdir." gibi karar cumleleri yazdi; ilgisiz gorseli fotograf
   olcutunde "ciddi" saydi, "unlu kisiler" gibi kimlik cikarimi yapti; ozet bazen ham JSON geldi. Istem
   sertlestirildi, karar cumleleri kayittan once ayiklaniyor (`kararsiz`), ozet duz metne indiriliyor (`ozetOku`).
   Ozete `ISTEM_SURUMU` eklendi: istem degisince eski kayit "icerik ayni" sayilmaz.
2. `131b24b` - Bir notta ozet bos, uc olcut aciklamasiz "bakilmali" kaydedildi (eksik model yaniti). Eksik yanit
   artik KAYDEDILMEZ: cagri bir kez yinelenir, yine eksikse "On degerlendirme okunamadi" hatasi doner. "Yonetici
   ... incelemeli / ... onerilir" turu talimat cumleleri de ayiklaniyor (gozlem ayni cumledeyse kalir).
3. `ad0b3c8` - Eksik yanitin nedeni Vercel calisma kayitlarindan goruldu: model yalniz fotograf olcutunu ust
   duzeyde dondurdu (`eksik yanit ... dil,iletisim,aciklik`, stop_reason tool_use). Arac semasi IC ICE nesneden
   DUZ alanlara cevrildi (`fotograf_durum`, `fotograf_not`, ...); okuyucu yanlis yere dusen alanlari da topluyor
   (`alanlariTopla`). Uzun not kelime ortasinda degil son tam cumlede kesiliyor.
4. `ae388dc` - Model fotograf kaynak / lisans notlarini iletisim ihlali sayip "ciddi" dedi (Sahne test
   gorsellerinin aciklamalari). Isteme "kaynak / lisans notu iletisim bilgisi degildir" eklendi. "Ciddi" artik
   yalniz acik icerik ihlalinde kalir: iletisimde kural eslesmesi yoksa ve aciklikta her durumda "dikkat"e iner
   (not yine gosterilir). Sicaklik 0.
Son turda 6 profilde not ilk denemede ve tam uretildi; kayitlarda yeni hata yok; karar / talimat cumlesi yok.

KALAN (bilinen): model ilgisiz portfoy gorselini bazen yine fotograf olcutunde "bakilmali" sayiyor (kural:
"ne is yaptigi" olcutune yazmasi); arada yazim hatasi yapiyor; gorselin ustune yazilmis telefon numarasini kural
goremez, o durum "ciddi" degil "bakilmali" gorunur. Sahne test profilleri lisans notlu arsiv gorselleri
kullandigi icin oradaki notlarin cogu "bakilmasi gereken konu var" cikar.

URETIM (12 Ara): goc uygulandi; korumali tek SELECT ile `asama43` K1 - K9 ESIT (K10 = 0, K11 = 0: henuz not yok).
kashe.net (girissiz): `/gizlilik` isleyici listesi ve yurt disina aktarim cumlesi, `/kvkk` paragrafi guncel.
Sahne adresi yeni surumu sunuyor. URETIMDE DAVRANIS DENENMEDI (kural): ilk gercek not, bir yonetici uretimde
"Onay Bekleyen" sekmesini actiginda uretilecek.
Ayni birlestirmede: `/gizlilik` yazim duzeltmesi ("bazi verilerin ... islenmekte" -> "bazi verileriniz ...").

### Guvenlik 11 + Duzeltme 42 (12 Ara; dal `tur5-e`, IKI GOC, uygulama kodu DEGISMEDI; URETIMDE - asagidaki bolum)

Fahri'nin yanitini beklemeyen iki kucuk is (Guven onayi, 12 Ara): bulgu 212 ve bulgu 214.

GUVENLIK 11 - sohbet acma kurali, profesyonel tarafi (`20261212090000_guvenlik_11_sohbet_acma_kurali.sql`):
- Eski "Professionals create conversations as professional" ekleme politikasinin kosulu yalniz
  `professional_id = auth.uid()` idi: profesyonel / ajans kimligini bildigi herhangi bir kullaniciyla sohbet satiri
  acabiliyordu (bulgu 212). Satir baska kurallarda "iliski" sayildigi icin (Guvenlik 04, Guvenlik 10) tek tarafli
  iliski kurmanin yoluydu; Duzeltme 33 kendi tarafini mesaj sartiyla kapatmisti.
- Yeni politika `conversations_insert_teklif_topla_alicisi`: ayni iki kosul + `fn_guv11_teklif_topla_alicisi(customer_id)`.
  Fonksiyon (SECURITY DEFINER, yalniz uyeler): cagiran, o musterinin ACIK (`active`) teklif topla talebinin henuz
  yanitlamamis (`sent` / `viewed`) alicisi mi? `submitOffer`in aradigi durumla ayni; uygulama bu yolu baska yerde
  kullanmiyor (tarama: `conversations` eklemesi uc yerde; ikisi musteri tarafi).
- Musteri tarafi (`conversations_insert_customer`) DEGISMEDI. Musterinin yayinda olmayan saglayiciya sohbet acabilmesi
  bilinen kabul olarak duruyor (Bolum 3 "Kalan / bilinen" 1).
- "Ajansim uzerinden" yonlendirmede alici satiri ajansindir; ajans sohbeti acar (testte var).

DUZELTME 42 - mekan "Belirtilmedi" (`20261212091000_duzeltme_42_mekan_belirtilmedi.sql`):
- `events.venue_status` NOT NULL DEFAULT 'searching' idi ve `create_event_from_spec` bos degeri 'searching'e
  ceviriyordu; sihirbazda mekan bos birakilan etkinlik sayfada "Mekan araniyor" gorunuyordu (bulgu 214).
- Sutun bos kalabilir, varsayilan kalkti: NULL = belirtilmedi. Etkinlik sayfasi NULL icin zaten "Belirtilmedi"
  yaziyor. Fonksiyonda TEK satir degisti (govde FAZ 4c dosyasindan kopyalandi).
- GERI DOLDURMA (uretim verisine dokunur; Guven'e soruldu): surumunde (`event_spec_versions.spec_jsonb`) mekan durumu
  olmayan ve 'searching' yazilmis etkinlikler NULL'a cekilir. Kullanicinin sectigi "Mekan araniyor" (surumde yazili)
  ve surumu olmayan etkinlikler DEGISMEZ. `updated_at` oynamaz (tetikleyici goc icinde kapatilip acilir).

YEREL TESTLER (harness; oncesi `/tmp/kashe_h31_t5e_onceki.dump`):
- `asama44` (yapi) K1 - K8 ESIT; goc oncesi durumda 5 FARKLI (kontrol calisiyor).
- `asama44b` (davranis) 23 / 23, kalinti yok. Zayiflatilmis kopyalar: eski politika geri konunca 17 / 23, onay
  fonksiyonu eski haline donunce 21 / 23.
- Geri doldurma ayri kopyada alti kurguyla sinandi: surumde yok -> NULL; surumde bos metin -> NULL; surumde
  `searching` / `confirmed` -> ayni; surumsuz -> ayni; surumde yok ama `not_needed` -> ayni; hepsinde `updated_at`
  ayni; goc ikinci kez calisinca 0 satir.
- `asama41b` GUNCELLENDI: T6 ve T23'te sohbet satirini profesyonel kendi kimligiyle aciyordu, yeni kuralla acamaz;
  satir artik ustun kullaniciyla eklenir (kural yine sinanir: satir tek basina iliski sayilmaz). 30 / 30.
- Gerileme: `asama4` 44; `30b` 10, `31b` 33, `32b` 9, `34b` 14, `35b` 13, `36b` 14, `37b` 23, `38b` 31, `39b` 25,
  `40b` 34, `42b` 34, `43b` 16; yapi kontrolleri 31, 38, 39, 40, 41, 42, 43 ESIT.
ONIZLEMEDE BAKILACAK (uygulama kodu degismedi; Sahne adresi de olur): sihirbazda mekan bos -> sayfada "Belirtilmedi";
teklif topla yanitinda yeni sohbet aciliyor; musteri "Teklif Al" ile sohbet aciyor.

### Guvenlik 11 + Duzeltme 42 - Sahne, onizleme ve uretim (12 Ara; main = sahne = ecb2544) - TAMAM

SAHNE VERITABANI (goc sonrasi): `asama44` K1 - K8 ESIT; `asama44b` 23 / 23, kalinti yok. Geri doldurma 15 etkinligi
"belirtilmedi" yapti (K9 = 15); kullanicinin sectigi 2 "mekan araniyor" ve surumu olmayan 28 etkinlik degismedi.

ONIZLEME (`tur5-e`, Sahne verisi):
- Eski deneme etkinligi (`b30240f0`, 11 Ara'da mekan bos birakilarak acilmis, "Mekan araniyor" gosteriyordu) artik
  "Mekan: Belirtilmedi".
- Sihirbazla mekan bos birakilarak yeni etkinlik ("Tur 5-e denemesi (silinecek)", `f47fea5c`): sayfada "Belirtilmedi";
  sonra iptal edildi.
- Profesyonel tarafi: Enes Ozdemir, Kaan Erol'un acik teklif topla talebine teklif verdi; yeni sohbet acildi
  (`d4f010b1`: 2 mesaj, 1 teklif, alici satiri `quoted`).
- Musteri tarafi: Kaan Erol, sohbeti olmayan Can Aydin'a "Teklif Al" ile yazdi; sohbet acildi (`bef39fea`).
- Arayuzde DENENEMEYEN: profesyonelin talep olmadan sohbet acamamasi (boyle bir dugme yok); `asama44b` T2, T5 - T9
  kanitliyor. Kurum uyesinin kurum adina sohbet acmasi bu turda arayuzde denenmedi (politikasi degismedi, K3).

URETIM (12 Ara): iki goc uygulandi; korumali tek SELECT ile `asama44` K1 - K8 ESIT. Geri doldurma 4 etkinligi
"belirtilmedi" yapti (K9 = 4); 1 "mekan araniyor" (kullanici secimi) degismedi; surumsuz etkinlik yok (K11 = 0).
kashe.net (girissiz): ana sayfa, Kesfet, sihirbaz ve Teklif Topla 200. URETIMDE DAVRANIS DENENMEDI (kural).
Sahne'de kalan deneme verisi: iptal edilmis `f47fea5c` etkinligi, `bef39fea` ve `d4f010b1` sohbetleri (Kaan Erol).

### Test rehberi 4.5 (12 Ara) - Fahri'ye gidecek surum

`docs/sahne/test-rehberi/` (kaynak `test-rehberi.html`, PDF 57 sayfa; 4.4: 51). Degisenler:
- "Bu surumde ne degisti" tablosu Tur 5'e gore yeniden yazildi (12 satir: Paket 37, 38, 33, 34-H, 40-A, 40-B, 39,
  Duzeltme 42, 36, 215, yasal metinler, gorunmeyen guvenlik isleri). 4.4 tablosu kalkti (yenilikleri hikayelerde).
- YENI bolum "Tur 5 kisa turu": 11 adim, rehber hesaplariyla (Irem, Mavi Sahne, Burcu Ates, yonetici); 8 yeni ekran
  goruntusu (`shots/33` - `40`; Sahne adresinden, Kaan Erol / Lumen / Can Aydin / yonetici hesaplariyla, yalniz
  goruntuleme).
- Hikayelerde: "Yeni etkinlik" -> "Etkinligini planla" (Hikaye 2 menu ve gezinti, Hikaye 3 adim 8); ajans adina
  kurulan etkinlikte "Kiminle" sorulmaz notu; Hikaye 1 adim 5'te iptal gecmisi; Hikaye 4'te ON DEGERLENDIRME NOTU ve
  onaylanacak profil MELIH ARSLAN (Melih Basak Sahne'de zaten onayli); Bolum 5 adim 1'de guven kartlari.
- Bolum 3 "Onceki turlarindan kalanlar": Hikaye 4 notu + bizim Tur 5 denemelerimiz ("(silinecek)" etkinlikler, Kaan
  Erol sohbetleri, sikayet kuyrugundaki uc "Tur 5-c denemesi" kaydi).
- Bolum 12: siradakiler Sorular 5, 12 - 15; "Bilerek boyle"ye uc madde (tarama engellemez, rezervasyonlu sohbette
  iletisim ifadesi isaretlenmez, not karar degil). Bolum 13: sari satirlar 5 ve 12 - 15. Ek A'ya yasal sayfalar, Ek
  B'ye uc terim.
PDF Playwright Chromium ile uretildi (A4, `preferCSSPageSize`); tum gorseller yuklendi.

### Duzeltme 41 + duvar (19 Ara; dal `tur5-f`, GOC VAR; KODLANDI - onizleme ve uretim BEKLIYOR)

Paket basinda tablo yeniden okundu (19 Ara): "Sorular" 12 = B, 13 = A, 14 = A, 15 = A; 5 hala bos. Bulgu sekmesinde
iki yeni not (65 - 66. satirlar, Fahri "Durum" sutununa yazmis): teklif isterken iletisim yolu secimi (gigbi ornegi)
ve kurumsal hesapta kisi adinin "Ad S." gosterimi. Ikisi de karar istiyor -> Sorular 16 ve 17.

ALTYAPI (bulgu 225): paket basinda iki Supabase projesi de duraklatilmis bulundu; panelde odenmemis fatura uyarisi
var. kashe.net veri gosteremiyor. Fatura ve "Resume project" Guven'de; biz dugmeye basmadik. Bu yuzden bu paketin
tamami YEREL harness, tsc ve eslint ile dogrulandi; Sahne'ye goc, onizleme turu ve uretim projeler acilinca.

#### Ilanlar kapanir (Sorular 12 = B)

Goc: `supabase/migrations/20261219100000_duzeltme_41_ilanlar_kapanir_herkese_gonder.sql`.

1. HABER: acik ilani (yayinda / onay bekleyen / revizyonda) olan her sahibe ve bu ilanlarda yanit bekleyen basvurusu
   olan her profesyonele kisi basina BIR uygulama ici bildirim (tur `message`, baglanti `/ilanlar`). E-posta kuyruguna
   girmez (kuyruk yalniz rfp / proposal / task / crm turlerini tarar). Basvuru sahiplerine haber Fahri'nin yanitinda
   yok; yanit bekleyen kisi sessizce bosta kalmasin diye eklendi.
2. Acik ilanlar `closed` olur. Dolu / iptal / reddedilmis / taslak ilanlara ve basvuru satirlarina dokunulmaz.
3. Yanit bekleyen ilan davetleri `cancelled` olur.
4. KAPI `fn_duz41_ilanlar_kapali` (uc tetikleyici): oturumlu hic kimse (yonetici dahil) yeni ilan, basvuru ya da ilan
   daveti ekleyemez; ilan yeniden yayina / onaya alinamaz. Oturumsuz baglam (goc, servis) serbest. Iptal, taslaga
   geri alma, metin duzeltme, basvuruyu geri cekme eskisi gibi.
5. Tablolar ve gecmis veri DURUR (hicbir satir silinmedi); eski basvurudan dogan sohbetler Mesajlar'da.
6. GORUNURLUK (bulgu 221): `fn_guv04_profil_gorunur` icindeki "ilan sahibi herkese acik" kurali kalkti.

Uygulama:

- `/ilanlar` artik kapanis notu sayfasi (ziyaretciye gore: satici -> Islerim, alici / girissiz -> Teklif Topla).
  `/ilanlar/...`, `/ilanlarim`, `/basvurularim` oraya, `/admin/ilanlar` `/admin`'e yonlenir (`next.config.ts`, 307).
  Eski sayfa dosyalari tek satirlik yonlendirmeye indi: modulun bilesen ve eylemleri derlemeye girmez.
- Menuler: ust bar ve mobil menu ("Ilanlar"), panel menusu ("Ilanlar", "Ilanlarim" x2, "Basvurularim"), alt bilgi,
  yonetim menusu ("Ilanlar"), site haritasi.
- Sayfalar: profil merkezi ("Acik ilan" kutusu -> "Acik talep"; "Ilanlarim" ve "Basvurularim" kartlari, premium
  istatistiginde "Yaptigin basvuru" kalkti), kamu profili ("Ilanima davet et" iki yerde), etkinlik sayfasi ("Ilan ac"
  baglantisi ve bagli ilan satirlari), Davetlerim (ilan davetleri), kategori sayfasi ve kurumsal panel ("Ilan ac" /
  "Ilan yayinla" -> Teklif Topla), Islerim bos durumu, profil duzenle ("Ilanlarima kimler basvursun"), yonetim
  istatistikleri ("Bekleyen ilanlar" kutusu).
- Metinler: ana sayfa kurumsal bolumu ("Sirket adiyla talep."), alt cagri, uye ol (kurumsal), hakkimizda, kategori
  tanitimi (ajanslar), hos geldin e-postasi (kurumsal: "Teklif topla"), askiya alma notu, Teklif Topla girisi.
- Fiyatlandirma: "Ilan one cikarma" bolumu ve Plus'taki "Daha fazla ilan basvurusu" kalkti (Sorular 18).
- DOKUNULMADI: KVKK / gizlilik / kullanim kosullari metinleri ("ilan" gecen cumleler gecmis veriyi ve ileriye donuk
  ucretlendirmeyi anlatiyor; hukukcu okumasina birakildi).
- Olu kod (bulgu 226): modulun bilesen / eylem dosyalari 25 Ara'da ayni dalda silindi (asagida "Olu kod temizligi").

#### Teklif Topla "Herkese gonder" (Sorular 13 = A, 14 = A)

- Formda dorduncu secenek: "Herkese gonder" (5 / 10 / 20 duruyor, varsayilan 10). Rolu (kategori) VE sehri tutan,
  onayli ve yayinda herkese gider; tek talep en cok 50 alici. Sehir secilmeden gonderilemez (form ve sunucu).
  50'den kalabalik havuzda bugunku kotali secim 50 kisi secer (premium %30, kalite %40, yeni %20, rotasyon %10).
- Bireysel ve kurumsal hesap icin AYNI (kurum adina acilan talep de ayni formu kullanir).
- Sunucu artik alici sayisini dogruluyor: yalniz 5 / 10 / 20 ya da "herkese" (bulgu 220).
- Veritabani: `fn_duz41_alici_ust_siniri` bir talebe 51. alici satirini reddeder (talep basina kilit).

#### Duvar (Sorular 15 = A)

`duvar-35` dali (32 gorsel, 23 kategori) `tur5-f` ile birlesir. `hero-3d.tsx` ve `public/images/hero` `86140c6`'dan
beri main'de degismedi; birlesme cakismasiz.

#### Dogrulama (yerel)

- `asama45` K1 - K10 ESIT (goc oncesi 6 FARKLI). `asama45b` 29 / 29, kalinti yok.
- Mutasyon: kapi tetikleyicileri kapali -> 13 / 24; ust sinir kapali -> 20 / 24; eski gorunurluk fonksiyonu -> 27 / 29.
- Goc verisi (kopya veritabani, alti durumda ilan + bekleyen davet): 19 bildirim (7 sahip + 12 basvuru sahibi),
  yalniz acik 8 ilan `closed`, basvurular ve `updated_at` degismedi, bekleyen davet iptal; ikinci calistirmada yeni
  bildirim yok. Asil harness: 12 ilan kapandi, 30 bildirim.
- Gerileme: asama4 44; 25b 25, 27b 24, 29b 32, 30b 10, 31b 33, 32b 9, 34b 14, 35b 13, 36b 14, 37b 23, 38b 31,
  39b 25, 40b 34, 41b 30, 42b 34, 43b 16, 44b 23 - hepsi goc oncesiyle AYNI. BEKLENEN iki degisiklik:
  `asama26b` 26 -> 12 (ilan akisi artik kapali; dosyanin basina not dustu) ve `asama28b` T7 ("girissiz ilan sahibi":
  beklenti GORUNMEZ olarak guncellendi, 32 / 32).
- tsc temiz; eslint degisen 40 dosyada 0 hata (tek uyari eski: `istatistikler` icinde kullanilmayan `flat`).
- Yerelde DENENEMEYEN: ekranlar (kapanis notu, form, menuler) - onizleme turunda bakilacak.

#### Fahri'ye yeni sorular (tabloya YAZILDI, 19 Ara)

"Sorular" sekmesinde 12 - 15'in sarisi kaldirildi; 17 - 19. satirlara 16 - 18. sorular eklendi (sari), aciklama notu
20. satira indi. Bulgu sekmesinde 65 - 66. satirlara numara, L sutununa "Sorular 16 / 17" notu, sari dolgu.

16. Teklif isterken iletisim yolu (gigbi ornegi): (A) eklemeyelim; (B) yalniz tercih notu, numara yine rezervasyonda;
    (C) musteri secerse numarasi alicilara acilsin. Onerimiz A; istersen B.
17. Kurumsal hesapta kisi adi: (A) sirket adi aynen, sirket adina yazan kisi "Ad S."; (B) kisi adi hic gorunmesin;
    (C) bugunku gibi. Ek: bireysel musteri de ayni kurala girsin mi? Onerimiz A + evet.
18. Fiyatlandirma, Plus paketi: (A) boyle kalsin; (B) "Teklif taleplerinde oncelik" yazilsin; (C) baska. Onerimiz B.

### Duzeltme 43 + 44 + 45 (22 Ara; dal `tur5-f`, BIR GOC; KODLANDI - onizleme ve uretim BEKLIYOR)

Paket basinda tablo yeniden okundu (22 Ara): "Sorular" 16 = B, 17 = "A Evet", 18 = B; 5 hala bos. Supabase projeleri
hala duraklatilmis (bulgu 225); Guven: "canliya almadan islerimize devam edelim". Uc paket ayni dala (`tur5-f`)
eklendi: Duzeltme 41 ile birlikte TEK onizleme turu, TEK uretim.

#### Duzeltme 43 - gorusme tercihi (Sorular 16 = B)

- Teklif Topla formunda (son tarih seceneklerinden sonra) ve profildeki "Teklif Al" penceresinde ("Mesajin"dan once)
  yeni secim: "Nasil gorusmek istersin?" - Kashe mesajlari (varsayilan) / Telefon / WhatsApp. Ortak bilesen:
  `app/components/brief/gorusme-tercihi.tsx`.
- YALNIZ TERCIH: numara acmaz. Telefon ve e-posta eskisi gibi onayli rezervasyonla iki tarafa acilir
  (`get_contact_info`); mesajlardaki iletisim bilgisi taramasi (40-A) aynen surer. Secimin altinda bunu soyleyen not var.
- Istemci KOD gonderir (`telefon` / `whatsapp`); brief'e yazilan metin sunucuda sabit haritadan uretilir
  (`briefVeriTemizle`, anahtar `gorusme_tercihi`). Varsayilan hic yazilmaz; taninmayan deger (serbest metin, numara)
  duser - bu alan uzerinden numara tasinamaz.
- Teklif veren uc yerde gorur ("Gorusme tercihi" satiri, `BRIEF_OZEL_ETIKETLER`): sohbet seridi, gelen talepler,
  talep detayi. Brief mesaj govdesi degildir; 40-A taramasi (yalniz `messages.body`) bu satiri isaretlemez.
- Goc YOK.

#### Duzeltme 44 - musteri ve kurumsal yetkili adi "Ad S." (Sorular 17 = "A Evet")

Kural (`app/lib/kamu-adi.ts`, TEK KAYNAK):

- Sirket / ajans UNVANI aynen. Kisi adi profesyonelde (05-E'den beri), bireysel musteride ve kurumsal hesapta sirket
  adina yazan kiside "Ad S." (ilk kelime + son kelimenin ilk harfi).
- TAM AD: kisinin kendisi, yonetici, onayli ya da tamamlanmis rezervasyonu olan karsi taraf.
- Yeni yardimcilar: `tarafAdi` (unvan ya da kisi kurali), `bildirimAdi` (bildirim metni: her zaman kisa),
  `tamAdAcanDurum`, `tamAdliKarsiTaraflar` (ziyaretcinin gorebildigi onayli / tamamlanmis rezervasyonlardan kume).

Ekranlar: gelen talepler, Islerim, Tekliflerim, Takvimim, Kazanclarim, Odemelerim, Rezervasyonlarim ve rezervasyon
sayfasi, mesaj listesi ve sohbet (balonlardaki gonderen adi dahil), teklif ozeti belgesi, profildeki yorumlar (yorum
yazanin adi; tam ad profil sahibine, yazana ve yoneticiye).

Bildirimler (bulgu 227): anlik bildirim metinleri (`app/mesajlar/actions.ts`, `quote-actions.ts`), "yeni mesaj"
e-postasi (`supabase/functions/send-message-notification`, `getPublicName`) ve veritabaninda uretilen uc bildirim.
Goc: `supabase/migrations/20261222100000_duzeltme_44_musteri_adi_kisa.sql` - `fn_duz44_kamu_adi`,
`fn_duz44_taraf_adi` (IMMUTABLE; EXECUTE yalniz authenticated) ve `on_quote_responded_notify_professional`,
`on_quote_insert_notify_customer`, `proposal_link_conversation` (yalniz ad ifadesi degisti). Veri DEGISMEZ; eski
bildirim satirlari oldugu gibi kalir.

Bilerek disarida (bulgu 229): ajans hesabinin kisi adi, rezervasyon sonrasi e-postalar, `fn_assignee_added_message`,
`rfp_award.approved_by_name`. Bilinen sinir (bulgu 228): kural ekran ve bildirim duzeyinde; `full_name` API'den okunur.

#### Duzeltme 45 - Plus paketi (Sorular 18 = B)

`/fiyatlandirma`: Plus maddeleri "Premium'un tum ozellikleri", "Teklif taleplerinde oncelik", "Kategori vitrini".
Dayanak: Teklif Topla'nin kotali seciminde Plus, Premium'dan once secilir.

#### Dogrulama (yerel)

- `asama46` K1 - K8 ESIT (goc oncesi 6 FARKLI). `asama46b` 22 / 22, kalinti yok. Mutasyon (uc fonksiyonun eski hali):
  10 / 22.
- Gerileme: Duzeltme 41 sonrasi taban ile AYNI. Tek beklenen degisiklik `asama38b` T7 (alici adi beklentisi artik
  `fn_duz44_kamu_adi` ile hesaplanir; 31 / 31). asama4 44.
- Ad kurali node ile denendi (`kamuAdi`, `gosterilecekAd`, `tarafAdi`, `bildirimAdi`, `tamAdAcanDurum`): bes rol,
  unvanli / unvansiz, bos ad, tek kelime, Turkce buyuk harf ("isik" -> "I.", "Ince" -> "I." noktali). Gorusme tercihi
  `briefVeriTemizle` ile denendi: kod -> metin, varsayilan yazilmaz, serbest metin ve sayi duser.
- `tarafAdi` / `bildirimAdi` cagrilan her sorguda `role` secili (rol bilinmezse ad kisaltilmaz; elle tarandi).
- tsc temiz; eslint degisen 20 dosyada 0 hata (6 uyari eski: kullanilmayan iceri aktarmalar).
- Yerelde DENENEMEYEN: ekranlar (oturumlu tur) ve e-posta fonksiyonu - Supabase acilinca.

#### Canliya alma sirasi (Supabase projeleri acilinca; 41 + 43 + 44 + 45 + Guvenlik 12 birlikte)

1. Sahne: `npx supabase@3 db push --remote` (uc goc: 20261219100000, 20261222100000, 20261225100000). Sahne'de
   `asama45`, `asama45b`, `asama46`, `asama46b`, `asama47`, `asama47b`; ayrica `asama4` (44 bekleniyor).
2. Onizleme turu (`tur5-f`, oturumlu): Teklif Topla ("Herkese gonder", gorusme tercihi), "Teklif Al" penceresi,
   panel menuleri, profil merkezi, Davetlerim, etkinlik sayfasi, yonetim menusu; gelen talepler / Islerim / mesajlar /
   rezervasyon ekranlarinda musteri adi "Ad S.", rezervasyonlu iste tam ad; profil yorumlarinda yazan adi.
   Guvenlik 12 icin ESKISI GIBI calismasi gerekenler: "Teklif Al" ile sohbet acma, Teklif Topla gonderimi (5 ve
   "Herkese"), Adaylar'dan ve havuzdan ekibe uye ekleme, kurumun RFP daveti, profilde ek hizmetler.
3. Uretim: once salt okunur ilan sayimi; `git merge`, uretime goc, `main` ve `sahne` itmesi, Sahne'ye yeniden
   baglanma; `send-message-notification` fonksiyonunun yeniden dagitimi (Guven).
4. Sonra: tabloda "Yapildi" notlari, test rehberi 4.6.

### Guvenlik 12 - hedef kontrolu (25 Ara; dal `tur5-f`, BIR GOC, uygulama kodu DEGISMEDI; KODLANDI - onizleme ve uretim BEKLIYOR)

Supabase hala kapali (bulgu 225); Guven: "push tamam, supabase henuz acilmadi". `tur5-f` onizlemesi (kayit 510fd6e)
girissiz bakildi: derleme ayakta, Fiyatlandirma'da Plus uc madde, `/ilanlar` kapanis notu; Teklif Topla'nin istemci
paketinde gorusme tercihi ve "Herkese gonder" metinleri var. Oturumlu ekranlar yine bekliyor.

Veritabani acilmadan yapilabilen is olarak Guvenlik 10'un "Kalan / bilinen" 1 ve 3. maddeleri ile bulgu 220'nin kalani
secildi. Duzeltme 44 (ad kisaltma) ve 41 ("Herkese gonder") bu ikisini daha onemli hale getirdi: ad ekranda kisalirken,
kimligi bilen biri tek ekleme istegiyle profil satirini okuyabiliyordu.

#### Sorun (bulgu 230 - 233)

Okuma kurallari (Guvenlik 04 / 10) "iliski" uzerine kurulu. Iliski satirlarinin dordunu tek taraf yaziyor ve yazarken
HEDEF dogrulanmiyordu:

- `conversations` (musteri tarafi): hedef herhangi bir kimlik olabiliyordu (yayinda olmayan saglayici, musteri,
  kurum). Satir yazilinca hedefin profili yazana gorunuyor, hedefe mesaj atilabiliyordu.
- `quote_request_recipients`: talep sahibi herhangi bir kimligi alici yazabiliyordu; alici satiri gorunurluk ve
  "yeni teklif talebi" bildirimi doguruyor (Duzeltme 41 yalniz sayiyi sinirlamisti).
- `crew_members`: ekibi yoneten (bireysel etkinlik sahibi dahil) herhangi bir saglayiciyi yazabiliyordu.
- `rfp_invite`: kurum, yayinda olmayan ajansi kimligiyle davet edebiliyordu.
- Okuma: `service_addons` herkese acik (yayinda olmayan profilin ek hizmetleri), `agency_members` (eski tablo)
  herkese acik.

Kimlikler listelenemedigi icin yol kimligi BILEN biri icindi. Yerelde kanit (goc oncesi, `asama47b`): 50 testin 24'u
kaldi; musteri yayinda olmayan profesyonelin saglayici ve profil satirini okudu, hedefe bildirim yazildi.

#### Kural ve goc

Tek cumle: iliski kuran satir yalniz ZATEN ulasilabilen hedefe yazilir - hedef yayinda ya da yazanla onceden iliskili
(`fn_guv10_saglayici_iliskili`). Sohbet ve alici icin hedef ayrica profesyonel / ajans olmali.

Goc: `supabase/migrations/20261225100000_guvenlik_12_hedef_kontrolu.sql`.

1. `fn_guv12_saglayici_ulasilir(hedef)`, `fn_guv12_ekip_uyesi_uygun(havuz_kaydi, saglayici)` (definer, STABLE, yalniz
   uyeler cagirir).
2. Uc ekleme politikasi `ALTER POLICY` ile ayni kosullarina bu denetimi ekler (ad ve roller ayni):
   `conversations_insert_customer`, "Customers add recipients to own requests", `crew_members_insert`.
3. `rfp_invite`: yayinda olmayan, iliskisiz saglayici "saglayici yok" (tur kontrolunden once; turu de sizmaz).
4. `service_addons`: `services` ile ayni okuma kurali (sahibi; yayindaki profilin etkin satirlari; yonetici).
5. `agency_members`: "herkese acik" politika kalkti (uygulama bu tabloyu okumuyor; veritabaninda bagimlisi yok).

Uygulama akislari kuralin icinde (kod okunarak dogrulandi): `startConversation` rol ve yayin kosulunu zaten ariyor;
Teklif Topla alicilari `v_providers_public`tan (onayli + yayinda) seciliyor; "ajansim uzerinden" yonlendirmesi yalniz
yayindaki ajansi donduruyor (`organization_team_public`); ekip ekranlari adaylari, havuzu ve ajansin kendi uyelerini
kullaniyor; RFP ajans listesi `v_providers_public`. Bu uc tabloya yazan baska veritabani fonksiyonu yok. Kural yalniz
YENI yazimlara uygulanir; gecmis veri degismez.

#### Dogrulama (yerel)

- `asama47` K1 - K10 ESIT (goc oncesi 9 FARKLI). `asama47b` 50 / 50, kalinti yok; goc oncesi 26 / 50.
- Mutasyon (10 deneme, hepsi yakalandi): sohbet politikasi eski -> 43 / 50; alici politikasi eski -> 43; ekip
  politikasi eski -> 47; `rfp_invite` eski -> 46; ek hizmet herkese acik -> 48; eski uyelik herkese acik -> 49; hedef
  fonksiyonu rol aramaz -> 47; iliskiye bakmaz -> 48; ekip fonksiyonu hep dogru -> 47; yalniz yayina bakar -> 48.
- Gerileme: 34 dosya goc oncesiyle AYNI. Iki eski testin KURGUSU yeni kurala uyduruldu (beklentiler ayni): `asama4`
  T24 (testin kurdugu ikinci ajans davetten once yayina alinir; 44 / 44) ve `asama45b` (ust sinir testleri alicilari
  yayindaki profesyonellerden secer; 29 / 29). `asama45`, `asama46`, `asama46b` degismedi.
- Yerelde DENENEMEYEN: ekranlar (oturumlu tur). `asama47` K11 - K14 uretimde gecmis satirlari sayar (bilgi).

#### Kalan / bilinen

- Kurulus daveti e-postayla yapilir; davet edilenin profili davet eden kurulusa gorunur (tasarim; bulgu 234).
- Havuz kaydina `talent_id` dogrudan yazilabilir; yetenek kimligi yalniz gorunen saglayicidan okunabildigi icin
  yayinda olmayan hesaba bu yoldan ulasilamaz (bulgu 234, dusuk).
- Gunluk teklif talebi siniri yok (bulgu 220'nin kalani; urun karari ister).
- Sutun yetkileri (`is_admin`, `premium_until`, `last_seen_at`, `full_name`) ayri paket (bulgu 228).

### Olu kod temizligi - ilan modulu (25 Ara; dal `tur5-f`, yalniz dosya silme; onizleme ve uretim BEKLIYOR)

Guven: "push tamam devam edebiliriz" (kayit 35f3e1e); Supabase hala kapali. Bulgu 226 "uretimden sonra" diye
ertelenmisti; uretim beklemede oldugu icin one alindi: tek onizleme turu son halini denesin.

- Yontem: Next.js giris noktalarindan (116 sayfa / duzen / rota dosyasi, `proxy.ts`, `next.config.ts`) baslayan iceri
  aktarma grafi (TypeScript cozumleyicisiyle; dinamik `import()` dahil). `app/` altindaki 524 dosyanin 28'i hicbir
  giris noktasindan erisilmiyor.
- Silinen: ilan modulune ait 20 dosya, 8.352 satir (liste: `docs/sahne/tur-5-olu-kod.txt`). Ilan listesi ve detayi,
  ilan formu, basvuru penceresi, Ilanlarim / Basvurularim listeleri, yonetici ilan dugmeleri, ilan davetleri, one
  cikarma penceresi, iki eylem dosyasi (`listings-actions`, `invitations-actions`), veri okuma dosyasi ve iki yardimci
  (`promotion`, `pano-hash`).
- DURAN: kapanis notu sayfasi (`/ilanlar`), tek satirlik alti yonlendirme sayfasi, `next.config.ts` yonlendirmeleri,
  veritabani tablolari ve gecmis veri, yonetim istatistiklerindeki ilan kartlari, Sahne ureteci (`scripts/sahne`).
- Dogrulama: depo kopyasinda 20 dosya silinip tip denetimi calistirildi (temiz); tarama yeniden calistirildi
  (erisilemeyen yalniz ilgisiz 8 dosya kaldi - bulgu 235). `app/` disinda bu dosyalara basvuran yok (`proxy.ts`,
  `next.config.ts`, `scripts`, `supabase/functions`). Derleme, itmeden sonra onizlemede dogrulanir.
- Silme komutu Guven'de: `git rm --pathspec-from-file=docs/sahne/tur-5-olu-kod.txt`.
