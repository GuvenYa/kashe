# PDF varliklari (Duzeltme 32)

Bu klasordeki dosyalar sunucuda uretilen PDF'lere gomulur (`app/lib/pdf/belge.ts`). Tarayiciya gitmezler.

| Dosya | Ne | Kaynak |
|---|---|---|
| `Inter-Regular.ttf`, `Inter-SemiBold.ttf` | PDF govde ve baslik yazi tipi | `app/fonts/InterVariable.woff2` (Inter, SIL Open Font License 1.1) dosyasindan uretildi |
| `LICENSE-Inter.txt` | Inter lisansi (yazi tipiyle birlikte durmali) | `app/fonts/LICENSE-Inter.txt` kopyasi |
| `kashe-mark.png` | Kashe isareti, 144 x 189 px | `public/kashe-mark.png` kucultulmus kopyasi |

## Neden ayri yazi tipi dosyasi

- PDF'in yerlesik yazi tipleri (Helvetica ...) Turkce harfleri (g, s, i'nin noktali / noktasiz halleri) cizemez.
- PDF kutuphanesi (pdfkit) degisken yazi tipini (`InterVariable.woff2`) tek agirlikta gomemez; bu yuzden iki sabit
  agirlik (400 ve 600) uretildi.
- Marka yazi tipi Gilroy PDF'e GOMULMEZ (lisansi web kullanimi icin).

## Kapsam (alt kume)

Latin, Latin-1, Latin Extended-A / B (Turkce dahil), Yunan, Kiril, genel noktalama, para birimi isaretleri (TL isareti
dahil), ok ve birkac isaret. Toplam 1096 karakter. Emoji ve diger alfabeler YOK: `app/lib/pdf/metin.ts` bunlari PDF'e
girmeden once ayiklar (emoji atilir, cizilemeyen harf "?" olur).

ONEMLI: `metin.ts` icindeki `CIZILEBILIR` listesi bu dosyalarin karakter haritasindan uretildi. Yazi tipi yeniden
uretilirse liste de yeniden uretilmeli; ikisi ayri duserse PDF'te bos kutu gorunur.

## Yeniden uretim

Python + fonttools (`pip install fonttools brotli`):

```python
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools import subset

ARALIKLAR = [
    (0x0020, 0x007E), (0x00A0, 0x00FF), (0x0100, 0x017F), (0x0180, 0x024F),
    (0x0370, 0x03FF), (0x0400, 0x04FF),
    (0x2010, 0x205E), (0x2070, 0x209F), (0x20A0, 0x20BF), (0x2100, 0x214F),
    (0x2150, 0x215F), (0x2190, 0x2199), (0x2200, 0x222F), (0x2248, 0x2265),
    (0x25A0, 0x25CF), (0x2605, 0x2606), (0x2713, 0x2717),
]
cps = [c for a, b in ARALIKLAR for c in range(a, b + 1)]

for agirlik, stil in [(400, 'Regular'), (600, 'SemiBold')]:
    f = TTFont('app/fonts/InterVariable.woff2')
    eksenler = {a.axisTag: a.defaultValue for a in f['fvar'].axes}
    eksenler['wght'] = agirlik
    if 'opsz' in eksenler:
        eksenler['opsz'] = 14
    f = instancer.instantiateVariableFont(f, eksenler, inplace=False)
    ops = subset.Options()
    ops.layout_features = ['kern', 'mark', 'mkmk', 'ccmp', 'locl', 'tnum']
    ops.hinting = False
    ops.notdef_outline = True
    ops.name_IDs = [0, 1, 2, 3, 4, 5, 6, 13, 14]
    ops.name_languages = [0x409]
    ops.glyph_names = False
    ops.drop_tables += ['STAT', 'DSIG', 'meta']
    s = subset.Subsetter(ops)
    s.populate(unicodes=cps)
    s.subset(f)
    f.flavor = None
    f.save(f'app/lib/pdf/varliklar/Inter-{stil}.ttf')
```

(Uretimde ad tablosu da duzeltildi: aile "Inter", PostScript adi "Inter-Regular" / "Inter-SemiBold".)

`CIZILEBILIR` listesi: uretilen dosyanin `getBestCmap()` anahtarlari ardisik araliklara toplanip `\uXXXX-\uXXXX`
biciminde yazilir.
