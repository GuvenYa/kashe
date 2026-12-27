/**
 * Revizyon R3.2 - talep cozumleme icin KURAL TABANLI taban cizgi.
 *
 * Model kullanmadan, yalniz duzenli ifadelerle bir talep metninden alan
 * cikarir. Iki amaci var:
 *   1. Model secim deneyinde (R3.2) "form ve kural yaklasimi" kolu: modelin
 *      kurala gore ne kazandirdigi ancak boyle olculur.
 *   2. Ayni test kumesinde tekrarlanabilir, maliyetsiz bir karsilastirma.
 *
 * URUNE BAGLI DEGILDIR: hicbir sayfa ya da sunucu islemi bu dosyayi cagirmaz.
 * Saf fonksiyondur; veritabani, ag ve saat okumaz ("bugun" disaridan verilir).
 *
 * Kurallar etiketleme kilavuzuyla aynidir (Claude Docs "Kashe etiketleme
 * kilavuzu"): yalniz metinde YAZAN cikarilir; gun yazmayan tarih ifadesi
 * tarih sayilmaz; aralik verilen katilimci sayisinda ust sinir alinir; tek
 * tutar ust sinirdir; yabanci para butce sayilmaz.
 *
 * BILINEN SINIRLAR: yaziyla yazilmis sayilar ("yuz kisi"), yalniz ilce gecen
 * yer ("Kadikoy'de"), "gelecek cuma" gibi goreli gunler ve es sesli il adlari
 * ("ordu", "tokat") dogru cozulmez. Bunlar deneyde kuralin eksigi olarak
 * gorunmelidir; burada gizlenmez.
 */

export type KuralRol = { slug: string; quantity?: number };

export type KuralSonucu = {
  event_type?: string;
  start_date?: string;
  end_date?: string;
  /** gun yazmayan tarih ifadesi ("haziranda") */
  date_note?: string;
  start_time?: string;
  end_time?: string;
  is_date_flexible?: boolean;
  city_name?: string;
  participant_count?: number;
  budget_min?: number;
  budget_max?: number;
  urgency?: 'urgent' | 'flexible';
  venue_status?: 'confirmed' | 'searching' | 'not_needed';
  suggested_roles?: KuralRol[];
};

export type KuralSozlugu = { anahtar: string; kelimeler: string[] };

export type KuralSecenekleri = {
  /** "YYYY-MM-DD" (Istanbul gunu); yili yazilmayan tarihler buna gore tamamlanir. */
  bugun: string;
  /** 81 il adi (veritabanindaki yazimiyla). */
  iller?: string[];
  /** etkinlik turleri: anahtar = `event_types.key` */
  turler?: KuralSozlugu[];
  /** roller: anahtar = `service_roles.slug` */
  roller?: KuralSozlugu[];
};

const AYLAR = [
  'ocak', 'şubat', 'mart', 'nisan', 'mayıs', 'haziran',
  'temmuz', 'ağustos', 'eylül', 'ekim', 'kasım', 'aralık',
];
const AY = `(${AYLAR.join('|')})`;
const HARF = 'a-zçğıöşü';
const SAYI = String.raw`(\d{1,3}(?:\.\d{3})+|\d+(?:,\d+)?)`;
const CARPAN = String.raw`(?:\s*(bin|milyon))?`;
const PARA = String.raw`\s*(?:tl|₺|lira|türk lirası)`;
const KISI = '(?:kişi|davetli|katılımcı|misafir|konuk)';

/** Kucuk harf (Turkce), sapkali harfler sade, tirnaklar tek tip, bosluklar tek. */
export function duzle(metin: string): string {
  return metin
    .toLocaleLowerCase('tr-TR')
    .replace(/â/g, 'a')
    .replace(/î/g, 'i')
    .replace(/û/g, 'u')
    .replace(/[’`´]/g, "'")
    .replace(/[–—]/g, '-')
    .replace(/\s+/g, ' ')
    .trim();
}

function iki(n: number): string {
  return String(n).padStart(2, '0');
}

function sayiOku(ham: string): number {
  return Number(ham.includes(',') ? ham.replace(/\./g, '').replace(',', '.') : ham.replace(/\./g, ''));
}

function carp(deger: number, carpan: string | undefined): number {
  return Math.round(deger * (carpan === 'milyon' ? 1_000_000 : carpan === 'bin' ? 1_000 : 1));
}

function gecerliGun(yil: number, ay: number, gun: number): string | null {
  if (ay < 1 || ay > 12 || gun < 1 || gun > 31) return null;
  const d = new Date(Date.UTC(yil, ay - 1, gun));
  if (d.getUTCMonth() !== ay - 1 || d.getUTCDate() !== gun) return null;
  return `${yil}-${iki(ay)}-${iki(gun)}`;
}

/** Yili yazilmayan gun: bugunden onceyse gelecek yil. */
function yilsizGun(ay: number, gun: number, bugun: string): string | null {
  const yil = Number(bugun.slice(0, 4));
  const bu = gecerliGun(yil, ay, gun);
  if (bu && bu >= bugun) return bu;
  return gecerliGun(yil + 1, ay, gun) ?? bu;
}

function tarihler(m: string, bugun: string, s: KuralSonucu): void {
  const bulunan: { yer: number; gun: string }[] = [];
  const ekle = (yer: number, gun: string | null) => {
    if (gun) bulunan.push({ yer, gun });
  };
  let e: RegExpExecArray | null;

  const aralik = new RegExp(String.raw`(?<!\d)(\d{1,2})\s*(?:-|ile|ve)\s*(\d{1,2})\s+${AY}(?:\s+(\d{4}))?`, 'g');
  const aralikYerleri: [number, number][] = [];
  while ((e = aralik.exec(m))) {
    const ay = AYLAR.indexOf(e[3]) + 1;
    const g1 = e[4] ? gecerliGun(Number(e[4]), ay, Number(e[1])) : yilsizGun(ay, Number(e[1]), bugun);
    const g2 = e[4] ? gecerliGun(Number(e[4]), ay, Number(e[2])) : yilsizGun(ay, Number(e[2]), bugun);
    if (g1 && g2) {
      ekle(e.index, g1);
      ekle(e.index + 1, g2);
      aralikYerleri.push([e.index, e.index + e[0].length]);
    }
  }
  const adli = new RegExp(String.raw`(?<!\d)(\d{1,2})\s+${AY}(?:\s+(\d{4}))?`, 'g');
  while ((e = adli.exec(m))) {
    const yer = e.index;
    if (aralikYerleri.some(([a, b]) => yer >= a && yer < b)) continue;
    const ay = AYLAR.indexOf(e[2]) + 1;
    ekle(yer, e[3] ? gecerliGun(Number(e[3]), ay, Number(e[1])) : yilsizGun(ay, Number(e[1]), bugun));
  }
  const sayisal = /(?<!\d)(\d{1,2})[./](\d{1,2})[./](\d{4})(?!\d)/g;
  while ((e = sayisal.exec(m))) ekle(e.index, gecerliGun(Number(e[3]), Number(e[2]), Number(e[1])));
  const iso = /(?<!\d)(\d{4})-(\d{2})-(\d{2})(?!\d)/g;
  while ((e = iso.exec(m))) ekle(e.index, gecerliGun(Number(e[1]), Number(e[2]), Number(e[3])));

  bulunan.sort((a, b) => a.yer - b.yer);
  if (bulunan.length > 0) {
    s.start_date = bulunan[0].gun;
    const sonraki = bulunan.find((b) => b.gun > bulunan[0].gun);
    if (sonraki) s.end_date = sonraki.gun;
    return;
  }
  // gun yok: ay ifadesi tarih DEGIL, not olur
  const yalnizAy = new RegExp(String.raw`(?<![${HARF}])${AY}(?:'?[dt][ae]| ayında| ayı| içinde| sonu| başı| ortası)(?![${HARF}])`);
  const n = yalnizAy.exec(m);
  if (n) s.date_note = n[0];
}

function saatYaz(saat: number, dakika: number): string | null {
  if (saat > 23 || dakika > 59) return null;
  return `${iki(saat)}:${iki(dakika)}`;
}

function saatler(m: string, s: KuralSonucu): void {
  const aralik = /(?<!\d)(\d{1,2}):(\d{2})\s*(?:-|ile)\s*(\d{1,2}):(\d{2})(?!\d)/.exec(m);
  if (aralik) {
    const a = saatYaz(Number(aralik[1]), Number(aralik[2]));
    const b = saatYaz(Number(aralik[3]), Number(aralik[4]));
    if (a && b) {
      s.start_time = a;
      s.end_time = b;
      return;
    }
  }
  const dilim = new RegExp(
    String.raw`(sabah|öğlen|öğleden sonra|akşam|gece)\s*(?:saat\s*)?(\d{1,2})(?:[:.](\d{2}))?(?!\d)(?!\s*(?:${KISI}|bin|milyon|tl|₺|${AYLAR.join('|')}))`
  ).exec(m);
  if (dilim) {
    let saat = Number(dilim[2]);
    if (['öğleden sonra', 'akşam', 'gece'].includes(dilim[1]) && saat < 12) saat += 12;
    const a = saatYaz(saat, dilim[3] ? Number(dilim[3]) : 0);
    if (a) {
      s.start_time = a;
      return;
    }
  }
  const saatli = /saat\s*(\d{1,2})(?:[:.](\d{2}))?(?!\d)/.exec(m);
  if (saatli) {
    const a = saatYaz(Number(saatli[1]), saatli[2] ? Number(saatli[2]) : 0);
    if (a) {
      s.start_time = a;
      return;
    }
  }
  const yalin = /(?<![\d.:])(\d{1,2}):(\d{2})(?![\d:])/.exec(m);
  if (yalin) {
    const a = saatYaz(Number(yalin[1]), Number(yalin[2]));
    if (a) s.start_time = a;
  }
}

function katilimci(m: string, s: KuralSonucu): void {
  const aralik = new RegExp(String.raw`(?<![\d.,])(\d{1,5})\s*(?:-|ile|ila)\s*(\d{1,5})\s*${KISI}`).exec(m);
  if (aralik) {
    s.participant_count = Math.max(Number(aralik[1]), Number(aralik[2]));
    return;
  }
  const tek = new RegExp(String.raw`(?<![\d.,])(\d{1,3}(?:\.\d{3})+|\d{1,5})\s*${KISI}`).exec(m);
  if (tek) s.participant_count = sayiOku(tek[1]);
}

function butce(m: string, s: KuralSonucu): void {
  const yaz = (min: number | null, max: number | null) => {
    if (min !== null && min > 0) s.budget_min = min;
    if (max !== null && max > 0) s.budget_max = max;
  };
  const aralikCoz = (e: RegExpExecArray) => {
    const c2 = e[4] as string | undefined;
    const c1 = (e[2] as string | undefined) ?? c2;
    const a = carp(sayiOku(e[1]), c1);
    const b = carp(sayiOku(e[3]), c2);
    yaz(Math.min(a, b), Math.max(a, b));
  };
  const tekCoz = (deger: number, once: string, sonra: string) => {
    const cevre = `${once} | ${sonra}`;
    if (/en fazla|maksimum|max|azami|üst limit|geçme|aşma|kadar/.test(cevre)) yaz(null, deger);
    else if (/en az|minimum|asgari|alt limit|üzeri|üstü|başlayan/.test(cevre)) yaz(deger, null);
    else if (/civarı|yaklaşık|ortalama|dolay|gibi/.test(cevre)) yaz(deger, deger);
    else yaz(null, deger);
  };

  const aralikPara = new RegExp(`${SAYI}${CARPAN}\\s*(?:-|ile|ila)\\s*${SAYI}${CARPAN}(?:\\s*arası)?${PARA}`).exec(m);
  if (aralikPara) return aralikCoz(aralikPara);
  const tekPara = new RegExp(`${SAYI}${CARPAN}${PARA}`).exec(m);
  if (tekPara) {
    return tekCoz(
      carp(sayiOku(tekPara[1]), tekPara[2]),
      m.slice(Math.max(0, tekPara.index - 30), tekPara.index),
      m.slice(tekPara.index + tekPara[0].length, tekPara.index + tekPara[0].length + 20)
    );
  }
  // para birimi yazmiyor ama "butce" kelimesinin hemen ardinda tutar var
  const yer = m.indexOf('bütçe');
  if (yer < 0) return;
  const pencere = m.slice(yer, yer + 70);
  if (/dolar|usd|\$|euro|eur|€|sterlin/.test(pencere)) return;
  const aralik = new RegExp(`${SAYI}${CARPAN}\\s*(?:-|ile|ila)\\s*${SAYI}${CARPAN}`).exec(pencere);
  if (aralik && (aralik[2] || aralik[4] || sayiOku(aralik[3]) >= 1000)) return aralikCoz(aralik);
  const tek = new RegExp(`${SAYI}${CARPAN}(?!\\s*${KISI})`).exec(pencere);
  if (tek && (tek[2] || sayiOku(tek[1]) >= 1000)) {
    tekCoz(carp(sayiOku(tek[1]), tek[2]), pencere.slice(0, tek.index), pencere.slice(tek.index + tek[0].length));
  }
}

function durumlar(m: string, s: KuralSonucu): void {
  if (/tarih[a-zçğıöşü]* esnek|esnek tarih|tarih[a-zçğıöşü]* (?:fark etmez|önemli değil)|uygun (?:bir )?(?:gün|tarih)/.test(m)) {
    s.is_date_flexible = true;
  }
  if (/(?<![a-zçğıöşü])(?:acil|acele|ivedi|hemen|en kısa sürede|bu hafta|yarın|bugün)(?![a-zçğıöşü])/.test(m)) {
    s.urgency = 'urgent';
  } else if (s.is_date_flexible || /plan[a-zçğıöşü]* esnek|esneğiz/.test(m)) {
    s.urgency = 'flexible';
  }
  if (/mekan[a-zçğıöşü]*\s*(?:gerekmiyor|gerekmez|istemiyoruz|lazım değil)|mekan ihtiyacımız yok/.test(m)) {
    s.venue_status = 'not_needed';
  } else if (/mekan[a-zçğıöşü]*\s*(?:da |de )?(?:arıyoruz|aranıyor|lazım|bulmamız|gerekiyor|öner)/.test(m)) {
    s.venue_status = 'searching';
  } else if (
    /mekan[a-zçğıöşü]*\s*(?:belli|hazır|ayarlandı|ayarlı|tutuldu|tuttuk|kiralandı|kiraladık|var)(?![a-zçğıöşü])/.test(m) ||
    /(?<![a-zçğıöşü])(?:evde|evimizde|ofisimizde|bahçemizde|iş yerimizde)(?![a-zçğıöşü])/.test(m)
  ) {
    s.venue_status = 'confirmed';
  }
}

function kacis(metin: string): string {
  return metin.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

function il(m: string, iller: string[], s: KuralSonucu): void {
  let enErken = -1;
  for (const ad of iller) {
    const d = duzle(ad);
    if (!d) continue;
    const kalip = new RegExp(
      String.raw`(?<![${HARF}])${kacis(d)}(?:'?(?:d[ae]ki|t[ae]ki|d[ae]n|t[ae]n|d[ae]|t[ae]|n[ıiuü]n|[yn]?[aeıiuü]|l[ıiuü]))?(?![${HARF}])`
    ).exec(m);
    if (kalip && (enErken < 0 || kalip.index < enErken)) {
      enErken = kalip.index;
      s.city_name = ad;
    }
  }
}

/** Sozlukteki kelimenin metindeki ilk yeri; kisa kelimede (<= 3 harf) sag sinir da aranir. */
function kelimeYeri(m: string, kelime: string): number {
  const d = duzle(kelime);
  if (!d) return -1;
  const sag = d.length <= 3 ? String.raw`(?![${HARF}])` : '';
  const e = new RegExp(String.raw`(?<![${HARF}])${kacis(d)}${sag}`).exec(m);
  return e ? e.index : -1;
}

function sozlukler(m: string, secenek: KuralSecenekleri, s: KuralSonucu): void {
  let turYeri = -1;
  for (const t of secenek.turler ?? []) {
    for (const k of t.kelimeler) {
      const yer = kelimeYeri(m, k);
      if (yer >= 0 && (turYeri < 0 || yer < turYeri)) {
        turYeri = yer;
        s.event_type = t.anahtar;
      }
    }
  }
  const roller: KuralRol[] = [];
  for (const r of secenek.roller ?? []) {
    let yer = -1;
    for (const k of r.kelimeler) {
      const y = kelimeYeri(m, k);
      if (y >= 0 && (yer < 0 || y < yer)) yer = y;
    }
    if (yer < 0) continue;
    const once = /(?<!\d)(\d{1,2})\s+(?:adet\s+)?$/.exec(m.slice(Math.max(0, yer - 12), yer));
    roller.push(once ? { slug: r.anahtar, quantity: Number(once[1]) } : { slug: r.anahtar });
  }
  if (roller.length > 0) s.suggested_roles = roller;
}

/** Talep metninden kural tabanli alan cikarimi. */
export function talepKuralCoz(metin: string, secenek: KuralSecenekleri): KuralSonucu {
  const m = duzle(metin);
  const s: KuralSonucu = {};
  if (!m) return s;
  tarihler(m, secenek.bugun, s);
  saatler(m, s);
  katilimci(m, s);
  butce(m, s);
  durumlar(m, s);
  if (secenek.iller) il(m, secenek.iller, s);
  sozlukler(m, secenek, s);
  return s;
}
