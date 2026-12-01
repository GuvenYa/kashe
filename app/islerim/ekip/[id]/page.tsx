import Link from 'next/link';
import { redirect } from 'next/navigation';
import { SuspendedNotice } from '@/app/components/suspended-notice';
import {
  DurumKarti,
  PanelBaslik,
  PanelKabugu,
  PanelKart,
  type DurumSatiri,
} from '@/app/components/panel';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { getCachedUser } from '@/app/lib/auth';
import { createClient } from '@/app/lib/supabase-server';
import { saticiMerkeziAcik } from '@/app/lib/satici-merkezi';
import { EKIP_ISLERI_YOLU, ekipIsi, type EkipIsi } from '../../ekip-isleri';

export const metadata = {
  title: 'Ekip işi — Kashe',
};

/**
 * EKIP ISI OZETI (Duzeltme 31, Fahri satir 45) — `/islerim/ekip/<uye id>`.
 *
 * Ekibe alinan kisinin gordugu SALT OKUNUR sayfa: etkinlik, rolu, ekibi
 * kuran, durum ve yeri onaylanmis diger uyeler. Fiyat, musteri ve ic notlar
 * burada YOK (RPC dondurmez). Kabul / ret dugmesi yok; ekip bildirimleri
 * ("seni ekibine ekledi", "is kesinlesti") bu sayfaya gelir.
 */
const SATIR = 'flex flex-col sm:flex-row gap-0.5 sm:gap-4 py-2.5';
const ETIKET =
  'shrink-0 sm:w-36 font-mono text-[10px] uppercase tracking-[0.14em] text-ink-50 sm:pt-0.5';

function durumOzeti(is: EkipIsi): {
  tamam: boolean;
  ilerleme: number;
  satirlar: DurumSatiri[];
} {
  if (is.durum === 'iptal') {
    return {
      tamam: false,
      ilerleme: 0,
      satirlar: [{ metin: 'Etkinlik ya da ekip iptal edildi', tamam: false }],
    };
  }
  // Gecmis iste de gercek durum yazilir (onaylanmadan gecmis olabilir).
  const onayli = is.yeriOnayli;
  const kesin = is.isKesin;
  const gecti = is.durum === 'tamamlandi';
  const satirlar: DurumSatiri[] = [
    {
      metin: is.eklendi ? `Ekibe alındın · ${is.eklendi}` : 'Ekibe alındın',
      tamam: true,
    },
    {
      metin: onayli
        ? 'Ekipteki yerin onaylandı'
        : gecti
          ? 'Ekipteki yerin onaylanmadı'
          : 'Ekipteki yerin henüz onaylanmadı',
      tamam: onayli,
    },
  ];
  // Kesinlesme (rezervasyon) yalniz ajans ekibinde olur.
  if (is.kuranKurulus && (kesin || !gecti)) {
    satirlar.push({
      metin: kesin
        ? 'Müşteri teklifi onayladı, iş kesinleşti'
        : 'İş, müşteri teklifi onaylayınca kesinleşir',
      tamam: kesin,
    });
  }
  if (gecti) {
    satirlar.push({ metin: 'Etkinlik tarihi geçti', tamam: true });
  }
  const tamamSayisi = satirlar.filter((s) => s.tamam).length;
  return {
    // Gecmis is "suruyor" gorunmesin: nokta yesil, cizgi dolu.
    tamam: gecti || tamamSayisi === satirlar.length,
    ilerleme: gecti ? 100 : (tamamSayisi / satirlar.length) * 100,
    satirlar,
  };
}

export default async function EkipIsiPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const supabase = await createClient();

  const user = await getCachedUser();
  if (!user) redirect(`/giris?redirect=/islerim/ekip/${id}`);

  const { data: suspensionCheck } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (suspensionCheck?.suspended_at) return <SuspendedNotice />;

  if (!(await saticiMerkeziAcik())) redirect('/profil');

  const [is, kabuk] = await Promise.all([
    ekipIsi(supabase, id),
    panelKabukProps(),
  ]);

  const geri = (
    <Link
      href={EKIP_ISLERI_YOLU}
      className="kashe-tap inline-flex items-center gap-2 px-4 py-2.5 border border-line-strong text-ink rounded-lg font-display font-semibold text-sm hover:border-brand-ink hover:text-brand-ink transition-colors whitespace-nowrap"
    >
      ← Ekip işlerim
    </Link>
  );

  if (!is) {
    return (
      <PanelKabugu {...kabuk}>
        <div className="max-w-3xl">
          <PanelBaslik eyebrow="İşlerim · Ekip işi" sagAlan={geri}>
            Ekip{' '}
            <em className="not-italic font-medium text-brand-accent">işi</em>
          </PanelBaslik>
          <div className="bg-card border border-line rounded-xl p-8 text-center">
            <p className="font-display text-lg text-ink mb-1">
              Bu ekip işi görünmüyor
            </p>
            <p className="text-ink-72 text-sm max-w-md mx-auto">
              Ekipten çıkarılmış olabilirsin ya da iş kaldırılmış olabilir.
              Güncel ekip işlerin İşlerim sayfasında.
            </p>
          </div>
        </div>
      </PanelKabugu>
    );
  }

  const ozet = durumOzeti(is);

  return (
    <PanelKabugu {...kabuk}>
      <div className="max-w-3xl">
        <PanelBaslik
          eyebrow="İşlerim · Ekip işi"
          altNot={
            is.kuranKurulus
              ? `${is.kuran} seni bu etkinliğin ekibine aldı. Bu sayfa bilgi içindir; teklifi ve müşteriyle iletişimi ajans yürütür.`
              : `${is.kuran} seni bu etkinliğin ekibine aldı. Bu sayfa bilgi içindir.`
          }
          sagAlan={geri}
        >
          Ekip{' '}
          <em className="not-italic font-medium text-brand-accent">işi</em>
        </PanelBaslik>

        <DurumKarti
          baslik={is.durumEtiketi}
          tamam={ozet.tamam}
          ilerleme={ozet.ilerleme}
          satirlar={ozet.satirlar}
        />
        <p className="text-sm text-ink-72 mt-3">{is.aciklama}</p>

        <div className="mt-6 space-y-6">
          <PanelKart baslik={is.etkinlikAdi}>
            <dl className="divide-y divide-line text-sm text-ink">
              {is.rol && (
                <div className={SATIR}>
                  <dt className={ETIKET}>Rolün</dt>
                  <dd className="min-w-0 font-semibold">{is.rol}</dd>
                </div>
              )}
              {is.etkinlikTuru && (
                <div className={SATIR}>
                  <dt className={ETIKET}>Etkinlik türü</dt>
                  <dd className="min-w-0">{is.etkinlikTuru}</dd>
                </div>
              )}
              <div className={SATIR}>
                <dt className={ETIKET}>Tarih</dt>
                <dd className="min-w-0">
                  {is.tarih ?? 'Tarih henüz belli değil'}
                  {is.saat && <span className="text-ink-72"> · {is.saat}</span>}
                </dd>
              </div>
              {is.sehir && (
                <div className={SATIR}>
                  <dt className={ETIKET}>Şehir</dt>
                  <dd className="min-w-0">{is.sehir}</dd>
                </div>
              )}
              <div className={SATIR}>
                <dt className={ETIKET}>Ekibi kuran</dt>
                <dd className="min-w-0">
                  {is.kuran}
                  {is.kuranProfilId && (
                    <>
                      {' · '}
                      <Link
                        href={`/p/${is.kuranProfilId}`}
                        className="kashe-tap text-brand-ink hover:underline"
                      >
                        Profili gör →
                      </Link>
                    </>
                  )}
                </dd>
              </div>
            </dl>
          </PanelKart>

          <PanelKart baslik="Ekipteki diğer kişiler">
            {is.digerleri.length === 0 ? (
              <p className="text-sm text-ink-72">
                Ekipte yeri onaylanmış başka kimse yok.
              </p>
            ) : (
              <ul className="divide-y divide-line">
                {is.digerleri.map((d, i) => (
                  <li
                    key={`${d.ad}-${d.rol ?? ''}-${i}`}
                    className="flex items-center justify-between gap-3 py-2.5 text-sm"
                  >
                    <span className="min-w-0 text-ink truncate">{d.ad}</span>
                    {d.rol && (
                      <span className="shrink-0 font-mono text-[10px] uppercase tracking-[0.12em] text-ink-72">
                        {d.rol}
                      </span>
                    )}
                  </li>
                ))}
              </ul>
            )}
            {is.netlesmeyen > 0 && (
              <p className="text-xs text-ink-72 mt-3">
                {is.netlesmeyen} kişinin yeri henüz netleşmedi; onaylanınca
                burada görünür.
              </p>
            )}
          </PanelKart>

          <p className="rounded-xl border border-line bg-paper-2 px-4 py-3 text-sm text-ink-72">
            Bu sayfada yalnız yeri onaylanan ekip üyeleri görünür; fiyat ve
            müşteri bilgisi yer almaz. Ekipteki yerinle ilgili bir değişiklik
            için {is.kuran} ile görüş; kabul ya da ret buradan verilmez.
          </p>
        </div>
      </div>
    </PanelKabugu>
  );
}
