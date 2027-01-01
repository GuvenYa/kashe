import Link from 'next/link';
import { TopNav } from '@/app/components/sections/top-nav';
import { getZiyaretci, saticiRol } from '@/app/lib/ziyaretci';

export const metadata = {
  title: 'Fiyatlandırma — Kashe',
  description:
    "Kashe premium profil paketleri ve fiyatları. Lansmana özel 3 ay ücretsiz.",
};

// Premium profil paketleri (doküman 12.2)
const PLANS = [
  {
    key: 'standard',
    name: 'Standart',
    price: 'Ücretsiz',
    period: '',
    highlight: false,
    features: [
      'Temel profil',
      'Sınırlı portföy',
      'Standart listelenme',
    ],
  },
  {
    key: 'premium',
    name: 'Premium',
    price: '499 TL',
    period: '/ ay',
    highlight: true,
    features: [
      'Sponsorlu alanda öne çıkma (organik sıralama değişmez)',
      'Daha geniş portföy',
      'Profil istatistikleri',
      'Premium rozeti',
    ],
  },
  {
    key: 'plus',
    name: 'Profesyonel Plus',
    price: '999 TL',
    period: '/ ay',
    highlight: false,
    features: [
      'Premium\'un tüm özellikleri',
      // Sorular 18-B: Teklif Topla'nin kotali seciminde (5 / 10 / 20) Plus
      // hesaplar Premium'dan once secilir (`select-recipients.ts`).
      'Teklif taleplerinde öncelik',
      'Kategori vitrini',
    ],
  },
  {
    key: 'agency',
    name: 'Ajans Paketi',
    price: '1.999 TL',
    period: '/ ay',
    highlight: false,
    features: [
      'Çoklu profil yönetimi',
      'Ekip ve portföy alanı',
      'Paket hizmet sunumu',
      'Ajans rozeti',
    ],
  },
];

function Check() {
  return (
    <svg
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      className="shrink-0 mt-0.5 text-moss"
      xmlns="http://www.w3.org/2000/svg"
      aria-hidden="true"
    >
      <path
        d="M5 12l4 4 10-10"
        stroke="currentColor"
        strokeWidth="2.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
    </svg>
  );
}

export default async function FiyatlandirmaPage() {
  // Girisli kullaniciya "uye ol" gosterilmez. Paketler SATICI tarafina ait:
  // profesyonel/ajans Premium sayfasina gider, alici rollerde dugme hic cikmaz.
  const ziyaretci = await getZiyaretci();
  const satici = saticiRol(ziyaretci);
  const planDugmesi = !ziyaretci.girisli || satici;

  return (
    <>
      <TopNav />
      <main className="min-h-screen bg-paper">
        {/* HERO */}
        <section className="border-b border-line">
          <div className="max-w-5xl mx-auto px-6 md:px-12 py-16 md:py-24 text-center">
            <p className="font-mono text-xs uppercase tracking-[0.16em] text-brand-ink mb-4">
              Fiyatlandırma
            </p>
            <h1 className="font-display font-semibold text-4xl md:text-6xl text-ink tracking-tight leading-[1.05]">
              Görünürlüğünü{' '}
              <em className="text-brand-ink not-italic italic font-medium">
                büyüt
              </em>
              .
            </h1>
            <p className="text-ink-72 text-lg mt-5 max-w-2xl mx-auto leading-relaxed">
              Kashe&apos;de profil oluşturmak her zaman ücretsiz. Daha fazla
              görünürlük ve özellik isteyenler için premium paketler.
            </p>

            {/* Kampanya rozeti */}
            <div className="inline-flex items-center gap-2 mt-7 px-4 py-2 rounded-full bg-[#F4E9C8] border border-[#D9C179] text-[#8A6D1F]">
              <svg width="16" height="16" viewBox="0 0 24 24" fill="currentColor" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
                <path d="M12 2L15.09 8.26L22 9.27L17 14.14L18.18 21.02L12 17.77L5.82 21.02L7 14.14L2 9.27L8.91 8.26L12 2Z" />
              </svg>
              <span className="font-display font-semibold text-sm">
                Lansmana özel: tüm premium paketler 3 ay ücretsiz
              </span>
            </div>
          </div>
        </section>

        {/* PREMIUM PAKETLER */}
        <section className="max-w-7xl mx-auto px-6 md:px-12 py-16 md:py-20">
          <div className="grid grid-cols-1 md:grid-cols-2 lg:grid-cols-4 gap-5">
            {PLANS.map((plan) => (
              <div
                key={plan.key}
                className={`relative flex flex-col rounded-2xl p-6 transition-all ${
                  plan.highlight
                    ? 'bg-card border-2 border-[#D9C179] ring-1 ring-[#D9C179]/40 shadow-[0_18px_40px_-20px_rgba(138,109,31,0.30)]'
                    : 'bg-card border border-line'
                }`}
              >
                {plan.highlight && (
                  <span className="absolute -top-3 left-1/2 -translate-x-1/2 font-mono text-[10px] uppercase tracking-[0.14em] text-[#8A6D1F] bg-[#F4E9C8] border border-[#D9C179] px-3 py-1 rounded-full">
                    En popüler
                  </span>
                )}
                <h3 className="font-display text-xl text-ink mb-1">
                  {plan.name}
                </h3>
                <div className="flex items-baseline gap-1 mb-5">
                  <span className="font-display text-3xl text-ink font-medium">
                    {plan.price}
                  </span>
                  {plan.period && (
                    <span className="text-sm text-ink-72">{plan.period}</span>
                  )}
                </div>
                <ul className="space-y-2.5 flex-1 mb-6">
                  {plan.features.map((f) => (
                    <li
                      key={f}
                      className="flex items-start gap-2 text-sm text-ink-72"
                    >
                      <Check />
                      <span>{f}</span>
                    </li>
                  ))}
                </ul>
                {planDugmesi && (
                  <Link
                    href={
                      ziyaretci.girisli
                        ? '/premium'
                        : plan.key === 'agency'
                          ? '/uye-ol/ajans'
                          : '/uye-ol?rol=profesyonel'
                    }
                    className={`inline-flex items-center justify-center px-4 py-2.5 rounded-lg font-display font-semibold text-sm transition-all ${
                      plan.highlight
                        ? 'bg-brand-ink text-paper hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)]'
                        : 'border border-ink text-ink hover:bg-ink hover:text-paper'
                    }`}
                  >
                    {ziyaretci.girisli
                      ? 'Planı seç'
                      : plan.key === 'standard'
                        ? 'Ücretsiz başla'
                        : 'Üye ol'}
                  </Link>
                )}
              </div>
            ))}
          </div>
          <p className="text-center text-xs text-ink-72 mt-6">
            Premium profiller &quot;Sponsorlu&quot; etiketiyle gösterilir.
          </p>
          <p className="text-center text-xs text-ink-72 mt-2">
            Tüm fiyatlara KDV dahil değildir. Lansman kampanyası boyunca premium
            özellikler ücretsiz sunulur.
          </p>
        </section>

        {/* Duzeltme 41: "Ilan one cikarma" bolumu kalkti (ilanlar kapandi). */}

        {/* KOMISYON NOTU: 1 Ocak 2027 karari, islemden komisyon alinmaz ve
            tahsilat platformdan gecmez (docs/envanter/55). */}
        <section className="max-w-3xl mx-auto px-6 md:px-12 py-14 text-center">
          <p className="text-ink-72 leading-relaxed">
            Kashe işlerden{' '}
            <span className="text-ink font-medium">komisyon almaz</span>; ödeme
            müşteri ile profesyonel arasında kalır. Profil oluşturmak ve teklif
            almak ücretsizdir. Lansman döneminde teklif vermek de ücretsizdir;
            sonrasında alınacak teklif ücreti önceden duyurulur.
          </p>
        </section>

        {/* CTA — satici cagrisi. Girisli ALICI rolunde (client/business) bu blok
            hic render edilmez: paketler ona ait degil. */}
        {planDugmesi && (
        <section className="border-t border-line bg-card">
          <div className="max-w-4xl mx-auto px-6 md:px-12 py-16 text-center">
            <h2 className="font-display font-semibold text-3xl md:text-4xl text-ink tracking-tight">
              Sahnede{' '}
              <em className="text-brand-ink not-italic italic font-medium">
                yerini al
              </em>
            </h2>
            <p className="text-ink-72 mt-3 max-w-xl mx-auto">
              {ziyaretci.girisli
                ? 'Profilini güncel tut, lansman kampanyasıyla premium özellikleri 3 ay ücretsiz dene.'
                : 'Profilini oluştur, lansman kampanyasıyla premium özellikleri 3 ay ücretsiz dene.'}
            </p>
            <div className="flex flex-col sm:flex-row gap-3 justify-center mt-7">
              <Link
                href={ziyaretci.girisli ? '/premium' : '/uye-ol?rol=profesyonel'}
                className="inline-flex items-center justify-center gap-2 px-7 py-3.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:-translate-x-0.5 hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)] transition-all"
              >
                {ziyaretci.girisli ? 'Premium sayfası →' : 'Ücretsiz üye ol'}
              </Link>
              <Link
                href="/kesfet"
                className="inline-flex items-center justify-center gap-2 px-7 py-3.5 bg-transparent border border-ink text-ink rounded-lg font-display font-semibold text-sm hover:bg-ink hover:text-paper transition-all"
              >
                Profesyonelleri keşfet
              </Link>
            </div>
          </div>
        </section>
        )}
      </main>
    </>
  );
}
