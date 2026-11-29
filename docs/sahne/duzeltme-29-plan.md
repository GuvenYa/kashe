# Duzeltme 29 - Ekip sekmesi yeni duzen, teklif blogu, kapali etkinlik (Fahri satir 43, 44, 47)

Hazirlayan: Guven + Claude, 29 Kasim 2026. Kaynak: `docs/sahne/tur-4-plan.md` (Tur 4, ikinci paket). Goc (migration) YOK.

Durum: DALDA (`duzeltme-29`), onizleme turu bekliyor.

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

## Dogrulama

- `tsc --noEmit` ve `eslint` (degisen dokuz dosya) temiz.
- Onizleme turu (yapilacak), Lumen ile Sahne'de test etkinligi `b6398872`:
  - Ekip: dort rol seridi; uye kartlari yan yana; "Kac kisi?"; uc kaynak sutunu ve basliklari ("Lumen Produksiyon
    profesyonelleri / kayitli kisileri"); kiside rol yazisi; "Baska rollerdeki N kisi"; "Ekle" -> uye geldi, satirda
    "Ekipte"; ayni kisi ikinci kez eklenemiyor; "Profil" hizli bakis; "Cikar".
  - Adaylar: "Ekibinden" isareti (Lumen'in Kashe'de profili olan kisisi adaylar arasindaysa).
  - Teklif blogu: durum, tutar, alici, "Teklifi ac"; dort sekmede de gorunuyor.
  - Kapali etkinlik (`94f1d394`, iptal): not, Adaylar ve Ekip salt okunur.
  - Merkez: acik etkinlik kartinda "Etkinligi iptal et" (pencere acilir, "Vazgec"); kapali kartta yok.
  - 375 px: serit basligi, uye kartlari, uc sutun alt alta, teklif blogu.
