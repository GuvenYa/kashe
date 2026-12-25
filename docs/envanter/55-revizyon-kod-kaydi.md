# 55 - Revizyon plani: kod kaydi

Dal: `revizyon-a` (`tur5-f` uzerinden acildi). Bu dosya, revizyon planinin Kod
kalemlerinin kaydidir: ne eklendi, yerelde nasil dogrulandi, yayina alirken
hangi adimlar gerekir. Plan: Claude Docs "Kashe revizyon plani: TUBITAK karar
metnine gore".

## Sira

`tur5-f` ONCE canliya alinir (uc goc: 20261219100000, 20261222100000,
20261225100000). `revizyon-a` onun ustune gelir.

## R13.1 + R13.2 - test hesabi isareti ve kullanim raporu (25 Aralik 2026)

### Ne eklendi

- Goc `20261226100000_revizyon_r13_test_hesabi_kullanim_raporu.sql`
  - `test_accounts`: yoneticinin isaretledigi test hesaplari. RLS acik,
    politika yok, tablo yetkisi yok; yalniz fonksiyonlar erisir.
  - `test_hesabi_isaretle(p_eposta, p_not)`, `test_hesabi_kaldir(p_profile_id)`:
    yalniz yonetici; ikisi de `admin_audit_log` kaydi yazar
    (`test_account_mark`, `test_account_unmark`).
  - `kullanim_raporu(p_hafta)`: yalniz yonetici; haftalik sayilar (Pazartesi
    baslangicli, Istanbul saati). Test hesaplari ve yonetici hesaplari sayilmaz.
    Tahsilat `null` doner (olculmuyor).
  - `fn_r13_hafta_basi(timestamptz)`: hafta basi yardimcisi.
- Uygulama
  - `app/admin/kullanim/page.tsx`: rapor sayfasi (`/admin/kullanim`).
  - `app/admin/kullanim/actions.ts`, `test-hesabi-yonetimi.tsx`: e-posta ile
    isaretleme ve isareti kaldirma.
  - `app/lib/kullanim-raporu.ts`: tipler ve bicimleme.
  - `app/admin/layout.tsx`: Denetim menusune "Kullanim" baglantisi.
- Testler
  - `asama49-r13-kontrol.sql` (yapi, salt okuma; dal ve uretim): K1-K7 ESIT.
  - `asama49b-r13-davranis.sql` (yalniz dal): 24 test.

### Yerel dogrulama

- Goc iki kez uygulandi (tekrar calistirilabilir).
- asama49: K1-K7 ESIT. asama49b: 24 / 24.
- Bozma denemeleri (5): rapor yonetici denetimi yok -> test 2; rapor test
  hesaplarini sayiyor -> test 18; isaretleme yonetici denetimi yok -> 5, 17,
  18, 23, 24; isaretleme denetim kaydi yazmiyor -> 24; tablo dogrudan acik ->
  test 4 ve asama49 K2, K3. Hepsi yakalandi.
- Regresyon: 34 dosya goc oncesiyle ayni. asama45b 29, asama46b 22,
  asama47b 50, asama48b 72.
- Uygulama: tsc cikis 0; eslint (degisen dosyalar) cikis 0.

### Yayina alirken

1. Sahne: `npx supabase@3 db push --remote` (20261226100000), sonra asama49
   ve asama49b.
2. Onizleme turu: yonetici ile `/admin/kullanim` acilir; bir Sahne hesabi
   e-posta ile isaretlenir, sayilarin dustugu ve isaret kalkinca geri geldigi
   gorulur. (Yonetici hesabi Fahri'nin rehber hesabi oldugu icin bu adimi
   Guven ya da Fahri yapar.)
3. Uretim: goc, sonra asama49 (salt okuma).
4. Uretimdeki test hesaplari sayfadan e-posta ile isaretlenir. SQL ile
   isaretleme YAPILMAZ.

### Acik noktalar

- `analytics_summary` (`/admin/zeka`) ve `/admin/istatistikler` sorgulari test
  hesaplarini hala sayiyor. "Gercek kullanim" icin bakilacak yer simdilik
  yalniz `/admin/kullanim`.
- `app/lib/ai-actions.ts` icindeki `generateListingDescription` hicbir yerden
  cagrilmiyor (ilan modulu kapandi); bir sonraki temizlikte silinecek.
