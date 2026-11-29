# Duzeltme 30 - sohbetten ve sihirbazdan planlama (Fahri satir 37, 38)

Hazirlayan: Guven + Claude, 29 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, ucuncu paket). Goc (migration) YOK.

Durum: DALDA (`duzeltme-30`), onizleme turu bekliyor.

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
- Onizleme turu (yapilacak), Sahne verisiyle:
  - 30-B: sihirbazda adim 3'teyken "Butce", "Tarih", "Katilimci" kutulari -> alan ortada, odakta, halka; adim
    degismeden. Baska adimdan "Sehir", "Etkinlik turu", "Roller" -> adim acilir + vurgu. "Geri" tusu adimlar arasinda
    dolasir. 375 px.
  - 30-A: ajans hesabinda dogrudan talep sohbeti -> satir ve dugme; dugme sihirbazi acar, metin dolu, analiz
    kendiliginden baslar, ozet kutulari dolar. Musteri hesabinda ayni sohbette dugme YOK. Bireysel profesyonelde YOK.
  - RFP ekranindaki "Bu talebi Kashe AI'da planla" eskisi gibi calisiyor (ortak fonksiyona gecti).
