import Link from 'next/link';
import { createClient } from '@/app/lib/supabase-server';
import { yoneticiKapisi } from '@/app/lib/yonetici-kapisi';
import {
  PanelBaslik,
  PanelKart,
  KpiKutu,
  KpiSatir,
  VeriTablosu,
  type VeriSatiri,
  type VeriSutunu,
} from '@/app/components/panel';
import { zamanMetni } from '@/app/lib/tarih';
import { durumEtiketi, tlMetni, turEtiketi } from '@/app/lib/teklif-ucreti-ozeti';
import {
  DEFTER_SUTUNLARI,
  UUID_KALIBI,
  cuzdanOzeti,
  defterSatirlariOku,
  hareketOzeti,
} from '@/app/lib/bakiye';
import { BakiyeIslemleri } from '../bakiye-islemleri';
import { UcretIadesi } from '../ucret-iadesi';

/**
 * Bir saglayicinin bakiyesi - yonetici sayfasi (`/admin/bakiyeler/[id]`).
 *
 * VERI KAYNAGI: `provider_wallets`, `wallet_ledger`, `offer_fees` (RLS:
 * yonetici hepsini okur). Yazma yalniz RPC'lerle (`../actions.ts`); her islem
 * denetim kaydina yazilir. Burada bakiye hesabi YOKTUR.
 *
 * ERISIM: ilk satir `yoneticiKapisi()` (Guvenlik 09 kurali).
 */

export const dynamic = 'force-dynamic';

export const metadata = { title: 'Sağlayıcı bakiyesi — Kashe' };

const DEFTER_SINIRI = 200;
const UCRET_SINIRI = 100;

const UCRET_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'teklif', baslik: 'Teklif', kartEtiketiGizle: true },
  { anahtar: 'tarih', baslik: 'Tarih', dar: true },
  { anahtar: 'durum', baslik: 'Durum' },
  { anahtar: 'ucret', baslik: 'Ücret', sayisal: true },
  { anahtar: 'islem', baslik: 'İşlem' },
];

const DEFTER_TABLOSU: VeriSutunu[] = [
  { anahtar: 'hareket', baslik: 'Hareket', kartEtiketiGizle: true },
  { anahtar: 'tarih', baslik: 'Tarih' },
  { anahtar: 'aciklama', baslik: 'Açıklama / referans', dar: true },
  { anahtar: 'tutar', baslik: 'Tutar', sayisal: true },
  { anahtar: 'bakiye', baslik: 'Bakiye', sayisal: true },
  { anahtar: 'ayrilan', baslik: 'Ayrılan', sayisal: true, dar: true },
];

type UcretSatiri = {
  id: string;
  kind: string;
  ordinal: number | null;
  fee: number | string;
  status: string;
  quote_request_id: string | null;
  created_at: string;
  viewed_at: string | null;
};

type ProfilSatiri = {
  id: string;
  full_name: string | null;
  company_name: string | null;
  role: string | null;
};

const YON_SINIFI: Record<string, string> = {
  arti: 'text-moss',
  eksi: 'text-ink',
  notr: 'text-ink-72',
};

function Geri() {
  return (
    <Link href="/admin/bakiyeler" className="hover:underline">
      ← Bakiyeler
    </Link>
  );
}

export default async function SaglayiciBakiyesiSayfasi({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  await yoneticiKapisi();
  const { id } = await params;

  if (!UUID_KALIBI.test(id)) {
    return (
      <div>
        <PanelBaslik eyebrow={<Geri />}>Sağlayıcı bulunamadı</PanelBaslik>
      </div>
    );
  }

  const supabase = await createClient();
  const [profilSonuc, cuzdanSonuc, ayarSonuc, defterSonuc, ucretSonuc] = await Promise.all([
    supabase
      .from('profiles')
      .select('id, full_name, company_name, role')
      .eq('id', id)
      .maybeSingle(),
    supabase
      .from('provider_wallets')
      .select('paid_balance, gift_balance, held_paid, held_gift')
      .eq('provider_id', id)
      .maybeSingle(),
    supabase.from('offer_fee_settings').select('min_topup').maybeSingle(),
    supabase
      .from('wallet_ledger')
      .select(DEFTER_SUTUNLARI)
      .eq('provider_id', id)
      .order('id', { ascending: false })
      .limit(DEFTER_SINIRI),
    supabase
      .from('offer_fees')
      .select('id, kind, ordinal, fee, status, quote_request_id, created_at, viewed_at')
      .eq('provider_id', id)
      .in('status', ['ayrildi', 'kesildi', 'serbest', 'iade'])
      .order('created_at', { ascending: false })
      .limit(UCRET_SINIRI),
  ]);

  if (cuzdanSonuc.error || defterSonuc.error) {
    console.error(
      '[admin-bakiye] ayrinti:',
      cuzdanSonuc.error?.code ?? defterSonuc.error?.code
    );
    return (
      <div>
        <PanelBaslik eyebrow={<Geri />}>Sağlayıcı bakiyesi</PanelBaslik>
        <p className="text-sm text-ink-72">
          Bakiye okunamadı. Teklif ücreti Aşama B göçü bu ortama uygulanmamış olabilir.
        </p>
      </div>
    );
  }

  const profil = (profilSonuc.data ?? null) as ProfilSatiri | null;
  const saglayiciMi = profil?.role === 'professional' || profil?.role === 'agency';
  const ad = profil
    ? (profil.role === 'agency' ? profil.company_name?.trim() : null) ||
      profil.full_name?.trim() ||
      profil.company_name?.trim() ||
      'Adsız hesap'
    : 'Silinmiş hesap';

  const cuzdan = (cuzdanSonuc.data ?? null) as Parameters<typeof cuzdanOzeti>[0];
  const ozet = cuzdanOzeti(cuzdan);
  const enAzYukleme = Number(
    (ayarSonuc.data as { min_topup: number | string | null } | null)?.min_topup ?? 250
  );
  const defter = defterSatirlariOku(defterSonuc.data);
  if (ucretSonuc.error) console.error('[admin-bakiye] ucretler:', ucretSonuc.error.code);
  const ucretler = (ucretSonuc.error ? [] : (ucretSonuc.data ?? [])) as UcretSatiri[];

  const ucretSatirlari: VeriSatiri[] = ucretler.map((u) => ({
    anahtar: u.id,
    hucreler: {
      teklif:
        u.kind === 'teklif_topla' && u.ordinal
          ? `${turEtiketi(u.kind)} · talebin ${u.ordinal}. teklifi`
          : turEtiketi(u.kind),
      tarih: zamanMetni(u.created_at) ?? '—',
      durum: durumEtiketi(u.status, ''),
      ucret: tlMetni(Number(u.fee)),
      islem:
        u.status === 'kesildi' || u.status === 'ayrildi' ? (
          <UcretIadesi ucretId={u.id} talepId={u.quote_request_id} saglayici={id} />
        ) : (
          '—'
        ),
    },
  }));

  const defterSatirlari: VeriSatiri[] = defter.map((s) => {
    const h = hareketOzeti(s);
    const aciklama = [s.not, s.referans ? `ref: ${s.referans}` : null]
      .filter(Boolean)
      .join(' · ');
    return {
      anahtar: String(s.id),
      hucreler: {
        hareket: h.baslik,
        tarih: zamanMetni(s.tarih) ?? '—',
        aciklama: aciklama || '—',
        tutar: <span className={YON_SINIFI[h.yon]}>{h.tutar}</span>,
        bakiye: tlMetni(s.bakiyeSonra),
        ayrilan: tlMetni(s.ayrilanSonra),
      },
    };
  });

  return (
    <div className="space-y-6">
      <PanelBaslik
        eyebrow={<Geri />}
        altNot={
          profil
            ? profil.role === 'agency'
              ? 'Ajans hesabı'
              : profil.role === 'professional'
                ? 'Profesyonel hesap'
                : 'Bu hesap sağlayıcı değil; bakiye yüklenemez.'
            : 'Hesap silinmiş; defter satırları saklanır.'
        }
      >
        {ad}
      </PanelBaslik>

      <KpiSatir>
        <KpiKutu etiket="Kullanılabilir" deger={tlMetni(ozet.kullanilabilir)} vurgu="moss" />
        <KpiKutu
          etiket="Ödenmiş bakiye"
          deger={tlMetni(ozet.odenmis)}
          altNot={`Çekilebilir: ${tlMetni(ozet.cekilebilir)}`}
        />
        <KpiKutu etiket="Hediye kredisi" deger={tlMetni(ozet.hediye)} />
        <KpiKutu etiket="Ayrılan" deger={tlMetni(ozet.ayrilan)} altNot="Bekleyen tekliflerin ücreti" />
      </KpiSatir>

      <PanelKart baslik="Bakiye işlemi">
        {saglayiciMi ? (
          <BakiyeIslemleri
            saglayici={id}
            cekilebilir={ozet.cekilebilir}
            enAzYukleme={enAzYukleme}
          />
        ) : (
          <p className="text-sm text-ink-72">
            Bakiye işlemi yalnız profesyonel ve ajans hesaplarında yapılır.
          </p>
        )}
      </PanelKart>

      <PanelKart baslik="Bakiyeden karşılanan teklif ücretleri">
        <VeriTablosu
          sutunlar={UCRET_SUTUNLARI}
          satirlar={ucretSatirlari}
          bosMetin="Bu sağlayıcının bakiyesinden ayrılmış ya da kesilmiş teklif ücreti yok."
        />
        <p className="mt-3 text-xs text-ink-72">
          Yalnız para hareketi olan ücretler listelenir (ayrıldı, kesildi, serbest
          kaldı, iade edildi). İade yalnız ayrılmış ya da kesilmiş ücrette yapılır.
          {ucretler.length >= UCRET_SINIRI ? ` Son ${UCRET_SINIRI} kayıt gösteriliyor.` : ''}
        </p>
      </PanelKart>

      <PanelKart baslik="Defter">
        <VeriTablosu
          sutunlar={DEFTER_TABLOSU}
          satirlar={defterSatirlari}
          bosMetin="Bu sağlayıcının bakiye hareketi yok."
        />
        <p className="mt-3 text-xs text-ink-72">
          Defter satırları değiştirilemez ve silinemez. Bakiye ve ayrılan sütunları
          hareketten sonraki toplamdır (ödenmiş + hediye).
          {defter.length >= DEFTER_SINIRI ? ` Son ${DEFTER_SINIRI} hareket gösteriliyor.` : ''}
        </p>
      </PanelKart>
    </div>
  );
}
