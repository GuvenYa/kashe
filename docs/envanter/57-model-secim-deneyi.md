# 57 - Talep cozumleme icin model secim deneyi

Tarih: 27 Aralik 2026
Revizyon plani: R3.2
Durum: deney TASARLANDI, iki araci yazildi; kosu etiketli test kumesini (R6.2)
ve canli ortami bekliyor.

## Soru

Talep metninden alan cikarmak icin hangi yaklasim yeterli: kural, bugun
canlida calisan hazir model, yoksa kendi sunucumuzda calisabilen acik bir
model? Yanit dogruluk, gecikme ve talep basina maliyetle verilir.

## Uc kol

| Kol | Ne | Durum |
|---|---|---|
| A. Form ve kural | Model yok. `app/lib/talep-kural-cozucu.ts` duzenli ifadelerle alan cikarir | Yazildi, 66 denemeden gecti |
| B. Canlidaki model | `claude-haiku-4-5`, istem p2, ayristirici `analyze-event-needs/1.2`, en cok 1.200 cikti tokeni | Canlida calisiyor; deneyde ayni istem ve ayristirici kullanilir |
| C. Acik model | Kendi sunucumuzda calisabilen en az bir acik model, B ile AYNI istem | Model deney gunu secilir (asagida) |

Uc kolun ciktisi ayni fonksiyonla puanlanir: `app/lib/talep-olcum.ts`.

## Test kumesi

- Etiketleme kilavuzuyla (Claude Docs "Kashe etiketleme kilavuzu") iki kisinin
  etiketledigi gercek talepler. Ilk tur 50 talep; hedef 150.
- Iki etiketleyicinin ayristigi alanlarda uzlasilan etiket kullanilir; uyumu
  0,80'in altinda kalan alan olcuye girmez (kilavuz, "Sonuc").
- Istem ayari gerekirse deneme turundaki talepler ve ayrica secilen 20 talep
  kullanilir. Olcum kumesi istem ayarina SOKULMAZ; sokulursa sonuc sisirilmis
  olur.

## Olculer

| Olcu | Nasil |
|---|---|
| Dogruluk | Alan bazinda kesinlik, duyarlilik, F1 (`olcumOzeti`). Ana sayi: en az 10 etiketli ornegi olan alanlarin F1 ortalamasi. Roller ayri raporlanir |
| Uydurma | "fazla" sayisi: etikette olmayan alanin doldurulmasi. Butce ve tarih icin ayri yazilir |
| Gecikme | Talep basina sure; ortanca ve P95. Her kol uc kez kosulur |
| Maliyet | B: API yanitindaki girdi ve cikti tokeni x liste fiyati (27 Aralik 2026: 1 ve 5 USD / 1M token) x kur. A: sifir. C: sunucu saat ucreti / saatte islenen talep |

## Karar kurali (oneri)

1. Hedef: ana F1 en az 0,90 (cekirdek 2 esigi).
2. Gecikme: P95 en cok 5 saniye. Kullanici bu sirada bekleme ekranindadir.
3. Bu iki kosulu saglayan kollardan talep basina maliyeti en dusuk olan
   secilir. Hicbiri saglamiyorsa en yuksek F1'li kol kalir ve eksik alanlar
   icin form sorulari eklenir.
4. Kural kolu tek basina yetmese de, modelin kurala gore HANGI alanlarda fark
   yarattigi raporda yazilir: model yalniz o alanlar icin cagrilabilir.

## Acik modelin secimi

Model adi burada yazilmadi: acik model listesi hizla degisiyor ve bugun
yazilan ad deney gunu eskimis olur. Secim olcutleri:

- Turkce metinde alan cikarimi yapabilmesi (kucuk bir on denemeyle bakilir).
- Ticari kullanima izin veren lisans.
- Tek bir ekran kartinda ya da islemcide calisabilmesi.
- Yapilandirilmis (JSON) cikti verebilmesi.

Sunucu maliyeti deney gunu gercek fiyatla yazilir; tahmin yazilmaz.

## Kural kolunun bugunku durumu

- `talepKuralCoz(metin, { bugun, iller, turler, roller })` su alanlari
  cikarir: etkinlik turu, baslangic ve bitis tarihi, tarih notu, baslangic ve
  bitis saati, tarih esnekligi, il, katilimci sayisi, butce alt ve ust siniri,
  aciliyet, mekan durumu, roller.
- Kurallar etiketleme kilavuzuyla aynidir.
- Bilinen sinirlar (deneyde kuralin eksigi olarak gorunecek): yaziyla
  yazilmis sayilar, yalniz ilce gecen yer, "gelecek cuma" gibi goreli gunler,
  es sesli il adlari.
- Urune bagli degildir: hicbir sayfa ya da sunucu islemi bu dosyayi cagirmaz.

## Yerel dogrulama (27 Aralik 2026)

- `node docs/envanter/araclar/talep-kural-deneme.mjs`: 66 GECTI / 66 (bulut
  ortaminda Node 22.23, Guven'in bilgisayarinda Node 22.24).
- Bozma denemesi (14): aralikta alt sinir, yil tamamlama yok, gecersiz gun
  kabul, tek tutar iki sinira, aksam saati 12 eklenmez, yabanci para
  kontrolu yok, il sag siniri yok, kisa kelimede sag sinir yok, yalniz ay
  tarih sayilir, sapka sadelestirme yok, carpan ilk sayiya uygulanmaz,
  olcumde fazla eksik sayilir, payda sifirken sifir, buyuk kucuk harf ayri.
  Hepsi yakalandi.
- `tsc` cikis 0; `eslint` (iki yeni dosya) cikis 0.

## Kosu icin kalanlar

1. Canli ortam acilir; R6.2 etiketleme testi yapilir.
2. Etiket dosyasinin bicimi kesinlesince uc kolu kosan betik yazilir. B kolu
   icin API anahtari gerekir; betigi Guven calistirir, anahtar paylasilmaz.
3. B kolunun istemi ve ayristiricisi bugun `app/lib/ai-actions.ts` icinde;
   deneyde ayni kodu kullanmak icin ortak bir dosyaya tasinmasi gerekir.
4. Sonuc tablosu ve secim gerekcesi bu belgeye eklenir.
