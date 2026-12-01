# Duzeltme 31 - ekipteki profesyonelin gorunumu + dashboard donusum oranlari (Fahri satir 45, 48)

Hazirlayan: Guven + Claude, 1 Aralik 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, besinci paket) ve
`docs/sahne/duzeltme-34-plan.md` (34-D). GOC VAR: `20261201120000_duzeltme_31_ekip_isleri_ve_donusum.sql`.

Durum: DALDA DEGIL (dosyalar yazildi, yerelde test edildi; dal ve Sahne veritabani Guven'de).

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

## Onizleme turu (yapilacak)

- Lumen (ajans) bir etkinligin ekibine Ilker'i ekler -> Ilker'de bildirim -> baglanti is ozeti sayfasi.
- Ilker `/islerim`: "Ekip isleri" sekmesi, kart, durum "Dusunuluyorsun"; is ozeti sayfasi: fiyat / musteri yok,
  onaylanmamis diger uyeler adla gorunmuyor ("N kisinin yeri henuz netlesmedi").
- Lumen uyeyi "Onaylandi" yapar -> Ilker'de "Yerin onaylandi"; ikinci bir uyeyi onaylar -> Ilker'de adi "Ad S."
  biciminde.
- Ekipte olmayan hesapla ayni adres -> "Bu ekip isi gorunmuyor".
- Tekrar engeli: arayuzden ayni kisi ayni role ikinci kez eklenemiyor (28-A davranisi degismedi).
- Yonetici `/admin`: "Talepten anlasmaya" karti, uc oran ve not; 375 px.
- GORULEMEYECEK (yerelde test edildi): "is kesinlesti" (teklif onayi + rezervasyon gerekir), es zamanli iki
  istek.
