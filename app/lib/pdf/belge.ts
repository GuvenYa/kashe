import { readFileSync } from 'node:fs';
import path from 'node:path';
import PDFDocument from 'pdfkit';
import { pdfMetni } from './metin';

/**
 * PDF BELGE CIZICISI (Duzeltme 32).
 *
 * Tek is: hazir bir belge tarifini (`PdfBelgesi`) A4 PDF'e cizer. Veri OKUMAZ,
 * tutar HESAPLAMAZ, metin URETMEZ; hepsi cagiranin (`teklif-pdf.ts`) isidir.
 * Boylece pazaryeri teklif ozeti ve ajans teklif dosyasi ayni cizimi kullanir.
 *
 * YAZI TIPI: Inter (OFL), depodaki `app/fonts/InterVariable.woff2` dosyasindan
 * uretilmis iki sabit alt kume (`varliklar/`). PDF'in kendi yazi tipleri
 * (Helvetica ...) Turkce harfleri (ğ, ş, ı, İ) cizemedigi icin KULLANILMAZ.
 * Marka yazi tipi Gilroy PDF'e GOMULMEZ (lisansi web icin).
 *
 * DOSYA YOLU: `process.cwd()` + sabit metin. Next.js bu kalibi derlemede
 * izler ve dosyalari sunucu islevine koyar; `next.config.ts` icindeki
 * `outputFileTracingIncludes` ayni dosyalari ayrica garantiye alir.
 *
 * Yalniz SUNUCUDA calisir (`node:fs`); istemci bileseninden import edilmez.
 */

export type PdfAlan = {
  etiket: string;
  deger: string;
  /** Uzun deger (yer, adres): satirin tamamini kaplar. */
  genis?: boolean;
};

export type PdfTaraf = {
  etiket: string;
  ad: string;
  altSatir?: string | null;
};

export type PdfKalem = {
  aciklama: string;
  altSatir?: string | null;
  adet: string;
  birimFiyat: string;
  toplam: string;
};

export type PdfToplamSatiri = {
  etiket: string;
  deger: string;
  /** Sonuc satiri: dolgulu bant, kalin yazi. */
  vurgu?: boolean;
};

export type PdfBolum =
  | { tur: 'alanlar'; baslik: string; alanlar: PdfAlan[] }
  | { tur: 'metin'; baslik: string; metin: string }
  | { tur: 'kalemler'; baslik: string; kalemler: PdfKalem[]; bosMetin: string }
  | {
      tur: 'toplamlar';
      satirlar: PdfToplamSatiri[];
      /** Blok sayfa genisligini kaplar (tek tutarli belge). */
      genis?: boolean;
      not?: string | null;
    };

export type PdfBelgesi = {
  /** PDF ust verisindeki baslik (okuyucunun sekmesinde gorunur). */
  dosyaBasligi: string;
  /** Sol ustte Kashe isareti ve adi. Ajansin kendi belgesinde false. */
  marka: boolean;
  ustEtiket: string;
  baslik: string;
  altBaslik?: string | null;
  /** Sag ust kose: belge no, tarih, durum. */
  kunye: PdfAlan[];
  taraflar: PdfTaraf[];
  bolumler: PdfBolum[];
  /** Her sayfanin altindaki uyari cumlesi. */
  altNot: string;
  /** Alt bilginin ikinci satiri (kaynak ve uretim zamani). */
  altBilgi: string;
};

const RENK = {
  murekkep: '#040D26',
  soluk: '#4A5163',
  silik: '#828693',
  cizgi: '#E1E2E5',
  cizgiKoyu: '#CDCFD4',
  zemin: '#EDF2FA',
  vurgu: '#FA0B96',
} as const;

const KENAR = { sol: 50, sag: 50, ust: 48, alt: 70 } as const;
const DUZ = 'kashe-duz';
const KALIN = 'kashe-kalin';
const RAKAM = { features: ['tnum' as const] };

type Varliklar = { duz: Buffer; kalin: Buffer; isaret: Buffer | null };
let onbellek: Varliklar | null = null;

function varliklar(): Varliklar {
  if (onbellek) return onbellek;
  const duz = readFileSync(
    path.join(process.cwd(), 'app/lib/pdf/varliklar/Inter-Regular.ttf')
  );
  const kalin = readFileSync(
    path.join(process.cwd(), 'app/lib/pdf/varliklar/Inter-SemiBold.ttf')
  );
  // Isaret okunamazsa belge yine uretilir (yalniz ad yazilir).
  let isaret: Buffer | null = null;
  try {
    isaret = readFileSync(
      path.join(process.cwd(), 'app/lib/pdf/varliklar/kashe-mark.png')
    );
  } catch (e) {
    console.error('[pdf] isaret okunamadi', e);
  }
  onbellek = { duz, kalin, isaret };
  return onbellek;
}

type Belge = InstanceType<typeof PDFDocument>;

function buyukHarf(m: string): string {
  return m.toLocaleUpperCase('tr');
}

/** Sayfada `yukseklik` kadar yer yoksa yeni sayfa acar. */
function yerAc(doc: Belge, yukseklik: number): boolean {
  if (doc.y + yukseklik > doc.page.height - doc.page.margins.bottom) {
    doc.addPage();
    return true;
  }
  return false;
}

function yatayCizgi(doc: Belge, y: number, renk: string, kalinlik = 0.75) {
  doc
    .moveTo(KENAR.sol, y)
    .lineTo(doc.page.width - KENAR.sag, y)
    .lineWidth(kalinlik)
    .strokeColor(renk)
    .stroke();
}

function kucukEtiket(
  doc: Belge,
  metin: string,
  x: number,
  y: number,
  genislik: number,
  hiza: 'left' | 'right' = 'left',
  renk: string = RENK.soluk
) {
  doc
    .font(KALIN)
    .fontSize(7)
    .fillColor(renk)
    .text(buyukHarf(metin), x, y, {
      width: genislik,
      align: hiza,
      characterSpacing: 0.8,
    });
}

function bolumBasligi(doc: Belge, metin: string, genislik: number) {
  // Baslik sayfa sonunda yalniz kalmasin: altinda en az iki satir yer olsun.
  yerAc(doc, 40);
  kucukEtiket(doc, metin, KENAR.sol, doc.y, genislik);
  doc.y += 6;
}

function ustBolum(doc: Belge, belge: PdfBelgesi, v: Varliklar, genislik: number) {
  const sagGenislik = 190;
  const solGenislik = genislik - sagGenislik - 20;
  const sagX = KENAR.sol + genislik - sagGenislik;
  let y = KENAR.ust;

  if (belge.marka) {
    let adX = KENAR.sol;
    if (v.isaret) {
      doc.image(v.isaret, KENAR.sol, y - 1, { height: 19 });
      adX = KENAR.sol + 21;
    }
    doc
      .font(KALIN)
      .fontSize(14)
      .fillColor(RENK.murekkep)
      .text('Kashe', adX, y + 1, { lineBreak: false });
    y += 34;
  }

  // Sol: etiket, baslik, alt baslik
  kucukEtiket(doc, belge.ustEtiket, KENAR.sol, y, solGenislik, 'left', RENK.vurgu);
  doc
    .font(KALIN)
    .fontSize(20)
    .fillColor(RENK.murekkep)
    .text(pdfMetni(belge.baslik, { enFazla: 120 }), KENAR.sol, y + 13, {
      width: solGenislik,
      lineGap: 1,
    });
  if (belge.altBaslik) {
    doc
      .font(DUZ)
      .fontSize(11)
      .fillColor(RENK.soluk)
      .text(pdfMetni(belge.altBaslik, { enFazla: 200 }), KENAR.sol, doc.y + 3, {
        width: solGenislik,
        lineGap: 1.5,
      });
  }
  const solAlt = doc.y;

  // Sag: kunye (etiket ustte, deger altta; saga yasli)
  let ky = y;
  for (const alan of belge.kunye) {
    kucukEtiket(doc, alan.etiket, sagX, ky, sagGenislik, 'right', RENK.silik);
    doc
      .font(DUZ)
      .fontSize(9.5)
      .fillColor(RENK.murekkep)
      .text(pdfMetni(alan.deger, { enFazla: 80 }), sagX, ky + 10, {
        width: sagGenislik,
        align: 'right',
      });
    ky = doc.y + 7;
  }

  doc.y = Math.max(solAlt, ky - 7) + 16;
  yatayCizgi(doc, doc.y, RENK.cizgiKoyu);
  doc.y += 18;
}

function taraflar(doc: Belge, liste: PdfTaraf[], genislik: number) {
  if (liste.length === 0) return;
  const bosluk = 12;
  const dolgu = 12;
  const kutu = (genislik - bosluk * (liste.length - 1)) / liste.length;
  const icGenislik = kutu - dolgu * 2;

  const olcu = liste.map((t) => {
    const ad = pdfMetni(t.ad, { enFazla: 120 }) || '—';
    const alt = t.altSatir ? pdfMetni(t.altSatir, { enFazla: 160 }) : '';
    doc.font(KALIN).fontSize(11.5);
    const adYuksekligi = doc.heightOfString(ad, { width: icGenislik });
    doc.font(DUZ).fontSize(9);
    const altYuksekligi = alt
      ? doc.heightOfString(alt, { width: icGenislik }) + 3
      : 0;
    return { ad, alt, adYuksekligi, altYuksekligi };
  });
  const yukseklik =
    dolgu * 2 +
    12 +
    Math.max(...olcu.map((o) => o.adYuksekligi + o.altYuksekligi));

  yerAc(doc, yukseklik + 8);
  const y = doc.y;
  liste.forEach((t, i) => {
    const x = KENAR.sol + i * (kutu + bosluk);
    doc.roundedRect(x, y, kutu, yukseklik, 6).fill(RENK.zemin);
    kucukEtiket(doc, t.etiket, x + dolgu, y + dolgu, icGenislik);
    doc
      .font(KALIN)
      .fontSize(11.5)
      .fillColor(RENK.murekkep)
      .text(olcu[i].ad, x + dolgu, y + dolgu + 12, { width: icGenislik });
    if (olcu[i].alt) {
      doc
        .font(DUZ)
        .fontSize(9)
        .fillColor(RENK.soluk)
        .text(olcu[i].alt, x + dolgu, doc.y + 3, { width: icGenislik });
    }
  });
  doc.y = y + yukseklik + 22;
}

function alanlarBolumu(
  doc: Belge,
  bolum: Extract<PdfBolum, { tur: 'alanlar' }>,
  genislik: number
) {
  const dolu = bolum.alanlar
    .map((a) => ({ ...a, deger: pdfMetni(a.deger, { enFazla: 300 }) }))
    .filter((a) => a.deger !== '');
  if (dolu.length === 0) return;
  bolumBasligi(doc, bolum.baslik, genislik);

  // Satirlara ayir: genis alan tek basina, digerleri ikiserli.
  const satirlar: (typeof dolu)[] = [];
  let bekleyen: typeof dolu = [];
  for (const a of dolu) {
    if (a.genis) {
      if (bekleyen.length) satirlar.push(bekleyen);
      bekleyen = [];
      satirlar.push([a]);
    } else {
      bekleyen.push(a);
      if (bekleyen.length === 2) {
        satirlar.push(bekleyen);
        bekleyen = [];
      }
    }
  }
  if (bekleyen.length) satirlar.push(bekleyen);

  const bosluk = 20;
  const yarim = (genislik - bosluk) / 2;
  for (const satir of satirlar) {
    const hucreGenisligi = satir[0].genis ? genislik : yarim;
    doc.font(DUZ).fontSize(10.5);
    const yukseklik =
      11 +
      Math.max(
        ...satir.map((a) =>
          doc.heightOfString(a.deger, { width: hucreGenisligi, lineGap: 1.5 })
        )
      );
    yerAc(doc, yukseklik + 10);
    const y = doc.y;
    satir.forEach((a, i) => {
      const x = KENAR.sol + i * (yarim + bosluk);
      kucukEtiket(doc, a.etiket, x, y, hucreGenisligi, 'left', RENK.silik);
      doc
        .font(DUZ)
        .fontSize(10.5)
        .fillColor(RENK.murekkep)
        .text(a.deger, x, y + 11, { width: hucreGenisligi, lineGap: 1.5 });
    });
    doc.y = y + yukseklik + 10;
  }
  doc.y += 12;
}

function metinBolumu(
  doc: Belge,
  bolum: Extract<PdfBolum, { tur: 'metin' }>,
  genislik: number
) {
  const metin = pdfMetni(bolum.metin, { satirKorunur: true });
  if (!metin) return;
  bolumBasligi(doc, bolum.baslik, genislik);
  // Uzun metin sayfa sonunda kendiliginden sonraki sayfaya akar.
  doc
    .font(DUZ)
    .fontSize(10.5)
    .fillColor(RENK.murekkep)
    .text(metin, KENAR.sol, doc.y, {
      width: genislik,
      lineGap: 2.5,
      paragraphGap: 4,
    });
  doc.y += 18;
}

function kalemlerBolumu(
  doc: Belge,
  bolum: Extract<PdfBolum, { tur: 'kalemler' }>,
  genislik: number
) {
  bolumBasligi(doc, bolum.baslik, genislik);
  if (bolum.kalemler.length === 0) {
    doc
      .font(DUZ)
      .fontSize(10.5)
      .fillColor(RENK.soluk)
      .text(pdfMetni(bolum.bosMetin), KENAR.sol, doc.y, { width: genislik });
    doc.y += 18;
    return;
  }

  const adetG = 52;
  const birimG = 98;
  const toplamG = 98;
  const ara = 12;
  const aciklamaG = genislik - adetG - birimG - toplamG - ara * 3;
  const adetX = KENAR.sol + aciklamaG + ara;
  const birimX = adetX + adetG + ara;
  const toplamX = birimX + birimG + ara;

  const baslikSatiri = () => {
    const y = doc.y;
    kucukEtiket(doc, 'Kalem', KENAR.sol, y, aciklamaG, 'left', RENK.silik);
    kucukEtiket(doc, 'Adet', adetX, y, adetG, 'right', RENK.silik);
    kucukEtiket(doc, 'Birim fiyat', birimX, y, birimG, 'right', RENK.silik);
    kucukEtiket(doc, 'Toplam', toplamX, y, toplamG, 'right', RENK.silik);
    doc.y = y + 14;
    yatayCizgi(doc, doc.y, RENK.cizgiKoyu);
    doc.y += 1;
  };
  baslikSatiri();

  for (const k of bolum.kalemler) {
    const aciklama = pdfMetni(k.aciklama, { enFazla: 400 }) || '—';
    const alt = k.altSatir ? pdfMetni(k.altSatir, { enFazla: 120 }) : '';
    doc.font(DUZ).fontSize(10.5);
    const aciklamaY = doc.heightOfString(aciklama, {
      width: aciklamaG,
      lineGap: 1.5,
    });
    doc.fontSize(8.5);
    const altY = alt ? doc.heightOfString(alt, { width: aciklamaG }) + 2 : 0;
    const yukseklik = 8 + aciklamaY + altY + 8;

    if (yerAc(doc, yukseklik + 2)) baslikSatiri();
    const y = doc.y + 8;
    doc
      .font(DUZ)
      .fontSize(10.5)
      .fillColor(RENK.murekkep)
      .text(aciklama, KENAR.sol, y, { width: aciklamaG, lineGap: 1.5 });
    if (alt) {
      doc
        .fontSize(8.5)
        .fillColor(RENK.soluk)
        .text(alt, KENAR.sol, doc.y + 2, { width: aciklamaG });
    }
    doc.font(DUZ).fontSize(10.5).fillColor(RENK.soluk);
    doc.text(pdfMetni(k.adet), adetX, y, {
      width: adetG,
      align: 'right',
      ...RAKAM,
    });
    doc.text(pdfMetni(k.birimFiyat), birimX, y, {
      width: birimG,
      align: 'right',
      ...RAKAM,
    });
    doc.fillColor(RENK.murekkep).text(pdfMetni(k.toplam), toplamX, y, {
      width: toplamG,
      align: 'right',
      ...RAKAM,
    });
    doc.y = y - 8 + yukseklik;
    yatayCizgi(doc, doc.y, RENK.cizgi, 0.5);
  }
  doc.y += 14;
}

function toplamlarBolumu(
  doc: Belge,
  bolum: Extract<PdfBolum, { tur: 'toplamlar' }>,
  genislik: number
) {
  const blokG = bolum.genis ? genislik : 250;
  const x = KENAR.sol + genislik - blokG;
  const not = bolum.not ? pdfMetni(bolum.not, { enFazla: 240 }) : '';
  const duzSatir = 19;
  const vurguSatir = 38;

  doc.font(DUZ).fontSize(8.5);
  const notY = not ? doc.heightOfString(not, { width: blokG }) + 8 : 0;
  const toplamYukseklik =
    bolum.satirlar.reduce((t, s) => t + (s.vurgu ? vurguSatir + 6 : duzSatir), 0) +
    notY;
  yerAc(doc, toplamYukseklik + 6);

  for (const s of bolum.satirlar) {
    const y = doc.y;
    const etiket = pdfMetni(s.etiket, { enFazla: 60 });
    const deger = pdfMetni(s.deger, { enFazla: 40 });
    if (s.vurgu) {
      const yy = y + 6;
      doc.roundedRect(x, yy, blokG, vurguSatir, 6).fill(RENK.zemin);
      doc
        .font(KALIN)
        .fontSize(10.5)
        .fillColor(RENK.murekkep)
        .text(etiket, x + 14, yy + 13.5, {
          width: blokG * 0.45,
          lineBreak: false,
        });
      doc
        .font(KALIN)
        .fontSize(15)
        .fillColor(RENK.murekkep)
        .text(deger, x + blokG * 0.4, yy + 10.5, {
          width: blokG * 0.6 - 14,
          align: 'right',
          lineBreak: false,
          ...RAKAM,
        });
      doc.y = yy + vurguSatir;
    } else {
      doc
        .font(DUZ)
        .fontSize(10.5)
        .fillColor(RENK.soluk)
        .text(etiket, x + 14, y + 3, { width: blokG * 0.5, lineBreak: false });
      doc.fillColor(RENK.murekkep).text(deger, x + blokG * 0.4, y + 3, {
        width: blokG * 0.6 - 14,
        align: 'right',
        lineBreak: false,
        ...RAKAM,
      });
      doc.y = y + duzSatir;
    }
  }
  if (not) {
    doc
      .font(DUZ)
      .fontSize(8.5)
      .fillColor(RENK.soluk)
      .text(not, x, doc.y + 8, {
        width: blokG,
        align: bolum.genis ? 'left' : 'right',
      });
  }
  doc.y += 22;
}

function altBilgiler(doc: Belge, belge: PdfBelgesi, genislik: number) {
  const aralik = doc.bufferedPageRange();
  const altNot = pdfMetni(belge.altNot, { enFazla: 200 });
  const altBilgi = pdfMetni(belge.altBilgi, { enFazla: 160 });
  for (let i = 0; i < aralik.count; i++) {
    doc.switchToPage(aralik.start + i);
    // Alt kenar gecici olarak sifirlanir: yoksa kenarin altina yazilan metin
    // yeni sayfa actirir.
    const altKenar = doc.page.margins.bottom;
    doc.page.margins.bottom = 0;
    const y = doc.page.height - 56;
    yatayCizgi(doc, y, RENK.cizgi, 0.5);
    doc
      .font(KALIN)
      .fontSize(8)
      .fillColor(RENK.soluk)
      .text(altNot, KENAR.sol, y + 9, {
        width: genislik - 80,
        lineBreak: false,
      });
    doc
      .font(DUZ)
      .fontSize(8)
      .fillColor(RENK.silik)
      .text(`Sayfa ${i + 1} / ${aralik.count}`, KENAR.sol, y + 9, {
        width: genislik,
        align: 'right',
        lineBreak: false,
        ...RAKAM,
      });
    doc
      .font(DUZ)
      .fontSize(7.5)
      .fillColor(RENK.silik)
      .text(altBilgi, KENAR.sol, y + 22, {
        width: genislik,
        lineBreak: false,
      });
    doc.page.margins.bottom = altKenar;
  }
}

/** Belge tarifini A4 PDF'e cizer. */
export function pdfBelgesiUret(belge: PdfBelgesi): Promise<Buffer> {
  const v = varliklar();
  const doc = new PDFDocument({
    size: 'A4',
    margins: {
      top: KENAR.ust,
      bottom: KENAR.alt,
      left: KENAR.sol,
      right: KENAR.sag,
    },
    bufferPages: true,
    // Varsayilan yazi tipi (Helvetica) YUKLENMEZ. pdfkit Next.js tarafindan
    // paketlendiginde yerlesik yazi tipi dosyalarina ulasamiyor ve belge daha
    // acilirken hata veriyordu (onizlemede goruldu: 500). Bos deger varsayilani
    // atlatir; ilk sayfa, kendi yazi tiplerimiz kaydedildikten SONRA elle
    // acilir (`autoFirstPage: false`).
    font: '',
    autoFirstPage: false,
    lang: 'tr-TR',
    displayTitle: true,
    info: {
      Title: pdfMetni(belge.dosyaBasligi, { enFazla: 160 }),
      Author: 'Kashe',
      Creator: 'Kashe (kashe.net)',
    },
  });

  const parcalar: Buffer[] = [];
  const bitti = new Promise<Buffer>((coz, reddet) => {
    doc.on('data', (p: Buffer) => parcalar.push(p));
    doc.on('end', () => coz(Buffer.concat(parcalar)));
    doc.on('error', reddet);
  });

  try {
    doc.registerFont(DUZ, v.duz);
    doc.registerFont(KALIN, v.kalin);
    doc.font(DUZ);
    doc.addPage();

    const genislik = doc.page.width - KENAR.sol - KENAR.sag;
    ustBolum(doc, belge, v, genislik);
    taraflar(doc, belge.taraflar, genislik);
    for (const bolum of belge.bolumler) {
      switch (bolum.tur) {
        case 'alanlar':
          alanlarBolumu(doc, bolum, genislik);
          break;
        case 'metin':
          metinBolumu(doc, bolum, genislik);
          break;
        case 'kalemler':
          kalemlerBolumu(doc, bolum, genislik);
          break;
        case 'toplamlar':
          toplamlarBolumu(doc, bolum, genislik);
          break;
      }
    }
    altBilgiler(doc, belge, genislik);
    doc.end();
  } catch (e) {
    doc.destroy();
    return Promise.reject(e);
  }
  return bitti;
}
