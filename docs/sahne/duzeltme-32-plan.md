# Duzeltme 32 - teklif belgeleri: PDF, sozlesme eki, ajans teklifinin alicisi (Fahri satir 20, 46; Sorular 2 = C)

Hazirlayan: Guven + Claude, 1 Aralik 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, altinci paket).

Iki dal:

| Dal | Icerik | Goc | Durum |
|---|---|---|---|
| `duzeltme-32-pdf` | 32-A teklif ozeti PDF'i, 32-B ajans teklifinde "PDF indir", kucuk duzeltmeler (bulgu 185, 186, 187) | YOK; yeni bagimlilik `pdfkit` | YAZILDI (1 Ara): dosyalar yazildi, PDF uretimi ayri ortamda denendi; `npm install` ve dal Guven'de |
| `duzeltme-32-ek` | 32-C sozlesme eki, 32-D alici (talepten acilan teklifte otomatik + uygulama ici iletim) | VAR | PLANLANDI (32-D'nin elle alici secimi Fahri soru 11'i bekler) |

Fahri'ye sorular (tablo, "Sorular" sekmesi): soru 8 (belge alt notu, iptal metni, dosya siniri) ve soru 11 (alici:
birden cok kisi mi, degistirme mi) YANITSIZ. Guven'in karari (1 Ara): beklemeden onerimizle ilerle. Alt not tek
sabitte (`TEKLIF_PDF_ALT_NOTU`); yanit farkli gelirse orada degisir.

## 32-A Teklif ozeti PDF'i (bulgu 116, 179; Fahri satir 20, Sorular 2 = C)

Fahri'nin istedigi: teklifle birlikte bir belge; karari "Kashe'nin teklif ozeti PDF'i VE profesyonelin kendi
sozlesmesi" (ikincisi 32-C).

YAPILDI:
- `app/teklif-ozeti/[id]/route.ts` (YENI): `/teklif-ozeti/<teklif id>` adresi PDF dondurur
  (`kashe-teklif-ozeti-kt-xxxxxxxx.pdf`). Sunucuda uretilir.
  - Icerik: taraflar (hizmet veren, musteri), etkinlik (tarih, saat, tur, kisi sayisi, yer), hizmet kapsami, toplam
    tutar, gecerlilik cumlesi (duruma gore: bekliyor / onaylandi / reddedildi / geri cekildi / suresi doldu), iptal
    politikasi (teklifte yoksa "belirtilmedi"). Sag ustte belge no (teklif kimliginin ilk 8 hanesi), teklif tarihi,
    durum. Her sayfanin altinda: "Bu belge teklif ozetidir, sozlesme yerine gecmez." + uretim zamani + sayfa no.
  - Tarih / saat / yer onceligi rezervasyonla ayni: teklifin kendi degeri, yoksa sohbetteki musteri secimi.
  - KIM INDIRIR: teklif kartini goren herkes; kural sohbet sayfasiyla ayni (musteri, saglayici, atanan uye, musteri
    kurumunun ekip uyesi). Okuma kullanicinin oturumuyla (RLS) + acik kontrol.
  - AD KURALI (05-E): bireysel profesyonelin tam adi yalniz kendisine ve onayli / tamamlanmis rezervasyonu olan karsi
    tarafa yazilir; anlasma oncesi musterinin indirdigi belgede "Ad S." yazar. PDF ekrandan fazlasini gostermez.
  - Telefon / e-posta belgede YOK (iletisim kapisi degismedi).
- Baglanti: teklif kartinda (`quote-message.tsx`) "Teklif ozeti (PDF)" - her durumda, iki tarafta; rezervasyon
  sayfasinda "Anlasilan tutar" kutusunda (yalniz pazaryeri teklifinden acilan rezervasyonda).

## 32-B Ajans teklif dosyasinda "PDF indir" (bulgu 169; Fahri satir 46)

Fahri: "PDF pasif oldugunu belirtmistin zaten ama inerse cok iyi olur."

YAPILDI:
- `app/ajans/teklifler/[id]/pdf/route.ts` (YENI): `/ajans/teklifler/<id>/pdf` (`teklif-<baslik>-s<surum>.pdf`).
  - Belge, editordeki "Musteri gorunumu" ile AYNI veriyi tasir: kurulus adi, alici, baslik, surum, gonderim /
    duzenlenme tarihi, gecerlilik, durum, etkinlik ozeti (erisim varsa), musteriye gorunen kalemler, ara toplam, KDV,
    genel toplam (veritabaninda hesaplanan degerler), not.
  - IC MALIYET VE MARJ GIRMEZ: kalem sorgusu `is_visible_to_client = true`; belge tarifinin girdi tipi ekrandaki
    `TeklifBelgesi` ile ayni (ic maliyet alani yok).
  - KIM INDIRIR: satici kurulusun teklifleri gorebilen uyesi. Taslak da iner (durum "Taslak").
- `teklif-baslik.tsx`: devre disi "PDF indir" dugmesi gercek baglanti oldu (surum yoksa cizilmez).
- KAPSAM DISI: musteri portalinda (`/portal/teklif/<jeton>`) PDF yok. Portalin her acilisi goruntuleme sayiyor ve
  baglantinin goruntuleme hakki sinirli olabiliyor; PDF icin ayri bir okuma yolu gerekir. Istenirse ayri is.

## PDF altyapisi

- Kutuphane: `pdfkit` 0.21.0 (MIT; tam surum sabitlenir) + `@types/pdfkit`. Secim nedeni: sunucuda calisir, metin
  sarma ve sayfa tasmasi hazir. `@react-pdf/renderer` React 19 / Next 16 ile surtusmeli oldugu icin alinmadi.
- PAKETLEME NOTU: Next.js pdfkit'i sunucu paketinin icine gomuyor; gomulu pdfkit kendi YERLESIK yazi tiplerini
  (Helvetica ...) yukleyemiyor ve belge acilirken hata veriyor. Bu yuzden belge varsayilan yazi tipi OLMADAN acilir
  (`font: ''`, `autoFirstPage: false`), kendi yazi tiplerimiz kaydedilir, ilk sayfa sonra eklenir. Yerlesik yazi
  tiplerini zaten kullanmiyoruz. Ilk onizlemede bu yuzden 500 goruldu (1 Ara), ikinci commit ile duzeldi.
- `app/lib/pdf/belge.ts`: tek cizici. Bir belge tarifini (`PdfBelgesi`: ust bolum, taraf kutulari, alan / metin /
  kalem tablosu / toplam bolumleri, alt bilgi) A4'e cizer. Veri okumaz, tutar hesaplamaz.
- `app/lib/pdf/teklif-pdf.ts`: iki saf fonksiyon (`pazaryeriTeklifBelgesi`, `ajansTeklifBelgesi`) veriyi tarife
  cevirir. Para ve tarih bicimi tek kaynaklardan (`para.ts`, `tarih.ts`).
- `app/lib/pdf/metin.ts`: kullanici metnini temizler (emoji atilir, cizilemeyen harf "?" olur, NFC).
- `app/lib/pdf/varliklar/`: Inter Regular / SemiBold (OFL; depodaki `InterVariable.woff2`den uretilmis alt kume:
  Latin + Turkce + Yunan + Kiril, 1096 karakter), lisans, kucultulmus Kashe isareti. Ayrinti: `varliklar/OKU.md`.
  PDF'in yerlesik yazi tipleri Turkce harfleri cizemedigi icin kullanilmaz; Gilroy gomulmez (lisans).
- `next.config.ts`: `outputFileTracingIncludes` iki rota icin varlik klasorunu acikca ekler (Next.js zaten izliyor;
  sigorta).

## Kucuk duzeltmeler (ayni dalda)

- Bulgu 187: `/profil`de "Onay bekliyor" / "Revizyon istendi" / "Reddedildi" bandi sayfanin EN USTUNE alindi
  (eskiden "Pazar araligi" ve "Guven dokumu" kartlarinin altinda, ilk ekranda gorunmuyordu). Bant ortak bilesen oldu:
  `app/profil/onay-durumu-bandi.tsx` (metinler ve "Tekrar onaya gonder" ayni).
- Bulgu 185: ayni bant ajans panelinde (`/ajans`) de cizilir; yalniz ajansin KENDI hesabinda. Ajans hesabi
  `/profil`den panele yonlendigi icin bandi hic gormuyordu.
- Bulgu 186: Ekip sekmesinde "Bu role ekle" kaynak sutunlari 1024 px'te sikisiyordu: uc sutun 1280'den itibaren,
  768 - 1279 arasi iki sutun (ucuncu kutu tam genislik).

## Dogrulama (dal oncesi)

- Ayri ortamda (Next.js 16.4.6 + pdfkit 0.21.0, depodaki dosyalarla ayni `app/lib/pdf`): `next build` (Turbopack)
  temiz; rota `.nft.json` izinde uc varlik dosyasi var.
- DERS: ilk denemede rota `next start` ile (tam `node_modules` yanindayken) denenmisti ve 200 donmustu; Vercel'de
  500 verdi. Dogru deneme `output: 'standalone'` ciktisidir (yalniz izlenen dosyalar; sunucu islevine en yakin
  ortam): hata orada birebir goruldu, duzeltmeden sonra ayni ortamda rota 200, `application/pdf`, iki yazi tipi ve
  isaret gomulu.
- Ornek belgeler goruntuye cevrilip bakildi: tek sayfalik teklif ozeti; uc sayfaya tasan uzun kapsam metni; 5 ve 34
  kalemli ajans teklifi (tablo basligi her sayfada tekrar ediyor, toplam blogu bolunmuyor). Turkce harfler, TL
  tutarlari, uzun kurulus adi, bosluksuz uzun sozcuk, Kiril ad dogru; emoji atiliyor, Cince harf "?" oluyor.
- `metin.ts` karakter listesi yazi tipi dosyasinin karakter haritasiyla birebir (0x20 - 0xFFFF taramasi).
- Depoda: `eslint` (yeni ve degisen dosyalar) temiz; `tsc` yalniz "pdfkit bulunamadi" diyor (kurulum bekliyor).

## Dal sirasi (`duzeltme-32-pdf`)

1. Dal ac, `npm install pdfkit@0.21.0 --save-exact` ve `npm install --save-dev @types/pdfkit` (Guven).
2. `tsc` + `eslint` (Claude, depoda) -> commit, push -> onizleme.
3. Onizleme turu (asagida) -> main / sahne.

## Onizleme turu (yapilacak)

- Kaan Erol (musteri): bir sohbette teklif karti -> "Teklif ozeti (PDF)" iner; saglayici adi "Ad S." (rezervasyon
  yoksa), tutar ve tarih kartla ayni.
- Ayni teklif saglayici hesabindan: kendi adi tam.
- Onayli teklif / rezervasyon sayfasi: baglanti var, belgede "onaylandi" cumlesi ve tam ad.
- Taraf olmayan hesapla adres: 404. Girissiz: giris sayfasina yonlenir.
- Lumen (ajans): teklif dosyasi -> "PDF indir"; kalemler ve toplamlar "Musteri gorunumu" ile ayni, gizli kalem ve
  ic maliyet yok; taslakta "Taslak".
- Ajans uyesi olmayan hesapla `/ajans/teklifler/<id>/pdf`: 404.
- `/profil` (Gul Sezer revizyonda, Orhan Yalcin bekliyor): bant en ustte; onayli hesapta yok.
- Ekip sekmesi 1024 px ve 1280 px: "Bu role ekle" sutunlari.
- GORULEMEYEBILIR: ajans panelindeki bant (Sahne'de onaysiz ajans hesabi yoksa yalniz kod okunarak dogrulanir).
