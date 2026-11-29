# Duzeltme 29 - Ekip sekmesi yeni duzen, teklif blogu, kapali etkinlik (Fahri satir 43, 44, 47)

Hazirlayan: Guven + Claude, 29 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, ikinci paket). Goc (migration) YOK.

Durum: 29-A / B / C / D URETIMDE (29 Kas; main = sahne = 526506d; uretim `dpl_J61J3ztqc2vDqfJKE7LRojpB8sFe`, Sahne adresi
`dpl_9qSaMEQkNcNM7dnuQ7QYRvwzxFRm`). 29-E (takilma icin bekci) URETIMDE (29 Kas; main = sahne = 786beb0; uretim
`dpl_A281x2kVa4kFH6qhweFAuRdX9qWp`, Sahne adresi `dpl_FtcsCjQDdKXoptfKqH2MjUhsZf56`). 29-F (Next.js 16.4.6
yukseltmesi; bekci ikinci kademe 5 sn) URETIMDE (29 Kas; main = sahne = 123334b). Bulgu 184 KAPANDI: Guven
kashe.net'te kendi tarayicisinda yeniden denedi (30 Kas), sorun yok.

## 29-A Ekip sekmesi: rol seritleri ve uc kaynak (bulgu 166, 167; Fahri satir 43, 44)

Fahri'nin istegi: oneriler, Kashe'de acik profili olan kendi ekibi ve kapali kayitlari AYRI ve belirgin gorunsun;
yatay bir duzen olsun; kayitli kisinin isi (DJ mi sunucu mu) yazsin; ekle - cikar ve kisi sayisi kolay degissin;
"havuz" sozu yerine ajansin adi gecsin; adayin kendi ekibinden oldugu belli olsun.

Onceki duzen: ustte "Kapsam" listesi, altinda TUM uyeler tek sutunda, en altta rol basina "Uye ekle" blogu (adaylar
duz liste, kendi kisiler bir acilir secim kutusunda; kisinin rolu gorunmuyordu).

YAPILDI (`ekip-paneli.tsx`, `ekip-data.ts`, `page.tsx`):
- Her rol bir SERIT: baslikta rol adi, "n/m onayli" (+ onerilen, istege bagli), "Kac kisi?" sayaci. Altinda o rolun
  ekipteki kisileri YAN YANA kartlarda (durum, "Profili gor", "Kilitle", "Not", "Cikar"). En altta "Bu role ekle":
  uc sutun (dar ekranda alt alta):
  1. "Kashe onerileri": eslestirmenin o rol icin onerdigi profesyoneller (uyum yuzdesi, "Profil", "Ekle");
     ajansin kendi kisisi olan adayda "Ekibinden" isareti.
  2. "<Ajans adi> profesyonelleri": ajansin kayitli kisilerinden Kashe'de YAYINDA profili olanlar.
  3. "<Ajans adi> kayitli kisileri": yalniz kurulusun kaydinda duranlar (Kashe profili yok ya da yayinda degil);
     altinda "Kisileri duzenle" baglantisi.
- 2 ve 3'te her kiside ISI (kayitli rolleri) yazar; o roldekiler once gelir, digerleri "Baska rollerdeki N kisiyi
  goster" ile acilir. Secim kutusu kalkti: her satirda "Ekle" dugmesi, ekipteyse "Ekipte" isareti.
- Kaynak ayrimi: kurulus kaydi bir Kashe uyesine bagliysa (`organization_talent_records.talent_id`) saglayici
  `providers.talent_id` ile bulunur; `v_providers_public.is_published` ise 2. sutuna, degilse 3. sutuna duser.
  Yeni sorgular: `kendiEkipBlogu` (uc kucuk okuma; yalniz ajans + `talent.view` + modul acikken) ve kayitlardaki
  rollerin adlari (`service_roles`). Diger okumalarla es zamanli.
- Uye kartindaki kaynak etiketi: "Havuz" -> "Ekibinden", "Pazaryeri" -> "Kashe'den". Bu ekranda "havuz" sozu
  kalmadi; Adaylar'daki "Havuzdan ekle (Ekip sekmesi)" -> "Kendi ekibinden ekle (Ekip sekmesi)".
- Adaylar'da aday kartinda "Ekibinden" isareti (ekip henuz kurulmamisken de calisir: ekip kurulacak kurulusa
  bakilir).
- Ajans olmayan (kisisel / alici kurum) ekipte yalniz "Kashe onerileri" sutunu cizilir (eski kural: K1).
- Rolu ihtiyac listesinden cikarilmis uyeler "Kapsam disindaki uyeler" seridinde.

Veritabani sigortasi (ayni kisinin iki kez eklenmesini engelleyen tetikleyici) Duzeltme 31 gocunde.

## 29-B Etkinlik sayfasinda teklif blogu (bulgu 170; Fahri satir 47)

Neden: verilen teklif yalniz Ekip sekmesinin icinde tek satir baglantiydi; etkinlik sayfasina giren ajans teklifini
goremiyordu.

YAPILDI (`page.tsx`): sekmelerin USTUNDE "Teklif" blogu (her sekmede gorunur): baslik, durum, tutar, alici, "Teklifi
ac". Etkinlige bagli en yeni bes teklif (`proposals.event_id`); RLS geregi yalniz satici kurulusta `proposals.view`
olan gorur. Yalniz ajans etkinliginde okunur. Merkezdeki etkinlik kartinda giden teklif satiri Duzeltme 19-A'dan
beri var; degismedi.

## 29-C Kapali etkinlik salt okunur, kartta iptal kisa yolu (bulgu 182; Fahri satir 42'nin devami)

Neden: iptal edilen / tamamlanan etkinlikte aday secimi, "Ekibi olustur" ve "Kac kisi?" acik kaliyordu; iptal
dugmesi yalniz etkinlik sayfasindaydi.

YAPILDI:
- `page.tsx`: kapali etkinlikte sekmelerin ustunde not; Adaylar ve Ekip panellerine yazma yetkileri KAPALI gider
  (`ekipYazilir`, `ihtiyacDuzenlenir`, `yazabilir`, `teklifYazilir`, `maliyetYazilir`), "Kendi ekibinle" karti
  cizilmez. Iki panelde de "yalniz goruntulenir" notu.
- Sunucu: `createCrew`, uye ekleme on kontrolu (`eklemeOnKontrol`) ve `rolIhtiyaciGuncelle` kapali etkinlikte
  reddeder ("Etkinlik kapali ..."). Uye durumu / cikarma eylemleri arayuzde cizilmez; sunucu kontrolu eklenmedi.
- Merkez: etkinlik kartinda "Etkinligi iptal et" kisa yolu (`Is.iptalEtkinlikId`; sahip ya da kurulusta
  `events.manage`, etkinlik acikken). Ayni onay penceresi ve ayni eylem.

## 29-D Turda bulunan: uye kartindaki kaynak etiketi (ikinci commit)

(Uretim sonrasi Sahne adresinde GORULDU: Can Uysal ve Levent Avci "Ekibinden", Taner Basak ve Cagri Keskin
"Kashe'den", kayittan eklenen Bahar Toprak "Ekibinden"; "Harici" ve "havuz" sozu yok.)

Uye kartindaki etiket `crew_members.pool_origin`'dan okunuyordu: adaylardan eklenen Can Uysal ve Levent Avci ajansin
kendi kisileri olduklari halde "Kashe'den", kurulus kaydindan eklenen Bahar Toprak (Kashe hesabi yok) "Harici"
yaziyordu. Fahri'nin sordugu sey ("benim ekibimden mi") bu degil. DUZELTILDI: `UyeKarti.ekibinden` (kurulus kaydindan
eklendi YA DA saglayicisi ajansin kisilerinden) -> kartta "Ekibinden"; degilse "Kashe'den". Onizlemede GORULMEDI;
uretim sonrasi Sahne adresinde bakilacak.

## 29-E Eylem sonrasi ekranin tazelenmemesi: bekci (bulgu 184)

Uretim sonrasi kontrolde (Sahne adresi, Lumen, 29 Kas) Ekip sekmesinde eylemlerin bir kisminda EKRAN TAKILDI: eylem
sunucuda basarili (yeniden yuklenince uye ekli / cikmis, sayi degismis), "Uye ekibe eklendi." yazisi cikiyor, ama
liste eski halinde ve TUM dugmeler pasif kaliyor; sayfa yenilenene ya da baska sekmeye gecilene kadar duzelmiyor.
Uye ekle, uye cikar ve "Kac kisi?" eylemlerinin ucunde de; temiz sayfada da (olcum kodu yokken). Onizleme turunda
(ayni kod, bir saat once) dokuz eylemde hic gorulmemisti; Duzeltme 28 ilk turundaki "Kac kisi?" takilmasi ve
Duzeltme 08 (#51) "durum tazelenmiyor" bulgusu buyuk olasilikla ayni sey.

Olculenler:
- Eylemin yaniti EKSIKSIZ geliyor (43 KB, akis tamamlaniyor; hata ya da iptal yok); konsolda hata yok.
- Normalde yanit bitince yonlendirici yeni agaci isliyor (`history.replaceState`); takilan eylemde bu HIC olmuyor.
- Uygulama kodundan gelen gezinme / `history` cagrisi yok; ayni yola giden on yuklemeleri engellemek sonucu
  degistirmedi; eylemden sonra durum guncellemesi yapmayan "Kac kisi?" de takiliyor.
- `router.refresh()` uc denemenin birinde kurtarmadi. AYNI adrese gezinme (`router.replace` ya da gecerli sekmeye
  tiklama) dort denemenin dordunde kurtardi (0,7 - 1,4 sn).
- 12 art arda "Kac kisi?" eyleminde 3 takilma; ucu de `router.replace` ile kurtuldu.

Kok neden BULUNAMADI (Next.js 16.2.6 istemci yonlendiricisi yeni agaci isleme koymuyor). Yalniz bu gomulu tarayicida
mi, gercek tarayicida da mi oldugu BILINMIYOR (Guven kendi tarayicisinda deneyecek). Onizleme adreslerinde Vercel
arac cubugu betigi (`vercel.live/.../feedback.js`) yuklu; etkisi olculmedi.

YAPILDI (emniyet agi): `app/lib/tazeleme-bekcisi.ts` `useTazelemeBekcisi`. Eylemin sonucu gelince 2,5 sn'lik bekci
kurulur; sunucudan yeni agac gelirse (sayfanin her cizimde degisen `sunucuDamgasi`) iptal olur, gelmezse sayfa ayni
adreste yeniden okunur (`router.replace`, kaydirma yok). Ekip panelinde dokuz eylem (ekip kur, durum, adaydan /
kayittan ekle, kac kisi, uye durumu, kilit, not, cikar), Adaylar panelinde iki (eslestir, kac kisi). Diger
ekranlardaki eylemler KAPSANMADI; gercek tarayicida da goruluyorsa ortak cozum ayri is.

Onizleme olcumu (29 Kas, `dpl_6co4xF29SbtUxaHuGa1S8LnF6cTi`, a47e57b), Lumen, "Kac kisi?" art arda, 50 eylem:
- 42 eylem olagan (0,95 - 1,4 sn); 8 eylem TAKILDI (yaklasik altida bir).
- Sekiz takilmanin YEDISINI bekci kendiliginden kurtardi: tiklamadan 3,6 - 4,7 sn sonra sayi degisti, dugmeler
  acildi (iz: tik -> 3,0 sn sonra `router.replace` -> 0,7 sn sonra agac islendi).
- BIRINDE (ilk kosunun ikinci eylemi) bekci cagrildi ama ekran 12 sn icinde duzelmedi (eylem sunucuda basariliydi).
- Olagan eylemden sonra bekci bos yere CALISMIYOR (9 sn izlendi, cagri yok).

Ikinci kademe (ikinci commit): ilk kademeden 10 sn sonra yeni agac hala gelmediyse sayfa bastan yuklenir
(`location.reload`). Donmus ekran yeniden yuklemeden kotu. Bu kademe onizlemede GORULMEDI (tetiklemek icin cifte
takilma gerekir); kod yalniz bir zamanlayici.

Uretim sonrasi kontrol (29 Kas, 786beb0):
- kashe.net girissiz: yeni dagitim, `fra1::fra1`, Kesfet 34 sonuc. Uretim sayfasinda Vercel arac cubugu betigi YOK.
- Sahne adresi, Lumen, "Kac kisi?" art arda, iki kosu: IKISINDE de ikinci kademe calisti (sayfa `reload` ile yeniden
  yuklendi, olcum betigi kesildi). Kayitli kosu: 4 olagan eylem (1,1 - 1,4 sn), 1 ilk kademe kurtarmasi (3,6 sn),
  altinci eylemde ekran yaklasik 13 sn donuk kaldi, sonra yeniden yuklendi; eylem sunucuda basariliydi, sayfa
  saglikli acildi. Yani ilk kademenin kurtaramadigi durum onizlemedekinden SIK (iki kosuda iki kez).
- Bunun uzerine ikinci kademe 10 sn -> 5 sn (ana dalda, commit'lenmedi): en kotu durumda donukluk yaklasik 8 sn.
- Vercel arac cubugunu devre disi birakip olcme denemesi SONUC VERMEDI (betik sunucu HTML'inde degil, belge
  isteklerine kenarda ekleniyor; `fetch` ile gelen HTML'de yok, cerceve belgesinde var; cerceveye icerik politikasi
  dayatmak belgeyi engelledi). Arac cubugunun etkisi hala BILINMIYOR.
- Sahne verisi degismedi (`b6398872`: dort uye, her rolde 1 kisi).

## 29-F Kok neden arastirmasi ve Next.js yukseltmesi (bulgu 184)

Guven kendi tarayicisinda, URETIMDE (kashe.net; Vercel arac cubugu yok) denedi (29 Kas): "Kac kisi?" eylemlerinin
yaklasik YARISINDA gecikme, bazen sayfa kendiliginden yenileniyor. Sorun gercek; gomulu tarayiciya ya da arac
cubuguna ozgu degil.

Eylemsiz olcum (Sahne adresi, Lumen, Ekip sekmesi; sunucu eylemi YOK):
- `router.refresh()` 15 cagri: 5'i 8 sn icinde islenmedi (ucte bir); islenenler 0,8 - 1,3 sn.
- Ayni adrese `router.replace` 15 cagri: 1'i islenmedi; islenenler 0,7 - 0,9 sn.
(Ilk olcumun bir bolumu, yarida kesilen onceki olcum betigiyle ust uste bindi; oran yaklasiktir.)
Yani sorun sunucu eylemine ozgu degil: sayfanin TAZELENMESI (akan sunucu agaci) istemcide ara sira isleme konmuyor.

Yukari akis:
- Next.js tartismasi #88767: ayni kalip (`startTransition(async)` icinde `revalidatePath` yazan eylem), araliklarla,
  yalniz uretim derlemesinde; onayli kok neden yok. #82289 ve #87529 benzer.
- React PR #36134 (24 Mart 2026): "pinged lanes" kaydi; askiya alinan gecisin "ping"inin kaybolup gecisin sonsuza
  kadar beklemesi turunden bir hatayi gideriyor.
- Kurulu Next.js 16.2.6'nin icindeki React: `19.3.0-canary-3f0b9e61-20260317` (duzeltmeden ONCE). Guncel kararli
  Next.js 16.4.6'nin icindeki React: `19.3.0-canary-278794d7-20261002` (duzeltmeden SONRA). (Paketlerden okundu.)
- Bir yorumcu sorunun 16.3.3'te de surdugunu yaziyor; yukseltmenin bizdeki durumu cozecegi KESIN DEGIL, olculecek.

YAPILDI (`nextjs-16-4`, 34cbaf5): `next` ve `eslint-config-next` 16.2.6 -> 16.4.6 (surum sabit yazildi; `^` yok).
Vercel derlemesi gecti; `tsc` ve `eslint` temiz.

Onizleme olcumu (29 Kas, Next.js 16.4.6, Lumen, Ekip sekmesi):

| Olcum | 16.2.6 | 16.4.6 |
|---|---|---|
| `router.refresh()` (eylemsiz) | 15'te 5 islenmedi | 30'da 0 (0,7 - 1,5 sn) |
| "Kac kisi?" art arda | 50'de 8 takildi | 30'da 0 (0,9 - 1,4 sn), bekci hic calismadi |
| Uye ekle / cikar art arda | yaklasik 15'te 7 takildi (ayri kosular) | 16'da 0 (1,0 - 1,6 sn), bekci hic calismadi |

Toplam 76 islemde takilma YOK. Kok neden buyuk olasilikla 16.2.6'nin icindeki eski React'ti (kaybolan "ping").
Bekci (29-E) sigorta olarak kaliyor.

Duman turu (ayni onizleme): istemci gezinmesiyle 23 sayfa (ajans paneli, etkinlik merkezi, etkinlik sayfasinin alti
sekmesi, teklifler, yetenek havuzu, musteriler, tedarikciler, gelen RFP'ler, mesajlar, bildirimler, ekibim, islerim,
takvim, sihirbaz, Kashe AI, Kesfet, ilanlar, ana sayfa): hepsi basligiyla acildi (0,8 - 1,9 sn), konsolda hata yok.
`/profil` ajans hesabinda `/ajans`'a yonleniyor (eski davranis). Hizli bakis penceresi, profil sayfasi, girissiz
Kesfet (117 sonuc), `/ilanlar`, `/uye-ol`, `sitemap.xml` 200.

Uretim sonrasi kontrol (29 Kas, 123334b):
- kashe.net girissiz: `window.next.version` 16.4.6, `fra1::fra1`, Kesfet 34 sonuc, konsolda hata yok.
- Sahne adresi (16.4.6), Lumen, Ekip sekmesi: `router.refresh()` 20'de 0 islenmeyen (en cok 1,25 sn); "Kac kisi?"
  20'de 0 takilma, bekci hic calismadi (en cok 1,32 sn). Sahne verisi degismedi.
- Profesyonel hesap (Ilker Sezer) 13 sayfa: profil, islerim, basvurularim, davetlerim, bildirimler, mesajlar,
  takvim, hizmetlerim, paketler, portfoy, deneyim, ilanlar, Kesfet. Hepsi acildi (0,8 - 2,0 sn).
- Musteri hesap (Kaan Erol) 11 sayfa: etkinlik merkezi, gelen teklifler, favoriler, ilanlarim, ilan detayi,
  mesajlar, bildirimler, profil, teklif topla, Kashe AI, yeni ilan. Hepsi acildi (0,5 - 1,2 sn).
- Fahri tablosu K44: "dugmeler gri kalirsa yenile" notu kaldirildi, sorunun giderildigi yazildi.
- GORULMEDI: odeme / premium, yonetici paneli, e-posta ve bildirim gonderimi, 375 px, yazma eylemleri (profesyonel
  ve musteri hesaplarinda yalniz sayfa acilisi).

## Dogrulama

- `tsc --noEmit` ve `eslint` (degisen dosyalar) iki commit'te de temiz.
- Onizleme turu (29 Kas, `dpl_5kZttSrm6CDCNMKkPieJoSLZqVt7`, ilk commit 0f956eb), Lumen, test etkinligi `b6398872`:
  - Ekip: dort rol seridi (Videograf, Ses & Isik, Organizasyon, Sunucu), baslikta "1/1 onayli" ve "Kac kisi?";
    uye karti seridin icinde; "Bu role ekle" uc sutun yan yana (264 px x 3): "Kashe onerileri", "Lumen Produksiyon
    profesyonelleri", "Lumen Produksiyon kayitli kisileri". Sayfada "havuz" sozu YOK. TAMAM.
  - Kiside is yazisi: "Tarik Cakir - Videograf", "Levent Avci - Ses & Isik, Canli Yayin", "Bahar Toprak - Ses & Isik".
    "Baska rollerdeki 4 kisiyi goster" -> 6 satir, dugme "Yalniz bu roldekileri goster". Rolde kayitli kimse yokken
    liste acik ve "Bu rolde kayitli kimse yok; baska rollerdeki kisiler:" notu. TAMAM.
  - Ekle / cikar: "Lumen Produksiyon profesyonelleri"nden Tarik Cakir Videograf'a eklendi ("Uye ekibe eklendi.",
    "1/1 onayli - 1 onerildi", iki kart YAN YANA); iki sutunda da satir "Ekipte"ye dondu (dugme yok). "Cikar" ->
    onay -> "Uye ekipten cikarildi.". Kayitli kisilerden Bahar Toprak Ses & Isik'a eklendi (kartta "Profili gor"
    yok), cikarildi. TAMAM.
  - "Kac kisi?" serit basligindan: Ses & Isik 1 -> 2 ("1/2 onayli", "Tam hizmet" rozeti kalkti) -> 1. TAMAM.
  - "Profil" (ikinci sutun) hizli bakis penceresini aciyor. TAMAM.
  - Adaylar: Can U., Tarik C. ve Levent A. kartlarinda "Ekibinden"; dort "Ekipte"; "Kendi ekibinden ekle (Ekip
    sekmesi)" baglantisi. TAMAM.
  - Teklif blogu sekmelerin ustunde, Adaylar ve Ekip sekmelerinde goruldu: "Revizyon istendi - 60.000 TL - Alici:
    Tur 19-A Musteri", "Teklifi ac". TAMAM. Merkez kartinda teklif satiri zaten vardi (Duzeltme 19-A).
  - Kapali etkinlik (`94f1d394`, iptal): sayfa notu; Adaylar'da "Kac kisi?", "Kashe'den ara" ve "Kendi ekibinle"
    karti yok, "Ekibi olustur" kapali; Ekip'te "Etkinlik kapali oldugu icin ekip kurulamaz.", dugme yok. TAMAM.
  - Sunucu sigortasi (eski sekmeyle): yeni deneme etkinligi `e988ac6b` iki sekmede acikken ucuncu sekmeden iptal
    edildi; eski Adaylar sekmesinde "+" -> "Etkinlik kapali ...; kisi sayisi degistirilemez.", eski Ekip sekmesinde
    "Ekip kur" -> "Etkinlik kapali ...; ekip degistirilemez.", ekip kurulmadi. TAMAM.
  - Merkez: iki acik etkinlik kartinda "Etkinligi iptal et"; deneme etkinliginde pencere -> "Evet, iptal et" ->
    "Sonuclanmayan" 2 -> 3, kart listeden kalkti, takili dugme yok. TAMAM.
  - 375 px: Ekip sekmesi (teklif blogu 24 - 351 px, sayac 186 - 330 px, uye karti ve uc sutun 45 - 330 px alt alta)
    ve merkez karti (kisa yol 247 - 330 px); sayfa 375 px, tasma yok. TAMAM.
  - GORULMEDI: uye ekleme on kontrolunun kapali etkinlik reddi (iptal edilmis etkinlikte ekip gerekir); kisisel /
    alici kurum ekibinde tek sutun; tamamlanmis etkinlik notu.
  - Sahne'de kalan veri: `b6398872` degismedi (4 onayli uye, "Onerildi"); iptal edilmis iki deneme etkinligi
    (`94f1d394`, `e988ac6b`) "Sonuclanmayan"da.
