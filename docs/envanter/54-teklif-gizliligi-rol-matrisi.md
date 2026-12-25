# 54 - Teklif ve fiyat gizliligi: rol ve veri matrisi

Tarih: 25 Aralik 2026
Dayanak sema: `tur5-f` dali (Guvenlik 12 dahil), yerel dogrulama veritabani
Test: `docs/envanter/asama48b-teklif-gizliligi-davranis.sql` (72 test, hepsi GECTI)
Revizyon plani: R8.1 (bu belge), R8.2 (test)

## Soru

Bir saglayicinin verdigi teklifi ve fiyati kim gorur, kim goremez?

## Kisa yanit

- Bir saglayicinin teklifini yalniz teklifi alan musteri gorur; musteri bir
  kurumsa kurum ekibi de gorur. Ayni talebi alan rakip saglayicilar birbirinin
  teklifini, tutarini, gorusmesini ve mesajlarini goremez. Talebin baska
  kimlere gittigini de goremez.
- Ajans teklif dosyasini yalniz satici ajansin yetkili uyeleri ve alici gorur.
  Alici gizli kalemleri goremez. Ic maliyet yalniz satici ajansin sahibine ve
  yonetici rolundeki uyesine, ayri ve kayit tutan bir yoldan acilir.
- Fiyat kiyasi tablosu ve ozeti yalniz platform yoneticisine aciktir.
  Yayimlanan hucrelerin dort sayisi (alt ceyrek, ortanca, ust ceyrek, islem
  sayisi) `price_benchmark_lookup` ile herkese aciktir. Hucre ancak 15 gozlem,
  5 farkli saglayici ve en cok %50 pay kosuluyla yayimlanir (R8.3).
- Girissiz ziyaretci bu verilerin hicbirini goremez. Bilerek acik olan tek
  fiyat, saglayicinin kendi profilinde yayimladigi liste fiyatidir.

## Roller

| Rol | Tanim |
|---|---|
| Alici | Talebi acan ya da teklifi alan musteri |
| Alici kurum ekibi | Alici bir kurumsa, o kurumun uyeleri |
| Teklif sahibi | Teklifi veren saglayici (profesyonel ya da ajans) |
| Satici ajans ekibi | Teklif dosyasini hazirlayan ajansin uyeleri (yetkiye gore) |
| Rakip saglayici | Ayni talebi ya da ayni RFP davetini alan baska saglayici |
| Ilgisiz uye | Talep, gorusme ya da dosyayla iliskisi olmayan, giris yapmis kullanici |
| Yonetici | Platform yoneticisi (`is_admin`) |
| Girissiz | Oturum acmamis ziyaretci |

## Matris

G = gorur, - = goremez, K = yalniz kendi satirini gorur, bos = uygulanmaz.
Parantez icindeki sayilar asama48b test numaralaridir. "(kural)" = politika
bunu soyluyor, bu testte ayrica olculmedi. Numarasiz "-" hucreleri kuraldan
okunmustur (ilgili politika o role hic satir vermiyor).

| Veri | Alici | Alici kurum ekibi | Teklif sahibi / satici | Rakip saglayici | Ilgisiz uye | Yonetici | Girissiz |
|---|---|---|---|---|---|---|---|
| Teklif talebi (ozet, tarih, butce) | G (1) | G (kural) | G, kendisine gonderildigi icin (2) | G, kendisine gonderildigi icin (3) | - (4, 5) | G (7) | - (6) |
| Talebin alici listesi | G, tumu (8) | G (kural) | K (9, 10) | K (11) | - (12) | G, tumu (14) | - (13) |
| Sohbet teklifi ve tutari | G (15) | G (29) | G (16) | - (17, 18, 19) | - (20, 21, 30, 31) | - (23) | - (22) |
| Gorusme ve mesajlar | G (26) | G (kural) | G (kural) | - (24, 27) | - | - (25, 69) | - (28) |
| Rezervasyon tutari | G (32) | G (kural) | G (33) | - | - (34, 35) | G (68) | - (36) |
| Ajans teklif dosyasi ve tutari | G (38) | G (kural) | G, yetkili uye (37); izleyici uye - (65) | - (39, 42) | - (40) | G (63) | - (41) |
| Teklif kalemleri | G, gizli kalem haric (44) | G, gizli kalem haric (kural) | G, tumu (43) | - (45) | - | G, gizli dahil (64) | - |
| Ic maliyet | - (48) | - | Yalniz sahip ve yonetici rolu, yetkili yoldan (47); satis uyesi - (66); izleyici uye - (50); tablo dogrudan kimseye acik degil (46) | - (49) | - | - (67) | - |
| RFP davet listesi | G, tumu (51) | G, tumu (51) | K (52) | - (53) | - (54) | G, tumu (70) | - |
| RFP butce ipucu (alicinin verisi) | G, yetkili yoldan (71) | G, yetkili yoldan (71) | - (56, 72) | - (56, 72) | - | | - |
| Fiyat kiyasi tablosu ve ozeti | - | - | - (57, 60) | - (57, 60) | - | G (59) | - (58) |
| Yayimlanan fiyat araligi (dort sayi, kimlik yok) | G | G | G | G | G | G | G (asama4 T32) |
| Liste fiyati (profilde yayimlanan) | G | G | G | G | G | G | G (62) |

## Dayanak kurallar

| Veri | Kural |
|---|---|
| `quote_requests` | "Customers see own quote requests", "Recipients see quote requests sent to them", "Business members read team quote requests", "Admins see all quote requests" |
| `quote_request_recipients` | "Customers see recipients of own requests", "Recipients see own recipient rows" (`professional_id = auth.uid()`), "Business members read team request recipients", "Admins see all recipients" |
| `quotes` | "Quotes visible to conversation participants", "Business members read team quotes". Yonetici icin politika yok |
| `conversations`, `messages` | `conversations_select_participant`, `messages_select_participant`, kurum ekibi politikalari. Yonetici icin politika yok |
| `bookings` | Taraf, kurum ekibi ve ajans ekibi politikalari; `bookings_select_org` (`can_access_booking_row`, yonetici sarti bunun icinde) |
| `proposals`, `proposal_versions` | `proposals_select` (`can_access_proposal_row`, yonetici sarti bunun icinde), `proposal_versions_select` |
| `proposal_items` | `proposal_items_select`: alici icin `is_visible_to_client` ve gonderilmis surum sarti |
| `internal.*` | Sema `anon` ve `authenticated` rollerine kapali. `public.internal_*` fonksiyonlari yetkiyi `internal.assert_org_permission` ile arar ve erisimi `internal.access_audit` tablosuna yazar |
| `rfp_invites` | `rfp_invites_select` (`can_access_rfp_invite_row`, yonetici sarti bunun icinde) |
| `rfp_items` | Butce ipucu sutunlari `authenticated` rolune verilmemis; alici `rfp_detail` ile okur, davetli ajansin `rfp_detail` ciktisinda ipucu yok |
| `price_benchmarks` | `price_benchmarks_admin_select`; `price_benchmarks_summary` icinde `is_admin` sarti; yayin esigi `fn_faz9b_yayin_esigi()` = 15; R8.3: `fn_r83_en_az_saglayici()` = 5, `fn_r83_en_cok_pay()` = 0.50; yayimlanan hucreler `price_benchmark_lookup` ile herkese acik |

## Bulgular

1. KAPALI - Rakipler arasi sizinti yok. 72 testin hepsi gecti; asagidaki 12
   bozma denemesinin 12'sini test yakaladi.
2. ACIK - Yonetici okumasi kayit altinda degil. Yonetici; teklif taleplerini,
   alici listelerini, ajans teklif dosyalarini (gizli kalemler dahil),
   rezervasyon tutarlarini, RFP davetlerini ve fiyat kiyasini okuyabiliyor.
   Bu okumalar icin kayit tutulmuyor: `admin_audit_log` yalniz yonetici
   islemlerini tutuyor. Sohbet tekliflerini, gorusmeleri, mesajlari ve ic
   maliyeti yonetici de goremiyor. KARAR (25 Aralik 2026): erisim kalir ve
   saglayici guvence metninde (R8.4) acikca yazilir. Okuma kaydi simdilik
   eklenmez; kurucular disinda biri yonetici yetkisi aldiginda yeniden ele
   alinir.
3. ACIK - Fiyat kiyasinda anonimlik. Yayin esigi gozlem sayisina bakiyor;
   farkli saglayici sayisi icin ayri bir kosul yok. DUZELTME (26 Aralik
   2026): ilk yazimda "kiyas yalniz yoneticiye acik" denmisti; dogrusu,
   yayimlanan hucreler `price_benchmark_lookup` ile herkese aciktir. Uretimde
   yayinda hucre olmadigi icin dis etkisi olmadi. KAPANDI: R8.3 (goc
   20261227100000) en az 5 farkli saglayici ve en cok %50 pay kosulunu ekledi.
4. BILGI - Satici ajans icinde ayrim var. Teklif dosyasini yalniz
   `proposals.view` yetkisi olan uyeler gorur (izleyici uye goremez). Ic
   maliyeti yalniz sahip ve yonetici rolu gorur (satis uyesi goremez).
5. BILGI - Veritabani yoneticisi erisimi (servis anahtari, Supabase paneli) bu
   matrisin disindadir; uygulama kullanicilarinin hicbiri bu yolu kullanamaz.

## Bozma denemeleri (25 Aralik 2026, yerel kopya)

Her satirda bir kural bilerek gevsetildi, test calistirildi, kural geri
alindi. "Kalan" sutunu o durumda KALDI veren test numaralaridir.

| Deneme | Sonuc | Kalan testler |
|---|---|---|
| M1 `quotes` herkese acik | 64 / 72 | 17 18 19 20 21 23 30 31 |
| M2 alici listesi herkese acik | 68 / 72 | 9 10 11 12 |
| M3 talepler herkese acik | 70 / 72 | 4 5 |
| M4 gorusme ve mesajlar acik | 68 / 72 | 24 25 27 69 |
| M5 rezervasyonlar acik | 70 / 72 | 34 35 |
| M6 teklif dosyalari acik | 68 / 72 | 39 40 42 65 |
| M7 teklif kalemleri acik (gizli dahil) | 70 / 72 | 44 45 |
| M8 RFP davetleri acik | 69 / 72 | 52 53 54 |
| M9 butce ipucu sutunu acik | 71 / 72 | 56 |
| M10 fiyat kiyasi acik | 71 / 72 | 57 |
| M11 ic sema acik | 71 / 72 | 46 |
| M12 esik alti hucre yayinda | 71 / 72 | 61 |

## Testi calistirma

Yalniz Sahne (dal) veritabaninda calisir; uretimde calistirilmaz. Tek islem,
sonunda ROLLBACK; kalici hicbir sey yazmaz. Beklenen son satir:

```
99|OZET|72 GECTI / 72|72 GECTI / 72|
```

Sahne'de calistirma sirasi: `tur5-f` goclerinin Sahne'ye uygulanmis olmasi
gerekir (Guvenlik 12 dahil). Sahne veritabani acildiginda bu test, asama45-47
dosyalariyla ayni turda calistirilir.
