import type { createClient } from '@/app/lib/supabase-server';

/**
 * AD GOSTERIMI "Ad S." (Duzeltme 05-E, urun karari — bulgu 66 d;
 * Duzeltme 44 ile musteri tarafina genisledi — Fahri: Sorular 17-A + "evet").
 *
 * KISI adi, iliskisi olmayan herkese kisaltilmis gosterilir: soyadin ilk harfi
 * + nokta. Sebep: tam ad soyad gorunurken kullanici platform disinda
 * aranabiliyor. Kural su hesaplarda gecerli:
 *   - bireysel profesyonel (rol `professional`)            — Duzeltme 05-E
 *   - bireysel musteri (rol `client`)                      — Duzeltme 44
 *   - kurumsal hesabin yetkilisi (rol `business`, kisi adi) — Duzeltme 44
 *
 * Tam ad YALNIZ su uc durumda gorunur:
 *   1. kisinin kendisi (ve ayni kurulusun ekip arkadaslari),
 *   2. platform yoneticisi (`is_admin`),
 *   3. aralarinda ONAYLI ya da TAMAMLANMIS rezervasyon olan karsi taraf.
 *
 * Ajans / kurulus adlari (`company_name`) DEGISMEZ — ticari unvan zaten
 * kamuya aciktir. Ajans hesabinin kisi adi (`agency` + `full_name`) bu kuralin
 * DISINDA (karar yalniz profesyonel, musteri ve kurumsal icin).
 *
 * SINIR (bilincli): bu UI duzeyinde bir gizlemedir. `v_providers_public.full_name`
 * anon role hala acik; API duzeyinde gizleme 10c-2 sonrasi ayri karardir.
 *
 * Bu modul ISTEMCIDEN de import edilebilir: Supabase istemcisi yalniz TIP
 * olarak alinir (`import type`), derlemede silinir — `next/headers` istemci
 * paketine girmez.
 */

/**
 * "Ayse Nur Kaya" -> "Ayse K." · "Kerem" -> "Kerem" · "" -> ""
 *
 * Ilk kelime oldugu gibi kalir, SON kelimenin ilk harfi (Turkce buyuk harf
 * kuraliyla) nokta ile eklenir. Tek kelimelik ad kisaltilmaz.
 */
export function kamuAdi(fullName: string | null | undefined): string {
  const ad = (fullName ?? '').trim().replace(/\s+/g, ' ');
  if (!ad) return '';
  const parcalar = ad.split(' ');
  if (parcalar.length === 1) return ad;
  const ilk = parcalar[0];
  const son = parcalar[parcalar.length - 1];
  const harf = son.slice(0, 1).toLocaleUpperCase('tr');
  return harf ? `${ilk} ${harf}.` : ilk;
}

/** Kisi adi kisaltilan roller (Duzeltme 05-E + 44). */
const KISALTILAN_ROLLER: ReadonlySet<string> = new Set([
  'professional',
  'client',
  'business',
]);

/**
 * Gosterilecek KISI adi: profesyonel, musteri ve kurumsal yetkilide kisaltilir;
 * ajansta ve rolu bilinmeyende oldugu gibi kalir.
 *
 * `tamAd` true ise (kendisi / admin / rezervasyonlu karsi taraf) kisaltma YOK.
 * Rol kontrolu burada yapilir — cagiran her yuzeyde tekrar yazilmaz. Kurulus
 * hesabinin UNVANI icin `tarafAdi` kullanilir (unvan kisaltilmaz).
 */
export function gosterilecekAd(
  rol: string | null | undefined,
  fullName: string | null | undefined,
  tamAd: boolean
): string {
  const ad = (fullName ?? '').trim();
  if (tamAd || !rol || !KISALTILAN_ROLLER.has(rol)) return ad;
  return kamuAdi(ad);
}

/** Ad kuralinin okudugu en kucuk profil sekli. */
export type AdSahibi = {
  role?: string | null;
  full_name?: string | null;
  company_name?: string | null;
};

/**
 * TARAF ADI (Duzeltme 44) — bir karsi tarafin ekranda yazilacak adi, TEK KURAL:
 *   - ajans / kurumsal hesapta ticari unvan (varsa) AYNEN,
 *   - kiside `gosterilecekAd` (kamu ad kurali).
 *
 * Eskiden her sayfa `company_name || full_name` zincirini kendi yaziyordu;
 * musteri adi boylece hicbir kurala girmiyordu.
 */
export function tarafAdi(
  kisi: AdSahibi | null | undefined,
  tamAd: boolean,
  yedek = ''
): string {
  if (!kisi) return yedek;
  const unvan = kisi.company_name?.trim();
  if ((kisi.role === 'agency' || kisi.role === 'business') && unvan) {
    return unvan;
  }
  return gosterilecekAd(kisi.role, kisi.full_name, tamAd) || yedek;
}

/**
 * BILDIRIM ADI (Duzeltme 44) — anlik bildirim ve e-posta metninde gecen ad.
 * Bu metinler rezervasyondan ONCE de gider ve alici tarafinda saklanir; bu
 * yuzden her zaman kisaltilmis kisi adi / unvan yazilir.
 */
export function bildirimAdi(
  kisi: AdSahibi | null | undefined,
  yedek = ''
): string {
  return tarafAdi(kisi, false, yedek);
}

/** Tam adi (ve iletisimi) acan rezervasyon durumlari. */
export function tamAdAcanDurum(durum: string | null | undefined): boolean {
  return durum === 'confirmed' || durum === 'completed';
}

type SunucuIstemcisi = Awaited<ReturnType<typeof createClient>>;

/**
 * Ziyaretcinin TAM ADINI gorebilecegi karsi taraflar (sunucu, Duzeltme 44).
 *
 * Olcut `tamAdGorebilirMi` ile ayni: aralarinda onayli ya da tamamlanmis
 * rezervasyon. Liste sayfalari (gelen talepler, islerim, tekliflerim) tek
 * sorguyla butun karsi taraflari ogrenir. Okuma ziyaretcinin GOREBILDIGI
 * rezervasyon satirlari uzerinden yapilir (RLS): kendi rezervasyonlari ve uyesi
 * oldugu kurulusunkiler. Donen kume iki yonu de tasir (musteri ve saglayici
 * kimlikleri); ziyaretcinin kendi kimligi de icinde olabilir, zarari yok.
 *
 * Hata halinde BOS kume doner: adlar kisaltilmis gorunur (guvenli taraf).
 */
export async function tamAdliKarsiTaraflar(
  supabase: SunucuIstemcisi
): Promise<Set<string>> {
  const kume = new Set<string>();
  const { data, error } = await supabase
    .from('bookings')
    .select('customer_id, professional_id, seller_provider_id')
    .in('status', ['confirmed', 'completed'])
    .limit(1000);
  if (error) {
    console.error('[kamu adi] karsi taraflar', error.code, error.message);
    return kume;
  }
  for (const b of (data ?? []) as {
    customer_id: string | null;
    professional_id: string | null;
    seller_provider_id: string | null;
  }[]) {
    if (b.customer_id) kume.add(b.customer_id);
    if (b.professional_id) kume.add(b.professional_id);
    if (b.seller_provider_id) kume.add(b.seller_provider_id);
  }
  return kume;
}

/**
 * Bu ziyaretci bu saglayicinin TAM adini gorebilir mi? (sunucu)
 *
 * Olcut iletisim bilgisi kapisiyla AYNI: onayli ya da tamamlanmis rezervasyon
 * (`app/mesajlar/[id]/page.tsx` `contactUnlocked` ve DB'deki `get_contact_info`
 * ayni kurali uyguluyor) — yeni bir DB nesnesi EKLENMEDI.
 *
 * Rezervasyon okumasi ziyaretcinin KENDI satirlari uzerinden yapilir
 * (`customer_id = ziyaretci`); ucuncu kisi adina sayim yapilmaz (bulgu 29).
 * Iki rezervasyon sekli de kapsanir (FAZ 7c): eski sekilde `professional_id`,
 * teklif seklinde `seller_provider_id`.
 */
export async function tamAdGorebilirMi(
  supabase: SunucuIstemcisi,
  opts: {
    providerId: string;
    viewerId: string | null;
    viewerIsAdmin?: boolean;
  }
): Promise<boolean> {
  const { providerId, viewerId, viewerIsAdmin = false } = opts;
  if (!viewerId) return false;
  if (viewerId === providerId) return true;
  if (viewerIsAdmin) return true;

  const { data, error } = await supabase
    .from('bookings')
    .select('id')
    .eq('customer_id', viewerId)
    .or(`professional_id.eq.${providerId},seller_provider_id.eq.${providerId}`)
    .in('status', ['confirmed', 'completed'])
    .limit(1);

  if (error) {
    // Hata halinde KISALTILMIS ad gosterilir (guvenli taraf).
    console.error('[kamu adi] rezervasyon kontrolu', error.code, error.message);
    return false;
  }
  return (data ?? []).length > 0;
}
