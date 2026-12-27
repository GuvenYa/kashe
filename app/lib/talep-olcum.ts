/**
 * Revizyon R3.2 - talep cozumleme olcumu.
 *
 * Bir yaklasimin (kural, canlidaki model, acik model) ciktisini elle
 * etiketlenmis dogruyla alan alan karsilastirir. Uc yaklasim da AYNI
 * fonksiyonla puanlanir. Saf fonksiyonlardir; urune bagli degildir.
 *
 * ALAN SONUCU
 *   dogru  ikisi de dolu ve ayni
 *   yanlis ikisi de dolu, farkli
 *   eksik  etiket dolu, tahmin bos
 *   fazla  etiket bos, tahmin dolu (uydurma)
 *   bos    ikisi de bos (olcuye girmez)
 *
 *   kesinlik   = dogru / (dogru + yanlis + fazla)
 *   duyarlilik = dogru / (dogru + yanlis + eksik)
 *   f1         = iki oranin harmonik ortalamasi
 * Payda 0 ise oran `null` (olculmedi); 0 yazilmaz.
 *
 * ROLLER kume olarak karsilastirilir: talep basina ortak rol dogru, yalniz
 * tahminde olan fazla, yalniz etikette olan eksik sayilir; adet karsilastirilmaz.
 */

export const OLCUM_ALANLARI = [
  'event_type', 'start_date', 'end_date', 'start_time', 'end_time', 'is_date_flexible',
  'city_name', 'participant_count', 'budget_min', 'budget_max', 'urgency', 'venue_status',
] as const;

export type OlcumAlani = (typeof OLCUM_ALANLARI)[number];
export type AlanSonucu = 'dogru' | 'yanlis' | 'eksik' | 'fazla' | 'bos';

export type OlcumKaydi = Partial<Record<OlcumAlani, string | number | boolean | null>> & {
  suggested_roles?: { slug: string }[] | null;
};

export type AlanOzeti = {
  dogru: number;
  yanlis: number;
  eksik: number;
  fazla: number;
  bos: number;
  kesinlik: number | null;
  duyarlilik: number | null;
  f1: number | null;
};

function dolu(d: unknown): boolean {
  return d !== null && d !== undefined && d !== '';
}

function ayni(a: unknown, b: unknown): boolean {
  if (typeof a === 'string' && typeof b === 'string') {
    return a.trim().toLocaleLowerCase('tr-TR') === b.trim().toLocaleLowerCase('tr-TR');
  }
  return a === b;
}

export function alanKarsilastir(tahmin: unknown, etiket: unknown): AlanSonucu {
  const t = dolu(tahmin);
  const e = dolu(etiket);
  if (!t && !e) return 'bos';
  if (t && !e) return 'fazla';
  if (!t && e) return 'eksik';
  return ayni(tahmin, etiket) ? 'dogru' : 'yanlis';
}

function bosOzet(): AlanOzeti {
  return { dogru: 0, yanlis: 0, eksik: 0, fazla: 0, bos: 0, kesinlik: null, duyarlilik: null, f1: null };
}

function oranlar(o: AlanOzeti): AlanOzeti {
  const kp = o.dogru + o.yanlis + o.fazla;
  const dp = o.dogru + o.yanlis + o.eksik;
  const kesinlik = kp > 0 ? o.dogru / kp : null;
  const duyarlilik = dp > 0 ? o.dogru / dp : null;
  const f1 =
    kesinlik === null || duyarlilik === null
      ? null
      : kesinlik + duyarlilik > 0
        ? (2 * kesinlik * duyarlilik) / (kesinlik + duyarlilik)
        : 0;
  return { ...o, kesinlik, duyarlilik, f1 };
}

/** Bir yaklasimin butun test kumesindeki alan bazinda ozeti (roller dahil). */
export function olcumOzeti(
  ciftler: { tahmin: OlcumKaydi; etiket: OlcumKaydi }[]
): Record<OlcumAlani | 'suggested_roles', AlanOzeti> {
  const ozet = {} as Record<OlcumAlani | 'suggested_roles', AlanOzeti>;
  for (const alan of OLCUM_ALANLARI) ozet[alan] = bosOzet();
  ozet.suggested_roles = bosOzet();

  for (const { tahmin, etiket } of ciftler) {
    for (const alan of OLCUM_ALANLARI) ozet[alan][alanKarsilastir(tahmin[alan], etiket[alan])] += 1;
    const t = new Set((tahmin.suggested_roles ?? []).map((r) => r.slug));
    const e = new Set((etiket.suggested_roles ?? []).map((r) => r.slug));
    if (t.size === 0 && e.size === 0) {
      ozet.suggested_roles.bos += 1;
      continue;
    }
    for (const slug of t) ozet.suggested_roles[e.has(slug) ? 'dogru' : 'fazla'] += 1;
    for (const slug of e) if (!t.has(slug)) ozet.suggested_roles.eksik += 1;
  }
  for (const alan of [...OLCUM_ALANLARI, 'suggested_roles'] as const) ozet[alan] = oranlar(ozet[alan]);
  return ozet;
}
