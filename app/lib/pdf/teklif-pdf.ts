import { paraBirimliMetin } from '@/app/lib/para';
import { tarihMetni, zamanMetni } from '@/app/lib/tarih';
import {
  getQuoteStatusLabel,
  teklifSaatiMetni,
  teklifTarihiMetni,
  type QuoteStatus,
} from '@/app/mesajlar/quotes-data';
import type {
  BelgeSayisi,
  TeklifBelgesiVerisi,
} from '@/app/components/teklif/teklif-belgesi';
import type { PdfAlan, PdfBelgesi, PdfBolum, PdfTaraf } from './belge';

/**
 * TEKLIF PDF TARIFLERI (Duzeltme 32-A, 32-B).
 *
 * Okunmus veriyi `PdfBelgesi` tarifine cevirir; cizim `belge.ts`te. Burada
 * veritabani yok, dosya yok: saf fonksiyonlar (ayni girdi, ayni tarif).
 *
 *   - `pazaryeriTeklifBelgesi`: sohbetteki teklifin ozeti (32-A).
 *   - `ajansTeklifBelgesi`: ajans teklif dosyasinin musteri gorunumu (32-B);
 *     girdi tipi ekrandaki `TeklifBelgesi` ile AYNI, yani ic maliyet ve marj
 *     buraya da TIP GEREGI giremez.
 *
 * SAYI URETILMEZ: tutarlar girdideki degerlerdir (ajans teklifinde toplamlar
 * veritabaninda hesaplanir); burada yalniz bicim var.
 */

/** Her belgenin altinda yazan cumle (Fahri: soru 8; yanit gelirse burada degisir). */
export const TEKLIF_PDF_ALT_NOTU =
  'Bu belge teklif özetidir, sözleşme yerine geçmez.';

function sayi(v: BelgeSayisi): number | null {
  if (v === null || v === undefined || v === '') return null;
  const n = typeof v === 'string' ? Number(v) : v;
  return Number.isFinite(n) ? n : null;
}

function adetMetni(v: BelgeSayisi): string {
  const n = sayi(v);
  if (n === null) return '—';
  return new Intl.NumberFormat('tr-TR', { maximumFractionDigits: 2 }).format(n);
}

/** `tax_rate` (0-1) -> "20" / "1,5" (yuzde isareti cagiranda). */
function kdvYuzdesi(oran: BelgeSayisi): string {
  const n = sayi(oran) ?? 0;
  return new Intl.NumberFormat('tr-TR', { maximumFractionDigits: 1 }).format(
    Math.round(n * 1000) / 10
  );
}

function altBilgi(simdi: Date): string {
  return `Kashe üzerinden oluşturuldu · kashe.net · ${zamanMetni(simdi.toISOString()) ?? ''}`;
}

/**
 * Dosya adi icin: Turkce harfler sadelesir, bosluklar tire olur. Uzun ad
 * sozcuk ortasindan degil, son tam sozcukten kesilir.
 */
export function dosyaAdiParcasi(metin: string, enFazla = 40): string {
  const harita: Record<string, string> = {
    ç: 'c', ğ: 'g', ı: 'i', ö: 'o', ş: 's', ü: 'u',
    Ç: 'c', Ğ: 'g', İ: 'i', Ö: 'o', Ş: 's', Ü: 'u',
  };
  const tam = metin
    .replace(/[çğıöşüÇĞİÖŞÜ]/g, (h) => harita[h] ?? h)
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '');
  if (tam.length <= enFazla) return tam;
  const kesik = tam.slice(0, enFazla);
  // Kesim bir sozcugun ortasina denk geldiyse o sozcuk atilir (ad cok
  // kisalmayacaksa).
  const sonTire = kesik.lastIndexOf('-');
  const sozcukOrtasi = tam[enFazla] !== '-';
  return (
    sozcukOrtasi && sonTire >= 15 ? kesik.slice(0, sonTire) : kesik
  ).replace(/-+$/g, '');
}

/**
 * Teklif kimliginden kisa belge numarasi: "KT-1A2B3C4D".
 *
 * Kimligin SON sekiz hanesi: Sahne ornek kayitlarinin kimlikleri ayni onekle
 * basliyor (ilk sekiz hane hepsinde ayni cikiyordu; onizlemede goruldu).
 */
export function teklifBelgeNo(teklifId: string): string {
  return `KT-${teklifId.replace(/-/g, '').slice(-8).toUpperCase()}`;
}

// ---------------------------------------------------------------------------
// 32-A: pazaryeri teklifi
// ---------------------------------------------------------------------------

export type PazaryeriTeklifGirdisi = {
  teklifId: string;
  /** Gorunen durum: suresi gecmis `pending` cagiranda `expired` yapilir. */
  durum: QuoteStatus;
  olusturuldu: string;
  yanitlandi: string | null;
  gecerlilikSonu: string;
  tutar: number;
  paraBirimi: string | null;
  kapsam: string;
  iptalKosulu: string | null;
  /** Tarih / saat / yer: teklifin kendi degeri, yoksa sohbetteki musteri secimi. */
  etkinlikGunu: string | null;
  baslangic: string | null;
  bitis: string | null;
  yer: string | null;
  etkinlikTuru: string | null;
  kisiSayisi: number | null;
  /** Adlar cagiranda cozulur (kamu ad kurali: `gosterilecekAd`). */
  saglayiciAdi: string;
  /** "Ajans" / "Profesyonel"; bilinmiyorsa null. */
  saglayiciTuru: string | null;
  musteriAdi: string;
  /** Sohbette birden fazla talep varsa talep numarasi; yoksa null. */
  talepNo: number | null;
  /** 32-C: profesyonelin teklife ekledigi sozlesme dosyasinin adi; yoksa null. */
  sozlesmeAdi: string | null;
  simdi: Date;
};

function gecerlilikCumlesi(g: PazaryeriTeklifGirdisi): string {
  const son = zamanMetni(g.gecerlilikSonu);
  const yanit = tarihMetni(g.yanitlandi);
  switch (g.durum) {
    case 'pending':
      return son
        ? `Bu teklif ${son} tarihine kadar geçerlidir.`
        : 'Bu teklif müşteri onayını bekliyor.';
    case 'accepted':
      return yanit
        ? `Teklif ${yanit} tarihinde müşteri tarafından onaylandı.`
        : 'Teklif müşteri tarafından onaylandı.';
    case 'declined':
      return yanit
        ? `Teklif ${yanit} tarihinde reddedildi.`
        : 'Teklif reddedildi.';
    case 'withdrawn':
      return yanit
        ? `Teklif ${yanit} tarihinde hizmet veren tarafından geri çekildi.`
        : 'Teklif hizmet veren tarafından geri çekildi.';
    case 'expired':
      return son
        ? `Teklifin geçerlilik süresi ${son} tarihinde doldu; teklif onaylanmadı.`
        : 'Teklifin geçerlilik süresi doldu; teklif onaylanmadı.';
  }
}

export function pazaryeriTeklifBelgesi(g: PazaryeriTeklifGirdisi): PdfBelgesi {
  const belgeNo = teklifBelgeNo(g.teklifId);
  const kunye: PdfAlan[] = [
    { etiket: 'Belge no', deger: belgeNo },
    { etiket: 'Teklif tarihi', deger: tarihMetni(g.olusturuldu) ?? '—' },
    { etiket: 'Durum', deger: getQuoteStatusLabel(g.durum) },
  ];

  const taraflar: PdfTaraf[] = [
    {
      etiket: 'Hizmet veren',
      ad: g.saglayiciAdi,
      altSatir: g.saglayiciTuru,
    },
    { etiket: 'Müşteri', ad: g.musteriAdi },
  ];

  const etkinlik: PdfAlan[] = [
    { etiket: 'Tarih', deger: teklifTarihiMetni(g.etkinlikGunu) ?? '' },
    { etiket: 'Saat', deger: teklifSaatiMetni(g.baslangic, g.bitis) ?? '' },
    { etiket: 'Etkinlik türü', deger: g.etkinlikTuru ?? '' },
    {
      etiket: 'Kişi sayısı',
      deger: g.kisiSayisi && g.kisiSayisi > 0 ? `${g.kisiSayisi} kişi` : '',
    },
    { etiket: 'Yer', deger: g.yer ?? '', genis: true },
  ];

  const bolumler: PdfBolum[] = [
    { tur: 'alanlar', baslik: 'Etkinlik', alanlar: etkinlik },
    { tur: 'metin', baslik: 'Hizmet kapsamı', metin: g.kapsam },
    {
      tur: 'toplamlar',
      genis: true,
      satirlar: [
        {
          etiket: 'Toplam tutar',
          deger: paraBirimliMetin(g.tutar, g.paraBirimi) || '—',
          vurgu: true,
        },
      ],
    },
    { tur: 'metin', baslik: 'Geçerlilik', metin: gecerlilikCumlesi(g) },
    {
      tur: 'metin',
      baslik: 'İptal politikası',
      metin:
        g.iptalKosulu?.trim() || 'Teklifte iptal politikası belirtilmedi.',
    },
  ];
  if (g.sozlesmeAdi?.trim()) {
    bolumler.push({
      tur: 'metin',
      baslik: 'Ek',
      metin: `Hizmet verenin sözleşme dosyası: ${g.sozlesmeAdi.trim()}\nDosya bu belgenin parçası değildir; Kashe'deki teklif kartından indirilir.`,
    });
  }

  return {
    dosyaBasligi: `Teklif özeti ${belgeNo}`,
    marka: true,
    ustEtiket: g.talepNo ? `Teklif özeti · Talep #${g.talepNo}` : 'Teklif özeti',
    baslik: g.saglayiciAdi,
    altBaslik: `${g.musteriAdi} için hazırlanan teklif`,
    kunye,
    taraflar,
    bolumler,
    altNot: TEKLIF_PDF_ALT_NOTU,
    altBilgi: altBilgi(g.simdi),
  };
}

// ---------------------------------------------------------------------------
// 32-B: ajans teklif dosyasi (musteri gorunumu)
// ---------------------------------------------------------------------------

export type AjansTeklifGirdisi = {
  /** Ekrandaki "Musteri gorunumu" ile ayni veri; rozet sinifi PDF'te yok. */
  teklif: Omit<TeklifBelgesiVerisi, 'durumSinifi'>;
  etkinlikTuruMetni: string | null;
  simdi: Date;
};

export function ajansTeklifBelgesi(g: AjansTeklifGirdisi): PdfBelgesi {
  const t = g.teklif;
  const para = (v: BelgeSayisi) => paraBirimliMetin(sayi(v), t.currency) || '—';
  const satici = t.seller_name?.trim() || 'Kashe kuruluşu';
  const alici = t.client_name?.trim() || null;
  const surum = sayi(t.version_no);
  const gecerlilik = tarihMetni(t.valid_until);
  const gecerlilikGecti =
    !!t.valid_until && new Date(t.valid_until).getTime() < g.simdi.getTime();
  const sonuclandi = t.status === 'approved' || t.status === 'declined';

  const kunye: PdfAlan[] = [];
  if (surum !== null) kunye.push({ etiket: 'Sürüm', deger: String(surum) });
  kunye.push(
    t.sent_at
      ? { etiket: 'Gönderim', deger: tarihMetni(t.sent_at) ?? '—' }
      : { etiket: 'Düzenlenme', deger: tarihMetni(g.simdi.toISOString()) ?? '—' }
  );
  if (gecerlilik) kunye.push({ etiket: 'Geçerlilik', deger: gecerlilik });
  kunye.push({ etiket: 'Durum', deger: t.durumEtiketi });

  const taraflar: PdfTaraf[] = [{ etiket: 'Teklifi veren', ad: satici }];
  if (alici) taraflar.push({ etiket: 'Alıcı', ad: alici });

  const bolumler: PdfBolum[] = [];
  if (t.event) {
    const katilimci = sayi(t.event.participant_count);
    bolumler.push({
      tur: 'alanlar',
      baslik: 'Etkinlik',
      alanlar: [
        { etiket: 'Ad', deger: t.event.title ?? '', genis: true },
        { etiket: 'Tür', deger: g.etkinlikTuruMetni ?? '' },
        { etiket: 'Tarih', deger: tarihMetni(t.event.start_date) ?? '' },
        { etiket: 'Şehir', deger: t.event.city ?? '' },
        { etiket: 'Katılımcı', deger: katilimci ? `${katilimci} kişi` : '' },
      ],
    });
  }

  bolumler.push({
    tur: 'kalemler',
    baslik: 'Kalemler',
    bosMetin: 'Teklifte kalem yok.',
    kalemler: t.items.map((k) => ({
      aciklama: k.description,
      altSatir: k.role && k.role !== k.description ? k.role : null,
      adet: adetMetni(k.quantity),
      birimFiyat: para(k.unit_client_price),
      toplam: para(k.total_client_price),
    })),
  });

  bolumler.push({
    tur: 'toplamlar',
    satirlar: [
      { etiket: 'Ara toplam', deger: para(t.subtotal) },
      { etiket: `KDV (%${kdvYuzdesi(t.tax_rate)})`, deger: para(t.tax_amount) },
      { etiket: 'Genel toplam', deger: para(t.total_amount), vurgu: true },
    ],
    // Sonuclanmis teklifte (onaylandi / kapatildi) gecerlilik cumlesi yazilmaz:
    // onayli teklifin altinda "suresi doldu" yanlis anlasilir (onizlemede
    // goruldu). Tarih kunyede durur.
    not:
      !gecerlilik || sonuclandi
        ? null
        : gecerlilikGecti || t.status === 'expired'
          ? `Geçerlilik: ${gecerlilik} (süresi doldu)`
          : `Bu teklif ${gecerlilik} tarihine kadar geçerlidir.`,
  });

  if (t.notes?.trim()) {
    bolumler.push({ tur: 'metin', baslik: 'Not', metin: t.notes });
  }

  return {
    dosyaBasligi: `${t.title} · ${satici}`,
    marka: false,
    ustEtiket: 'Teklif',
    baslik: satici,
    altBaslik: t.title,
    kunye,
    taraflar,
    bolumler,
    altNot: TEKLIF_PDF_ALT_NOTU,
    altBilgi: altBilgi(g.simdi),
  };
}
