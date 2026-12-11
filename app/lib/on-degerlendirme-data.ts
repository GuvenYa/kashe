import type { createClient } from '@/app/lib/supabase-server';
import {
  onDegerlendirmeKaydiOku,
  type OnDegerlendirmeKaydi,
} from '@/app/lib/on-degerlendirme-tipleri';

type SunucuIstemcisi = Awaited<ReturnType<typeof createClient>>;

/**
 * Verilen profillerin EN SON on degerlendirme kaydi (Duzeltme 40-B).
 *
 * `profile_prechecks` yalniz yoneticiye acik (RLS): yonetici olmayan oturumda
 * bos harita doner. Hata sayfayi dusurmez; kayit "yok" sayilir.
 */
export async function sonOnDegerlendirmeler(
  supabase: SunucuIstemcisi,
  profilIdleri: string[]
): Promise<Map<string, OnDegerlendirmeKaydi>> {
  const harita = new Map<string, OnDegerlendirmeKaydi>();
  if (profilIdleri.length === 0) return harita;

  const { data, error } = await supabase
    .from('profile_prechecks')
    .select(
      'id, provider_id, created_at, model, sonuc, bulgular, girdi_ozeti, gorsel_sayisi'
    )
    .in('provider_id', profilIdleri)
    .order('created_at', { ascending: false })
    .limit(500);
  if (error) {
    console.error('[on-degerlendirme] liste', error.code, error.message);
    return harita;
  }
  for (const satir of (data ?? []) as unknown[]) {
    const kayit = onDegerlendirmeKaydiOku(satir);
    // Sira yeni -> eski: ilk gorulen en son kayittir.
    if (kayit && !harita.has(kayit.provider_id)) {
      harita.set(kayit.provider_id, kayit);
    }
  }
  return harita;
}
