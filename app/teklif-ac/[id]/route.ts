// TEKLIF DOSYASINI AC - /teklif-ac/<teklif id> (GET) -> /portal/teklif/<jeton>
//
// Duzeltme 32-D (Fahri satir 46): ajansin gonderdigi teklif dosyasi musteriye
// sohbetten iletilir. Sohbetteki "Teklifi ac" baglantisi buraya gelir; alici
// kendi oturumuyla 1 gun omurlu bir portal baglantisi uretir
// (`proposal_buyer_link`) ve portala yonlenir. Teklifin goruntusu, onayi ve
// revizyon istegi portalda: iki ayri ekran tutulmaz.
//
// KIM ACAR: teklifin alicisi (talebin musterisi) ya da alici kurumun
// yoneticisi. Kural veritabaninda; burada yalniz oturum ve askiya alma
// kontrolu var (route handler layout korumasindan gecmez).
//
// JETON: RPC donusunde bir kez gelir, yalniz yonlendirme adresine konur;
// LOGLANMAZ, veritabaninda yalniz ozeti durur.
//
// NEDEN ROUTE HANDLER: sayfa icindeki `redirect()` kok `loading.tsx`
// (Suspense) altinda akis basladiktan sonra HTTP yonlendirmesi yerine meta
// refresh uretir (bkz. `proxy.ts` notu). Burada gercek 303 doner.
//
// BAGLANTI `Link` ILE VERILMEZ: on yukleme (prefetch) bu adresi cagirir ve her
// cagri yeni baglanti uretir. Cagiranlar duz `a` kullanir.

import { NextResponse } from 'next/server';
import { createClient } from '@/app/lib/supabase-server';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
/** `encode(gen_random_bytes(32), 'hex')` -> 64 hex. */
const JETON_KALIBI = /^[0-9a-f]{64}$/;

/** RPC hatasi -> durum sayfasinin `neden` degeri (metinler ASCII; DB ile ayni). */
function neden(hata: { code?: string | null; message?: string | null }): string {
  const kod = hata.code ?? '';
  const mesaj = hata.message ?? '';
  if (kod === 'P0002') return 'yok';
  if (kod === '22023' && mesaj.includes('henuz gonderilmedi')) return 'taslak';
  if (kod === '22023' && mesaj.includes('kapatildi')) return 'kapali';
  return 'hata';
}

export async function GET(
  istek: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  const { id } = await params;
  const git = (yol: string) =>
    NextResponse.redirect(new URL(yol, istek.url), 303);

  if (!UUID_KALIBI.test(id)) return git('/teklif-ac?neden=yok');

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return git(`/giris?redirect=/teklif-ac/${id}`);

  const { data: askiKontrolu } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (askiKontrolu?.suspended_at) return git('/askiya-alindi');

  const { data, error } = await supabase.rpc('proposal_buyer_link', {
    p_proposal_id: id,
  });
  if (error) {
    // Jeton bu yolda yok; yalniz kod ve mesaj loglanir.
    console.error('[teklif-ac]', error.code, error.message);
    return git(`/teklif-ac?neden=${neden(error)}`);
  }
  if (typeof data !== 'string' || !JETON_KALIBI.test(data)) {
    console.error('[teklif-ac] beklenmeyen donus');
    return git('/teklif-ac?neden=hata');
  }

  const yanit = git(`/portal/teklif/${data}`);
  yanit.headers.set('Cache-Control', 'private, no-store');
  yanit.headers.set('Referrer-Policy', 'no-referrer');
  return yanit;
}
