# 58 - Canliya alma sirasi: tur5-f ve revizyon-a

Yazim: 1 Ocak 2027. Bu belge, Supabase odemesi yapilip iki proje yeniden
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

### Gocler (7 dosya, bu sirayla uygulanir)

| Dosya | Ne yapar | Dikkat |
| --- | --- | --- |
| `20261219100000_duzeltme_41_ilanlar_kapanir_herkese_gonder.sql` | Ilanlar bolumu kapanir; Teklif Topla "herkese gonder" ust siniri 50 | Uretimde GERCEK veriye dokunur: acik ilani ya da bekleyen basvurusu olanlara uygulama ici bildirim yazar (ayrinti gocun basliginda). Geri alinmaz |
| `20261222100000_duzeltme_44_musteri_adi_kisa.sql` | Veritabaninin yazdigi bildirim metinlerinde "Ad S." | Tablo, sutun, politika degismez |
| `20261225100000_guvenlik_12_hedef_kontrolu.sql` | Iliski kuran yazma yollarinda hedef kontrolu | - |
| `20261226100000_revizyon_r13_test_hesabi_kullanim_raporu.sql` | `test_accounts`, `kullanim_raporu` | - |
| `20261227100000_revizyon_r83_fiyat_kiyasi_anonimlik.sql` | Fiyat kiyasinda anonimlik kurali | Kurala uymayan eski yayimlanmis hucreler yayindan kalkar |
| `20261228100000_revizyon_r122_kayit_kaynagi.sql` | `signup_sources` ve kayit tetikleyicisi | Gizlilik ve KVKK sayfalarindaki birer madde Fahri onayi bekliyor |
| `20261229100000_revizyon_r64_isletim_etiketleri.sql` | Uc etiket fonksiyonu | Yeni tablo yok |

### Edge fonksiyonu

`send-message-notification` degisti (Tur 5-g, Duzeltme 44: ad bicimi). Uretime
ayrica dagitilir; `db push` fonksiyonu dagitmaz.

### Testler

| Tur | Dosyalar | Nerede | Beklenen |
| --- | --- | --- | --- |
| Kontrol | `asama45`, `asama46`, `asama47`, `asama49`, `asama50`, `asama51`, `asama52` (`-kontrol.sql`) | Sahne ve uretim | Hepsi ESIT |
| Davranis | `asama45b`, `asama46b`, `asama47b`, `asama48b`, `asama49b`, `asama50b`, `asama51b`, `asama52b` | YALNIZ Sahne | Son satir "N GECTI / N"; 48b 72, 50b 20, 51b 21, 52b 26 |
| Davranis (guncellenen) | `asama4`, `asama26b`, `asama28b`, `asama38b` | YALNIZ Sahne | Son satir "N GECTI / N"; asama4 44 |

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

Uzak tarafta eksik gorunen 7 dosya yukaridaki tabloyla ayni olmali. Baska bir
dosya eksik ya da fazla gorunuyorsa DURULUR.

```
npx supabase@3 db push --remote
```

Komut uygulayacagi dosyalari listeler; liste 7 dosyaysa `y` yanitlanir.

### 2. Sahne testleri (Claude)

Once kontrol dosyalari, sonra davranis dosyalari calisir. Bir dosya FARKLI ya
da eksik GECTI verirse DURULUR; uretime gecilmez.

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

Liste yine ayni 7 dosya olmali; degilse `n` yanitlanir ve DURULUR.

Ardindan Claude uretimde YALNIZ kontrol dosyalarini calistirir (`asama45`,
`asama46`, `asama47`, `asama49`, `asama50`, `asama51`, `asama52`); hepsi ESIT
olmali.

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
isaretler. Uretime SQL ile veri yazilmaz.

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

## Canliya cikis tarihine bagli isler

- Teklif ucreti canliya cikistan sonra 3 ay alinmaz (1 Ocak 2027 karari).
  Canliya cikis tarihi `55-revizyon-kod-kaydi.md` dosyasina yazilir; ucretin
  baslayacagi gun bu tarihten 3 ay sonradir. O gune kadar teklif ucreti kodu,
  odeme kurulusu sozlesmesi, bakiye ve fatura akisi ile hukuk metinleri hazir
  olmalidir.
- Premium lansman kampanyasi da 3 aydir (`LANSMAN_UCRETSIZ_AY`).
- Canli acildiktan sonra: R10.3 yedekten geri yukleme denemesi, R6.2
  etiketleme testi, R3.2 model deneyi, R12.1 kampanya baglantilari.
