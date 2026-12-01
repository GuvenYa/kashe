# Duzeltme 34 - yonetici paneli ve profil yayini (Fahri satir 48 - 54)

Hazirlayan: Guven + Claude, 29 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, dorduncu paket). Goc (migration) YOK.

Durum: URETIMDE (29 Kas; main = sahne = 86943a4). Onizleme turu `duzeltme-34` @ 6394bfc; ikinci commit (onizlemede
sekme basligi, bir not metni) uretim sonrasi Sahne adresinde goruldu. 34-G (rehber 4.0) YAPILDI (1 Ara). Acik kalan:
34-D (goc turu).

Bu dalda: 34-A, 34-B, 34-C, 34-E, 34-F. Bu dalda OLMAYANLAR: 34-D (goc gerektiriyor, asagida) ve 34-G (test rehberi
4.0; yeni ekranlar uretime ciktiktan sonra, ekran goruntuleriyle).

## 34-A Profiller ve Kullanicilar: kapsam ve sekmeler (bulgu 175; Fahri satir 52)

Fahri'nin gordugu: Profiller'de "Tumu" sayisi Kullanicilar sayfasiyla tutmuyor; "Onayli" ve "Askida" bolumleri yok.

Neden tutmuyordu: iki sayfanin kapsami farkli. Kullanicilar TUM hesaplari listeler; Profiller yalniz hizmet veren ve
kurum hesaplarini (profesyonel, ajans, isletme). Sayfalarda bu yazmiyordu.

YAPILDI:
- `app/admin/profiller/page.tsx`: iki yeni sekme: "Onayli" (`approval_status = approved`) ve "Askida" (`suspended_at`
  dolu). Askida bir onay durumu degil ayri bir bayrak; askidaki hesap onay durumuna gore diger sekmelerde de sayilir
  (sayfada yaziyor) ve her kartta "Askida" isareti cikar. Baslik altinda kapsam notu + Kullanicilar baglantisi.
  "Tumu"nde dort onay durumunun disinda kalan (henuz onaya gonderilmemis, `draft`) hesap varsa sayisi yazilir (sekme
  sayaclarindan turer).
- `app/admin/kullanicilar/page.tsx`: baslikta gercek sayilar (toplam, musteri, profesyonel, ajans, isletme, yonetici
  yetkili) ve "Profiller bunlardan profesyonel + ajans + isletme = N hesabi gosterir" notu. Yedi kucuk sayim, liste
  sorgusuyla es zamanli. Liste ve suzgecler degismedi.

## 34-B Itirazlar ayri sayfa ve menu (bulgu 176; Fahri satir 53)

YAPILDI:
- `app/admin/itirazlar/` (YENI): `page.tsx` + `itirazlar-ekrani.tsx`. Uc sayac (acik, incelendi, kapatildi), durum
  suzgeci (varsayilan "Acik"), kuyruk tablosu (saglayici, itirazin yapildigi dokumun puani ve guncel puan, itiraz metni,
  not kutusu + "Incelendi" / "Kapat"), "Profili ac" (yeni sekme). Iki dugmenin farki sayfada yaziyor.
- Kod `/admin/zeka` icinden TASINDI; kural degismedi: veri `trust_score_summary()` (en yeni 50 itiraz), karar
  `trust_appeal_review`. Yeni veritabani nesnesi yok.
- `app/admin/layout.tsx`: Yonetim grubunda "Itirazlar" maddesi, acik itiraz sayisi rozetiyle (`trust_appeals` sayimi;
  RLS yoneticiye acik). Karardan sonra rozet yenilenir. `panel-yan-menu.tsx`: `itiraz` ikonu.
- `app/admin/zeka/page.tsx`: kuyruk tablosu ve karar kodu cikarildi; "Acik itiraz" kutusu ve bir baglanti Itirazlar
  sayfasina goturur.

## 34-C Zeka gostergelerine aciklama notlari (bulgu 177; Fahri satir 54)

YAPILDI: `app/admin/zeka/gosterge-notu.tsx` (YENI) + bes blokta not: Gunluk olaylar, Fiyat kiyaslari, Guven puani, Huni,
Adalet. Her not uc satir: "Ne olcer", "Nereden gelir", "Nasil hesaplanir". Metinler hesabin kaynagindan yazildi (goc
basliklari: faz9a olay zinciri, faz9b fiyat kiyaslari, faz9c guven puani). Hesap degisirse notlar da guncellenir.

## 34-D Dashboard donusum oranlari (bulgu 171; Fahri satir 48) - BU DALDA YOK

Fahri'nin istedigi uc oran: 24 saat icinde teklif alan talep, teklif alan talebin anlasmaya donusumu, talebin anlasmaya
donusumu.

Neden ertelendi: yonetici hesabi sohbetleri, teklifleri ve rezervasyonlari RLS geregi DOGRUDAN okuyamaz (yalniz taraf
oldugu satirlar gelir; dashboard'daki rezervasyon sayilari bu yuzden RPC'den okunuyor). Mevcut yonetici RPC'lerinin
hicbiri bu uc orani vermiyor (`admin_stats_quotes` durum sayisi, `admin_booking_summary` rezervasyon ozeti). Oran
uydurulamaz; yeni bir `SECURITY DEFINER` ozet fonksiyonu gerekir = GOC. Goc turuna (Duzeltme 31 ile ayni veritabani
turu) tasindi.

## 34-E Profil sahibi yayinda olmayan profilini onizler; "Tekrar onaya gonder" (bulgu 174; Fahri satir 51)

Fahri'nin gordugu: revizyon notunu duzelttikten sonra "Profilimi goruntule" -> "sayfa bulunamadi"; yayina / onaya
gonderecek dugmeyi bulamadi.

Neden: `/p/[id]` yayinda olmayan profili yonetici disinda herkese 404 veriyordu (sahibine de). Revizyondaki profil
yalniz "Duzenle" formu kaydedilince yeniden incelemeye giriyordu; hizmet, portfoy ya da gorsel duzelten kullanicinin
basacagi dugme yoktu.

YAPILDI:
- `app/p/[id]/page.tsx`: profil sahibi yayinda olmayan profilini acar; ustte "Onizleme - profilin yayinda degil; bu
  sayfayi yalniz sen ve Kashe ekibi gorebilir" bandi ve "Panele don". Baskasi icin kural ayni (404).
- `app/profil/duzenle/actions.ts`: `tekrarOnayaGonder()` - yalniz `revision` durumunda `pending`e ceker. `updateProfile`in
  zaten yaptigi yazimin aynisi; yeni yetki acmaz.
- `app/profil/tekrar-onaya-gonder.tsx` (YENI) + `app/profil/page.tsx`: revizyon bandinda "Tekrar onaya gonder" dugmesi
  ve "Profilimi onizle"; onay bekleyen bandinda "Incelenen profili onizle"; basliktaki baglanti yayinda degilken
  "Profilimi onizle" yazar.

Kapsam disi (yeni bulgu 185): ajans hesabinda `/profil` ajans paneline yonlenir ve ajans panelinde onay durumu bandi
YOK (kodda goruldu, ekranda dogrulanmadi). Ajans kendi profilini `/p/<id>` adresinden artik onizleyebilir, ama
revizyon notunu ve "Tekrar onaya gonder"i panelinde gormez. Karar / ayri is.

## 34-F Yonetici onay listesinde hizli bakis (bulgu 173; Fahri satir 50)

YAPILDI:
- `app/admin/profiller/admin-profil-onizle.tsx` (YENI): "Hizli bakis" (Duzeltme 28-D'deki pencere) + "Yeni sekmede ac".
  Eski "Onizle" ayni sekmede aciyordu. Isletme hesabinin acik profili olmadigi icin onda cizilmez.
- `app/lib/profil-hizli-bakis.ts`: `yayinsizDahil` secenegi. Istemciden gelen bayraga GUVENILMEZ: yoneticilik sunucu
  eyleminde oturumdan dogrulanir; yonetici degilse yalniz yayindaki profil okunur (eski davranis).
- `app/components/profil-hizli-bakis.tsx`: `yonetici` ozelligi; yayinda olmayan profilde "Yayinda degil" isareti.

Satir 50'nin ikinci yarisi (profilleri degerlendiren yapay zeka ajani) KARAR BEKLIYOR (Fahri'ye soru 3).

## 34-G Test rehberi 4.0 (bulgu 172; Fahri satir 49) - YAPILDI (1 Ara)

Not (1 Ara): ayni gun Duzeltme 31 uretime cikinca rehber 4.1 oldu (48 sayfa; `duzeltme-31-plan.md`).

Dosyalar: `docs/sahne/test-rehberi/test-rehberi.html` (Surum 4.0, 1 Aralik 2026), `kashe-sahne-test-rehberi.pdf`
(46 sayfa; onceki 3.3), `shots/` (3 goruntu yenilendi: 04, 05, 10; 6 yeni: 22 - 27). Kod degisikligi YOK.

Icerik:
- "Bu surumde ne degisti" bastan yazildi: ikinci turun 18 bulgusu (14 yapildi, 1 yarim, 3 sirada) ve on satirlik tablo.
- Hikaye 2: sohbetten "Bu talebi Kashe AI'da planla", sihirbaz ozet kutulari, Adaylar (hizli bakis, "Kendi ekibinle
  de yapabilirsin", Ekibinden / Ekipte), yeni Ekip sekmesi (rol seritleri, "Kac kisi?", uc kaynak), etkinlik sayfasinda
  "Teklif" kutusu ve "Etkinligi iptal et".
- Hikaye 4: Perde 1'deki "Bolum 12'ye bak" cumlesi CIKTI (satir 49'un kendisi; "Bu hafta rezervasyon" artik tum
  rezervasyonlardan sayiliyor); Profiller sekmeleri ve kapsam notu, "Hizli bakis", revizyon bandi + "Tekrar onaya
  gonder" + onizleme, Kullanicilar rol sayilari, `/admin/itirazlar`, Zeka notlari.
- Bolum 12: "Karar bekleyenler" yerine "Sirada olanlar ve senden beklediklerimiz" (soru numaralariyla); telefonla
  gorusme karari "Bilerek boyle"ye tasindi; bulgu 185 - 187 "Bilinen kucuk eksikler"e eklendi.
- Bolum 13: sari satir kurali ve Sorular sekmesi (5 - 11); Ek A: `/admin/itirazlar`.

Ekran goruntuleri Sahne adresinden (uretimdeki kodla ayni), 1280 x 900: Lumen (ajans), `sahne+admin` (yalniz
goruntuleme), Gul Sezer (revizyonda). Rehber metni Mavi Sahne ile yurur; Lumen ile cekilen goruntulerin etiketinde
"ornek: Lumen Produksiyon hesabi" yaziyor.

Dogrulama: PDF Chromium ile uretildi (A4), 27 gorselin hepsi yuklendi, 46 sayfa goruntu olarak gozden gecirildi
(tasma, kirik gorsel, yetim kutu yok). GORULMEDI: rehberdeki yeni adimlar Fahri'nin hesaplariyla (Mavi Sahne, Deniz
Avci, Burcu Ates) bastan sona YURUNMEDI; metin kod ve Lumen / Gul Sezer ekranlarindan yazildi. Bolum 10'da
"Fiyat kiyasi nasil olusur?" paragrafinin son dort satiri ayri sayfaya tasiyor (bu surumde dokunulmadi).

## Dogrulama

- `tsc --noEmit` ve `eslint` (degisen ve yeni 15 dosya) temiz.
- Onizleme turu (29 Kas, `duzeltme-34` @ 6394bfc, Sahne verisi). Yonetici ekranlari Sahne'nin tek yonetici hesabiyla
  (`sahne+admin`, Fahri'nin rehber hesabi) yalniz GORUNTULENDI; onay / ret / revizyon ve itiraz karari dugmelerine
  basilmadi.
  - 34-A: sekmeler Onay Bekleyen 8, Revizyonda 3, Reddedilen 2, Onayli 129, Askida 1, Tumu 142 (8 + 3 + 2 + 129 =
    142; taslak yok, not cizilmedi). "Askida": Hakan Guler (Onayli + Yayinda + Askida isaretleri). Kullanicilar:
    171 hesap = musteri 29 + profesyonel 122 + ajans 12 + isletme 8; profesyonel + ajans + isletme = 142 = Profiller
    "Tumu". Isletme kartinda hizli bakis yok.
  - 34-B: menude "Itirazlar" (acik itiraz 0, rozet cizilmedi); sayfa: Acik 0, Incelendi 1, Kapatildi 0; "Incelendi"
    suzgecinde bir satir (itiraz metni, Kashe notu, puan / guncel puan, not kutusu, iki dugme, "Profili ac" yeni
    sekme). Zeka: kuyruk yok; "Acik itiraz" kutusu ve "Itirazlar sayfasina git" baglantisi var.
  - 34-C: bes blokta uc satirlik not; 375 px'te tasma yok. Konsolda hata yok.
  - 34-F: yonetici, revizyondaki (yayinda olmayan) profilde "Hizli bakis" -> pencere acildi ("Yayinda degil" isareti,
    hakkinda, uc hizmet, portfoy); "Yeni sekmede ac" `target=_blank`. Yetki kontrolu: ayni sunucu eylemi ayni
    girdiyle (`yayinsizDahil: true`) yeniden cagrildi - yonetici: veri geldi; girissiz: "Bu profil su an yayinda
    degil."; giris yapmis ama yonetici olmayan hesap: ayni ret.
  - 34-E (Orhan Yalcin, revizyonda, yayinda degil): `/profil` revizyon bandi: not, yeni metin, "Tekrar onaya gonder",
    "Profilimi onizle"; basliktaki baglanti "Profilimi onizle". `/p/<id>` sahibi olarak: onizleme bandi + "Panele
    don", profilin tamami; teklif dugmesi yok. Ayni adres girissiz: "Profil bulunamadi". "Tekrar onaya gonder" ->
    bant "Profilin onay bekliyor" + "Incelenen profili onizle"; dugme kalkti, hata yok. Yayindaki bir profil
    girissiz: eskisi gibi, bant yok.
  - Turda bulunan (ikinci commit): onizlemede sekme basligi sahibine de "Profil bulunamadi" yaziyordu (yoneticide
    eskiden beri boyle) -> onizleyene "Profil onizleme". Zeka notunda "profil dolulugu" -> tablodaki adla "profil
    onayi ve tamligi". Ikisi uretim sonrasi Sahne adresinde bakilacak.
- GORULMEDI: acik itiraz varken menu rozeti ve itiraz karari (karar kodu tasindi, degismedi; dugmelere basilmadi);
  taslak hesap notu; onay bekleyen profilin onaylanip kendiliginden yayina girmesi; isletme hesabinda "Tekrar onaya
  gonder"; ajans hesabinda onizleme; Profiller / Itirazlar 375 px.
- Sahne'de biraktigim veri: Orhan Yalcin (`sahne+orhan-yalcin`) revizyondan ONAY BEKLIYOR'a gecti (Revizyonda 3 -> 2,
  Onay Bekleyen 8 -> 9); revizyon notu DB kurali geregi temizlendi. Geri almak yonetici islemi ister; yapilmadi.
- Uretim sonrasi (29 Kas, 86943a4):
  - Sahne adresi: yayinda olmayan profil sahibinde sekme basligi "Profil onizleme", bant yerinde; ayni adres girissiz
    "Profil bulunamadi". Yonetici (yalniz goruntuleme): Zeka notunda "profil onayi ve tamligi", kuyruk yok; Profiller
    sekmeleri 9 / 2 / 2 / 129 / 1 / 142; menude "Itirazlar"; dashboard aciliyor.
  - kashe.net (girissiz, yalniz okuma): `/admin/itirazlar` ana sayfaya yonlendiriyor (rota var, korumali); Kesfet 34
    sonuc; konsolda hata yok. Uretimde profil sayfasi ACILMADI (goruntulenme sayaci artar), giris yapilmadi.
- Fahri tablosu: K48 (ertelendi notu), K50 - K54 yazildi ve geri okundu; K49 rehber 4.0 ile yazildi (1 Ara).
