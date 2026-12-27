/**
 * Revizyon R9.3 - takvim dosyasi (.ics, RFC 5545).
 *
 * Bir rezervasyonu takvim uygulamalarinin (Google Takvim, Apple Takvim,
 * Outlook) acabildigi tek bir dosyaya cevirir. Saf fonksiyonlardir: veritabani
 * ya da oturum bilgisi BURADA yoktur; cagiran taraf yalniz kullanicinin zaten
 * gorebildigi alanlari verir.
 *
 * SAAT: rezervasyon gunu ve saati Istanbul saatidir. Istanbul 2016'dan beri
 * yil boyu UTC+3'tur (yaz saati yok); saatler bu sabit farkla UTC'ye cevrilir
 * ve "Z" ile yazilir. Boylece dosyaya saat dilimi tanimi koymak gerekmez.
 *
 * KURALLAR
 *   - Baslangic saati yoksa olay TUM GUN yazilir.
 *   - Bitis saati yoksa olay 1 saat surer.
 *   - Bitis baslangictan once ya da ona esitse ertesi gune tasar (gece yarisi).
 *   - Iptal edilmis rezervasyon STATUS:CANCELLED tasir.
 *   - Kisi adi, tutar ve iletisim bilgisi dosyaya YAZILMAZ.
 */

export type TakvimOlayi = {
  /** Rezervasyon kimligi; olayin degismeyen UID'sini uretir. */
  id: string;
  baslik: string;
  /** "YYYY-MM-DD" (Istanbul gunu). */
  gun: string;
  /** "HH:MM" ya da "HH:MM:SS" (Istanbul saati); yoksa tum gun. */
  baslangic: string | null;
  bitis: string | null;
  yer: string | null;
  aciklama: string | null;
  baglanti: string | null;
  iptal: boolean;
};

const GUN_KALIBI = /^(\d{4})-(\d{2})-(\d{2})$/;
const SAAT_KALIBI = /^(\d{2}):(\d{2})(?::(\d{2}))?/;
const ISTANBUL_FARKI_MS = 3 * 60 * 60 * 1000;
const SAAT_MS = 60 * 60 * 1000;
const GUN_MS = 24 * SAAT_MS;

function iki(n: number): string {
  return String(n).padStart(2, '0');
}

function gunDamga(d: Date): string {
  return `${d.getUTCFullYear()}${iki(d.getUTCMonth() + 1)}${iki(d.getUTCDate())}`;
}

function utcDamga(d: Date): string {
  return `${gunDamga(d)}T${iki(d.getUTCHours())}${iki(d.getUTCMinutes())}${iki(d.getUTCSeconds())}Z`;
}

/** Istanbul gunu + saati -> an (UTC). Kalip uymuyorsa `null`. */
function istanbulAni(gun: string, saat: string): Date | null {
  const g = GUN_KALIBI.exec(gun);
  const s = SAAT_KALIBI.exec(saat);
  if (!g || !s) return null;
  const saatSayi = Number(s[1]);
  const dakika = Number(s[2]);
  if (saatSayi > 23 || dakika > 59) return null;
  return new Date(
    Date.UTC(Number(g[1]), Number(g[2]) - 1, Number(g[3]), saatSayi, dakika, s[3] ? Number(s[3]) : 0) -
      ISTANBUL_FARKI_MS
  );
}

/** Metin degerlerinde ters egik cizgi, noktali virgul, virgul ve satir sonu kacisi (RFC 5545 3.3.11). */
export function icsKacis(metin: string): string {
  return metin
    .replace(/\\/g, '\\\\')
    .replace(/;/g, '\\;')
    .replace(/,/g, '\\,')
    .replace(/\r\n|\r|\n/g, '\\n');
}

/**
 * Satir katlama (RFC 5545 3.1): bir satir en cok 75 OKTET olur; devami bir
 * boslukla baslar. Cok baytli bir harf iki satira bolunmez.
 */
export function icsKatla(satir: string): string {
  const kodlayici = new TextEncoder();
  const parcalar: string[] = [];
  let mevcut = '';
  let boyut = 0;
  for (const harf of satir) {
    const b = kodlayici.encode(harf).length;
    if (boyut + b > 75) {
      parcalar.push(mevcut);
      mevcut = ' ';
      boyut = 1;
    }
    mevcut += harf;
    boyut += b;
  }
  parcalar.push(mevcut);
  return parcalar.join('\r\n');
}

function olaySatirlari(o: TakvimOlayi, damga: string): string[] | null {
  const g = GUN_KALIBI.exec(o.gun);
  if (!g) return null;
  const s: string[] = ['BEGIN:VEVENT', `UID:rezervasyon-${o.id}@kashe.net`, `DTSTAMP:${damga}`];
  const bas = o.baslangic ? istanbulAni(o.gun, o.baslangic) : null;
  if (bas) {
    let bit = o.bitis ? istanbulAni(o.gun, o.bitis) : null;
    if (!bit) bit = new Date(bas.getTime() + SAAT_MS);
    else if (bit.getTime() <= bas.getTime()) bit = new Date(bit.getTime() + GUN_MS);
    s.push(`DTSTART:${utcDamga(bas)}`, `DTEND:${utcDamga(bit)}`);
  } else {
    const ilk = new Date(Date.UTC(Number(g[1]), Number(g[2]) - 1, Number(g[3])));
    s.push(
      `DTSTART;VALUE=DATE:${gunDamga(ilk)}`,
      `DTEND;VALUE=DATE:${gunDamga(new Date(ilk.getTime() + GUN_MS))}`
    );
  }
  s.push(`SUMMARY:${icsKacis(o.baslik)}`);
  if (o.yer) s.push(`LOCATION:${icsKacis(o.yer)}`);
  if (o.aciklama) s.push(`DESCRIPTION:${icsKacis(o.aciklama)}`);
  if (o.baglanti) s.push(`URL:${o.baglanti}`);
  s.push(`STATUS:${o.iptal ? 'CANCELLED' : 'CONFIRMED'}`, 'TRANSP:OPAQUE', 'END:VEVENT');
  return s;
}

/**
 * Olaylari tek bir takvim dosyasi metnine cevirir. Gecerli tarihi olan hic
 * olay yoksa `null` doner (bos takvim gecerli bir dosya degildir).
 */
export function icsMetni(olaylar: TakvimOlayi[], uretildi: Date = new Date()): string | null {
  const damga = utcDamga(uretildi);
  const govde: string[] = [];
  for (const o of olaylar) {
    const s = olaySatirlari(o, damga);
    if (s) govde.push(...s);
  }
  if (govde.length === 0) return null;
  const satirlar = [
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Kashe//Rezervasyon//TR',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    ...govde,
    'END:VCALENDAR',
  ];
  return satirlar.map(icsKatla).join('\r\n') + '\r\n';
}
