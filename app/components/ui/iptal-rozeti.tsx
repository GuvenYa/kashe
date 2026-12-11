import {
  IPTAL_ROZETI_ACIKLAMASI,
  iptalRozetMetni,
} from '@/app/lib/iptal-gecmisi';

/**
 * IPTAL GECMISI ROZETI (Duzeltme 33) - musterinin adinin yaninda kucuk etiket.
 *
 * Yalniz saglayici tarafinin gordugu kartlarda cizilir (Islerim, teklif
 * talepleri). Renk bilerek sakin: iptal sayisi bir bilgidir, uyari degil;
 * iptali olan musteri koyu, olmayan soluk yazilir.
 */
export function IptalRozeti({ sayi }: { sayi: number }) {
  return (
    <span
      title={IPTAL_ROZETI_ACIKLAMASI}
      className={`inline-flex items-center gap-1.5 px-2 py-0.5 rounded border font-mono text-[10px] uppercase tracking-[0.12em] whitespace-nowrap ${
        sayi > 0
          ? 'border-line-strong text-ink'
          : 'border-line text-ink-72'
      }`}
    >
      <span className="sr-only">Müşterinin iptal geçmişi: </span>
      {iptalRozetMetni(sayi)}
    </span>
  );
}
