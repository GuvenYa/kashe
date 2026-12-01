/**
 * PDF METNI (Duzeltme 32): kullanicinin yazdigi metni PDF'e girmeden once
 * temizler.
 *
 * NEDEN: PDF'e gomulen yazi tipi (`varliklar/Inter-*.ttf`) bir ALT KUMEDIR
 * (Latin, Turkce, Yunan, Kiril, noktalama, para birimi). Alt kumede olmayan
 * bir karakter (emoji, baska alfabe) PDF'te BOS KUTU olarak cizilir. Burada:
 *   - bicim / kontrol karakterleri ve emoji SESSIZCE atilir,
 *   - cizilemeyen diger karakterler "?" olur (bir sey eksik, belli olsun),
 *   - metin NFC'ye cevrilir (macOS'ta "g + kisaltma isareti" tek "ğ" olur).
 *
 * `CIZILEBILIR` listesi yazi tipi dosyalarinin karakter haritasindan URETILDI;
 * yazi tipi degisirse liste de yeniden uretilir (bkz. `varliklar/OKU.md`).
 *
 * 'use client' YOKTUR; sunucu modulu.
 */

/** Yazi tipinde cizimi olan karakterler (satir sonu ayrica korunur). */
const CIZILEBILIR =
  '\\u0020-\\u007E\\u00A0-\\u00AC\\u00AE-\\u0148\\u014A-\\u01C3\\u01C5-\\u024F' +
  '\\u0374-\\u0376\\u037A-\\u037F\\u0384-\\u038A\\u038C\\u038E-\\u03A1' +
  '\\u03A3-\\u03D7\\u03DC-\\u03DD\\u03F0-\\u03F6\\u03F9-\\u03FA\\u03FC-\\u0479' +
  '\\u0480-\\u049D\\u04A0-\\u04FF\\u2010-\\u2027\\u202F-\\u2055\\u2057' +
  '\\u2070-\\u2071\\u2074-\\u208E\\u2090-\\u209C\\u20A0-\\u20AF\\u20B1-\\u20B5' +
  '\\u20B8-\\u20BA\\u20BC-\\u20BF\\u2100-\\u2101\\u2103\\u2105-\\u2106\\u2109' +
  '\\u2113\\u2116-\\u2117\\u211E-\\u2122\\u2126\\u212A-\\u212B\\u212E\\u2132' +
  '\\u213B\\u214D\\u2150-\\u215F\\u2190-\\u2199\\u2202\\u2205-\\u2206\\u220F' +
  '\\u2211-\\u2212\\u221A\\u221E\\u222B\\u2248\\u2260\\u2264-\\u2265' +
  '\\u25A0-\\u25A2\\u25AA\\u25B2-\\u25B3\\u25B6-\\u25B7\\u25BA-\\u25BD' +
  '\\u25C0-\\u25C1\\u25C4-\\u25C7\\u25CA-\\u25CB\\u25CF\\u2605-\\u2606' +
  '\\u2713\\u2717';

const CIZILEMEYEN = new RegExp(`[^\\n${CIZILEBILIR}]`, 'gu');

/** Gorunmeyen bicim karakterleri: sifir genislik, yon isaretleri, secici. */
const BICIM_KARAKTERI =
  /[\u00AD\u0300-\u036F\u200B-\u200F\u202A-\u202E\u2060-\u2064\uFE00-\uFE0F\uFEFF]/g;

/** Satir sonu ve sekme disindaki kontrol karakterleri. */
const KONTROL_KARAKTERI = /[\u0000-\u0008\u000B-\u001F\u007F-\u009F]/g;

/** Emoji ve resim yazilari (sessizce atilir). */
const RESIM_YAZISI =
  /^[\u2300-\u23FF\u2460-\u24FF\u2600-\u27BF\u2900-\u297F\u2B00-\u2BFF\u3030\u303D\u3297\u3299\u{1F000}-\u{1FAFF}\u{E0020}-\u{E007F}]$/u;

/**
 * Metni PDF'e yazilabilir hale getirir.
 *
 * `satirKorunur` true ise satir sonlari kalir (serbest metin bloklari);
 * degilse tek satira iner (etiket, ad, tablo hucresi).
 */
export function pdfMetni(
  ham: string | null | undefined,
  secenek: { satirKorunur?: boolean; enFazla?: number } = {}
): string {
  let m = (ham ?? '').normalize('NFC');
  m = m.replace(/\r\n?/g, '\n').replace(/\t/g, ' ');
  m = m.replace(KONTROL_KARAKTERI, '').replace(BICIM_KARAKTERI, '');
  m = m.replace(CIZILEMEYEN, (k) => (RESIM_YAZISI.test(k) ? '' : '?'));
  if (secenek.satirKorunur) {
    m = m
      .split('\n')
      .map((satir) => satir.replace(/ {2,}/g, ' ').trim())
      .join('\n')
      .replace(/\n{3,}/g, '\n\n')
      .trim();
  } else {
    m = m.replace(/\s+/g, ' ').trim();
  }
  if (secenek.enFazla && m.length > secenek.enFazla) {
    m = `${m.slice(0, secenek.enFazla - 1).trimEnd()}…`;
  }
  return m;
}
