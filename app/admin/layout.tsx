import { redirect } from 'next/navigation';
import { createClient } from '@/app/lib/supabase-server';
import { PanelKabugu } from '@/app/components/panel';
import type { PanelMenuGrubu } from '@/app/lib/panel-menu-tipler';

export const metadata = {
  title: 'Admin — Kashe',
  robots: {
    index: false,
    follow: false,
  },
};

/**
 * Admin layout — panel kabuğu ve menü.
 *
 * DIKKAT (Guvenlik 09): buradaki is_admin kontrolu TEK BASINA koruma DEGILDIR.
 * Next.js layout ile sayfayi ayni anda cizer; buradaki redirect() sayfanin
 * ciktisini durdurmaz. Asil kapi iki yerdedir:
 *   1. app/lib/supabase-middleware.ts (proxy): /admin istekleri cizimden once
 *      307 ile geri cevrilir.
 *   2. app/lib/yonetici-kapisi.ts: her admin sayfasinin ilk satiri
 *      `await yoneticiKapisi();`.
 * Buradaki kontrol ucuncu katman olarak durur.
 *
 * Yönetici olmayanlar /'a yönlendirilir (404 yerine sessiz yönlendirme —
 * admin sayfasının varlığını dışarıya sızdırmamak için).
 *
 * D1a: yerlesim artik ortak `PanelKabugu` (eski `AdminNav` bu kabuga dondu).
 * Menu SABIT: admin yuzeyinde rol/izin dallanmasi yok, maddeler ve siralari
 * aynen korundu — degisen yalniz kabuk.
 *
 * Duzeltme 34-B (Fahri satir 53): "Itirazlar" ayri madde (Yonetim grubunda;
 * eskiden yalniz Zeka sayfasinin icindeydi). Acik itiraz sayisi rozet olarak
 * yazilir; 0 ise rozet cizilmez.
 */
function adminMenusu(acikItiraz: number): PanelMenuGrubu[] {
  return [
    {
      baslik: 'Yönetim',
      maddeler: [
        { href: '/admin', etiket: 'Dashboard', ikon: 'gosterge' },
        { href: '/admin/profiller', etiket: 'Profiller', ikon: 'profil' },
        { href: '/admin/kullanicilar', etiket: 'Kullanıcılar', ikon: 'havuz' },
        {
          href: '/admin/kategori-talepleri',
          etiket: 'Kategori Talepleri',
          ikon: 'kategori',
        },
        {
          href: '/admin/itirazlar',
          etiket: 'İtirazlar',
          ikon: 'itiraz',
          rozet: acikItiraz,
        },
      ],
    },
    {
      baslik: 'Denetim',
      maddeler: [
        { href: '/admin/yorumlar', etiket: 'Yorumlar', ikon: 'mesaj' },
        { href: '/admin/sikayetler', etiket: 'Şikayetler', ikon: 'sikayet' },
        { href: '/admin/istatistikler', etiket: 'İstatistikler', ikon: 'istatistik' },
        // FAZ 9a: olay zinciri gostergeleri (huni + adalet). Veri yalniz
        // `analytics_summary` RPC'sinden gelir.
        { href: '/admin/zeka', etiket: 'Zeka', ikon: 'zeka' },
        // Revizyon R13.2: test hesaplari disarida tutulan haftalik kullanim raporu.
        { href: '/admin/kullanim', etiket: 'Kullanım', ikon: 'istatistik' },
        // Teklif ucreti Asama A: golge ucret ozeti, ucretsiz donem ve ayarlar.
        {
          href: '/admin/teklif-ucretleri',
          etiket: 'Teklif ücretleri',
          ikon: 'istatistik',
        },
        // Teklif ucreti Asama B: saglayici bakiyeleri, yukleme, iade, tahsilat anahtari.
        { href: '/admin/bakiyeler', etiket: 'Bakiyeler', ikon: 'istatistik' },
      ],
    },
    {
      baslik: 'İçerik',
      maddeler: [
        { href: '/admin/blog', etiket: 'Blog', ikon: 'blog' },
        { href: '/admin/gorusler', etiket: 'Görüşler', ikon: 'gorus' },
      ],
    },
  ];
}

export default async function AdminLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect('/');
  }

  const { data: profile } = await supabase
    .from('profiles')
    .select('is_admin, full_name, avatar_url')
    .eq('id', user.id)
    .single();

  if (!profile?.is_admin) {
    redirect('/');
  }

  const adminName = profile.full_name || user.email || 'Admin';

  // Acik itiraz sayisi (RLS: `trust_appeals` SELECT yoneticiye acik). Hata
  // olursa rozet cizilmez; menu yine gelir.
  const { count: acikItiraz, error: itirazHatasi } = await supabase
    .from('trust_appeals')
    .select('id', { count: 'exact', head: true })
    .eq('status', 'open');
  if (itirazHatasi) console.error('[admin] acik itiraz sayisi', itirazHatasi);

  return (
    <PanelKabugu
      menu={adminMenusu(acikItiraz ?? 0)}
      hesap={{
        ad: adminName,
        altSatir: 'Platform yöneticisi',
        avatarUrl: profile.avatar_url ?? null,
        rozet: 'Admin',
      }}
    >
      {children}
    </PanelKabugu>
  );
}
