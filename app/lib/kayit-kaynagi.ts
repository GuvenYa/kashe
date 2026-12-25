/**
 * Revizyon R12.2 - kayit kaynagi.
 *
 * Kayit formlari iki bilgiyi kayit istegiyle birlikte gonderir (auth
 * metadata):
 *   - signup_source : uyenin ISTEGE BAGLI beyani (sabit liste),
 *   - utm_source / utm_medium / utm_campaign : kayit sayfasinin ADRESINDEKI
 *     kampanya etiketleri, varsa.
 *
 * Cihazda hicbir sey saklanmaz (cerez / yerel depolama YOK): etiketler yalniz
 * form gonderilirken o anki adresten okunur. Tam adres, yonlendiren sayfa ya
 * da cihaz bilgisi gonderilmez.
 *
 * Sunucu tarafi (goc 20261228100000) degerleri YENIDEN dogrular; buradaki
 * kontrol yalniz temiz veri gondermek icindir, guvenlik siniri degildir.
 */

export const KAYNAK_SECENEKLERI = [
  { deger: 'arama', etiket: 'Arama motoru (Google vb.)' },
  { deger: 'sosyal_medya', etiket: 'Sosyal medya' },
  { deger: 'tavsiye', etiket: 'Tavsiye / tanıdık' },
  { deger: 'etkinlik', etiket: 'Etkinlik ya da fuar' },
  { deger: 'haber', etiket: 'Haber ya da basın' },
  { deger: 'diger', etiket: 'Diğer' },
] as const;

export type KaynakBeyani = (typeof KAYNAK_SECENEKLERI)[number]['deger'];

/** DB'deki `fn_r122_etiket` ile AYNI kalip: kucuk harf, rakam, alt cizgi, nokta, tire; en cok 60. */
const ETIKET_KALIBI = /^[a-z0-9][a-z0-9_.-]{0,59}$/;

const ETIKET_ANAHTARLARI = ['utm_source', 'utm_medium', 'utm_campaign'] as const;

/** Kampanya etiketini duzeltir; kaliba uymuyorsa `null`. */
export function etiketTemizle(deger: string | null | undefined): string | null {
  if (typeof deger !== 'string') return null;
  const t = deger.trim().toLowerCase();
  return ETIKET_KALIBI.test(t) ? t : null;
}

/**
 * Kayit istegine eklenecek alanlar. Bos ya da gecersiz olanlar HIC gonderilmez.
 *
 * @param beyan         secim kutusundaki deger ('' = belirtilmedi)
 * @param adresSorgusu  `window.location.search` (form gonderilirken okunur)
 */
export function kayitKaynagiVerisi(
  beyan: string,
  adresSorgusu: string
): Record<string, string> {
  const veri: Record<string, string> = {};
  if (KAYNAK_SECENEKLERI.some((s) => s.deger === beyan)) {
    veri.signup_source = beyan;
  }
  let sorgu: URLSearchParams;
  try {
    sorgu = new URLSearchParams(adresSorgusu);
  } catch {
    return veri;
  }
  for (const anahtar of ETIKET_ANAHTARLARI) {
    const t = etiketTemizle(sorgu.get(anahtar));
    if (t) veri[anahtar] = t;
  }
  return veri;
}

/** Rapor satirindaki beyan anahtarinin okunur adi. */
export function kaynakEtiketi(deger: string | null | undefined): string {
  if (!deger || deger === 'belirtilmedi') return 'Belirtilmedi';
  return KAYNAK_SECENEKLERI.find((s) => s.deger === deger)?.etiket ?? deger;
}

/** `kayit_kaynagi_raporu()` satiri (beyan ve etiket listeleri ortak alanlar). */
export type KaynakSatiri = {
  kaynak: string | null;
  /** Yalniz etiket listesinde. */
  ortam?: string | null;
  /** Yalniz etiket listesinde. */
  kampanya?: string | null;
  kayit: number;
  saglayici: number;
  yayinda_saglayici: number;
  musteri: number;
  talep_acan_musteri: number;
};

export type KayitKaynagiRaporu = {
  uretildi: string;
  toplam_kayit: number;
  kaynagi_olan: number;
  beyan: KaynakSatiri[];
  utm: KaynakSatiri[];
};
