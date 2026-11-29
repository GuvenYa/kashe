'use server';

import { createClient } from '@/app/lib/supabase-server';

/**
 * PROFIL HIZLI BAKIS (Duzeltme 28-D, Fahri satir 39).
 *
 * Aday listesinden CIKMADAN profilin ozeti. Yalniz YAYINDAKI saglayicinin
 * herkese acik alanlari okunur (`v_providers_public`, aktif hizmetler, portfoy
 * gorselleri, puan ozeti); yetkiyi RLS zorlar. AD DONMEZ: cagiran ekranin
 * gosterdigi ad kullanilir (ad kisaltma kurali o ekranin kararidir).
 *
 * Duzeltme 34-F (Fahri satir 50): yonetici onay listesinde YAYINDA OLMAYAN
 * profili de acabilir (`yayinsizDahil`). Bayrak istemciden gelir ve ona
 * GUVENILMEZ: yoneticilik burada, oturumdaki kullanicidan dogrulanir; yonetici
 * degilse bayrak yok sayilir.
 */
export type ProfilHizliBakis = {
  id: string;
  /** Yalniz yonetici onizlemesinde `false` olabilir. */
  yayinda: boolean;
  avatarUrl: string | null;
  bio: string | null;
  ajans: boolean;
  sehir: string | null;
  kategori: string | null;
  puan: { ortalama: number; adet: number } | null;
  hizmetler: {
    id: string;
    baslik: string;
    fiyatMin: number | null;
    fiyatMax: number | null;
    fiyatSorulur: boolean;
  }[];
  /** Listede gosterilmeyen aktif hizmet sayisi. */
  kalanHizmet: number;
  gorseller: { id: string; url: string }[];
};

type Sonuc =
  | { success: true; data: ProfilHizliBakis }
  | { success: false; error: string };

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

const HIZMET_SINIRI = 5;
const GORSEL_SINIRI = 6;

export async function profilHizliBakis(
  providerId: string,
  secenek?: { yayinsizDahil?: boolean }
): Promise<Sonuc> {
  if (!UUID_KALIBI.test(providerId)) {
    return { success: false, error: 'Profil bulunamadı.' };
  }

  const supabase = await createClient();

  // Yayinda olmayan profil yalniz YONETICIYE acilir (bayrak burada dogrulanir).
  let yayinsizDahil = false;
  if (secenek?.yayinsizDahil) {
    const {
      data: { user },
    } = await supabase.auth.getUser();
    if (user) {
      const { data: ben } = await supabase
        .from('profiles')
        .select('is_admin')
        .eq('id', user.id)
        .maybeSingle();
      yayinsizDahil = (ben as { is_admin?: boolean } | null)?.is_admin === true;
    }
  }

  let sorgu = supabase
    .from('v_providers_public')
    .select(
      'id, avatar_url, bio, role, city_id, primary_category_id, is_published'
    )
    .eq('id', providerId);
  if (!yayinsizDahil) sorgu = sorgu.eq('is_published', true);
  const { data: satir, error } = await sorgu.maybeSingle();
  if (error) console.error('[hizli-bakis] profil', error);

  const profil = satir as unknown as {
    id: string;
    is_published: boolean | null;
    avatar_url: string | null;
    bio: string | null;
    role: string;
    city_id: number | null;
    primary_category_id: number | null;
  } | null;
  if (!profil) {
    return { success: false, error: 'Bu profil şu an yayında değil.' };
  }

  const [sehirRes, kategoriRes, hizmetRes, gorselRes, puanRes] =
    await Promise.all([
      profil.city_id != null
        ? supabase
            .from('turkish_cities')
            .select('name')
            .eq('id', profil.city_id)
            .maybeSingle()
        : null,
      profil.primary_category_id != null
        ? supabase
            .from('service_categories')
            .select('name_tr')
            .eq('id', profil.primary_category_id)
            .maybeSingle()
        : null,
      supabase
        .from('services')
        .select('id, title, price_min, price_max, price_on_request')
        .eq('provider_id', profil.id)
        .eq('is_active', true)
        .order('sort_order', { ascending: true })
        .order('created_at', { ascending: false }),
      supabase
        .from('portfolio_items')
        .select('id, media_url, media_type')
        .eq('provider_id', profil.id)
        .eq('media_type', 'image')
        .order('created_at', { ascending: false })
        .limit(GORSEL_SINIRI),
      supabase
        .from('professional_rating_summary')
        .select('review_count, average_rating')
        .eq('professional_id', profil.id)
        .maybeSingle(),
    ]);

  const hizmetler = (hizmetRes.data ?? []) as unknown as {
    id: string;
    title: string;
    price_min: number | null;
    price_max: number | null;
    price_on_request: boolean;
  }[];
  const gorseller = (gorselRes.data ?? []) as unknown as {
    id: string;
    media_url: string;
  }[];
  const puan = puanRes.data as unknown as {
    review_count: number | null;
    average_rating: number | null;
  } | null;

  return {
    success: true,
    data: {
      id: profil.id,
      yayinda: profil.is_published === true,
      avatarUrl: profil.avatar_url,
      bio: profil.bio,
      ajans: profil.role === 'agency',
      sehir:
        (sehirRes?.data as unknown as { name: string } | null)?.name ?? null,
      kategori:
        (kategoriRes?.data as unknown as { name_tr: string } | null)?.name_tr ??
        null,
      puan:
        puan && (puan.review_count ?? 0) > 0 && puan.average_rating != null
          ? { ortalama: Number(puan.average_rating), adet: puan.review_count! }
          : null,
      hizmetler: hizmetler.slice(0, HIZMET_SINIRI).map((h) => ({
        id: h.id,
        baslik: h.title,
        fiyatMin: h.price_min,
        fiyatMax: h.price_max,
        fiyatSorulur: h.price_on_request,
      })),
      kalanHizmet: Math.max(0, hizmetler.length - HIZMET_SINIRI),
      gorseller: gorseller.map((g) => ({ id: g.id, url: g.media_url })),
    },
  };
}
