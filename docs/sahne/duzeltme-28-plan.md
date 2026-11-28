# Duzeltme 28 - ekip kurma: hatalar (Fahri satir 39 - 43)

Hazirlayan: Guven + Claude, 28 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, ilk paket). Goc (migration) YOK.

Durum: DALDA (`duzeltme-28`). Ilk onizleme turu iki sorun cikardi; ikisi de ikinci commit'te duzeltildi, ikinci tur
bekliyor.

## 28-A Ayni kisi ekibe iki kez eklenemez (bulgu 164, 166; Fahri satir 41, 43)

Neden oluyordu:
- Adaylar'daki "Ekibi olustur" her basista TUM secili adaylari ekliyordu; ekip zaten varken ikinci basis ayni
  kisileri yeniden yaziyordu. `crew_members` tablosunda tekrar kisiti yok.
- "Havuzdan ekle" de ekibe bakmiyordu: adaylardan eklenmis kisi havuzdan ikinci kez eklenebiliyordu.
- Onayli ekipte arayuz kilitliydi ama sunucu degildi: Adaylar'dan onayli ekibe uye eklenebiliyordu.

YAPILDI:
- `ekip-actions.ts` `eklemeOnKontrol`: iki ekleme eylemi de once ekibe bakar. Ekip onayli / iptal ise eklemez
  (acik mesajla); ayni kaynak (saglayici ya da havuz kaydi) AYNI ROLDE varsa eklemez. Ayni kisi FARKLI rolde
  eklenebilir (bir kisi iki is ustlenebilir).
- Havuz kaydi bir Kashe uyesine bagliysa (tetikleyici `provider_id` turetir) ve o saglayici bu rolde zaten varsa yeni
  satir geri alinir. Bagli olmayan kayitta kimlik karsilastirilamaz: Ekip sekmesi ayni ADLA biri bu rolde varsa
  eklemeyi durdurur.
- `aday-paneli.tsx`: "Ekibi olustur" yalniz ekipte OLMAYAN secilileri ekler (`tekrariAtla`); ekip varken dugme
  "Ekibe N kisi ekle" / "Ekip sekmesine git" yazar; ekipteki aday kartinda "Ekipte" isareti.
- Veritabani sigortasi (tetikleyici) Duzeltme 31 gocunde.

## 28-B Ekip sekmesinde kisi sayisi ve kilit (bulgu 164; Fahri satir 41)

Neden: "Kac kisi?" yalniz Adaylar'daydi; onayli ekipte "Cikar" dugmesi cizilmiyordu ve kilidi acmanin yolu yoktu.

YAPILDI (`ekip-paneli.tsx`): "Kapsam" kutusunda her rol kendi satirinda, sagda "Kac kisi?" (azalt / artir; ayni eylem
`rolIhtiyaciGuncelle`). Onayli ekipte "Duzenlemeye ac" dugmesi (durum `proposed`'a doner) ve ne yapilacagini soyleyen
not.

## 28-C "Kendi ekibimle devam et" ayri secenek (bulgu 163; Fahri satir 40)

Neden: baslik altinda, yarim sutundaki paragrafin icinde bir baglantiydi; yarim kalan yazi gibi duruyordu.

YAPILDI (`aday-paneli.tsx`): baslik satirinin ALTINDA tam genislikte kart: baslik, tek cumle, belirgin dugme.
Yalniz havuzu olan ajans kurulusunda (eski kosul).

## 28-D Profil hizli bakis penceresi (bulgu 162; Fahri satir 39)

Neden: uc yerdeki "Profili gor" duz baglantiydi, sonuc ekranindan cikariyordu.

YAPILDI: `app/components/profil-hizli-bakis.tsx` + `app/lib/profil-hizli-bakis.ts`. Pencere: foto, ad (ekranin
gosterdigi ad), kategori ve sehir, puan, tanitim, ilk bes hizmet ve fiyat, alti portfoy gorseli; altta "Profili yeni
sekmede ac". Veri pencere acilinca okunur; yalniz yayindaki profilin herkese acik alanlari (RLS). Aday tiklama kaydi
(`markCandidateClicked`) aynen calisir. Yonetici listesinde ayni bilesen Duzeltme 34-F'de.

## 28-E Etkinligi iptal et (bulgu 165; Fahri satir 42)

Neden: uygulamada etkinligi kaldiran hicbir eylem yoktu.

YAPILDI: `etkinlik-actions.ts` `etkinligiIptalEt` + `etkinlik-iptal.tsx`. Etkinlik sayfasinin basliginda "Etkinligi
iptal et" (iki adimli onay). Durum `cancelled` olur; merkezde "Sonuclanmayan" sekmesine duser. FIZIKSEL SILME YOK
(ekip, eslestirme, teklif kayitlari izlenebilir kalsin). Onayli rezervasyonu ya da musterinin onayladigi teklifi olan
etkinlik iptal edilmez. Yetki: RLS `events_update` (sahip ya da `events.manage`).

Acik: dugme simdilik yalniz etkinlik SAYFASINDA; merkezdeki kartta kisa yol Duzeltme 29'da (kart zaten degisecek).

## Dogrulama

- `tsc --noEmit` ve `eslint` (degisen dort dosya + dort yeni dosya) temiz.
- Onizleme turu 1 (28 Kas, `dpl_ASK8qLNgam5qechuw75afHx25cz7`, ilk commit), Lumen, etkinlik `b6398872...`:
  - Hizli bakis: "Profili gor" -> pencere (Can U.: kategori, sehir, puan, tanitim, uc hizmet ve fiyat, bes gorsel,
    "Profili yeni sekmede ac"); Escape kapatiyor, sayfa yerinde kaliyor. TAMAM.
  - "Kendi ekibimle devam et" karti tam genislikte (858 / 954 px), dugme belirgin. TAMAM.
  - Mukerrer: "Ekibe 4 kisi ekle" -> 4 uye; Adaylar'a donunce 4 "Ekipte" isareti ve dugme "Ekip sekmesine git";
    basinca yeni uye EKLENMIYOR (4 uye). TAMAM.
  - Havuzdan ikinci kez: ekipteki "Can Uysal" Videograf rolunde havuzdan secildi -> "Can Uysal bu rolde ekipte zaten
    var.", uye sayisi degismedi. TAMAM (istemci kontrolu; sunucudaki kimlik kontrolu arayuzden tetiklenemedi).
  - Ekip kilidi: dort uye "Onaylandi" -> "Onayla" -> "Ekip - Onaylandi", "Cikar" ve "Kac kisi?" gizli, not gorunuyor;
    "Duzenlemeye ac" -> "Ekip - Onerildi", dugmeler geri geldi. TAMAM.
  - BULUNDU 1: "Kac kisi?" bes denemenin ikisinde TAKILDI (sunucu sayiyi yazdi ama dugmeler sayfa yenilenene kadar
    kapali kaldi). Neden: eylemden sonra ayrica `router.refresh()` cagriliyordu; arka arkaya eylemde gecis
    cozulmuyor. Ayni sayfadaki uye durumu eylemleri (yenileme cagirmayan) dort kez art arda sorunsuz calisti.
    DUZELTILDI (ikinci commit): `router.refresh()` kaldirildi; eylemin `revalidatePath`'i yeterli.
  - BULUNDU 2: "Etkinligi iptal et" onay kutusu panel basliginin icinde acilinca satiri tasiriyordu (kutu 1325 px,
    pencere 1209 px; yatay kaydirma). DUZELTILDI (ikinci commit): onay ayri PENCEREDE aciliyor.
  - Ek (ikinci commit): Ekip sekmesindeki uye kartinda da "Profili gor" hizli bakis penceresini aciyor.
  - Sahne'de kalan veri: test etkinliginin ekibinde 4 onayli uye (Can Uysal, Levent Avci ...), ekip "Onerildi".
- Onizleme turu 2 (yapilacak, ikinci commit): "Kac kisi?" art arda basis; iptal penceresi ve GERCEK iptal (sihirbazla
  acilan atilacak bir etkinlikte); onayli ekibe Adaylar'dan ekleme engeli; 375 px.

## Bu dala giren dokumanlar

Tur 4 plani (`tur-4-plan.md`), bulgular 160 - 181, Duzeltme 27 kapanisi.
