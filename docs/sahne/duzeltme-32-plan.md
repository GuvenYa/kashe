# Duzeltme 32 - teklif belgeleri: PDF, sozlesme eki, ajans teklifinin alicisi (Fahri satir 20, 46; Sorular 2 = C)

Hazirlayan: Guven + Claude, 1 Aralik 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, altinci paket).

Uc dal (1 Ara, inceleme sonrasi guncellendi: sozlesme eki goc GEREKTIRMIYOR, ayri dala alindi):

| Dal | Icerik | Goc | Durum |
|---|---|---|---|
| `duzeltme-32-pdf` | 32-A teklif ozeti PDF'i, 32-B ajans teklifinde "PDF indir", kucuk duzeltmeler (bulgu 185, 186, 187) | YOK; yeni bagimlilik `pdfkit` | URETIMDE (1 Ara; main = sahne = 4f7f066) |
| `duzeltme-32-sozlesme` | 32-C sozlesme eki, bulgu 188 | YOK | ONIZLEME TURU TAMAM (1 Ara); uretim adimlari Guven'de |
| `duzeltme-32-alici` | 32-D alici (talepten acilan teklifte otomatik + uygulama ici iletim) | VAR | PLANLANDI (elle alici secimi Fahri soru 11'i bekler) |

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

## 32-C Sozlesme eki (bulgu 179; Sorular 2 = C)

Inceleme (1 Ara): yeni tablo, kolon ya da depo kurali GEREKMEDI; mevcut mesaj eki yolu yetti.
- Dosya `message-attachments` kovasina, yukleyenin kendi klasorune gider (mevcut yazma kurali).
- Teklifin sohbetteki MESAJ SATIRI (`message_type = 'quote'`) eki tasir: `attachment_path / type / name` kolonlari
  zaten var; `fn_guv05_mesaj_turu` teklif mesajinda eki yasaklamiyor; Guvenlik 03 tetikleyicisi yolun gonderenin
  klasorunde olmasini zaten sart kosuyor.
- Okuma: depo kurali "bu yolu tasiyan mesaji gorebilen okur" (taraf, atanan uye, kurum uyesi); `getAttachmentUrl`
  aynen kullanildi.

YAPILDI (1 Ara; dal `duzeltme-32-sozlesme`, goc yok):
- `quote-modal.tsx`: "Sozlesme dosyasi (opsiyonel)" alani; istemcide tur (PDF) ve boyut (10 MB) kontrolu; gonderimde
  once dosya yuklenir (`<kullanici>/<sohbet>/<zaman>-<rastgele>.pdf`), sonra teklif yazilir; teklif yazilamazsa dosya
  silinir.
- `quote-actions.ts` `createQuote`: `sozlesme { path, name }` girdisi. Sunucu istemciye GUVENMEZ: yol kalibi ve
  klasoru, depodaki kayittan tur ve boyut, ayrica dosyanin ilk baytlarindan PDF imzasi ("%PDF-") dogrulanir; uygun
  degilse dosya silinir, teklif yazilmaz. Teklif mesaji ekle birlikte yazilir; ekli satir yazilamazsa teklif eksiz
  yazilir, dosya silinir ve kullaniciya uyari doner (teklif sohbette gorunmez kalmasin).
- `app/components/teklif/sozlesme-baglantisi.tsx` (YENI): "Sozlesme (PDF)" dugmesi; her tiklamada imzali adres.
  Teklif kartinda (PDF ozeti baglantisinin yaninda) ve rezervasyon sayfasinda ("Anlasilan tutar" kutusu).
- Teklif ozeti PDF'i: ek varsa sonda "Ek" bolumu (dosya adi + "bu belgenin parcasi degildir").
- Sinirlar tek yerde: `TEKLIF_SOZLESME_UST_SINIR` (10 MB), `TEKLIF_SOZLESME_TURU` (`quotes-data.ts`). Fahri soru 8'e
  onerimiz; yanit farkli gelirse orada degisir.
- Bilinen sinir: geri cekilen / suresi dolan teklifin dosyasi depoda kalir (mesaj ekleriyle ayni).

Bulgu 188 (ayni dalda): `teklif-belgesi.tsx` onayli / kapatilmis teklifte "suresi doldu" uyarisi yazmaz (tarih
yine gorunur). Portal ve editordeki "Musteri gorunumu" ayni bileseni kullanir.

Dogrulama (dal oncesi): `tsc` ve `eslint` temiz; PDF'teki "Ek" bolumu ayri ortamda uretilip bakildi. Davranis
(yukleme, sunucu dogrulamasi, indirme) ONIZLEMEDE denenecek.

ONIZLEMEDE BULUNAN HATA (1 Ara, ilk commit f6cfac4): sozlesme ekli teklif gonderimi "Gonderiliyor..."da asili kaldi
(dosya yuklendi, sunucu eylemi hic donmedi). Neden: PDF imzasi okunurken yanit govdesi akis okuyucusuyla okunup
`cancel()` BEKLENIYORDU; Next.js sunucu eyleminde `fetch` yanitini kopyaliyor ve bir kopyanin iptali digeri de iptal
edilene kadar cozulmuyor. Ayri ortamda (standalone derleme + tarayicidan cagrilan gercek sunucu eylemi) birebir
uretildi: eski kod asili kaliyor, `arrayBuffer()` + `AbortSignal.timeout` ile 206 / 8 bayt, birkac ms. Duzeltme
ikinci commit'te; form ayrica sunucu eylemi hata firlatirsa asili kalmiyor (hata gosterir, dosyayi temizler).
Not: asili kalan denemenin 25 baytlik deneme dosyasi Ilker Sezer'in depo klasorunde sahipsiz kaldi (Sahne).
DERS: sunucu eyleminde `fetch` yanitinin akisini elle iptal etme; kisa govdeyi `arrayBuffer()` ile oku.

Onizleme turu (1 Ara, `kashe-git-duzeltme-32-sozlesme`, ikinci commit 79db296; Claude, panel tarayicisi):
- Form: "Sozlesme dosyasi (opsiyonel)" alani var. 11 MB dosya ve PDF olmayan dosya secilir secilmez reddediliyor.
- Sahte PDF (turu PDF, icerigi duz metin): sunucu yaklasik 2 sn'de "gecerli bir PDF degil" diyor; teklif yazilmiyor,
  form acik kaliyor.
- Gecerli PDF (Ilker Sezer -> Kaan Erol, Turkce harfli dosya adi): teklif yaklasik 2 sn'de gitti; kartta "Teklif
  ozeti (PDF)" yaninda "Sozlesme (PDF)"; saglayici hesabinda imzali adres 200, `application/pdf`, icerik ayni.
- Musteri (Kaan Erol): ayni kartta baglanti var ve dosya aciliyor (dosya saglayicinin klasorunde; depo kurali
  mesaj uzerinden okutuyor). Teklif ONAYLANDI -> rezervasyon sayfasinda "Anlasilan tutar" kutusunda iki baglanti;
  sozlesme oradan da aciliyor.
- Teklif ozeti PDF'i: ekli teklifte sonda "Ek" bolumu (dosya adi + not); eksiz teklifte yok.
- Eksiz teklif (Lumen -> Kaan, ajans hesabi): eskisi gibi gidiyor, kartta sozlesme baglantisi yok; teklif sonra GERI
  CEKILDI.
- Bulgu 188 (Lumen, "Musteri gorunumu"): onayli teklifte "Gecerlilik: 16 Haziran 2026" (uyari yok); revizyon istenen
  teklifte "suresi doldu" duruyor.
- Konsol: yalniz ilk commit'teki asili kalan istegin 504'u (eski derleme); yeni derlemede hata yok.

GORULMEDI: sunucu tarafi 10 MB siniri (istemci daha once durduruyor), ajansin atanmis uyesinin yuklemesi, acilir
pencere engelleyen tarayici (Safari), teklifi goremeyen ucuncu hesabin reddi (kural mevcut mesaj eki kurali;
asama29b ile test edilmisti).

Sahne'de kalan test verisi: Ilker Sezer - Kaan Erol sohbetinde onayli teklif (8.200 TL, sozlesme ekli) ve
rezervasyonu (20 Aralik 2026); Lumen - Kaan sohbetinde geri cekilmis 6.400 TL teklif; asili kalan denemenin 25
baytlik sahipsiz dosyasi.

## 32-D Ajans teklifinin alicisi (bulgu 169; Fahri satir 46) - INCELEME NOTLARI, tasarim suruyor

Bugun: gelen talep (sohbet) -> "Planla" (`talepPlanYolu`, sihirbaza yalniz METIN gider) -> etkinlik
(`create_event_from_spec`) -> ekip -> teklif (`proposal_create`; uygulama `p_buyer_user_id`yi hep NULL veriyor) ->
alici adi / e-postasi elle -> `proposal_send` portal baglantisi uretir (e-posta ya da kopyala). Sohbet ile etkinlik /
teklif arasinda bag YOK; Fahri'nin "talepten geldiyse alici otomatik olsun, dogrudan mesaj gitsin" dedigi bosluk bu.

Elde olanlar: `proposals.buyer_user_id` (alici taslak disi teklifi okur; `booking_from_proposal` rezervasyonu o
hesaba baglar), portal sayfasi (jetonla goruntule / onayla / revizyon iste), `sistem_mesaji_ekle`.

Dusunulen zincir (goc gerekir):
1. "Planla" adresi sohbet kimligini de tasir; sihirbaz etkinligi kurarken kaynagi kaydeder (etkinlikte kaynak sohbet).
2. O etkinlikten acilan teklifte alici otomatik: sohbetin musterisi (`buyer_user_id` + ad). Dogrulama veritabaninda:
   sohbetin saglayicisi teklifi veren kurulus olmali (rastgele bir kullanici alici yapilamasin).
3. Gonderimde teklif, sohbete bir mesaj olarak duser (musteri bildirimini ve e-postasini mevcut mesaj yolu atar);
   musteri portal sayfasinda gorur / onaylar. Acik soru: mesajda portal jetonu duz metin durur (bugun yalniz ozeti
   saklaniyor); alternatif, alicinin oturumuyla acilan uygulama ici teklif sayfasi (daha buyuk is).
4. Elle alici (rehberden secme / degistirme / birden cok kisi): Fahri soru 11.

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

## Onizleme turu (1 Ara, `kashe-git-duzeltme-32-pdf`; Claude, panel tarayicisi)

Ilk dagitimda PDF rotasi 500 verdi (paketleme notu, yukarida); ikinci commit (8e81b44) sonrasi asagidakiler goruldu.
PDF'ler indirilmeden, sayfa icinde acilip metni okunarak kontrol edildi; bir tanesi tarayicinin PDF goruntuleyicisinde
goruntu olarak da bakildi (duzen ornek belgelerle ayni, yazi tipleri ve isaret gomulu).

Teklif ozeti (32-A):
- Kaan Erol (musteri), rezervasyonsuz teklif: hizmet veren "Eda S." (kisa ad); durum "Suresi doldu", cumle "... tarihinde
  doldu; teklif onaylanmadi"; tutar, tarih, yer, iptal politikasi kartla ayni.
- Kaan Erol, onayli teklif (rezervasyon var): "Berk Sari" tam ad; "13 Ekim 2026 tarihinde musteri tarafindan onaylandi"
  (rezervasyon sayfasindaki tarihle ayni). Rezervasyon sayfasinda baglanti "Anlasilan tutar" kutusunda.
- Cok talepli sohbet (Ilker Sezer - Kaan Erol, 7 talep): ust etikette "Talep #n"; reddedilmis ve geri cekilmis teklif
  cumleleri dogru; iptal politikasi olmayan teklifte "belirtilmedi".
- Ajans saglayici (Lumen - Kaan): taraf kutusunda "Ajans".
- BEKLEYEN teklif: Ilker Sezer hesabindan Kaan'a test teklifi gonderildi (7.500 TL, 19:00 - 23:00, emoji ve iki
  satirli kapsam): saglayici tarafinda PDF "Bekliyor", "... tarihine kadar gecerlidir", emoji atilmis, satirlar korunmus.
  Teklif sonra GERI CEKILDI (PDF "Geri cekildi" oldu); sohbette bekleyen teklif birakilmadi.
- Yetki: baskasinin teklifi 404; bozuk kimlik 404; girissiz istek `/giris?redirect=...`a yonlenir.

Ajans teklifi (32-B), Lumen:
- Gizli kalemli teklif (5 kalemden 1'i gizli): PDF'te 4 kalem; ara toplam / KDV / genel toplam veritabanindaki
  degerler (gizli kalem toplama girmiyor; ekrandaki kuralla ayni). Alicisi bos teklifte tek taraf kutusu.
- RFP yaniti: alici kurulus adi ("Anadolu Ilac"). Revizyon istenen teklif: durum ve tutarlar editorle ayni.
- "PDF indir" dugmesi "Musteri gorunumu"nun yaninda, ayni boyda. Musteri hesabiyla PDF adresi 404.

Kucuk duzeltmeler:
- 187: Gul Sezer'de "Revizyon istendi" (not + "Tekrar onaya gonder"), Orhan Yalcin'da "Profilin onay bekliyor"
  sayfanin en ustunde; 375 px'te tasma yok. Dugmeye BASILMADI.
- 186: 1024 px'te iki sutun + tam genislikte ucuncu kutu, 1280 px'te uc sutun; adlar bolunmuyor.
- 185: GORULMEDI. Sahne'de onaysiz ajans hesabi yok (veritabanindan bakildi). Onayli ajansta (Lumen) bant yok,
  panel yeni okumayla sorunsuz aciliyor; bant bileseni `/profil`de gorulenle ayni.

Tur sonrasi ucuncu commit (kucuk; yerelde testle dogrulandi, onizlemede yeniden bakilmadi):
- Belge no artik kimligin SON sekiz hanesi (Sahne ornek kayitlarinda ilk sekiz hane ayniydi: iki farkli teklif ayni
  numarayi ve dosya adini aliyordu).
- Ajans PDF dosya adi sozcuk ortasindan kesilmiyor.
- Ajans PDF'inde onayli / kapatilmis teklifin altina "suresi doldu" yazilmiyor (onayli teklifte yaniltiyordu).
- `metin.ts` ve `teklif-pdf.ts`: duzenli ifadelerdeki gorunmez / birlesen karakterler kacis dizisine cevrildi
  (dosyalara duz karakter olarak girmisti; davranis ayni, kaynak okunur oldu).

## Uretim (1 Ara; main = sahne = 4f7f066)

- Sahne adresi (dal `sahne`), ucuncu commit dahil: iki teklif ozetinde belge no artik farkli (`KT-00000258`,
  `KT-00000225`; dosya adlari da); onayli ajans teklifinin PDF'inde "suresi doldu" notu yok, revizyon istenen teklifte
  duruyor; dosya adlari sozcuk sinirinda kesiliyor.
- kashe.net (girissiz; uretimde giris yapilmadi): iki PDF adresi `/giris?redirect=...`a yonleniyor, bozuk kimlik 404.
  Uretimde PDF'in kendisi indirilmedi; ayni commit Sahne adresinde calisiyor.
- Fahri tablosu: K20 (teklif ozeti PDF'i yapildi; sozlesme eki sirada) ve K46 (PDF indir yapildi; alici sirada)
  yazildi. Satirlar sari kaldi (soru 8, 11 acik). Tabloda yeni yanit yok.
- Bekleyen: test rehberi (Bolum 12 ve ilgili perdeler) 32-ek dali bitince guncellenecek.
