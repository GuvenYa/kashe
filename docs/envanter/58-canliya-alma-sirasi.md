# 58 - Canliya alma sirasi: tur5-f ve revizyon-a

Yazim: 1 Ocak 2027. Son guncelleme: 2 Ocak 2027 (11. goc: gorulmeden icerik
ulasmaz). Bu belge, Supabase odemesi yapilip iki proje yeniden
acildiginda izlenecek sirayi verir. Uretim `main` dalindadir (`ecb2544`).
Bekleyen is iki daldadir: `tur5-f` (`05c7566`, 6 commit) ve onun uzerine
kurulu `revizyon-a`.

## Karar: tek gecis

`revizyon-a`, `tur5-f` dalinin butun commitlerini icerir ve `db push` bekleyen
butun gocleri tek seferde uygular. Bu yuzden iki dal ayri ayri alinmaz:
gocler `revizyon-a` uzerinden gider, onizleme turu tektir, `main` dalina tek
birlestirme yapilir.

Sira: once Sahne veritabani ve testler, sonra onizleme turu, sonra uretim
veritabani, sonra edge fonksiyonu, en son `main` birlestirmesi. Veritabani
koddan once gider; gocler yeni kodun bekledigi semayi hazirlar.

## Kim ne yapar

- Guven: Supabase projelerini acar, CLI komutlarini calistirir, birlestirir.
- Claude: Sahne'de testleri panel tarayicidaki SQL Editor'da calistirir (her
  Run oncesi proje ref'i dogrulanir), onizleme turunu yapar, uretimde yalniz
  salt-okunur kontrol sorgularini calistirir.

Degismeyen kurallar: uretimde `b` ile biten davranis dosyalari ve `asama4`
ASLA calistirilmaz; goc SQL Editor'a yapistirilmaz; uretimde test verisi
yazilmaz.

## Kapsam

### Gocler (11 dosya, bu sirayla uygulanir)

| Dosya | Ne yapar | Dikkat |
| --- | --- | --- |
| `20261219100000_duzeltme_41_ilanlar_kapanir_herkese_gonder.sql` | Ilanlar bolumu kapanir; Teklif Topla "herkese gonder" ust siniri 50 | Uretimde GERCEK veriye dokunur: acik ilani ya da bekleyen basvurusu olanlara uygulama ici bildirim yazar (ayrinti gocun basliginda). Geri alinmaz |
| `20261222100000_duzeltme_44_musteri_adi_kisa.sql` | Veritabaninin yazdigi bildirim metinlerinde "Ad S." | Tablo, sutun, politika degismez |
| `20261225100000_guvenlik_12_hedef_kontrolu.sql` | Iliski kuran yazma yollarinda hedef kontrolu | - |
| `20261226100000_revizyon_r13_test_hesabi_kullanim_raporu.sql` | `test_accounts`, `kullanim_raporu` | - |
| `20261227100000_revizyon_r83_fiyat_kiyasi_anonimlik.sql` | Fiyat kiyasinda anonimlik kurali | Kurala uymayan eski yayimlanmis hucreler yayindan kalkar |
| `20261228100000_revizyon_r122_kayit_kaynagi.sql` | `signup_sources` ve kayit tetikleyicisi | Gizlilik ve KVKK sayfalarindaki birer madde Fahri onayi bekliyor |
| `20261229100000_revizyon_r64_isletim_etiketleri.sql` | Uc etiket fonksiyonu | Yeni tablo yok |
| `20270101100000_teklif_ucreti_asama_a.sql` | Teklif ucreti Asama A (golge): dort tablo, `quotes` tablosuna iki sutun, teklif ve alici satiri tetikleyicileri, alti RPC | Teklif eklemeyi ETKILER: kontenjani dolan talebe teklif reddedilir (`TU001`). Para hareketi yok. Ayrinti: `59-teklif-ucreti-tasarimi.md` |
| `20270102100000_teklif_ucreti_asama_b_bakiye.sql` | Teklif ucreti Asama B, 1. kisim: saglayici bakiyesi, degismez defter, ucretin ayrilmasi / kesilmesi / iadesi | KAPALI gelir: tahsilat anahtari kapaliyken davranis Asama A ile aynidir, hicbir teklif bakiye istemez. `quotes` tablosuna durum degisimi tetikleyicisi ekler. Ayrinti: belge 59 bolum 5b |
| `20270103100000_teklif_ucreti_teklifsiz_yazisma.sql` | Teklifsiz yazisma kapisi: `conversations` tablosuna bir sutun; sohbet, mesaj, teklif dosyasi ve ekip atamasi tetikleyicileri | Uygulandigi anda YURURLUKTE (tahsilat anahtarindan bagimsiz). Saglayicinin kendi actigi sohbete teklif vermeden yazmasini ve sohbet alanlarina talep disi deger yazmasini reddeder (`TU003`, `TU004`). Onceden acilmis sohbetler etkilenmez; uygulamanin teklif akisi degismez. Ayrinti: belge 59 bolum 6b |
| `20270104100000_teklif_ucreti_gorulmeden_icerik.sql` | Gorulmeden icerik ulasmaz: `quotes.note`, gizleme baslangici, `quotes` ve `messages` tablolarina birer kisitlayici okuma politikasi, kapali sohbet taniminin sikilastirilmasi, saatlik sure sonu isi | Uygulandigi anda YURURLUKTE. Teklif Topla teklifinden sonra musteri teklifi gorene ya da yazana kadar saglayici o sohbete yazamaz; gorulmeden sona eren teklifi musteri okuyamaz. Bu gocten once olusturulmus teklifler gizlenmez. ESKI uygulama koduyla Teklif Topla notu yazilmaz (teklif gider); birlestirme (adim 6) geciktirilmez. Ayrinti: belge 59 bolum 6c |

### Edge fonksiyonu

`send-message-notification` degisti (Tur 5-g, Duzeltme 44: ad bicimi). Uretime
ayrica dagitilir; `db push` fonksiyonu dagitmaz.

### Testler

| Tur | Dosyalar | Nerede | Beklenen |
| --- | --- | --- | --- |
| Kontrol | `asama45`, `asama46`, `asama47`, `asama49`, `asama50`, `asama51`, `asama52`, `asama53`, `asama54`, `asama55`, `asama56` (`-kontrol.sql`) | Sahne ve uretim | Hepsi ESIT. `asama54` K20 satiri (tahsilat acik mi) uretimde `false` olmali |
| Davranis | `asama45b`, `asama46b`, `asama47b`, `asama48b`, `asama49b`, `asama50b`, `asama51b`, `asama52b`, `asama53b`, `asama54b`, `asama55b`, `asama56b` | YALNIZ Sahne | Son satir "N GECTI / N"; 48b 72, 50b 20, 51b 21, 52b 26, 53b 101, 54b 80, 55b 103, 56b 60 (53b, 54b, 55b ve 56b'de ozet satiri 999 numaralidir) |
| Davranis (teklifsiz yazisma kapisinin dokundugu yollar) | `asama27b`, `asama35b`, `asama36b`, `asama39b`, `asama40b`, `asama41b`, `asama44b` | YALNIZ Sahne | Son satir "N GECTI / N" (yerelde 24, 13, 14, 25, 34, 30, 23). `asama35b` ve `asama36b` uygulamanin sohbet guncellemesini yazar; kalirsa DURULUR |
| Davranis (guncellenen) | `asama4`, `asama26b`, `asama28b`, `asama38b` | YALNIZ Sahne | Son satir "N GECTI / N"; asama4 44; asama26b 12 / 26 (beklenen, dosya basindaki nota bakiniz) |

## Adimlar

### 0. On kosul

Supabase odemesi yapilmis ve iki proje de acilmis olmali (Sahne
`ukqhgspaallzjscjodbb`, uretim `qydsooqmflrrwtgawhsv`). Proje acildiktan sonra
birkac dakika beklenir.

R12.2 ile gizlilik ve KVKK sayfalarina eklenen birer madde Fahri'nin onayini
bekliyor. Onay gelmediyse canliya almadan once karar verilir: ya onay
beklenir ya da iki madde cikarilip kayit kaynagi alani kapali tutulur.

```
cd C:\Users\guven.GUVENY\Desktop\kashe
```

```
git status
```

```
git checkout revizyon-a
```

```
git pull origin revizyon-a
```

Calisma agaci temiz olmali (`.claude/` disinda degisiklik yok).

### 1. Sahne veritabani

```
npx supabase@3 link --project-ref ukqhgspaallzjscjodbb
```

```
npx supabase@3 migration list --remote
```

Uzak tarafta eksik gorunen 11 dosya yukaridaki tabloyla ayni olmali. Baska bir
dosya eksik ya da fazla gorunuyorsa DURULUR.

```
npx supabase@3 db push --remote
```

Komut uygulayacagi dosyalari listeler; liste 11 dosyaysa `y` yanitlanir.

### 2. Sahne testleri (Claude)

Once kontrol dosyalari, sonra davranis dosyalari calisir. Bir dosya FARKLI ya
da eksik GECTI verirse DURULUR; uretime gecilmez.

Teklif ucreti gocu teklif eklemeye tetikleyici ekledigi icin, teklif akisina
dokunan onceki davranis dosyalari da (yukaridaki tablonun tamami) goc
uygulandiktan SONRA kosulur. Yerel test veritabaninda goc oncesi ve sonrasi
sonuclar aynidir (28 dosya, 742 GECTI). Asama B gocu tahsilat kapali geldigi
icin bu sonuclari degistirmez (yerelde dogrulandi).

Teklifsiz yazisma kapisi gocu sohbet, mesaj, teklif dosyasi ve ekip atamasi
yazimina tetikleyici ekler; bu yollara dokunan onceki dosyalar (tablodaki son
satir) da gocten SONRA kosulur. Yerelde 28 dosyanin sonucu bu gocten sonra da
aynidir (742 GECTI).

Gorulmeden icerik ulasmaz gocu `quotes` ve `messages` okumasina kisitlayici
politika ekler. Yerelde 28 dosyanin sonucu bu gocten sonra da aynidir. Sahne'de
bir dosya bu gocten sonra farkli sonuc verirse once okuma politikalarindan
suphelenilir (sorun cikarsa bolumundeki iki `DROP POLICY`).

### 3. Onizleme turu (Claude, Sahne verisiyle)

Adres: `https://kashe-git-revizyon-a-guvenyapicioglu-8124s-projects.vercel.app`

tur5-f maddeleri (kaynak: commit basliklari; ayrinti `docs/sahne` altindaki
test rehberinde):

- `/ilanlar` kapanis sayfasini gosterir; menude Ilanlar yok (Duzeltme 41).
- Teklif Topla formunda "uyan herkese (en cok 50)" secenegi var; sehir
  secilmeden gonderilemez (Duzeltme 41).
- Brief'te gorusme tercihi alani var (Duzeltme 43).
- Profesyonel tarafinda musteri adi "Ad S."; onayli rezervasyonda tam ad
  (Duzeltme 44).
- Fiyat sayfasinda Plus paketi var (Duzeltme 45).
- Kategori sayfalarinda duvar gorselleri yukleniyor (Duzeltme 35).

revizyon-a maddeleri:

- `/admin/kullanim` acilir, sayilar ve "Kayit kaynagi" karti gorunur (yalniz
  goruntuleme; Sahne'deki tek yonetici hesabi Fahri'nin rehber hesabidir).
- `/admin/zeka`: Saglayici sutunu ve "Anonimlik kuralina takilan" tablosu.
- `/uye-ol?rol=profesyonel&utm_source=deneme`: "Kashe'yi nereden duydun?"
  alani gorunur (kayit yapilmaz).
- Onayli bir rezervasyonda "Takvime ekle" `.ics` dosyasi indirir; baska
  uyenin rezervasyon adresine `/takvim` eklenince dosya inmez.
- `/fiyatlandirma`: "komisyon almaz" notu; premium kampanyasi 3 ay.
- `/yardim` ve ana sayfa SSS: komisyon ve odeme yanitlari.
- `/kazanclarim`: iki kart (toplam kazanc, tamamlanan is), tabloda tek tutar
  sutunu. `/profil`: gelir kutularinda "net" ibaresi yok.
- `/premium`: sure seciminde yalniz 1 ay ve 3 ay; varsayilan 3 ay.

Teklif ucreti (Asama A; Sahne fikstur hesaplariyla, ayrinti belge 59 bolum 7):

- Saglayici `/teklif-talepleri`: yanit bekleyen talep kartinda "0/5 teklif
  verildi" yazar. "Teklif ver" penceresinde ucret kutusu cikar (kacinci
  teklif, "olacakti" ucreti, ucretin dayanagi, musteri satiri).
- Teklif gider; kart "Teklifi gor" olur. Ayni saglayici sohbetten duzeltilmis
  teklif gonderir: kutu "daha once teklif verdin" der.
- Musteri teklifi `/teklif-taleplerim` ve sohbette gorur. Sonra saglayici
  tarafinda `/tekliflerim`, `/islerim` ve sohbetteki teklif kartinda "Musteri
  gordu" cikar. Musteri sayfalarinda ucretle ilgili hicbir sey gorunmez.
- Musteri teklifi kabul eder; rezervasyon olusur (teklif akisi bozulmadi).
- `/admin/teklif-ucretleri` acilir: ozet, ayarlar, kademeler. Yalniz
  goruntuleme: Sahne'deki tek yonetici Fahri'nin rehber hesabidir; kaydet
  dugmelerine basilmaz.
- Sohbet ici teklifin musteriye giden e-postasinda ve anlik bildiriminde
  tutar yazmaz (sablon koddan okunur; gercek adrese e-posta gonderilmez).
- Yazisma kapisi (Sahne fikstur hesaplariyla): saglayici, ilk kez yazisilan
  bir musterinin talebine teklif verir ("Teklif notun" alani dolu). Teklif
  gider, sohbet acilir; teklif kartinda "Not" gorunur, ayri not mesaji YOKTUR.
  Sayfanin ustunde "Bu sohbette yazisma, musteri teklifini gordugunde ya da
  sana yazdiginda acilir" aciklamasi cikar; mesaj gonderme denemesi ayni
  iletiyle reddedilir. Musteri sohbeti acar (teklifi ve notu gorur); saglayici
  sayfayi yeniler: aciklama kalkar, mesaj gider.
- Gizleme: saglayici baska bir musterinin talebine teklif verip musteri
  gormeden geri ceker. Musteri hesabiyla sohbette yalniz "Teklif geri cekildi"
  satiri gorunur; teklif karti, tutar ve not gorunmez; `/teklif-taleplerim`
  sayfasinda o teklif listelenmez. Saglayici kendi sohbetinde karti gorur.
- Var olan sohbetle (musterinin daha once yazdigi) teklif verme de hatasiz
  tamamlanir; orada yazisma kapali degildir. "Konusma acilamadi" iletisi
  cikarsa DURULUR. Kapinin reddettigi diger yollar arayuzde yoktur; onlari
  `asama55b` ve `asama56b` sinar.
- Asama B kapali: `/admin/teklif-ucretleri` sayfasindaki "Bakiye ve
  tahsilat" karti "Tahsilat kapali" der. Teklif pencerelerindeki ucret
  kutusunda bakiyeyle ilgili satir CIKMAZ. Tahsilat anahtari Sahne'de de
  acilmaz (acilirsa bakiyesi olmayan fikstur hesaplari teklif veremez).
- Bakiye ekranlari (yalniz goruntuleme): saglayici hesabiyla `/bakiye`
  "Teklif ucreti tahsilati henuz baslamadi" der; musteri hesabiyla ayni adres
  "yalnizca profesyonel ve ajans hesaplari" der. Yonetici hesabiyla
  `/admin/bakiyeler` acilir: Tahsilat "Kapali", liste bos; menude "Bakiyeler"
  var. Hicbir dugmeye basilmaz (yukleme, iade ve tahsilat anahtari gercek
  kayit yazar).

### 4. Uretim veritabani

Sahne testleri ve onizleme turu temizse:

```
npx supabase@3 link --project-ref qydsooqmflrrwtgawhsv
```

```
npx supabase@3 migration list --remote
```

```
npx supabase@3 db push --remote
```

Liste yine ayni 11 dosya olmali; degilse `n` yanitlanir ve DURULUR.

Ardindan Claude uretimde YALNIZ kontrol dosyalarini calistirir (`asama45`,
`asama46`, `asama47`, `asama49`, `asama50`, `asama51`, `asama52`, `asama53`,
`asama54`, `asama55`, `asama56`); hepsi ESIT olmali. `asama54` K20 satiri `false` gostermelidir
(tahsilat kapali).

### 5. Edge fonksiyonu (uretim)

```
npx supabase@3 functions deploy send-message-notification --project-ref qydsooqmflrrwtgawhsv
```

### 6. Birlestirme

```
git checkout main
```

```
git pull origin main
```

```
git merge revizyon-a
```

```
git push origin main
```

Vercel uretim dagitimi kendiliginden baslar; READY olana kadar beklenir.

### 7. Uretimde kontrol (yalniz goruntuleme)

Girissiz: ana sayfa, `/fiyatlandirma`, `/yardim`, `/ilanlar`, `/uye-ol`.
Ilan ayrinti ve profil sayfalari (`/p/<id>`) acilmaz.

Guven yonetici hesabiyla `/admin/kullanim` sayfasini acar ve test hesaplarini
isaretler. Sonra `/admin/teklif-ucretleri` sayfasinda "Ucretsiz donemin son
gunu" alanina canliya cikis + 3 ay tarihini yazar ve kaydeder. Uretime SQL
ile veri yazilmaz.

### 8. Sahne'ye geri baglan

```
npx supabase@3 link --project-ref ukqhgspaallzjscjodbb
```

```
git checkout revizyon-a
```

## Sorun cikarsa

- Goc uretimde hata verirse: `db push` durur, sonraki dosyalar uygulanmaz.
  Birlestirme YAPILMAZ; eski kod uretimde calismaya devam eder. Hata Sahne'de
  yeniden uretilir, duzeltme yeni bir goc dosyasi olarak yazilir.
- Birlestirmeden sonra uygulama hatasi cikarsa: Vercel'de onceki dagitima
  donulur. Gocler geri alinmaz; gerekirse ileri dogru duzeltme gocu yazilir.
- `20261219100000` uretimde bildirim yazdigi icin ikinci kez
  calistirilmamalidir; `db push` uygulanmis gocu yeniden calistirmaz.
- Teklif ucreti gocunden sonra uretimde teklif eklenemiyorsa (kontenjan
  disinda bir hata): ucret tetikleyicileri yeni bir goc dosyasiyla
  kapatilir, tablolar ve kayitlar yerinde kalir. Dosyanin icerigi:
  `ALTER TABLE public.quotes DISABLE TRIGGER trg_tu_teklif;` ve
  `ALTER TABLE public.quote_request_recipients DISABLE TRIGGER trg_tu_alici_teklif;`
  Goc her zamanki yolla (`db push`) uygulanir; SQL Editor'a yapistirilmaz.
- Asama B gocunden sonra teklifin durumu degistirilemiyorsa (kabul, ret,
  geri cekme): ayni yolla `ALTER TABLE public.quotes DISABLE TRIGGER
  trg_tu_teklif_durum;` iceren bir goc uygulanir. Tahsilat zaten kapalidir;
  bakiye tablolari bostur, baska adim gerekmez.
- Teklifsiz yazisma kapisi gocunden sonra mesru bir islem reddediliyorsa
  (teklif verirken "Konusma acilamadi", mesajda ya da atamada "once teklif
  gondermen gerekiyor"): ayni yolla ilgili tetikleyiciyi kapatan bir goc
  uygulanir. Sohbet acma: `ALTER TABLE public.conversations DISABLE TRIGGER
  trg_tu_sohbet_ekleme;` (kapatilirsa yeni sohbetler isaretlenmez, kapi
  onlarda calismaz). Sohbet guncelleme: `trg_tu_sohbet_guncelleme`. Mesaj:
  `ALTER TABLE public.messages DISABLE TRIGGER trg_tu_teklifsiz_mesaj;`.
  Teklif dosyasi: `trg_tu_teklif_dosyasi_sohbeti` (`proposals`). Atama:
  `trg_tu_atama_sohbeti` (`conversation_assignees`). Sutun ve fonksiyonlar
  yerinde kalir.
- Gorulmeden icerik ulasmaz gocunden sonra musteri, gormesi gereken bir
  teklifi ya da teklif kartini goremiyorsa: ayni yolla `DROP POLICY
  quotes_gorulmeden_biten_gizli ON public.quotes;` ve `DROP POLICY
  messages_gizli_teklif_mesaji ON public.messages;` iceren bir goc uygulanir;
  okuma eski haline doner, baska hicbir sey degismez. Saglayici Teklif Topla
  teklifinden sonra hic yazamiyorsa (musteri gordugu halde) ilgili tetikleyici
  bir onceki maddedeki gibi kapatilir.

## Canliya cikis tarihine bagli isler

- Teklif ucreti canliya cikistan sonra 3 ay alinmaz (1 Ocak 2027 karari).
  Canliya cikis tarihi `55-revizyon-kod-kaydi.md` dosyasina yazilir; ucretin
  baslayacagi gun bu tarihten 3 ay sonradir. O gune kadar teklif ucreti kodu,
  odeme kurulusu sozlesmesi, bakiye ve fatura akisi ile hukuk metinleri hazir
  olmalidir. Bakiye cekirdegi yazildi (Asama B, 1. kisim); tahsilat anahtari,
  2. kisim (odeme, ekranlar, fatura) tamamlanmadan ACILMAZ.
- Ucretsiz donemin son gunu (canliya cikis + 3 ay) `/admin/teklif-ucretleri`
  sayfasindan yazilir (adim 7). Yazilana kadar ucretsiz donem acik sayilir.
  Uretime SQL ile yazilmaz.
- Premium lansman kampanyasi da 3 aydir (`LANSMAN_UCRETSIZ_AY`).
- Canli acildiktan sonra: R10.3 yedekten geri yukleme denemesi, R6.2
  etiketleme testi, R3.2 model deneyi, R12.1 kampanya baglantilari.
