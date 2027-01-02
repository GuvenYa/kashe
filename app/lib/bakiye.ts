import { tlMetni } from '@/app/lib/teklif-ucreti-ozeti';

/**
 * BAKIYE - teklif ucreti Asama B (docs/envanter/59 bolum 5b).
 *
 * Bakiye, defter ve ucretin yasam dongusu VERITABANINDADIR (goc
 * 20270102100000). Bu dosyada hesap YOKTUR: yalniz okunan satirlarin tipleri,
 * ekranda gosterilecek metinleri ve elle girilen tutarin okunmasi var.
 * Saglayici sayfasi (`/bakiye`) ve yonetici sayfalari (`/admin/bakiyeler`)
 * ortak kullanir; istemci bilesenleri de iceri alabilir (sunucuya ozel kod yok).
 */

export const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export type BakiyeOzeti = {
  /** Odenmis bakiye (geri odenebilir). */
  odenmis: number;
  /** Hediye kredisi (geri odenmez; once bu harcanir). */
  hediye: number;
  /** Bekleyen tekliflere ayrilan tutar (iki kovanin toplami). */
  ayrilan: number;
  /** Yeni teklifte kullanilabilecek tutar. */
  kullanilabilir: number;
  /** Geri odenebilecek tutar: odenmis bakiyenin ayrilmamis kismi. */
  cekilebilir: number;
  tahsilatAcik: boolean;
  enAzYukleme: number;
  /** Ucretsiz donemin bitis ani (ISO); bos = bitis tarihi belirlenmedi. */
  ucretsizBitis: string | null;
};

export type DefterTuru =
  | 'yukleme'
  | 'hediye'
  | 'ayirma'
  | 'serbest'
  | 'kesim'
  | 'iade'
  | 'cekim'
  | 'duzeltme';

const DEFTER_TURLERI: readonly DefterTuru[] = [
  'yukleme',
  'hediye',
  'ayirma',
  'serbest',
  'kesim',
  'iade',
  'cekim',
  'duzeltme',
];

export type DefterSatiri = {
  id: number;
  tur: DefterTuru;
  /** Degisimler (isaretli): odenmis, hediye, ayrilan odenmis, ayrilan hediye. */
  odenmis: number;
  hediye: number;
  ayrOdenmis: number;
  ayrHediye: number;
  /** Degisimden sonraki bakiye (odenmis + hediye) ve ayrilan toplam. */
  bakiyeSonra: number;
  ayrilanSonra: number;
  ucretId: string | null;
  referans: string | null;
  not: string | null;
  /** Satiri bir yonetici islemi yazdi (yukleme, cekim, duzeltme, iade). */
  yonetici: boolean;
  tarih: string;
};

/** `wallet_ledger` okumalarinin ortak sutun listesi. */
export const DEFTER_SUTUNLARI =
  'id, entry_type, paid_delta, gift_delta, held_paid_delta, held_gift_delta, paid_after, gift_after, held_paid_after, held_gift_after, offer_fee_id, reference, note, created_by, created_at';

function sayi(v: unknown): number {
  const n = Number(v);
  return Number.isFinite(n) ? n : 0;
}

/** `bakiyem()` RPC'sinin ya da `provider_wallets` satirinin ozeti. */
export function bakiyeOzetiOku(v: unknown): BakiyeOzeti | null {
  if (!v || typeof v !== 'object') return null;
  const o = v as Record<string, unknown>;
  if (!('odenmis' in o) || !('kullanilabilir' in o)) return null;
  return {
    odenmis: sayi(o.odenmis),
    hediye: sayi(o.hediye),
    ayrilan: sayi(o.ayrilan),
    kullanilabilir: sayi(o.kullanilabilir),
    cekilebilir: sayi(o.cekilebilir),
    tahsilatAcik: o.tahsilat_acik === true,
    enAzYukleme: sayi(o.en_az_yukleme),
    ucretsizBitis: typeof o.ucretsiz_bitis === 'string' ? o.ucretsiz_bitis : null,
  };
}

/** `provider_wallets` satirindan ozet (yonetici sayfalari; ayar alanlari bos). */
export function cuzdanOzeti(
  v: {
    paid_balance: unknown;
    gift_balance: unknown;
    held_paid: unknown;
    held_gift: unknown;
  } | null
): BakiyeOzeti {
  const odenmis = sayi(v?.paid_balance);
  const hediye = sayi(v?.gift_balance);
  const ayrOdenmis = sayi(v?.held_paid);
  const ayrHediye = sayi(v?.held_gift);
  return {
    odenmis,
    hediye,
    ayrilan: ayrOdenmis + ayrHediye,
    kullanilabilir: odenmis - ayrOdenmis + (hediye - ayrHediye),
    cekilebilir: odenmis - ayrOdenmis,
    tahsilatAcik: false,
    enAzYukleme: 0,
    ucretsizBitis: null,
  };
}

export function defterSatirlariOku(veri: unknown): DefterSatiri[] {
  if (!Array.isArray(veri)) return [];
  const satirlar: DefterSatiri[] = [];
  for (const r of veri as Record<string, unknown>[]) {
    const tur = DEFTER_TURLERI.find((t) => t === r.entry_type);
    if (!tur || typeof r.created_at !== 'string') continue;
    satirlar.push({
      id: sayi(r.id),
      tur,
      odenmis: sayi(r.paid_delta),
      hediye: sayi(r.gift_delta),
      ayrOdenmis: sayi(r.held_paid_delta),
      ayrHediye: sayi(r.held_gift_delta),
      bakiyeSonra: sayi(r.paid_after) + sayi(r.gift_after),
      ayrilanSonra: sayi(r.held_paid_after) + sayi(r.held_gift_after),
      ucretId: typeof r.offer_fee_id === 'string' ? r.offer_fee_id : null,
      referans: typeof r.reference === 'string' ? r.reference : null,
      not: typeof r.note === 'string' ? r.note : null,
      yonetici: typeof r.created_by === 'string',
      tarih: r.created_at,
    });
  }
  return satirlar;
}

export type Hareket = {
  baslik: string;
  /** Isaretli tutar metni; ayirma ve serbest kalmada isaret yoktur. */
  tutar: string;
  yon: 'arti' | 'eksi' | 'notr';
};

/**
 * Defter satirinin ekranda okunusu. Ayirma bakiyeyi dusurmez (tutar isaretsiz);
 * bakiyeden dusus KESIMDE olur. Boylece ayni ucret iki kez dusmus gorunmez.
 */
export function hareketOzeti(s: DefterSatiri): Hareket {
  switch (s.tur) {
    case 'yukleme':
      return { baslik: 'Bakiye yüklendi', tutar: `+${tlMetni(s.odenmis)}`, yon: 'arti' };
    case 'hediye':
      return { baslik: 'Hediye kredisi eklendi', tutar: `+${tlMetni(s.hediye)}`, yon: 'arti' };
    case 'cekim':
      return { baslik: 'Bakiye geri ödendi', tutar: `−${tlMetni(-s.odenmis)}`, yon: 'eksi' };
    case 'ayirma':
      return {
        baslik: 'Teklif ücreti ayrıldı',
        tutar: tlMetni(s.ayrOdenmis + s.ayrHediye),
        yon: 'notr',
      };
    case 'serbest':
      return {
        baslik: 'Ayrılan ücret serbest kaldı',
        tutar: tlMetni(-(s.ayrOdenmis + s.ayrHediye)),
        yon: 'notr',
      };
    case 'kesim':
      return {
        baslik: 'Teklif ücreti kesildi',
        tutar: `−${tlMetni(-(s.odenmis + s.hediye))}`,
        yon: 'eksi',
      };
    case 'iade':
      return {
        baslik: 'Teklif ücreti iade edildi',
        tutar: `+${tlMetni(s.odenmis + s.hediye)}`,
        yon: 'arti',
      };
    case 'duzeltme': {
      const t = s.odenmis + s.hediye;
      return {
        baslik: 'Bakiye düzeltmesi',
        tutar: `${t >= 0 ? '+' : '−'}${tlMetni(Math.abs(t))}`,
        yon: t >= 0 ? 'arti' : 'eksi',
      };
    }
  }
}

/**
 * Elle girilen TL tutarini okur. Ondalik ayirici VIRGULDUR; nokta yalniz binlik
 * ayirici olarak ("1.250", "12.500,75") kabul edilir. "1250.50" gibi belirsiz
 * yazim REDDEDILIR: nokta binlik sayilsaydi 125.050 TL okunurdu.
 * Gecersizse null. `isaretli` ise basta eksi kabul edilir (duzeltme).
 */
export function tutarOku(v: string, isaretli = false): number | null {
  const temiz = v.trim().replace(/\s/g, '').replace(/^−/, '-');
  const m = /^(-?)(\d{1,3}(?:\.\d{3})+|\d{1,7})(?:,(\d{1,2}))?$/.exec(temiz);
  if (!m) return null;
  if (m[1] && !isaretli) return null;
  const tam = Number(m[2].replace(/\./g, ''));
  const kurus = m[3] ? Number(m[3].padEnd(2, '0')) : 0;
  // Kurus uzerinden: 1 + 0,07 gibi toplamalarda kayan nokta kusurati olmasin.
  const n = (tam * 100 + kurus) / 100;
  if (!Number.isFinite(n) || n > 1_000_000) return null;
  return m[1] ? -n : n;
}
