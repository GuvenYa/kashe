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
| 58 | Kerem Oz'un /profil sayfasinda "Admin paneli" baglantisi var; /admin gercek Dashboard'u yukluyor | Kerem Oz ile bakildi: /profil'de admin baglantisi YOK ("Yonetim" profesyonel menusunun bolum basligi). /admin'in bir an gorunmesi ise GERCEK ve daha genis: Bolum 3 | KISMEN -> Guvenlik 05 |
| 59 | `/ajans/ekip` bos perde | Adres yok (404). Gercek adres `/ajans/ekipler` (menude "Ekip yonetimi") | YANLIS ALARM |
| 60 | `/ajans/kazanc` bos perde | Adres yok (404). Menudeki "Kazanclar" `/kazanclarim` adresine gider | YANLIS ALARM |

Yanlis alarmlarin ortak nedeni: arac menu maddesine tiklamak yerine baslik adindan adres uydurmus
(`yetenek-havuzu`, `ekip`, `kazanc`) ve 404 sayfasini ("Bu perde hic acilmamis.") bos ekran sanmis.

Fahri'ye oneri (tabloya YAZILMADI; Guven iletecek): arac satirlari icin (1) "Durum" sutunu bos kalsin, (2) ekran goruntuleri
Drive'a yuklenip baglantisi yazilsin, (3) arac adres yazmasin, menuden tiklasin, (4) satirda "arac" notu olsun.

## 3. Guvenlik 05 - /admin sayfalari yonetici olmayana icerik gonderiyordu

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

### Guvenlik 05-B (ACIK, ayri paket): `profiles` okuma kurallari

Sayfa kapaninca ayni liste genel (anon) anahtarla REST uzerinden hala okunabilir, cunku kok neden veritabaninda:

- `profiles_okuma_guv04`: rolu profesyonel / ajans olan HER satir herkese acik (yayinda olmayan, onay bekleyen,
  askidaki dahil).
- `profiles_read_published`: `is_published = true` olan her satir (rol ne olursa olsun) herkese acik.
- anon ve authenticated sutun yetkisinde `is_admin`, `suspended_at`, `approval_status`, `premium_tier`,
  `premium_until` var.

Yapilacak (goc + harness davranis testi + asama4 gerilemesi; uygulama taramasi gerekir):

1. `is_admin`, `suspended_at`, `approval_status`, `premium_until` sutunlarini anon'dan (mumkunse authenticated'dan da)
   geri al; uygulamanin bu sutunlari baskasinin satirinda okudugu yerleri RPC'ye / kendi satirina cevir.
2. Yayinda olmayan profesyonel / ajans satirini yalniz sahibi, yonetici ve iliskili taraf (sohbet, rezervasyon,
   ekip, teklif) gorsun: `profiles_okuma_guv04` ilk dalina `is_published` kosulu + `fn_guv04_profil_gorunur`
   genisletmesi.
3. Musteri satirlarinda `is_published` neden `true` (Sahne'de 26 musteri girissiz gorunuyor; uretimde 1): kayit
   akisi mi, eski veri mi? Salt okunur sorguyla bakilacak.

Not: 11 Ara'da Supabase panel oturumu kapaliydi; Sahne / uretim veritabani sorgusu yapilmadi (politikalar yerel
harness'ten okundu, goc zinciri ayni). 05-B'ye baslarken panelde oturum acilmasi gerekiyor.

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
| 1 | Guvenlik 05 + Duzeltme 36 | /admin kapisi; ana sayfa guven kartlari | Yok. YAZILDI, onizleme bekliyor |
| 2 | Guvenlik 05-B | `profiles` okuma kurallari (goc) | Supabase paneli oturumu |
| 3 | 33 | Iptal gecmisi rozeti + KVKK cumlesi | Yok (Sorular 9 = A) |
| 4 | 34-H | Ajans teklifinde rehberden secilen aliciyi degistirme | Yok (Sorular 11 = B) |
| 5 | 35 | Duvar: 24 gorsel, kategori basina bir, tekrar yok; onay sayfasi | Yok (Sorular 10) |
| 6 | 39 | Tek ad: "Etkinligini planla" / "Kashe AI" | Yok |
| 7 | 37 | Kashe AI basinda "Kiminle calismak istersin?" | Yok |
| 8 | 38 | Ajans profilinde etkinlik turleri (+ arama ve eslestirmede kullanim) | Yok |
| 9 | 40 | Mesaj sikayet dugmesi, otomatik tarama, profil on degerlendirme notu | Yok (metin taslagi hazir) |
| 10 | 41 | Ilanlar kalkar; Teklif Topla "herkese gonder" | Sorular 12 - 14 |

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
