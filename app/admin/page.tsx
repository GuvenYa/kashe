import { KASHE_SAAT_DILIMI } from '@/app/lib/tarih';
import Link from 'next/link';
import { createClient } from '@/app/lib/supabase-server';
import { getAdminProfileContacts } from '@/app/lib/admin-contacts';
import { Eyebrow } from '@/app/components/ui/eyebrow';
import { DonusumOzetiKarti, donusumOzetiOku } from './donusum-ozeti';
import { yoneticiKapisi } from '@/app/lib/yonetici-kapisi';

export const metadata = {
  title: 'Dashboard — Kashe Admin',
};

// Helper: tarih formatlama
function formatDate(iso: string): string {
  return new Date(iso).toLocaleDateString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    day: 'numeric',
    month: 'short',
    hour: '2-digit',
    minute: '2-digit',
  });
}

export default async function AdminDashboardPage() {
  await yoneticiKapisi();
  const supabase = await createClient();

  const now = new Date();
  const startOfToday = new Date(now.getFullYear(), now.getMonth(), now.getDate());
  // NOT: "bu hafta" ve "toplam" rezervasyon artik RPC'den geliyor (A6), bu
  // yuzden yerel tarih penceresi gerekmiyor.

  // 4 ana sayı için paralel sorgular
  const [
    todayUsersResult,
    weekBookingsResult,
    pendingCategoryRequestsResult,
    suspendedUsersResult,
    pendingReportsResult,
    totalUsersResult,
    totalProsResult,
    totalBookingsResult,
    recentCategoryRequestsResult,
    recentSuspensionsResult,
    recentNewUsersResult,
    pendingProvidersResult,
    revisionProvidersResult,
    donusumResult,
  ] = await Promise.all([
    // Bugün yeni kayıt
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .gte('created_at', startOfToday.toISOString()),
    // A6 — rezervasyon sayilari RPC'den: `bookings` DOGRUDAN sayildiginda
    // admin RLS yalniz taraf oldugu satirlari donduruyor (eksik sayim).
    // `admin_stats_weekly_compare` ve `admin_report_stats` SECURITY DEFINER
    // (ayni RPC'ler `/admin/rapor` ve `/admin/istatistikler`de de kullaniliyor).
    supabase.rpc('admin_stats_weekly_compare'),
    // Bekleyen kategori talebi
    supabase
      .from('category_requests')
      .select('id', { count: 'exact', head: true })
      .eq('status', 'pending'),
    // Şu an askıda kullanıcı
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .not('suspended_at', 'is', null),
    // Bekleyen şikayet
    supabase
      .from('reports')
      .select('id', { count: 'exact', head: true })
      .eq('status', 'pending'),

    // Toplam istatistikler (alt bilgi)
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true }),
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .in('role', ['professional', 'agency']),
    supabase.rpc('admin_report_stats'),

    // Son 5 kategori talebi
    supabase
      .from('category_requests')
      .select('id, category_name, status, created_at, user_id')
      .order('created_at', { ascending: false })
      .limit(5),

    // Son 5 askıya alınan
    supabase
      .from('profiles')
      .select('id, full_name, suspended_at')
      .not('suspended_at', 'is', null)
      .order('suspended_at', { ascending: false })
      .limit(5),

    // Son 5 yeni kullanıcı
    supabase
      .from('profiles')
      .select('id, full_name, company_name, role, created_at')
      .order('created_at', { ascending: false })
      .limit(5),

    // Duzeltme 01 (#6): onay kuyrugu. Kaynak `profiles` — /admin/profiller
    // listesiyle ayni kume (profesyonel + isletme + ajans). Isletme (kurum)
    // hesaplarinin `providers` satiri yok; providers'dan sayinca kart eksik
    // kaliyordu (Sahne turu 3 Kas). Revizyon istenenler ayri sayilir, ikisi
    // ayni karta girer.
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .in('role', ['professional', 'business', 'agency'])
      .eq('approval_status', 'pending'),
    supabase
      .from('profiles')
      .select('id', { count: 'exact', head: true })
      .in('role', ['professional', 'business', 'agency'])
      .eq('approval_status', 'revision'),
    // Duzeltme 31 / 34-D (Fahri satir 48): talep -> teklif -> anlasma
    // oranlari. Sohbet ve teklifler admin RLS'inde dogrudan okunamaz; RPC
    // yalniz sayi doner.
    supabase.rpc('admin_conversion_summary', { p_days: 30 }),
  ]);

  const todayUsers = todayUsersResult.count ?? 0;
  // "Bu hafta rezervasyon": weekly_compare'in `rezervasyon` satiri.
  // Hata ya da satir yoksa null -> kartta "—" (sayi uydurulmaz).
  let weekBookings: number | null = null;
  if (weekBookingsResult.error) {
    console.error(
      '[admin] admin_stats_weekly_compare:',
      weekBookingsResult.error
    );
  } else {
    const satir = (
      (weekBookingsResult.data ?? []) as {
        metric: string;
        this_week: number | string | null;
      }[]
    ).find((r) => r.metric === 'rezervasyon');
    weekBookings = satir ? Number(satir.this_week ?? 0) : null;
  }
  const pendingCategoryRequests = pendingCategoryRequestsResult.count ?? 0;
  const suspendedUsers = suspendedUsersResult.count ?? 0;
  const pendingReports = pendingReportsResult.count ?? 0;
  const pendingProviders = pendingProvidersResult.count ?? 0;
  const revisionProviders = revisionProvidersResult.count ?? 0;
  // Hata ya da beklenmeyen bicim -> null (kartta "okunamadi"; sayi uydurulmaz).
  if (donusumResult.error) {
    console.error('[admin] admin_conversion_summary:', donusumResult.error);
  }
  const donusum = donusumResult.error
    ? null
    : donusumOzetiOku(donusumResult.data);

  const totalUsers = totalUsersResult.count ?? 0;
  const totalPros = totalProsResult.count ?? 0;
  // "Rezervasyon" (toplam): `admin_report_stats` `bookings` metriginin
  // aylik satirlarinin toplami.
  let totalBookings: number | null = null;
  if (totalBookingsResult.error) {
    console.error('[admin] admin_report_stats:', totalBookingsResult.error);
  } else {
    totalBookings = (
      (totalBookingsResult.data ?? []) as {
        metric: string;
        cnt: number | string | null;
      }[]
    )
      .filter((r) => r.metric === 'bookings')
      .reduce((t, r) => t + Number(r.cnt ?? 0), 0);
  }

  const recentCategoryRequests = recentCategoryRequestsResult.data ?? [];
  // email ve suspension_reason authenticated rolüne kapalı (PII adım 2b) — admin RPC'siyle birleşir.
  const dashboardContacts = await getAdminProfileContacts(supabase, [
    ...(recentSuspensionsResult.data ?? []).map((u) => u.id),
    ...(recentNewUsersResult.data ?? []).map((u) => u.id),
  ]);
  const recentSuspensions = (recentSuspensionsResult.data ?? []).map((u) => ({
    ...u,
    email: dashboardContacts.get(u.id)?.email ?? null,
    suspension_reason: dashboardContacts.get(u.id)?.suspension_reason ?? null,
  }));
  const recentNewUsers = (recentNewUsersResult.data ?? []).map((u) => ({
    ...u,
    email: dashboardContacts.get(u.id)?.email ?? null,
  }));

  return (
    <>
      {/* Header */}
      <div className="mb-8 md:mb-10 flex items-start justify-between gap-4 flex-wrap">
        <div>
          <Eyebrow variant="inline" className="mb-2">
            Admin Paneli
          </Eyebrow>
          <h1 className="font-display font-light text-3xl md:text-4xl text-ink tracking-[-0.02em] leading-tight">
            Dashboard
          </h1>
          <p className="text-sm text-ink-72 mt-2">
            Platformun canlı durumu ve hızlı aksiyonlar.
          </p>
        </div>
        {/* Excel raporu — admin-only route handler (server üretim) */}
        <a
          href="/admin/rapor"
          className="shrink-0 inline-flex items-center gap-2 px-4 py-2.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors"
        >
          <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
            <path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4M7 10l5 5 5-5M12 15V3" />
          </svg>
          Rapor indir (.xlsx)
        </a>
      </div>

      {/* Ust sayi kartlari (Duzeltme 01 ile alti oldu) */}
      <div className="grid grid-cols-2 md:grid-cols-3 lg:grid-cols-6 gap-3 md:gap-4 mb-10">
        <StatCard
          label="Bugün yeni kayıt"
          value={todayUsers}
          accent="brandInk"
        />
        <StatCard
          label="Bu hafta rezervasyon"
          value={weekBookings}
          accent="moss"
        />
        <StatCard
          label="Bekleyen kategori talebi"
          value={pendingCategoryRequests}
          accent="brandAccent"
          href="/admin/kategori-talepleri"
        />
        <StatCard
          label="Askıdaki kullanıcı"
          value={suspendedUsers}
          accent="brandInkDeep"
          href={
            suspendedUsers > 0
              ? '/admin/kullanicilar?filter=suspended'
              : undefined
          }
        />
        <StatCard
          label="Bekleyen şikayet"
          value={pendingReports}
          accent="brandInk"
          href={
            pendingReports > 0 ? '/admin/sikayetler' : '/admin/sikayetler'
          }
        />
        {/* Duzeltme 01 (#6): onay kuyrugu panelde gorunmuyordu. */}
        <StatCard
          label="Onay bekleyen profil"
          value={pendingProviders}
          accent="brandAccent"
          altNot={
            revisionProviders > 0
              ? `${revisionProviders.toLocaleString('tr-TR')} revizyon istendi`
              : undefined
          }
          href="/admin/profiller?durum=pending"
        />
      </div>

      {/* Duzeltme 31 / 34-D: talepten anlasmaya uc oran */}
      <DonusumOzetiKarti veri={donusum} />

      {/* 2 kolon — son aktiviteler */}
      <div className="grid grid-cols-1 lg:grid-cols-2 gap-6 mb-10">
        {/* Sol — son kategori talepleri */}
        <div className="bg-card border border-line rounded-2xl p-5 md:p-6">
          <div className="flex items-center justify-between mb-4">
            <h2 className="font-display font-medium text-lg text-ink">
              Son kategori talepleri
            </h2>
            <Link
              href="/admin/kategori-talepleri"
              className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:underline"
            >
              Tümü →
            </Link>
          </div>
          {recentCategoryRequests.length === 0 ? (
            <p className="text-sm text-ink-50 py-4">Henüz talep yok.</p>
          ) : (
            <ul className="space-y-2.5">
              {recentCategoryRequests.map((req) => (
                <li
                  key={req.id}
                  className="flex items-center justify-between gap-3 py-2 border-b border-line last:border-b-0"
                >
                  <div className="min-w-0">
                    <p className="text-sm text-ink font-medium truncate">
                      {req.category_name}
                    </p>
                    <p className="text-[11px] text-ink-50 font-mono">
                      {formatDate(req.created_at)}
                    </p>
                  </div>
                  <StatusPill status={req.status} />
                </li>
              ))}
            </ul>
          )}
        </div>

        {/* Sağ — son yeni kullanıcılar */}
        <div className="bg-card border border-line rounded-2xl p-5 md:p-6">
          <div className="flex items-center justify-between mb-4">
            <h2 className="font-display font-medium text-lg text-ink">
              Son yeni kullanıcılar
            </h2>
            <Link
              href="/admin/kullanicilar"
              className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:underline"
            >
              Tümü →
            </Link>
          </div>
          {recentNewUsers.length === 0 ? (
            <p className="text-sm text-ink-50 py-4">Henüz kullanıcı yok.</p>
          ) : (
            <ul className="space-y-2.5">
              {recentNewUsers.map((u) => {
                const displayName =
                  (u.role === 'business' || u.role === 'agency') &&
                  u.company_name
                    ? u.company_name
                    : u.full_name || u.email || 'İsimsiz';
                return (
                  <li
                    key={u.id}
                    className="flex items-center justify-between gap-3 py-2 border-b border-line last:border-b-0"
                  >
                    <div className="min-w-0">
                      <p className="text-sm text-ink font-medium truncate">
                        {displayName}
                      </p>
                      <p className="text-[11px] text-ink-50 font-mono">
                        <RoleBadge role={u.role} /> ·{' '}
                        {formatDate(u.created_at)}
                      </p>
                    </div>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
      </div>

      {/* Son askıya alınanlar (varsa) */}
      {recentSuspensions.length > 0 && (
        <div className="bg-card border border-line rounded-2xl p-5 md:p-6 mb-10">
          <div className="flex items-center justify-between mb-4">
            <h2 className="font-display font-medium text-lg text-ink">
              Son askıya alınanlar
            </h2>
            <Link
              href="/admin/kullanicilar?filter=suspended"
              className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:underline"
            >
              Tümü →
            </Link>
          </div>
          <ul className="space-y-3">
            {recentSuspensions.map((u) => (
              <li
                key={u.id}
                className="flex flex-col sm:flex-row sm:items-center justify-between gap-2 py-2 border-b border-line last:border-b-0"
              >
                <div className="min-w-0">
                  <p className="text-sm text-ink font-medium truncate">
                    {u.full_name || u.email || 'İsimsiz'}
                  </p>
                  {u.suspension_reason && (
                    <p className="text-[12px] text-ink-72 truncate">
                      Sebep: {u.suspension_reason}
                    </p>
                  )}
                </div>
                <p className="text-[11px] text-ink-50 font-mono shrink-0">
                  {u.suspended_at ? formatDate(u.suspended_at) : '—'}
                </p>
              </li>
            ))}
          </ul>
        </div>
      )}

      {/* Toplam istatistikler — küçük şerit */}
      <div className="bg-paper-2/50 border border-line rounded-2xl px-5 py-4 md:px-6 md:py-5">
        <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-3">
          Toplam — tüm zamanlar
        </p>
        <div className="grid grid-cols-3 gap-4">
          <MiniStat label="Toplam kullanıcı" value={totalUsers} />
          <MiniStat label="Profesyonel + ajans" value={totalPros} />
          <MiniStat label="Rezervasyon" value={totalBookings} />
        </div>
      </div>
    </>
  );
}

// --- Yardımcı bileşenler ---

function StatCard({
  label,
  value,
  accent,
  href,
  altNot,
}: {
  label: string;
  /** `null` = OLCULEMEDI (RPC hatasi) -> "—"; sifirla karistirilmaz. */
  value: number | null;
  accent: 'brandInk' | 'moss' | 'brandAccent' | 'brandInkDeep';
  href?: string;
  /** Ikincil sayi (ornek: "3 revizyon istendi"); yoksa satir cizilmez. */
  altNot?: string;
}) {
  const accentColors = {
    brandInk: 'border-brand-ink/30 bg-brand-ink/[0.04]',
    moss: 'border-moss/30 bg-moss/[0.04]',
    brandAccent: 'border-brand-accent/30 bg-brand-accent/[0.04]',
    brandInkDeep: 'border-brand-ink-deep/30 bg-brand-ink-deep/[0.04]',
  };
  const accentText = {
    brandInk: 'text-brand-ink',
    moss: 'text-moss',
    brandAccent: 'text-brand-accent',
    brandInkDeep: 'text-brand-ink-deep',
  };

  const content = (
    <div
      className={`relative rounded-2xl border p-4 md:p-5 transition-all ${
        accentColors[accent]
      } ${href ? 'hover:-translate-y-0.5 cursor-pointer' : ''}`}
    >
      <p
        className={`font-mono text-[10px] uppercase tracking-[0.16em] ${accentText[accent]} mb-1.5`}
      >
        {label}
      </p>
      <p className="font-display font-light text-3xl md:text-4xl text-ink tabular-nums leading-none">
        {value === null ? '—' : value.toLocaleString('tr-TR')}
      </p>
      {altNot && (
        <p className="text-[11px] text-ink-72 mt-1.5 leading-snug">{altNot}</p>
      )}
      {href && (
        <span className="absolute top-3 right-3 text-ink-50 text-xs">→</span>
      )}
    </div>
  );

  if (href) {
    return <Link href={href}>{content}</Link>;
  }
  return content;
}

function MiniStat({ label, value }: { label: string; value: number | null }) {
  return (
    <div>
      <p className="font-display font-semibold text-xl text-ink tabular-nums">
        {value === null ? '—' : value.toLocaleString('tr-TR')}
      </p>
      <p className="text-[11px] text-ink-72">{label}</p>
    </div>
  );
}

function StatusPill({ status }: { status: string }) {
  const styles: Record<string, string> = {
    pending: 'bg-brand-ink/10 text-brand-ink border-brand-ink/30',
    reviewing: 'bg-brand-accent/10 text-brand-accent border-brand-accent/30',
    approved: 'bg-moss/10 text-moss border-moss/30',
    declined: 'bg-ink-72/10 text-ink-72 border-ink-72/20',
  };
  const labels: Record<string, string> = {
    pending: 'Bekliyor',
    reviewing: 'İnceleniyor',
    approved: 'Kabul',
    declined: 'Red',
  };
  return (
    <span
      className={`shrink-0 px-2 py-0.5 rounded-full text-[10px] font-mono uppercase tracking-[0.14em] border ${
        styles[status] || styles.pending
      }`}
    >
      {labels[status] || status}
    </span>
  );
}

function RoleBadge({ role }: { role: string }) {
  const labels: Record<string, string> = {
    client: 'Müşteri',
    professional: 'Profesyonel',
    agency: 'Ajans',
    business: 'İşletme',
  };
  return <span>{labels[role] || role}</span>;
}
