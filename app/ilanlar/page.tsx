import Link from 'next/link';
import { TopNav } from '@/app/components/sections/top-nav';
import { VurguEtiketi } from '@/app/components/ui/vurgu-etiketi';
import { getZiyaretci, saticiRol } from '@/app/lib/ziyaretci';

/**
 * ILANLAR KAPANDI (Duzeltme 41; Fahri: Sorular 12-B, "modul tamamen kapansin").
 *
 * Ilan tahtasi, "Ilanlarim" ve "Basvurularim" kalkti; is artik Teklif Topla ile
 * yuruyor. Bu sayfa eski baglantilarin (bildirim, e-posta, yer imi) dustugu
 * TEK yer: `next.config.ts` icindeki yonlendirmeler `/ilanlar/...`,
 * `/ilanlarim` ve `/basvurularim` adreslerini buraya getirir. Veritabaninda da
 * kapi var (`fn_duz41_ilanlar_kapali`): yeni ilan, basvuru ya da ilan daveti
 * eklenemez.
 *
 * Dugmeler ziyaretciye gore secilir: satici (profesyonel / ajans) gelen
 * taleplere, alici ve girissiz ziyaretci Teklif Topla'ya gider.
 */
export const metadata = {
  title: 'İlanlar bölümü kapandı — Kashe',
  robots: { index: false, follow: true },
};

const BIRINCIL =
  'kashe-tap inline-flex items-center justify-center gap-2 px-7 py-3.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:-translate-x-0.5 hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)] transition-all';
const IKINCIL =
  'kashe-tap inline-flex items-center justify-center gap-2 px-7 py-3.5 bg-transparent border border-ink text-ink rounded-lg font-display font-semibold text-sm hover:bg-ink hover:text-paper transition-all';

export default async function IlanlarKapandi() {
  const ziyaretci = await getZiyaretci();
  const satici = saticiRol(ziyaretci);

  const aciklama = satici
    ? 'Yeni işler artık teklif talebi olarak gelir. Müşteri ihtiyacını yazar; rolün ve şehrin tutuyorsa talep İşlerim sayfana düşer, teklifini oradan verirsin.'
    : 'İhtiyacını bir kez yaz; talebin, rolü ve şehri tutan profesyonellere gitsin. Gelen teklifleri tek yerde karşılaştırırsın.';
  const birincil = satici
    ? { href: '/islerim', etiket: 'İşlerime git' }
    : { href: '/teklif-topla', etiket: 'Teklif topla' };
  const ikincil = satici
    ? { href: '/profil/duzenle', etiket: 'Profilini güncelle' }
    : ziyaretci.girisli
      ? { href: '/kashe-ai', etiket: 'Etkinliğini planla' }
      : { href: '/kesfet', etiket: 'Profesyonelleri keşfet' };

  return (
    <>
      <TopNav />
      <main className="min-h-screen bg-paper px-6 md:px-12 py-16 md:py-24">
        <div className="max-w-2xl mx-auto text-center">
          <VurguEtiketi>İlanlar</VurguEtiketi>
          <h1 className="font-display font-semibold text-3xl md:text-5xl text-ink tracking-tight leading-tight mt-4">
            İlanlar bölümü{' '}
            <em className="not-italic text-brand-accent">kapandı</em>.
          </h1>
          <p className="mt-5 text-ink-72 text-base md:text-lg leading-relaxed">
            Kashe&apos;de iş artık Teklif Topla ile yürüyor. {aciklama}
          </p>

          <div className="flex flex-col sm:flex-row gap-3 justify-center mt-8">
            <Link href={birincil.href} className={BIRINCIL}>
              {birincil.etiket}
            </Link>
            <Link href={ikincil.href} className={IKINCIL}>
              {ikincil.etiket}
            </Link>
          </div>

          <p className="mt-10 text-sm text-ink-72 leading-relaxed">
            Açık ilanlar kapatıldı. Kabul edilmiş başvurulardan doğan sohbetler{' '}
            <Link href="/mesajlar" className="text-brand-ink hover:underline">
              Mesajlar
            </Link>
            &apos;da duruyor.
          </p>
        </div>
      </main>
    </>
  );
}
