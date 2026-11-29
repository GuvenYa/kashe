# Duzeltme 34 - yonetici paneli ve profil yayini (Fahri satir 48 - 54)

Hazirlayan: Guven + Claude, 29 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, dorduncu paket). Goc (migration) YOK.

Durum: DALDA (`duzeltme-34`), onizleme turu bekliyor.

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

## 34-G Test rehberi 4.0 (bulgu 172; Fahri satir 49) - URETIMDEN SONRA

Hikaye 4 Perde 1'deki "Bolum 12'ye bak" cumlesi, "Bu hafta rezervasyon" sayiminin kontrolu ve yeni ekranlar (Itirazlar,
Profiller sekmeleri, ekip sekmesi, sohbetten planlama) rehberin 4.0 surumunde; ekran goruntuleri uretimdeki halden
alinacagi icin bu dal uretime ciktiktan sonra yapilir.

## Dogrulama

- `tsc --noEmit` ve `eslint` (degisen ve yeni 15 dosya) temiz.
- Onizleme turu (yapilacak). Yonetici ekranlari icin Sahne'de tek yonetici hesabi var (`sahne+admin`, Fahri'nin
  rehber hesabi): yalniz GORUNTULEME; onay / ret / revizyon ve itiraz karari dugmelerine BASILMAYACAK.
  - 34-A: alti sekme ve sayaclari; "Onayli" ve "Askida" listeleri; kapsam notu; Kullanicilar'daki sayilarla
    profesyonel + ajans + isletme = Profiller "Tumu".
  - 34-B: menude "Itirazlar" ve rozet; sayaclar; suzgec; tablo. Zeka'da kuyruk yok, baglanti var.
  - 34-C: bes blokta not; 375 px.
  - 34-E: bir test profesyoneli yayindan kaldirilip `/p/<id>` sahibi olarak acilir (bant), cikis yapilip girissiz
    acilir (404), sonra yeniden yayina alinir. Revizyon bandi ve "Tekrar onaya gonder" icin revizyonda bir test
    hesabi gerekir; yoksa GORULMEDI yazilir.
  - 34-F: yonetici listesinde "Hizli bakis" (yayinda ve yayinda olmayan profil), "Yeni sekmede ac". Yonetici olmayan
    hesapla ayni eylem yayinda olmayan profili VERMEMELI.
