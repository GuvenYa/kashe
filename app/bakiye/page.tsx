import { redirect } from 'next/navigation';
import { createClient } from '@/app/lib/supabase-server';
import { getCachedUser } from '@/app/lib/auth';
import {
  PanelKabugu,
  PanelBaslik,
  PanelKart,
  KpiKutu,
  KpiSatir,
  VeriTablosu,
  type VeriSatiri,
  type VeriSutunu,
} from '@/app/components/panel';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { tarihMetni, zamanMetni } from '@/app/lib/tarih';
import { tlMetni, turEtiketi } from '@/app/lib/teklif-ucreti-ozeti';
import {
  DEFTER_SUTUNLARI,
  bakiyeOzetiOku,
  defterSatirlariOku,
  hareketOzeti,
} from '@/app/lib/bakiye';

/**
 * Saglayicinin bakiye sayfasi (`/bakiye`) - teklif ucreti Asama B.
 *
 * VERI KAYNAGI: ozet `bakiyem()` RPC'sinden; hareketler `wallet_ledger`,
 * bekleyen tekliflere ayrilan ucretler `offer_fees` tablosundan (RLS: saglayici
 * yalniz kendi satirlarini okur). Burada bakiye hesabi YOKTUR.
 *
 * Tahsilat kapaliyken (bugunku durum) sayfa yalniz bunu soyler. Menude
 * baglantisi yoktur; tahsilat acilirken eklenecek (belge 59 bolum 7).
 * Yukleme ekrani yok: odeme kurulusu baglanana kadar bakiyeyi yonetici yazar.
 */

export const dynamic = 'force-dynamic';

export const metadata = { title: 'Bakiye — Kashe' };

const HAREKET_SINIRI = 100;

const AYRILAN_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'is', baslik: 'Teklif', kartEtiketiGizle: true },
  { anahtar: 'tarih', baslik: 'Ayrıldığı gün', dar: true },
  { anahtar: 'tutar', baslik: 'Ayrılan', sayisal: true },
];

const HAREKET_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'hareket', baslik: 'Hareket', kartEtiketiGizle: true },
  { anahtar: 'tarih', baslik: 'Tarih' },
  { anahtar: 'aciklama', baslik: 'Açıklama', dar: true },
  { anahtar: 'tutar', baslik: 'Tutar', sayisal: true },
];

type AyrilanUcret = {
  id: string;
  kind: string;
  ordinal: number | null;
  fee: number | string;
  conversation_id: string | null;
  held_at: string | null;
};

const YON_SINIFI: Record<string, string> = {
  arti: 'text-moss',
  eksi: 'text-ink',
  notr: 'text-ink-72',
};

/** Ucretsiz donemin son gunu: bitis aninin bir onceki ani, Istanbul gunuyle. */
function ucretsizSonGunMetni(bitis: string | null): string | null {
  if (!bitis) return null;
  const t = new Date(bitis).getTime();
  if (!Number.isFinite(t)) return null;
  return tarihMetni(new Date(t - 1).toISOString());
}

function Kabuk({
  kabuk,
  children,
}: {
  kabuk: Awaited<ReturnType<typeof panelKabukProps>>;
  children: React.ReactNode;
}) {
  return (
    <PanelKabugu {...kabuk}>
      <div className="max-w-5xl space-y-6">
        <PanelBaslik
          eyebrow="Bakiye"
          altNot="Teklif ücretleri bu bakiyeden karşılanır. Kashe işlerden komisyon almaz."
        >
          <em className="not-italic font-medium text-brand-accent">Bakiye</em>.
        </PanelBaslik>
        {children}
      </div>
    </PanelKabugu>
  );
}

function BilgiKutusu({ children }: { children: React.ReactNode }) {
  return (
    <div className="rounded-2xl border border-line bg-card p-6 text-sm leading-relaxed text-ink-72">
      {children}
    </div>
  );
}

function NasilIsler() {
  return (
    <PanelKart baslik="Teklif ücreti nasıl işler">
      <ul className="list-disc space-y-1.5 pl-5 text-sm leading-relaxed text-ink-72">
        <li>Teklifi gönderdiğinde ücret bakiyenden ayrılır; henüz kesilmez.</li>
        <li>Müşteri teklifini gördüğünde ya da yanıtladığında ücret kesilir.</li>
        <li>
          Müşteri görmeden teklifin süresi dolarsa ya da teklifi geri çekersen
          ayrılan tutar bakiyene döner.
        </li>
        <li>Önce hediye kredin, sonra ödenmiş bakiyen kullanılır.</li>
        <li>Bakiyen bir teklifin ücretine yetmiyorsa o teklif gönderilemez.</li>
      </ul>
    </PanelKart>
  );
}

export default async function BakiyeSayfasi() {
  const user = await getCachedUser();
  if (!user) {
    redirect('/giris?redirect=/bakiye');
  }

  const supabase = await createClient();
  const { data: profil } = await supabase
    .from('profiles')
    .select('role, suspended_at')
    .eq('id', user.id)
    .single();

  if (profil?.suspended_at) {
    redirect('/askiya-alindi');
  }

  const kabuk = await panelKabukProps();
  const saglayici = profil?.role === 'professional' || profil?.role === 'agency';

  if (!saglayici) {
    return (
      <Kabuk kabuk={kabuk}>
        <BilgiKutusu>
          Bakiye yalnızca hizmet veren profesyonel ve ajans hesapları için
          görüntülenir.
        </BilgiKutusu>
      </Kabuk>
    );
  }

  const [ozetSonuc, defterSonuc, ayrilanSonuc] = await Promise.all([
    supabase.rpc('bakiyem'),
    supabase
      .from('wallet_ledger')
      .select(DEFTER_SUTUNLARI)
      .eq('provider_id', user.id)
      .order('id', { ascending: false })
      .limit(HAREKET_SINIRI),
    supabase
      .from('offer_fees')
      .select('id, kind, ordinal, fee, conversation_id, held_at')
      .eq('provider_id', user.id)
      .eq('status', 'ayrildi')
      .order('held_at', { ascending: false })
      .limit(50),
  ]);

  const ozet = ozetSonuc.error ? null : bakiyeOzetiOku(ozetSonuc.data);
  if (!ozet) {
    if (ozetSonuc.error) console.error('[bakiye] ozet:', ozetSonuc.error.code);
    return (
      <Kabuk kabuk={kabuk}>
        <BilgiKutusu>Bakiye bilgisi şu an alınamadı. Biraz sonra yeniden dene.</BilgiKutusu>
      </Kabuk>
    );
  }

  if (defterSonuc.error) console.error('[bakiye] defter:', defterSonuc.error.code);
  if (ayrilanSonuc.error) console.error('[bakiye] ayrilan:', ayrilanSonuc.error.code);
  const defter = defterSonuc.error ? [] : defterSatirlariOku(defterSonuc.data);
  const ayrilanlar = (ayrilanSonuc.error ? [] : (ayrilanSonuc.data ?? [])) as AyrilanUcret[];

  // Tahsilat hic baslamamis ve hesapta hareket yok: yalniz durumu soyle.
  if (!ozet.tahsilatAcik && defter.length === 0) {
    const sonGun = ucretsizSonGunMetni(ozet.ucretsizBitis);
    return (
      <Kabuk kabuk={kabuk}>
        <BilgiKutusu>
          <p className="font-medium text-ink">Teklif ücreti tahsilatı henüz başlamadı.</p>
          <p className="mt-2">
            Şu an teklif vermek için bakiye gerekmiyor. Tahsilat başladığında
            bakiyen ve hareketlerin bu sayfada görünür; başlamadan önce ayrıca
            duyurulur.
            {sonGun ? ` Ücretsiz dönemin son günü ${sonGun}.` : ''}
          </p>
        </BilgiKutusu>
      </Kabuk>
    );
  }

  // Hareketteki ucretin sohbeti (satir baglantisi icin). Silinmis ucret
  // kaydinin sohbeti bulunamaz; o satir baglantisiz kalir.
  const ucretIdleri = Array.from(
    new Set(defter.map((s) => s.ucretId).filter((id): id is string => !!id))
  );
  const sohbetler = new Map<string, string>();
  for (const a of ayrilanlar) {
    if (a.conversation_id) sohbetler.set(a.id, a.conversation_id);
  }
  const eksik = ucretIdleri.filter((id) => !sohbetler.has(id));
  if (eksik.length > 0) {
    const { data, error } = await supabase
      .from('offer_fees')
      .select('id, conversation_id')
      .in('id', eksik);
    if (error) console.error('[bakiye] ucret sohbetleri:', error.code);
    for (const r of (data ?? []) as { id: string; conversation_id: string | null }[]) {
      if (r.conversation_id) sohbetler.set(r.id, r.conversation_id);
    }
  }

  const ayrilanSatirlari: VeriSatiri[] = ayrilanlar.map((a) => ({
    anahtar: a.id,
    href: a.conversation_id ? `/mesajlar/${a.conversation_id}` : undefined,
    hucreler: {
      is:
        a.kind === 'teklif_topla' && a.ordinal
          ? `${turEtiketi(a.kind)} · talebin ${a.ordinal}. teklifi`
          : turEtiketi(a.kind),
      tarih: tarihMetni(a.held_at) ?? '—',
      tutar: tlMetni(Number(a.fee)),
    },
  }));

  const hareketSatirlari: VeriSatiri[] = defter.map((s) => {
    const h = hareketOzeti(s);
    const sohbet = s.ucretId ? sohbetler.get(s.ucretId) : undefined;
    return {
      anahtar: String(s.id),
      href: sohbet ? `/mesajlar/${sohbet}` : undefined,
      hucreler: {
        hareket: h.baslik,
        tarih: zamanMetni(s.tarih) ?? '—',
        // Yalniz yonetici isleminin aciklamasi gosterilir; sistem notlari ic kayittir.
        aciklama: s.yonetici && s.not ? s.not : '—',
        tutar: <span className={YON_SINIFI[h.yon]}>{h.tutar}</span>,
      },
    };
  });

  return (
    <Kabuk kabuk={kabuk}>
      <KpiSatir>
        <KpiKutu
          etiket="Kullanılabilir"
          deger={tlMetni(ozet.kullanilabilir)}
          vurgu="moss"
          altNot="Yeni tekliflerde kullanabileceğin tutar"
        />
        <KpiKutu etiket="Ödenmiş bakiye" deger={tlMetni(ozet.odenmis)} />
        <KpiKutu
          etiket="Hediye kredisi"
          deger={tlMetni(ozet.hediye)}
          altNot="Önce bu kullanılır; geri ödenmez"
        />
        <KpiKutu
          etiket="Ayrılan"
          deger={tlMetni(ozet.ayrilan)}
          altNot="Bekleyen tekliflerin ücreti"
        />
      </KpiSatir>

      {!ozet.tahsilatAcik && (
        <BilgiKutusu>
          Teklif ücreti tahsilatı şu an kapalı: yeni tekliflerde bakiyenden
          ücret ayrılmıyor.
        </BilgiKutusu>
      )}

      <NasilIsler />

      {ozet.tahsilatAcik && (
        <PanelKart baslik="Bakiye yükleme">
          <p className="text-sm leading-relaxed text-ink-72">
            Çevrim içi yükleme henüz açılmadı. Bakiye yüklemek ya da
            kullanmadığın ödenmiş bakiyeyi geri almak için{' '}
            <a href="mailto:info@kashe.net?subject=Bakiye" className="text-brand-ink hover:underline">
              info@kashe.net
            </a>{' '}
            adresine yazabilirsin.
            {ozet.enAzYukleme > 0
              ? ` En az yükleme tutarı ${tlMetni(ozet.enAzYukleme)}.`
              : ''}
          </p>
        </PanelKart>
      )}

      <PanelKart baslik="Bekleyen tekliflere ayrılan">
        <VeriTablosu
          sutunlar={AYRILAN_SUTUNLARI}
          satirlar={ayrilanSatirlari}
          bosMetin="Ücreti ayrılmış bekleyen teklifin yok."
        />
      </PanelKart>

      <PanelKart baslik="Hareketler">
        <VeriTablosu
          sutunlar={HAREKET_SUTUNLARI}
          satirlar={hareketSatirlari}
          bosMetin="Henüz bakiye hareketi yok."
        />
        {defter.length >= HAREKET_SINIRI && (
          <p className="mt-3 text-xs text-ink-72">
            Son {HAREKET_SINIRI} hareket gösteriliyor.
          </p>
        )}
      </PanelKart>
    </Kabuk>
  );
}
