import type { createClient } from '@/app/lib/supabase-server';

type SunucuIstemcisi = Awaited<ReturnType<typeof createClient>>;

/**
 * MUSTERININ IPTAL GECMISI (Duzeltme 33; Fahri satir 21 / 23, Sorular 1 = B).
 *
 * Musteri puanlanmaz; profesyonel teklif vermeden once yalniz sunu gorur:
 * musterinin son 12 ayda KENDI iptal ettigi rezervasyon sayisi. Sayi
 * `fn_duz33_iptal_gecmisi` RPC'sinden gelir; neden, karsi taraf, tarih donmez.
 *
 * Kapi veritabanindadir: yalniz musterinin talep gonderdigi saglayici tarafina
 * satir doner (teklif topla alicisi, ya da musterinin yazdigi sohbetin
 * saglayicisi / atanan profesyoneli). Haritada OLMAYAN musteri icin rozet
 * CIZILMEZ ("bilinmiyor" ile "iptal yok" ayni sey degil).
 *
 * Aydinlatma metni: `app/kvkk/page.tsx` bolum 4, `app/gizlilik/page.tsx`
 * "Platform kullanim verileri".
 */
const SORGU_SINIRI = 200;

export async function iptalGecmisleri(
  supabase: SunucuIstemcisi,
  musteriler: ReadonlyArray<string | null | undefined>
): Promise<Map<string, number>> {
  const tekil = Array.from(
    new Set(musteriler.filter((id): id is string => Boolean(id)))
  ).slice(0, SORGU_SINIRI);
  const sonuc = new Map<string, number>();
  if (tekil.length === 0) return sonuc;

  const { data, error } = await supabase.rpc('fn_duz33_iptal_gecmisi', {
    p_musteriler: tekil,
  });
  if (error) {
    // Rozet yardimci bilgidir: okunamazsa sayfa rozetsiz cizilir.
    console.error('[iptal gecmisi]', error.code, error.message);
    return sonuc;
  }
  for (const satir of (data ?? []) as {
    musteri_id: string;
    iptal_sayisi: number | string | null;
  }[]) {
    const sayi = Number(satir.iptal_sayisi ?? 0);
    sonuc.set(satir.musteri_id, Number.isFinite(sayi) && sayi > 0 ? sayi : 0);
  }
  return sonuc;
}

/** Rozet metni (Fahri onayli, Sorular 9): "Son 12 ayda 2 iptal" / "İptal yok". */
export function iptalRozetMetni(sayi: number): string {
  return sayi > 0 ? `Son 12 ayda ${sayi} iptal` : 'İptal yok';
}

/** Rozetin ne oldugunu anlatan kisa aciklama (ipucu ve panel notu). */
export const IPTAL_ROZETI_ACIKLAMASI =
  'Müşterinin son 12 ayda kendi iptal ettiği rezervasyon sayısı. Yalnız sen görürsün.';
