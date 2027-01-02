/**
 * Yonetici ozeti (`teklif_ucreti_ozeti` RPC'si) - tipler ve etiketler.
 * Sayfa: app/admin/teklif-ucretleri. Hesap veritabaninda; burada yalniz
 * bicimleme var.
 */

export type TeklifUcretiAyari = {
  step_pct: number;
  max_offers: number;
  max_offers_wide: number;
  wide_recipient_threshold: number;
  free_until: string | null;
  welcome_free_offers: number;
  /** Asama B: tahsilat acik mi (goc uygulanmadiysa alan yoktur). */
  charging_enabled?: boolean;
  min_topup?: number;
  updated_at?: string | null;
};

export type TeklifUcretiOzeti = {
  gun: number;
  baslangic: string;
  ayar: TeklifUcretiAyari | null;
  toplam: { kayit: number; ucret: number; goruldu: number; kabul: number; test: number };
  durum: { durum: string; neden: string; kayit: number; ucret: number }[];
  tur: { tur: string; kayit: number; ucret: number; goruldu: number; kabul: number }[];
  sira: { sira: number; kayit: number; ucret: number }[];
  kademe: { ilk_ucret: number; kayit: number; ucret: number }[];
  kaynak: { kaynak: string; kayit: number }[];
  talep: { talep: number; teklif_ortalama: number | null; dolu: number };
  /** Asama B: bugunku toplam bakiye (donemden bagimsiz). */
  bakiye?: { cuzdan: number; odenmis: number; hediye: number; ayrilan: number } | null;
  /** Asama B: donemdeki defter hareketleri, ture gore. */
  defter?: { tur: string; kayit: number; odenmis: number; hediye: number }[];
};

/** Turkiye saati sabit UTC+3 (yaz saati yok). */
const ISTANBUL_FARKI = '+03:00';
const GUN_MS = 86_400_000;

export const tlMetni = (n: number | null | undefined): string =>
  n == null || !Number.isFinite(Number(n))
    ? '—'
    : `${new Intl.NumberFormat('tr-TR').format(Number(n))} TL`;

export const sayiMetni = (n: number | null | undefined): string =>
  n == null || !Number.isFinite(Number(n))
    ? '—'
    : new Intl.NumberFormat('tr-TR').format(Number(n));

/** Pay / payda yuzdesi; payda sifirsa olculemez ("—"), sifir yazilmaz. */
export function oranMetni(pay: number, payda: number): string {
  if (!payda) return '—';
  return `%${new Intl.NumberFormat('tr-TR', { maximumFractionDigits: 0 }).format(
    (pay / payda) * 100
  )}`;
}

export function durumEtiketi(durum: string, neden: string): string {
  if (neden === 'lansman') return 'Lansman (ücretsiz dönem)';
  if (neden === 'ilk_teklifler') return 'Yeni sağlayıcının ücretsiz teklifi';
  if (neden === 'test_hesabi') return 'Test hesabı';
  if (durum === 'golge') return 'Tahsil edilecekti';
  if (durum === 'ayrildi') return 'Ayrıldı (teklif bekliyor)';
  if (durum === 'kesildi') return 'Kesildi (müşteri gördü)';
  if (durum === 'serbest') return 'Serbest kaldı (görülmedi)';
  if (durum === 'iade') return 'İade edildi';
  return durum;
}

export function turEtiketi(tur: string): string {
  if (tur === 'teklif_topla') return 'Teklif Topla yanıtı';
  if (tur === 'dogrudan') return 'Doğrudan teklif';
  return tur;
}

export function kaynakEtiketi(kaynak: string): string {
  if (kaynak === 'butce') return 'Müşterinin bütçesi';
  if (kaynak === 'referans') return 'Kategori referans tutarı';
  if (kaynak === 'taban') return 'Bütçe yok: en alt kademe';
  return kaynak;
}

/**
 * Ucretsiz donemin SON GUNU (YYYY-AA-GG, Istanbul). Veritabani bitis anini
 * tutar (`now() < free_until`): son gun, bitis anindan bir onceki gundur.
 */
export function ucretsizSonGun(freeUntil: string | null): string {
  if (!freeUntil) return '';
  const t = new Date(freeUntil).getTime();
  if (!Number.isFinite(t)) return '';
  // Istanbul gunu: an + 3 saat, UTC takvim gunu olarak okunur.
  return new Date(t - 1 + 3 * 3_600_000).toISOString().slice(0, 10);
}

/** Son gunden bitis anina: ertesi gun 00:00 Istanbul. Gecersizse null. */
export function ucretsizBitisAni(sonGun: string): string | null {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(sonGun)) return null;
  const t = new Date(`${sonGun}T00:00:00${ISTANBUL_FARKI}`).getTime();
  if (!Number.isFinite(t)) return null;
  return new Date(t + GUN_MS).toISOString();
}

/**
 * Ucretsiz donem suruyor mu (bitis tarihi yok ya da gelmedi). Bilesen
 * disinda: saat okumasi render saflik kuralina takilmasin.
 */
export function ucretsizDonemSuruyor(freeUntil: string | null): boolean {
  if (!freeUntil) return true;
  const t = new Date(freeUntil).getTime();
  return !Number.isFinite(t) || t > Date.now();
}

export function gunAyYil(iso: string | null | undefined): string {
  if (!iso) return '—';
  const t = new Date(iso);
  if (Number.isNaN(t.getTime())) return '—';
  return t.toLocaleDateString('tr-TR', {
    timeZone: 'Europe/Istanbul',
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  });
}
