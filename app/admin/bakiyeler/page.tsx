import Link from 'next/link';
import { createClient } from '@/app/lib/supabase-server';
import { yoneticiKapisi } from '@/app/lib/yonetici-kapisi';
import { findProfileIdsByEmail } from '@/app/lib/admin-contacts';
import {
  PanelBaslik,
  PanelKart,
  KpiKutu,
  KpiSatir,
  VeriTablosu,
  type VeriSatiri,
  type VeriSutunu,
} from '@/app/components/panel';
import { sayiMetni, tlMetni, ucretsizDonemSuruyor } from '@/app/lib/teklif-ucreti-ozeti';
import { cuzdanOzeti } from '@/app/lib/bakiye';
import { TahsilatFormu } from './tahsilat-formu';

/**
 * Bakiyeler - yonetici sayfasi (`/admin/bakiyeler`). Teklif ucreti Asama B.
 *
 * VERI KAYNAGI: `provider_wallets` ve `offer_fee_settings` (RLS: yonetici
 * hepsini okur), adlar `profiles` tablosundan. Yazma yalniz RPC'lerle
 * (`actions.ts`): yukleme, geri odeme, duzeltme ve iade saglayici
 * sayfasindadir (`/admin/bakiyeler/[id]`).
 *
 * ERISIM: ilk satir `yoneticiKapisi()` (Guvenlik 09 kurali).
 */

export const dynamic = 'force-dynamic';

export const metadata = { title: 'Bakiyeler — Kashe' };

const CUZDAN_SINIRI = 500;
const ARAMA_SINIRI = 20;

const SUTUNLAR: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'Sağlayıcı', kartEtiketiGizle: true },
  { anahtar: 'odenmis', baslik: 'Ödenmiş', sayisal: true },
  { anahtar: 'hediye', baslik: 'Hediye', sayisal: true, dar: true },
  { anahtar: 'ayrilan', baslik: 'Ayrılan', sayisal: true },
  { anahtar: 'kullanilabilir', baslik: 'Kullanılabilir', sayisal: true },
];

type CuzdanSatiri = {
  provider_id: string;
  paid_balance: number | string;
  gift_balance: number | string;
  held_paid: number | string;
  held_gift: number | string;
};

type ProfilSatiri = {
  id: string;
  full_name: string | null;
  company_name: string | null;
  role: string | null;
};

type AyarSatiri = {
  charging_enabled: boolean | null;
  min_topup: number | string | null;
  free_until: string | null;
};

function profilAdi(p: ProfilSatiri | undefined): string {
  if (!p) return 'Silinmiş hesap';
  const ad =
    (p.role === 'agency' ? p.company_name?.trim() : null) ||
    p.full_name?.trim() ||
    p.company_name?.trim() ||
    'Adsız hesap';
  return p.role === 'agency' ? `${ad} (ajans)` : ad;
}

/** PostgREST `or` suzgecini bozabilecek karakterler aramadan cikarilir. */
function aramaMetni(q: string | undefined): string {
  return (q ?? '').replace(/[,()%*\\"]/g, ' ').trim().slice(0, 60);
}

export default async function BakiyelerSayfasi({
  searchParams,
}: {
  searchParams: Promise<{ q?: string }>;
}) {
  await yoneticiKapisi();
  const params = await searchParams;
  const supabase = await createClient();
  const arama = aramaMetni(params.q);

  const [cuzdanSonuc, ayarSonuc] = await Promise.all([
    supabase
      .from('provider_wallets')
      .select('provider_id, paid_balance, gift_balance, held_paid, held_gift')
      .order('paid_balance', { ascending: false })
      .limit(CUZDAN_SINIRI),
    supabase
      .from('offer_fee_settings')
      .select('charging_enabled, min_topup, free_until')
      .maybeSingle(),
  ]);

  if (cuzdanSonuc.error || ayarSonuc.error) {
    console.error(
      '[admin-bakiye] liste:',
      cuzdanSonuc.error?.code ?? ayarSonuc.error?.code
    );
    return (
      <div>
        <PanelBaslik eyebrow="Denetim">Bakiyeler</PanelBaslik>
        <p className="text-sm text-ink-72">
          Bakiyeler okunamadı. Teklif ücreti Aşama B göçü bu ortama uygulanmamış olabilir.
        </p>
      </div>
    );
  }

  const cuzdanlar = (cuzdanSonuc.data ?? []) as CuzdanSatiri[];
  const ayar = (ayarSonuc.data ?? null) as AyarSatiri | null;

  // Arama: cuzdani henuz olmayan saglayiciyi bulup ilk yuklemeyi yapabilmek icin.
  let bulunanlar: ProfilSatiri[] = [];
  if (arama) {
    const epostaIdleri = await findProfileIdsByEmail(supabase, arama);
    const parcalar = [`full_name.ilike.%${arama}%`, `company_name.ilike.%${arama}%`];
    if (epostaIdleri.length > 0) parcalar.push(`id.in.(${epostaIdleri.join(',')})`);
    const { data, error } = await supabase
      .from('profiles')
      .select('id, full_name, company_name, role')
      .in('role', ['professional', 'agency'])
      .or(parcalar.join(','))
      .order('full_name')
      .limit(ARAMA_SINIRI);
    if (error) console.error('[admin-bakiye] arama:', error.code);
    bulunanlar = (data ?? []) as ProfilSatiri[];
  }

  const idler = cuzdanlar.map((c) => c.provider_id);
  const profiller = new Map<string, ProfilSatiri>();
  if (idler.length > 0) {
    const { data, error } = await supabase
      .from('profiles')
      .select('id, full_name, company_name, role')
      .in('id', idler);
    if (error) console.error('[admin-bakiye] adlar:', error.code);
    for (const p of (data ?? []) as ProfilSatiri[]) profiller.set(p.id, p);
  }

  const ozetler = cuzdanlar.map((c) => ({ id: c.provider_id, ozet: cuzdanOzeti(c) }));
  const toplam = ozetler.reduce(
    (t, { ozet }) => ({
      odenmis: t.odenmis + ozet.odenmis,
      hediye: t.hediye + ozet.hediye,
      ayrilan: t.ayrilan + ozet.ayrilan,
    }),
    { odenmis: 0, hediye: 0, ayrilan: 0 }
  );

  const satirlar: VeriSatiri[] = ozetler.map(({ id, ozet }) => ({
    anahtar: id,
    href: `/admin/bakiyeler/${id}`,
    hucreler: {
      ad: profilAdi(profiller.get(id)),
      odenmis: tlMetni(ozet.odenmis),
      hediye: tlMetni(ozet.hediye),
      ayrilan: tlMetni(ozet.ayrilan),
      kullanilabilir: tlMetni(ozet.kullanilabilir),
    },
  }));

  const tahsilatAcik = ayar?.charging_enabled === true;

  return (
    <div className="space-y-6">
      <PanelBaslik
        eyebrow="Denetim"
        altNot="Sağlayıcıların teklif ücreti bakiyeleri. Yükleme, geri ödeme, düzeltme ve iade sağlayıcının sayfasından yapılır; her işlem denetim kaydına yazılır."
      >
        Bakiyeler
      </PanelBaslik>

      <KpiSatir>
        <KpiKutu
          etiket="Tahsilat"
          deger={tahsilatAcik ? 'Açık' : 'Kapalı'}
          vurgu={tahsilatAcik ? 'moss' : 'none'}
        />
        <KpiKutu
          etiket="Ödenmiş bakiye"
          deger={tlMetni(toplam.odenmis)}
          altNot={`${sayiMetni(cuzdanlar.length)} sağlayıcı`}
        />
        <KpiKutu etiket="Hediye kredisi" deger={tlMetni(toplam.hediye)} />
        <KpiKutu
          etiket="Ayrılan"
          deger={tlMetni(toplam.ayrilan)}
          altNot="Bekleyen tekliflerin ücreti"
        />
      </KpiSatir>

      <PanelKart baslik="Sağlayıcı bul">
        <form method="get" className="flex flex-wrap items-end gap-3">
          <label className="flex min-w-0 flex-1 basis-64 flex-col gap-1 text-xs text-ink-72">
            Ad, firma adı ya da e-posta
            <input
              type="search"
              name="q"
              defaultValue={arama}
              className="rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink"
            />
          </label>
          <button
            type="submit"
            className="kashe-tap rounded-lg border border-line px-4 py-2 text-sm text-ink hover:border-brand-ink/40"
          >
            Ara
          </button>
        </form>
        {arama &&
          (bulunanlar.length === 0 ? (
            <p className="mt-3 text-sm text-ink-72">Eşleşen profesyonel ya da ajans hesabı yok.</p>
          ) : (
            <ul className="mt-3 divide-y divide-line">
              {bulunanlar.map((p) => (
                <li key={p.id} className="flex items-center justify-between gap-3 py-2">
                  <span className="min-w-0 break-words text-sm text-ink">{profilAdi(p)}</span>
                  <Link
                    href={`/admin/bakiyeler/${p.id}`}
                    className="kashe-tap shrink-0 text-sm text-brand-ink hover:underline"
                  >
                    Bakiyeyi aç →
                  </Link>
                </li>
              ))}
            </ul>
          ))}
        <p className="mt-3 text-xs text-ink-72">
          Bakiyesi olmayan bir sağlayıcıya ilk yüklemeyi yapmak için önce burada bul.
        </p>
      </PanelKart>

      <PanelKart baslik="Bakiyesi olan sağlayıcılar">
        <VeriTablosu
          sutunlar={SUTUNLAR}
          satirlar={satirlar}
          bosMetin="Henüz bakiyesi olan sağlayıcı yok."
        />
        {cuzdanlar.length >= CUZDAN_SINIRI && (
          <p className="mt-3 text-xs text-ink-72">
            İlk {CUZDAN_SINIRI} sağlayıcı gösteriliyor; toplamlar bu listeye göredir.
          </p>
        )}
      </PanelKart>

      <PanelKart baslik="Tahsilat anahtarı">
        {ayar ? (
          <TahsilatFormu
            acik={tahsilatAcik}
            enAzYukleme={Number(ayar.min_topup ?? 250)}
            ucretsizDonem={ucretsizDonemSuruyor(ayar.free_until)}
          />
        ) : (
          <p className="text-sm text-ink-72">Ayar satırı okunamadı.</p>
        )}
      </PanelKart>
    </div>
  );
}
