# Duzeltme 30 - sohbetten ve sihirbazdan planlama (Fahri satir 37, 38)

Hazirlayan: Guven + Claude, 29 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, ucuncu paket). Goc (migration) YOK.

Durum: URETIMDE (29 Kas; main = sahne = d29ea60). Onizleme turu `duzeltme-30` @ eabe31d; ikinci commit (kisi adi
metne girmez) uretim sonrasi Sahne adresinde goruldu.

## 30-A Sohbetten "Bu talebi Kashe AI'da planla" (bulgu 160; Fahri satir 37)

Fahri'nin istegi: ajans hesabinda, sohbete gelen dogrudan talebin ayrintilarini elle yeniden girmeden Kashe AI ile ekip
kurmaya gecmek. Sohbette boyle bir dugme yoktu; gecis yalniz Gelen RFP ekranindaydi (Duzeltme 13-E).

YAPILDI:
- `app/lib/talep-plan.ts` (YENI): adres kurali tek yerde. `talepPlanYolu(kurulusId, parcalar)` parcalari tek metne
  cevirir (bos parcalar atilir, sondaki nokta temizlenir, 1000 karakterde kesilir) ve
  `/etkinlik-sihirbazi?kurulus=<id>&metin=<metin>&otomatik=1` uretir. Metin 10 karakterden kisaysa `null` (sihirbaz o
  metinle kendiliginden baslamaz). RFP ekrani (`app/ajans/rfp/[id]/page.tsx`) ayni fonksiyona gecirildi; urettigi adres
  degismedi.
- `app/mesajlar/[id]/page.tsx`: `planlaYolu` sunucuda hesaplanir. Metnin parcalari sirayla: tur + tarih + yer + kisi
  sayisi (tek cumle), saat araligi, butce araligi, brief alanlari (ilk sekiz; "etiket: deger"), "Musterinin notu: ...".
  - "Tercih edilen ekip uyesi" alani metne GIRMEZ (kisi adi; planlamaya katkisi yok, analize gitmesi gereksiz).
    Onizleme turunda goruldu, ikinci commit'te cikarildi.
  - Musterinin notu = `guncelTalepNotu`: musteri tarafinin, saglayici tarafi yanit vermeden once yazdigi metinler (en
    cok uc mesaj, 600 karakter). Ayni sohbette yeni talep acildiysa not o talebin sistem satirindan sonra baslar ("Yeni
    talep #n" ya da rezervasyon talebi satiri; ikisini de yalniz `sistem_mesaji_ekle` yazar).
  - Kimde cizilir: talebi alan AJANS hesabi (`isOwnerAgency`) + kurulusta `events.manage` + is tamamlanmamis. Musteri
    tarafinda, atanan profesyonelde ve bireysel profesyonelde yok (sihirbaz etkinligi kurulus adina acar).
  - Yeni okuma: tek yetki sorusu (`has_org_permission`, uye listesiyle es zamanli). Tur etiketleri onbellekli okuma.
- `app/mesajlar/[id]/konusma-detay.tsx`: talep ozetinin (Etkinlik seridi + brief alanlari) hemen altinda tek satir:
  aciklama + "Bu talebi Kashe AI'da planla" dugmesi. Dar ekranda yalniz dugme (tam genislik).

Bilinen ozellikler (degismedi, RFP yolundakiyle ayni):
- Metin sihirbazin adresinde tasinir (sihirbazin tum durumu adreste yasar) ve analiz icin Kashe AI'a gider; ajansin
  metni elle yapistirmasiyla ayni sonuc. Analiz ajansin gunluk analiz hakkindan duser.
- Sihirbaz sehri, tarihi ve rolleri metinden CIKARIR; cikarim ozet kutularinda gorunur ve duzeltilebilir (30-B).

## 30-B Sihirbaz ozet kutusu ilgili alana goturur (bulgu 161; Fahri satir 38)

Fahri'nin gordugu: ozetteki eksik kutulara (butce, tarih) basinca nerede duzenlenecegi belli olmuyordu.

Neden: kutu yalniz ADIMI degistiriyordu. Tarih, katilimci ve butce ayni adimda (3); o adimdayken kutuya basmak hicbir
sey yapmiyordu (adres ayni kaliyor, ekran kipirdamiyordu). Baska adimdayken de adim aciliyor ama hangi alan oldugu
gosterilmiyordu.

YAPILDI:
- `anladim-ozeti.tsx`: her kutu duzenlenecek alanin kimligini tasir (`hedefler`): tur -> `sihirbaz-tur`, sehir ->
  `sihirbaz-sehir`, tarih -> `sihirbaz-tarih`, katilimci -> `sihirbaz-katilimci`, butce -> `sihirbaz-butce-min` +
  `sihirbaz-butce-max`, roller -> `sihirbaz-roller`. `onAdim(adim, hedefler)`. Aciklamaya bir cumle eklendi: "Bir kutuya
  basinca duzenleyecegin alan asagida acilir."
- `sihirbaz-client.tsx`: `ozettenGit` adimi (gerekiyorsa) degistirir; adim cizildikten sonra ilk hedef ekranin ortasina
  kaydirilir, odak ona gecer, tum hedefler iki saniye pembe halkayla vurgulanir. Ayni adimdaysa gecmise yeni kayit
  yazilmaz (eskiden her basis bir "geri" adimi ekliyordu). Tur ve rol secenekleri icin iki sarmalayiciya kimlik
  verildi (`sihirbaz-tur`, `sihirbaz-roller`).
- `globals.css`: `.kashe-ozet-vurgu` (animasyon; alanin kendi odak halkasini gecer). "Hareketi azalt" aciksa yanip
  sonmez, sabit halka cizilir; kaydirma da ani olur.

## Dogrulama

- `tsc --noEmit` ve `eslint` (degisen alti dosya) temiz.
- Onizleme turu (29 Kas, `duzeltme-30` @ eabe31d, Sahne verisi):
  - 30-B (Lumen; sihirbaz adim 3, tarih ve butce bos): "Butce", "Tarih", "Katilimci" kutulari -> adim degismedi,
    gecmise kayit yazilmadi, alan ekranin ortasina geldi, odak alanda, pembe halka; 2 sn sonra halka kalkti, odak
    kaldi. "Butce"de iki alan birden vurgulandi (odak alt sinirda). Adim 3'ten "Sehir" -> adim 2, "Etkinlik turu" ->
    adim 1, "Roller" -> adim 4, "Tarih" -> adim 3: her birinde adim acildi, hedef odakta ve vurgulu. Geri / ileri:
    3 -> (Butce) -> 2 -> 4, geri 2, geri 3, ileri 2; geri donuste eski vurgu yeniden calismadi. 375 px: yatay tasma
    yok, alan gorunur bolgede, halka gorunuyor.
  - 30-A (Lumen, Kaan Erol sohbeti `1562b136`): talep ozetinin altinda aciklama + dugme. Adres: `kurulus` = Lumen,
    `otomatik=1`, metin = "Lansman, 10 Nisan 2027, Istanbul. ... Musterinin notu: ..." (248 karakter). Dugme sihirbazi
    acti, analiz kendiliginden basladi: tur Lansman, sehir Istanbul, tarih 10 Nisan 2027, roller Drone Pilotu /
    Videograf / Etkinlik Koordinatoru / Ses & Isik; adim 3'te acildi (katilimci ve butce bos, kutulari "ekle").
    Ayni sohbet: musteri (Kaan Erol) -> dugme YOK; atanan profesyonel (Ilker Sezer) -> YOK. Ilker'in kendi sohbeti
    (`37500e4e`) -> YOK. 375 px: aciklama gizli, dugme tam genislikte, yatay tasma yok.
  - Turda gorulen: metne "Tercih edilen ekip uyesi: Ilker S." de giriyordu; ikinci commit'te cikarildi (uretim
    sonrasi Sahne adresinde bakilacak).
  - RFP ekrani (Lumen, `37c7df0f`): dugme duruyor; adres ayni bicimde (`kurulus`, `metin`, `otomatik`), metin
    "Tur 17-A ajans teklif talebi. ... Roller: Ses & Isik x1".
- GORULMEDI: isi tamamlanmis sohbette dugmenin gizlenmesi (Lumen'de tamamlanmis is yok); ayni sohbette ikinci talep
  ("Yeni talep #n") sonrasi notun yeni talepten alinmasi; "hareketi azalt" acikken sabit halka.
- Sahne'de biraktigim veri: analiz Lumen adina bir brief kaydi olusturdu (`addfc4bb`); etkinlik OLUSTURULMADI.
- Uretim sonrasi (29 Kas, d29ea60):
  - Sahne adresi (Lumen): sohbetteki dugmenin metni "Lansman, 10 Nisan 2027, Istanbul. Musterinin notu: ..." - "Tercih
    edilen ekip uyesi" metinde YOK, sohbet seridinde duruyor. Sihirbaz: "Butce" (ayni adim) ve "Sehir" (adim 2)
    kutulari alani odakladi ve vurguladi.
  - kashe.net (girissiz, yalniz okuma): Next 16.4.6; sihirbaz ozetinde yeni cumle ve `kasheOzetVurgu` kurali yuklu;
    ana sayfa aciliyor, konsolda hata yok. Uretimde kutuya basilmadi, sohbet acilmadi.
