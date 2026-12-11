import 'server-only';
import { cache } from 'react';
import { redirect } from 'next/navigation';
import { createClient } from '@/app/lib/supabase-server';

/**
 * Yonetici kapisi (Guvenlik 09, 11 Aralik 2026; ilk commit iletisinde "Guvenlik 05"
 * diye gecer - o ad 6 Kasim paketine aitti).
 *
 * NEDEN: yetki kontrolu yalniz `app/admin/layout.tsx` icindeydi. Next.js
 * layout ile sayfayi AYNI ANDA cizer; layout `redirect()` dese bile sayfanin
 * ciktisi (ve cektigi veri) yanita girmis olur. Kok `app/loading.tsx` akisi
 * erken baslattigi icin yanit 200 doner, yonlendirme ise 1 sn sonra calisan
 * bir meta etiketine donusur. Sonuc: yonetici olmayan biri (girissiz ziyaretci
 * dahil) /admin sayfalarinin icerigini yanitin icinde okuyabiliyordu
 * (Fahri bulgu satiri 58).
 *
 * COZUM iki katman:
 *   1. `proxy.ts` -> `updateSession` (app/lib/supabase-middleware.ts): /admin
 *      istekleri sayfa cizilmeden ONCE gercek bir 307 ile geri cevrilir.
 *   2. Bu dosya: her admin sayfasi ILK is olarak `yoneticiKapisi()` cagirir;
 *      yonetici degilse sayfa hicbir veri cekmeden `redirect('/')` atar.
 *
 * KURAL: `app/admin` altina eklenen her sunucu sayfasinin ilk satiri
 * `await yoneticiKapisi();` olmali. Istemci sayfalarinda (`'use client'`:
 * istatistikler, zeka) bu cagri yapilamaz; onlari 1. katman korur, verileri
 * de yalniz yoneticiye acik RPC'lerden gelir.
 *
 * Yonlendirme 404 degil sessizce ana sayfaya: admin yuzeyinin varligini
 * disariya soylememek icin (layout'taki eski davranisla ayni).
 *
 * `cache`: ayni istekte birden cok cagri tek sorguya iner.
 */
export const yoneticiMi = cache(async (): Promise<boolean> => {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return false;

  const { data: profil } = await supabase
    .from('profiles')
    .select('is_admin')
    .eq('id', user.id)
    .maybeSingle();

  return profil?.is_admin === true;
});

export async function yoneticiKapisi(): Promise<void> {
  if (!(await yoneticiMi())) {
    redirect('/');
  }
}
