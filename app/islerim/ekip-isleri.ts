import type { createClient } from '@/app/lib/supabase-server';
import { istanbulGunu, tarihMetni } from '@/app/lib/tarih';
import type { Is, IsAsamasi, IsTonu } from '@/app/lib/isler';

/**
 * EKIP ISLERI (Duzeltme 31, Fahri satir 45).
 *
 * Bir ajansin (ya da musterinin) ekibine alinan profesyonel eskiden yalniz
 * bildirim aliyordu; isi ve ekipteki diger kisileri goremiyordu. Bu modul
 * `my_crew_jobs()` RPC'sini okur ve "Islerim"deki "Ekip isleri" sekmesi ile
 * is ozeti sayfasi icin hazirlar.
 *
 * RPC yalniz cagiranin KENDI uyeliklerini doner; fiyat, musteri ve not
 * DONMEZ, yeri onaylanmamis diger uyelerin adi donmez (migration
 * 20261201120000). Burada yalniz etiket ve tarih bicimi var; kural DB'de.
 *
 * SALT OKUMA: kabul / ret yok (Fahri: "gorebilmeliyim ama degistirememeliyim").
 */
type SunucuIstemcisi = Awaited<ReturnType<typeof createClient>>;

export type EkipIsiDurumu =
  | 'dusunuluyor'
  | 'onaylandi'
  | 'kesinlesti'
  | 'tamamlandi'
  | 'iptal';

export type EkipIsi = {
  uyeId: string;
  durum: EkipIsiDurumu;
  durumEtiketi: string;
  ton: IsTonu;
  /** Durumu tek cumleyle anlatir (is ozeti sayfasi). */
  aciklama: string;
  /** Ekibi kuran, uyenin yerini onayladi (uye durumu `confirmed`). */
  yeriOnayli: boolean;
  /** Ekibe bagli teklifin iptal edilmemis rezervasyonu var. */
  isKesin: boolean;
  etkinlikAdi: string;
  etkinlikTuru: string | null;
  /** "12 Aralik 2026" ya da "12 Aralik 2026 - 14 Aralik 2026". */
  tarih: string | null;
  /** "19:00 - 23:00" ya da "19:00". */
  saat: string | null;
  sehir: string | null;
  rol: string | null;
  /** Ekibi kuran: ajansin adi ya da kisinin kisa adi. */
  kuran: string;
  kuranKurulus: boolean;
  /** Ekibi kuran ajansin ACIK profili (yayinda degilse null). */
  kuranProfilId: string | null;
  /** Ekibe alindigi gun ("12 Aralik 2026"). */
  eklendi: string | null;
  /** Yeri onaylanmis diger uyeler. */
  digerleri: { ad: string; rol: string | null }[];
  /** Yeri henuz netlesmemis diger uye sayisi. */
  netlesmeyen: number;
};

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const DURUM: Record<EkipIsiDurumu, { etiket: string; ton: IsTonu }> = {
  dusunuluyor: { etiket: 'Düşünülüyorsun', ton: 'notr' },
  onaylandi: { etiket: 'Yerin onaylandı', ton: 'olumlu' },
  kesinlesti: { etiket: 'İş kesinleşti', ton: 'olumlu' },
  tamamlandi: { etiket: 'Tamamlandı', ton: 'soluk' },
  iptal: { etiket: 'İptal edildi', ton: 'soluk' },
};

function metin(d: unknown): string | null {
  return typeof d === 'string' && d.trim() !== '' ? d.trim() : null;
}

/** "19:00:00" -> "19:00" */
function saatKisa(d: unknown): string | null {
  const s = metin(d);
  return s && /^\d{2}:\d{2}/.test(s) ? s.slice(0, 5) : null;
}

function aralik(bas: string | null, son: string | null): string | null {
  if (bas && son && bas !== son) return `${bas} – ${son}`;
  return bas ?? son;
}

function durumBul(
  h: Record<string, unknown>,
  bugun: string
): EkipIsiDurumu {
  if (h.event_status === 'cancelled' || h.crew_status === 'cancelled') {
    return 'iptal';
  }
  const sonGun = metin(h.end_date) ?? metin(h.start_date);
  if (h.event_status === 'completed' || (sonGun !== null && sonGun < bugun)) {
    return 'tamamlandi';
  }
  if (h.booked === true) return 'kesinlesti';
  if (h.member_status === 'confirmed') return 'onaylandi';
  return 'dusunuluyor';
}

function aciklamaYaz(
  durum: EkipIsiDurumu,
  kuran: string,
  kuranKurulus: boolean
): string {
  switch (durum) {
    case 'dusunuluyor':
      return `${kuran} seni bu iş için düşünüyor; ekipteki yerin henüz onaylanmadı.`;
    case 'onaylandi':
      return kuranKurulus
        ? `${kuran} ekipteki yerini onayladı. İş, müşteri teklifi onaylayınca kesinleşir.`
        : `${kuran} ekipteki yerini onayladı.`;
    case 'kesinlesti':
      return 'Müşteri teklifi onayladı ve rezervasyon oluştu; iş kesinleşti.';
    case 'tamamlandi':
      return 'Etkinlik tarihi geçti.';
    case 'iptal':
      return 'Etkinlik ya da ekip iptal edildi.';
  }
}

function cevir(h: Record<string, unknown>, bugun: string): EkipIsi | null {
  const uyeId = metin(h.member_id);
  if (!uyeId) return null;
  const kuranKurulus = h.builder_kind === 'organization';
  const kuran =
    metin(h.builder_name) ?? (kuranKurulus ? 'Bir ajans' : 'Bir müşteri');
  const durum = durumBul(h, bugun);
  const digerleri = Array.isArray(h.others)
    ? (h.others as Record<string, unknown>[])
        .map((d) => ({ ad: metin(d?.name) ?? 'Ekip üyesi', rol: metin(d?.role) }))
    : [];
  return {
    uyeId,
    durum,
    durumEtiketi: DURUM[durum].etiket,
    ton: DURUM[durum].ton,
    aciklama: aciklamaYaz(durum, kuran, kuranKurulus),
    yeriOnayli: h.member_status === 'confirmed',
    isKesin: h.booked === true,
    etkinlikAdi: metin(h.event_title) ?? 'Etkinlik',
    etkinlikTuru: metin(h.event_type),
    tarih: aralik(
      tarihMetni(metin(h.start_date)),
      tarihMetni(metin(h.end_date))
    ),
    saat: aralik(saatKisa(h.start_time), saatKisa(h.end_time)),
    sehir: metin(h.city),
    rol: metin(h.role),
    kuran,
    kuranKurulus,
    kuranProfilId: metin(h.builder_provider_id),
    eklendi: tarihMetni(metin(h.added_at)),
    digerleri,
    netlesmeyen: Number(h.others_pending ?? 0) || 0,
  };
}

/** Sirada once suren isler, sonra gecmis / iptal (RPC tarihe gore siralar). */
function sirala(isler: EkipIsi[]): EkipIsi[] {
  const kapali = (e: EkipIsi) =>
    e.durum === 'tamamlandi' || e.durum === 'iptal' ? 1 : 0;
  return [...isler].sort((a, b) => kapali(a) - kapali(b));
}

async function oku(
  supabase: SunucuIstemcisi,
  uyeId: string | null
): Promise<EkipIsi[]> {
  const { data, error } = await supabase.rpc(
    'my_crew_jobs',
    uyeId ? { p_member: uyeId } : {}
  );
  if (error) {
    // Liste bos gorunur; sayfanin kalani calisir. Hata gunlukte kalir.
    console.error('[ekip-isleri] my_crew_jobs', error);
    return [];
  }
  if (!Array.isArray(data)) return [];
  const bugun = istanbulGunu();
  return (data as Record<string, unknown>[])
    .map((h) => cevir(h, bugun))
    .filter((e): e is EkipIsi => e !== null);
}

/** Kullanicinin ekip isleri (suren isler once). */
export async function ekipIsleri(supabase: SunucuIstemcisi): Promise<EkipIsi[]> {
  return sirala(await oku(supabase, null));
}

/** Tek ekip isi; kullanicinin degilse ya da artik yoksa null. */
export async function ekipIsi(
  supabase: SunucuIstemcisi,
  uyeId: string
): Promise<EkipIsi | null> {
  if (!UUID_KALIBI.test(uyeId)) return null;
  const [ilk] = await oku(supabase, uyeId);
  return ilk ?? null;
}

export const EKIP_ISLERI_YOLU = '/islerim?sekme=ekip';

export function ekipIsiYolu(uyeId: string): string {
  return `/islerim/ekip/${uyeId}`;
}

const ASAMA: Record<EkipIsiDurumu, IsAsamasi> = {
  dusunuluyor: 'bekleyen',
  onaylandi: 'bekleyen',
  kesinlesti: 'yaklasan',
  tamamlandi: 'tamamlanan',
  iptal: 'sonuclanmayan',
};

/** Is merkezinin ortak kartina cevirir (`IsKarti`). Tutar YOK. */
export function ekipIsKarti(e: EkipIsi): Is {
  const parcalar = [
    e.rol ? `Rolün: ${e.rol}` : null,
    e.etkinlikTuru,
    e.tarih,
    e.sehir,
  ].filter((p): p is string => !!p);
  return {
    anahtar: `ekip-${e.uyeId}`,
    tur: 'ekip-isi',
    asama: ASAMA[e.durum],
    baslik: e.etkinlikAdi,
    ayrinti: parcalar.length > 0 ? parcalar.join(' · ') : null,
    durum: e.durumEtiketi,
    ton: e.ton,
    href: ekipIsiYolu(e.uyeId),
    hrefEtiketi: 'İşi gör →',
    ekBaglanti: null,
    tutar: null,
    teklifler: [],
    kalanTeklif: 0,
    kurulus: null,
    ustNot: e.kuranKurulus ? `${e.kuran} ekibi` : `${e.kuran} kurdu`,
  };
}
