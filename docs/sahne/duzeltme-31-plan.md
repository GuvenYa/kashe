# Duzeltme 31 - ekipteki profesyonelin gorunumu + dashboard donusum oranlari (Fahri satir 45, 48)

Hazirlayan: Guven + Claude, 1 Aralik 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, besinci paket) ve
`docs/sahne/duzeltme-34-plan.md` (34-D). GOC VAR: `20261201120000_duzeltme_31_ekip_isleri_ve_donusum.sql`.

Durum: URETIMDE (1 Ara; main = sahne = c146def). Uretim veritabanina goc uygulandi (Guven), `asama37` K1-K7 ESIT.
Uretim sonrasi kontrol asagida. Fahri tablosunda K45 ve K48 yazildi; test rehberi 4.1.

Fahri'ye soru 6 (ekipteki profesyonel neleri gorsun) YANITSIZ; Guven'in karari: beklemeden onerimizle ilerle
(1 Ara). Yanit farkli gelirse donen alanlar tek fonksiyonda (`my_crew_jobs`) degisir.

## 31-A Ekibe alinan kisi isini gorur (bulgu 168; Fahri satir 45)

Fahri'nin gordugu: ekibe alinan sunucu yalniz bildirim aliyor; bildirime basinca `/profil`e gidiyor, orada ise
dair hicbir sey yok. Istegi: "isi ve diger ekip uyelerini gorebilmeliyim ama degistirememeliyim."

Neden: `crews` / `crew_members` RLS'i yalniz ekibi kurana (ve kurulusun yetkili uyelerine) acik; ekibe alinan
kisinin okuyabilecegi bir yol yoktu.

YAPILDI:
- Goc: `my_crew_jobs(p_member)` (SECURITY DEFINER, STABLE). Yalniz `provider_id = auth.uid()` olan ve durumu
  onerildi / iletisime gecildi / onaylandi olan uyelikler; cagiranin KENDI kurdugu ekipler haric.
  - DONEN: etkinlik adi, turu, tarihi, saati, sehri; kendi rolu ve durumu; ekip ve etkinlik durumu; ekibi kuran
    (ajans adi; bireysel ekipte kisinin "Ad S." bicimi) ve ajansin acik profili; "is kesinlesti" (ekibe bagli
    teklifin iptal edilmemis rezervasyonu var mi); yeri ONAYLANMIS diger uyelerin kisa adi ve rolu; yeri henuz
    netlesmemis diger uye SAYISI.
  - DONMEYEN: fiyat, ic maliyet, musteri adi / iletisimi, uye notlari, diger uyelerin iletisimi, onaylanmamis
    uyelerin adlari, ilce / mekan.
  - Neden "yalniz onayli uyeler": taslak ekipte ajansin dusundugu ama aramadigi kisiler olabilir; ajansin
    kayitli kisileri (havuz) "yalniz ajansa gorunur" sozuyle tutuluyor. Adlar "Ad S." biciminde (Kesfet'teki
    kural).
- Uygulama:
  - `app/islerim/ekip-isleri.ts` (YENI): RPC'yi okur; durum etiketi: "Dusunuluyorsun" (onerildi / iletisime
    gecildi), "Yerin onaylandi" (onaylandi), "Is kesinlesti" (rezervasyon var), "Tamamlandi" (tarih gecti),
    "Iptal edildi". RPC hata verirse liste bos doner, sayfanin kalani calisir.
  - `app/islerim/satici-merkezi.tsx` + `page.tsx`: "Ekip isleri" sekmesi (yalniz doluysa; `?sekme=ekip`).
    Pazaryeri isi hic yoksa ve ekip isi varsa bu sekme acilir. Durum kartinda "N ekip isinde yer aliyorsun".
    Kart ortak `IsKarti` (tur etiketi "Ekip isi", yaninda "<Ajans> ekibi"); TUTAR YOK.
  - `app/islerim/ekip/[id]/page.tsx` (YENI): salt okunur is ozeti. Durum karti (ekibe alindin / yerin
    onaylandi / is kesinlesti), is bilgileri, "Ekipteki diger kisiler", aciklama notu. KABUL / RET DUGMESI YOK.
    Uye satiri artik yoksa (ekipten cikarildi) "Bu ekip isi gorunmuyor" bos durumu.
  - `app/lib/isler.ts`: `IsTuru` `ekip-isi`, `Is.ustNot`. `app/components/panel/is-karti.tsx`: sekme anahtari
    genel metin, `ustNot` cizimi.
- Goc: ekip bildirimlerinin baglantisi `/profil` -> `/islerim/ekip/<uye id>` (`fn_duz_crew_member_notify`,
  `fn_duz_booking_crew_notify`; metinler ayni). Eski bildirimler `/profil`de kalir.

Bilinen sinir: is ozeti sayfasi `/islerim` ile ayni kisilere acik (profesyonel, ajansin kendi hesabi). Ekibe
ajans UYESI olarak (kendi profesyonel hesabiyla) alinan kisi zaten profesyoneldir; sorun yok.

## 31-B Ayni kisi ayni rolde ikinci kez eklenemez - veritabani sigortasi (bulgu 164, 166; Duzeltme 28-A)

Uygulama 28-A'dan beri engelliyor (on kontrol). Es zamanli iki istek ve dogrudan API yazimi icin tetikleyici:
`trg_faz6_member_z_tekrar_engeli` (BEFORE INSERT; ad sirasi geregi `provider_id`yi havuz kaydindan tureten
tetikleyiciden SONRA calisir). Kural uygulamadakiyle ayni: ayni ekip + ayni rol + ayni saglayici YA DA ayni
havuz kaydi -> 23505. Ayni kisi farkli rolde eklenebilir. Mevcut satirlara dokunmaz; eski mukerrer kayit varsa
asama37 K8 sayar.

Uygulama: `ekip-actions.ts` 23505'i "Bu kisi bu rolde ekipte zaten var." diye cevirir; toplu aktarimda
("Ekibi olustur") atlanir.

## 31-C Dashboard donusum oranlari (bulgu 171; Fahri satir 48; 34-D)

Fahri'nin istedigi: 24 saat icinde teklif alan talep, teklif alan talebin anlasmaya donusumu, talebin anlasmaya
donusumu.

YAPILDI:
- Goc: `admin_conversion_summary(p_days)` (SECURITY DEFINER; yonetici degilse 42501). Yalniz SAYI doner.
- `app/admin/donusum-ozeti.tsx` (YENI) + `app/admin/page.tsx`: ust sayi kartlarinin altinda "Talepten anlasmaya"
  karti: uc oran (yuzde + "x / y talep") ve "ne olcer / nereden gelir / nasil hesaplanir" notu. Payda sifirsa
  ya da RPC okunamazsa "-" / "okunamadi" (sayi uydurulmaz).

Tanim (kartta da yaziyor):
- TALEP = dogrudan talep (musterinin bir saglayiciyla actigi sohbet; teklif topla yanitiyla acilan sohbetler
  haric) + teklif topla talebi (kac kisiye gittiginden bagimsiz bir talep). Son 30 gunde acilanlar.
- TEKLIF ALDI = talebe en az bir teklif geldi (geri cekilen de yanit sayilir). 24 SAAT oraninda payda yalniz 24
  saatini doldurmus talepler; pay, ilk teklifi 24 saat icinde gelenler.
- ANLASMA = musterinin kabul ettigi teklif.
- Bilinen sadelestirmeler: ayni sohbette acilan sonraki talepler ("Yeni talep #n") ayri sayilmaz (talebin
  baslangic ani ayri tutulmuyor); teklif topla yaniti onceden var olan bir sohbete yazildiysa o sohbetin eski
  dogrudan talebi sayimdan duser. Ajans teklif dosyalari ve kurumsal RFP bu sayima GIRMEZ.

## Dogrulama (yerel)

Yerel PG16 harness: 112 migration + Supabase simi + Sahne 00-04, 08 (1 Ara yeniden kuruldu; `kashe_h31`).
- Migration iki kez uygulandi (idempotan).
- `asama37` K1-K7 ESIT (K8 = 0, K9 = 0; yerel Sahne'de ekip yok).
- `asama37b` 22 / 22.
- DUZELTME (1 Ara): asagidaki "asama4 34 / 34" YANLISTI. asama4 44 test; tekrar engeli yuzunden 10'u kalmisti
  (34 GECTI + 10 HATA) ve fark edilmedi. Neden ve cozum: bulgu 189, Duzeltme 31-B
  (`20261202110000_duzeltme_31b_tekrar_engeli_yetkiden_sonra.sql`; `duzeltme-32-plan.md`). 31-B ile 44 / 44.
- Gerileme: asama4 34 / 34, asama30b 10 / 10, asama31b 33 / 33, asama32b 9 / 9, asama34b 14 / 14, asama35b
  13 / 13, asama36b 14 / 14.
- `tsc --noEmit` ve `eslint` (degisen ve yeni 9 dosya) temiz.

## Dal ve uretim sirasi

1. Dal `duzeltme-31` -> Sahne veritabanina goc (`npx supabase@3 db push --remote`) -> SQL Editor'da `asama37`
   (K1-K7 ESIT) ve `asama37b` (22 / 22; YALNIZ dal).
2. Onizleme turu (asagida).
3. Uretim veritabanina goc -> `asama37` (K1-K7 ESIT; K8 bilgi) -> main / sahne.
   Sira: once goc, hemen ardindan kod. Kod RPC yokken de calisir (ekip sekmesi cizilmez, donusum karti
   "okunamadi" der); goc once giderse arada olusan ekip bildirimi yeni sayfaya baglanir, kod birkac dakika
   icinde gelir.

## Onizleme turu (1 Ara, dal `duzeltme-31` @ 25af50e, Sahne veritabani)

Hesaplar: Lumen (ajans), Ilker Sezer (Lumen uyesi profesyonel), Halil Aydin (ekipte olmayan profesyonel),
`sahne+admin` (yalniz GORUNTULEME). Etkinlik: Lumen'in deneme etkinligi (`b6398872`, ekip "Onerildi", teklif
"Revizyon istendi · 60.000 TL").

GORULDU:
- Lumen, Organizasyon rolune Ilker'i ekledi -> Ilker'de "Lumen Produksiyon seni ... ekibine ekledi" bildirimi;
  basinca `/islerim/ekip/<uye id>` acildi (goc Sahne'de: yeni baglanti ve RPC calisiyor).
- Ilker `/islerim`: durum kartinda "1 ekip isinde yer aliyorsun"; "Ekip isleri 1" sekmesi; kart "EKIP ISI ·
  LUMEN PRODUKSIYON EKIBI", "Rolun: Organizasyon · Kurumsal · Istanbul", durum "DUSUNULUYORSUN", tutar yok.
- Is ozeti sayfasi: durum karti (ekibe alindin / yerin henuz onaylanmadi / is musteri teklifi onaylayinca
  kesinlesir), is bilgileri (tarihsiz etkinlikte "Tarih henuz belli degil"), "Ekibi kuran: Lumen Produksiyon ·
  Profili gor". Diger uyeler "Can U. / Levent A. / Taner B. / Cagri K." (hepsi onayli). Sayfada teklif tutari
  (60.000 TL) ve musteri adi YOK.
- Lumen, Ilker'i "Onaylandi", Cagri Keskin'i "Onerildi" yapti -> Ilker'de "Yerin onaylandi"; diger uyelerden
  Cagri K. listeden cikti, "1 kisinin yeri henuz netlesmedi; onaylaninca burada gorunur." yazdi.
- Halil Aydin ayni adreste: "Bu ekip isi gorunmuyor"; gecersiz kimlikte (`/islerim/ekip/abc`) ayni bos durum;
  Halil'in `/islerim`inde "Ekip isleri" sekmesi yok, `?sekme=ekip` olagan sekmeye dusuyor.
- Tekrar engeli (arayuz): Ilker eklendikten sonra Organizasyon seridinde "EKIPTE", Sunucu seridinde "Ekle"
  (ayni kisi farkli role eklenebilir).
- Yonetici `/admin`: "Talepten anlasmaya · son 30 gun · 17 talep": %47 (8 / 17), %70 (7 / 10), %41 (7 / 17);
  not: dogrudan talep 7, teklif topla 10. Hicbir dugmeye basilmadi.
- 375 px: `/islerim?sekme=ekip`, is ozeti sayfasi ve `/admin` karti; yatay tasma yok. Konsol hatasi yok.
- Ajans hesabi (Lumen) `/islerim`: sayfa aciliyor, "Ekip isleri" sekmesi yok (uyesi oldugu ekip yok).

GORULMEDI:
- "Is kesinlesti" durumu ve bildirimi (teklifin musteri onayi + rezervasyon gerekir), gecmis ve iptal durumlari,
  musterinin kendi kurdugu ekip, ekibe uye olarak alinan AJANS hesabi, es zamanli iki istek. Bunlar yerelde
  asama37b ile sinandi; arayuzde gorulmedi.
- Veritabani tetikleyicisi arayuzden tetiklenemedi (uygulama on kontrolu once yakaliyor).

Sahne veritabani kontrolleri (1 Ara, Claude; Supabase panelinde Sahne projesinin SQL Editor'i):
- `asama37`: K1-K7 ESIT; K8 = 6 (tetikleyiciden once olusmus mukerrer uye; dokunulmadi), K9 = 42.
- `asama37b`: 22 / 22. Ardindan salt okuma kontrolu: testten kalan etkinlik / havuz kaydi / teklif / bildirim
  0 (ROLLBACK calisti). Panel "destructive operations / RLS'siz tablo" uyarisi verdi (gecici tablolar);
  "Run without RLS" ile calistirildi ("enable RLS" secenegi testi bozar).
- T13 daraltildi: "is kesinlesti" bildirimi yalniz bu testin etkinligine bakarak sayiliyor (dalda kisinin eski
  bildirimleri olabilir). Calistirilan metin dosyadaki 22 testin aynisi; fark: baslik yorumu yok, son SELECT
  tek satirlik ozet ("22 GECTI / 22 | kalanlar: yok").
- Not: ilk denemede kontroller yanlislikla URETIM projesinin SQL Editor'inda calistirildi (Guven). Sonuc:
  `asama37` K1-K7 = 0 (goc uretimde henuz yok; beklenen), K8 = 0, K9 = 8; `asama37b` "Sahne verisi yok" ve
  asama4 "URETIM KORUMASI" diyerek DURDU. Uretime hicbir sey yazilmadi (asama37 yalniz okur).

Sahne'de kalan: Lumen ekibi eski haline dondu (Ilker cikarildi, Cagri yeniden "Onaylandi"). Ilker'de bir okunmus
ekip bildirimi kaldi; baglantisi artik "Bu ekip isi gorunmuyor" bos durumunu acar (uye satiri silindi).

## Uretim sonrasi kontrol (1 Ara, main = sahne = c146def)

- Uretim veritabani (Supabase paneli, uretim projesi, YALNIZ okuyan sorgu): `asama37` K1-K7 ESIT; K8 = 0 (mukerrer
  uye yok), K9 = 8. `asama37b` uretimde CALISTIRILMADI.
- kashe.net (girissiz, yalniz okuma): ana sayfa aciliyor; `/islerim/ekip/<kimlik>` girise yonlendiriyor (yeni rota
  yayinda), `/admin` ana sayfaya yonlendiriyor; konsolda (bilerek istenen olmayan sayfa disinda) hata yok. Uretimde
  giris yapilmadi, profil / ilan sayfasi acilmadi.
- Sahne adresi (uretim koduyla): Lumen, Ilker'i Organizasyon rolune ekleyip onayladi -> Ilker `/islerim`de "Ekip
  isleri 1", kart "YERIN ONAYLANDI"; is ozeti sayfasi dort onayli uyeyi "Ad S." biciminde gosteriyor; fiyat ve
  musteri yok. Yonetici `/admin`: "Talepten anlasmaya" karti (17 talep; %47 / %70 / %41). Sonra Ilker ekipten
  cikarildi (ekip eski halinde).
- Fahri tablosu: K45 ("Yapildi; onerimizle"; satir SARI kaldi, soru 6 acik) ve K48 ("Yapildi") yazildi, geri
  okundu. 1 Ara itibariyla Sorular 5 - 11 yanitsiz, yeni satir yok.
- Test rehberi 4.1 (48 sayfa): Hikaye 2 Perde 4 (bildirim -> is ozeti, "Ekip isleri" sekmesi), Perde 7 adim 25,
  Hikaye 4 Perde 1 (donusum karti), Bolum 12 (iki madde kapandi), uc yeni ekran goruntusu (28 - 30). "Is
  kesinlesti" durumu rehberde beklenen davranis olarak yaziyor; arayuzde GORULMEDI (yalniz asama37b).
