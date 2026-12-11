import { KASHE_SAAT_DILIMI } from '@/app/lib/tarih';
import { createClient } from '@/app/lib/supabase-server';
import { findProfileIdsByEmail, getAdminProfileContacts } from '@/app/lib/admin-contacts';
import Link from 'next/link';
import { ProfilOnayAksiyonlari } from './profil-onay-aksiyonlari';
import { ProfilArama } from './profil-arama';
import { AdminProfilOnizle } from './admin-profil-onizle';
import { yoneticiKapisi } from '@/app/lib/yonetici-kapisi';
import { sonOnDegerlendirmeler } from '@/app/lib/on-degerlendirme-data';
import { OnDegerlendirme, OnDegerlendirmeOtomatik } from './on-degerlendirme';

/**
 * Duzeltme 40-B: on degerlendirme eylemi bu sayfadan cagrilir ve gorselli
 * model cagrisi birkac saniye surebilir; islev suresi buna gore uzatilir.
 */
export const maxDuration = 60;

/** Sayfa acilisinda kendiliginden degerlendirilecek en fazla profil. */
const OTOMATIK_ON_DEGERLENDIRME_SINIRI = 5;

const ROLE_LABELS: Record<string, string> = {
  professional: 'Profesyonel',
  business: 'Kurumsal',
  agency: 'Ajans',
  client: 'Müşteri',
};

// Onay akışına giren roller (müşteri profilleri onay gerektirmez → panel dışı).
const APPROVABLE_ROLES = ['professional', 'business', 'agency'];
const PAGE_SIZE = 25;

/**
 * Duzeltme 34-A (Fahri satir 52): "Onayli" ve "Askida" sekmeleri. "Askida" bir
 * ONAY DURUMU degil, ayri bir bayraktir (`suspended_at`); askidaki hesap onay
 * durumuna gore diger sekmelerde de sayilir.
 */
type Durum =
  | 'pending'
  | 'revision'
  | 'rejected'
  | 'approved'
  | 'suspended'
  | 'all';

const DURUMLAR: readonly Durum[] = [
  'pending',
  'revision',
  'rejected',
  'approved',
  'suspended',
  'all',
];

const TABS: { key: Durum; label: string }[] = [
  { key: 'pending', label: 'Onay Bekleyen' },
  { key: 'revision', label: 'Revizyonda' },
  { key: 'rejected', label: 'Reddedilen' },
  { key: 'approved', label: 'Onaylı' },
  { key: 'suspended', label: 'Askıda' },
  { key: 'all', label: 'Tümü' },
];

const APPROVAL_BADGE: Record<string, { label: string; cls: string }> = {
  pending: { label: 'Onay bekliyor', cls: 'bg-amber-500/12 text-amber-700 border-amber-500/30' },
  revision: { label: 'Revizyonda', cls: 'bg-blue-500/12 text-blue-700 border-blue-500/30' },
  rejected: { label: 'Reddedildi', cls: 'bg-danger/10 text-danger border-danger/30' },
  approved: { label: 'Onaylı', cls: 'bg-moss/12 text-moss border-moss/30' },
};

function formatDate(iso: string | null): string {
  if (!iso) return '—';
  try {
    return new Date(iso).toLocaleDateString('tr-TR', {
      timeZone: KASHE_SAAT_DILIMI,
      day: '2-digit',
      month: 'short',
      year: 'numeric',
    });
  } catch {
    return '—';
  }
}

export default async function AdminProfillerPage({
  searchParams,
}: {
  searchParams: Promise<{ durum?: string; q?: string; sayfa?: string }>;
}) {
  await yoneticiKapisi();
  const params = await searchParams;
  const durum: Durum = DURUMLAR.includes(params.durum as Durum)
    ? (params.durum as Durum)
    : 'pending';

  const rawQ = (params.q ?? '').trim();
  // PostgREST or-filtresini bozan karakterleri ayıkla (virgül/parantez/wildcard).
  const q = rawQ.replace(/[%,()*\\]/g, '').slice(0, 80);

  const page = Math.max(1, parseInt(params.sayfa ?? '1', 10) || 1);
  const from = (page - 1) * PAGE_SIZE;
  const to = from + PAGE_SIZE - 1;

  const supabase = await createClient();

  // Sekme sayaçları — hepsi onay-akışı rollerine filtreli (global, aramadan bağımsız).
  const [
    pendingCount,
    revisionCount,
    rejectedCount,
    approvedCount,
    suspendedCount,
    allCount,
  ] = await Promise.all([
    supabase.from('profiles').select('id', { count: 'exact', head: true }).in('role', APPROVABLE_ROLES).eq('approval_status', 'pending'),
    supabase.from('profiles').select('id', { count: 'exact', head: true }).in('role', APPROVABLE_ROLES).eq('approval_status', 'revision'),
    supabase.from('profiles').select('id', { count: 'exact', head: true }).in('role', APPROVABLE_ROLES).eq('approval_status', 'rejected'),
    supabase.from('profiles').select('id', { count: 'exact', head: true }).in('role', APPROVABLE_ROLES).eq('approval_status', 'approved'),
    supabase.from('profiles').select('id', { count: 'exact', head: true }).in('role', APPROVABLE_ROLES).not('suspended_at', 'is', null),
    supabase.from('profiles').select('id', { count: 'exact', head: true }).in('role', APPROVABLE_ROLES),
  ]);

  const counts: Record<Durum, number> = {
    pending: pendingCount.count ?? 0,
    revision: revisionCount.count ?? 0,
    rejected: rejectedCount.count ?? 0,
    approved: approvedCount.count ?? 0,
    suspended: suspendedCount.count ?? 0,
    all: allCount.count ?? 0,
  };
  // Dort onay durumunun disinda kalan (henuz onaya gonderilmemis) hesaplar:
  // yalniz "Tumu"nde gorunur. Sayi sekme sayaclarindan turer, uydurulmaz.
  const taslakSayisi = Math.max(
    0,
    counts.all -
      counts.pending -
      counts.revision -
      counts.rejected -
      counts.approved
  );

  // Aktif sekme + arama + sayfalama
  let listQuery = supabase
    .from('profiles')
    .select(
      `
      id, full_name, company_name, role, avatar_url,
      approval_status, is_published, created_at, suspended_at,
      service_categories!profiles_primary_category_id_fkey(name_tr)
    `,
      { count: 'exact' }
    )
    .in('role', APPROVABLE_ROLES);

  if (durum === 'suspended') {
    listQuery = listQuery.not('suspended_at', 'is', null);
  } else if (durum !== 'all') {
    listQuery = listQuery.eq('approval_status', durum);
  }
  if (q) {
    // email authenticated rolüne kapalı (PII adım 2b): e-posta eşleşmesi admin RPC'siyle
    // id'ye çevrilir; sayfalama ve sayım aynı sorguda kalır.
    const emailIds = await findProfileIdsByEmail(supabase, q);
    const orParts = [`full_name.ilike.%${q}%`, `company_name.ilike.%${q}%`];
    if (emailIds.length > 0) orParts.push(`id.in.(${emailIds.join(',')})`);
    listQuery = listQuery.or(orParts.join(','));
  }

  // Onay bekleyen = eski FIFO (en eski önce); diğer sekmeler = en yeni önce.
  const { data: profiles, count: totalCount } = await listQuery
    .order('created_at', { ascending: durum === 'pending' })
    .range(from, to);

  // email ve approval_note authenticated rolüne kapalı (PII adım 2b) — admin RPC'siyle birleşir.
  const profileContacts = await getAdminProfileContacts(
    supabase,
    (profiles || []).map((p) => p.id)
  );
  const list = (profiles || []).map((p) => ({
    ...p,
    email: profileContacts.get(p.id)?.email ?? null,
    approval_note: profileContacts.get(p.id)?.approval_note ?? null,
  }));
  const total = totalCount ?? 0;
  const totalPages = Math.max(1, Math.ceil(total / PAGE_SIZE));

  /**
   * Duzeltme 40-B (Fahri satir 50, "Sorular" 7): yapay zeka on degerlendirme
   * notlari. Onay bekleyen sekmesinde notu OLMAYAN ilk birkac profil sayfa
   * acilinca kendiliginden degerlendirilir (yonetici notu hazir bulsun);
   * digerlerinde kartin dugmesi var. Karar yoneticide kalir.
   */
  const onDegerlendirmeler = await sonOnDegerlendirmeler(
    supabase,
    list.map((p) => p.id)
  );
  const otomatikIdler =
    durum === 'pending' && !q
      ? list
          .filter((p) => !onDegerlendirmeler.has(p.id))
          .slice(0, OTOMATIK_ON_DEGERLENDIRME_SINIRI)
          .map((p) => p.id)
      : [];

  function pageHref(n: number): string {
    const p = new URLSearchParams();
    if (durum !== 'pending') p.set('durum', durum);
    if (rawQ) p.set('q', rawQ);
    if (n > 1) p.set('sayfa', String(n));
    const qs = p.toString();
    return qs ? `/admin/profiller?${qs}` : '/admin/profiller';
  }

  return (
    <div>
      <div className="mb-6">
        <p className="font-mono text-[11px] uppercase tracking-[0.18em] text-ink-72 mb-2">
          Admin
        </p>
        <h1 className="font-display text-4xl text-ink tracking-tight">
          Profiller
        </h1>
        <p className="text-sm text-ink-72 mt-2 max-w-3xl">
          Bu sayfa hizmet veren ve kurum hesaplarını listeler: profesyonel,
          ajans ve işletme. Müşteriler ve Kashe ekibi burada görünmez; tüm
          hesaplar{' '}
          <Link
            href="/admin/kullanicilar"
            className="text-brand-ink hover:underline"
          >
            Kullanıcılar
          </Link>{' '}
          sayfasındadır.
        </p>
        <p className="text-xs text-ink-72 mt-1.5 max-w-3xl">
          Askıdaki hesaplar onay durumlarına göre diğer sekmelerde de sayılır.
          {taslakSayisi > 0 &&
            ` “Tümü”nde ayrıca henüz onaya gönderilmemiş ${taslakSayisi.toLocaleString('tr-TR')} hesap var.`}
        </p>
      </div>

      {/* Sekmeler */}
      <div className="flex gap-2 mb-5 flex-wrap">
        {TABS.map((tab) => {
          const isActive = durum === tab.key;
          return (
            <Link
              key={tab.key}
              href={`/admin/profiller?durum=${tab.key}`}
              className={`px-4 py-2 rounded-lg font-mono text-[11px] uppercase tracking-[0.1em] border transition flex items-center gap-2 ${
                isActive
                  ? 'bg-ink text-paper border-ink'
                  : 'bg-transparent text-ink-72 border-line hover:border-ink'
              }`}
            >
              {tab.label}
              <span
                className={`inline-flex items-center justify-center min-w-5 h-5 px-1.5 rounded-full text-[10px] ${
                  isActive ? 'bg-paper text-ink' : 'bg-ink/8 text-ink-72'
                }`}
              >
                {counts[tab.key]}
              </span>
            </Link>
          );
        })}
      </div>

      {/* Arama */}
      <div className="mb-7">
        {/* key: sekme degisince arama kutusu YENIDEN mount olur (FAZ 10d). */}
        <ProfilArama key={durum} initialQuery={rawQ} durum={durum} />
      </div>

      {list.length === 0 ? (
        <div className="bg-card border border-line rounded-lg p-12 text-center">
          <p className="font-display text-xl text-ink mb-2">
            {rawQ ? 'Eşleşen profil yok' : 'Profil yok'}
          </p>
          <p className="text-ink-72 text-sm">
            {rawQ
              ? `"${rawQ}" için isim veya e-posta eşleşmesi bulunamadı.`
              : durum === 'pending'
              ? 'Yeni profesyonel veya kurumsal kayıtlar burada görünecek.'
              : durum === 'suspended'
              ? 'Askıda hizmet veren ya da kurum hesabı yok.'
              : 'Bu sekmede profil bulunmuyor.'}
          </p>
        </div>
      ) : (
        <>
          <OnDegerlendirmeOtomatik
            key={`${durum}-${page}`}
            idler={otomatikIdler}
          />
          <div className="space-y-4">
            {list.map((p) => {
              const displayName =
                (p.role === 'business' || p.role === 'agency') && p.company_name
                  ? p.company_name
                  : p.full_name || 'İsimsiz';
              // Gomme alani supabase tipinde dizi gorunuyor (tek satir doner).
              const categoryName = (
                p.service_categories as unknown as { name_tr: string } | null
              )?.name_tr;
              const approval = APPROVAL_BADGE[p.approval_status as string] ?? {
                label: p.approval_status || '—',
                cls: 'bg-ink/6 text-ink-72 border-line',
              };

              return (
                <div key={p.id} className="bg-card border border-line rounded-lg p-6">
                  <div className="flex flex-col md:flex-row md:items-start gap-4 md:justify-between">
                    <div className="flex items-start gap-4 min-w-0">
                      {p.avatar_url ? (
                        /* eslint-disable-next-line @next/next/no-img-element */
                        <img
                          src={p.avatar_url}
                          alt={displayName}
                          className="w-14 h-14 rounded-full object-cover border border-line shrink-0"
                        />
                      ) : (
                        <div className="w-14 h-14 rounded-full bg-brand-ink/10 flex items-center justify-center text-brand-ink font-display font-semibold shrink-0">
                          {displayName.charAt(0).toUpperCase()}
                        </div>
                      )}
                      <div className="min-w-0">
                        <div className="flex items-center gap-2 flex-wrap">
                          <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink bg-brand-ink/8 px-2 py-0.5 rounded">
                            {ROLE_LABELS[p.role] ?? p.role}
                          </span>
                          {categoryName && (
                            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                              {categoryName}
                            </span>
                          )}
                        </div>
                        <h3 className="font-display text-xl text-ink mt-1 truncate">
                          {displayName}
                        </h3>
                        <p className="text-sm text-ink-72 mt-0.5 truncate">{p.email}</p>

                        {/* Rozetler: onay durumu + yayın durumu + kayıt tarihi */}
                        <div className="flex items-center gap-2 flex-wrap mt-2.5">
                          <span
                            className={`font-mono text-[10px] uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border ${approval.cls}`}
                          >
                            {approval.label}
                          </span>
                          <span
                            className={`font-mono text-[10px] uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border ${
                              p.is_published
                                ? 'bg-moss/12 text-moss border-moss/30'
                                : 'bg-ink/6 text-ink-72 border-line'
                            }`}
                          >
                            {p.is_published ? 'Yayında' : 'Yayında değil'}
                          </span>
                          {p.suspended_at && (
                            <span className="font-mono text-[10px] uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border bg-danger/10 text-danger border-danger/30">
                              Askıda
                            </span>
                          )}
                          <span className="font-mono text-[10px] uppercase tracking-[0.12em] text-ink-72">
                            Kayıt: {formatDate(p.created_at)}
                          </span>
                        </div>

                        {/* Önceki admin notu (revision/rejected için) */}
                        {p.approval_note && (
                          <p className="text-sm text-ink mt-2.5 p-2 bg-paper border border-line rounded">
                            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                              Not:
                            </span>{' '}
                            {p.approval_note}
                          </p>
                        )}

                        <div className="flex items-center gap-4 mt-2.5">
                          {/* Duzeltme 34-F (Fahri satir 50): profil ayni
                              sekmede aciliyordu; hizli bakis penceresi +
                              yeni sekme. Isletme hesabinin acik profili yok. */}
                          {p.role !== 'business' && (
                            <AdminProfilOnizle
                              providerId={p.id}
                              ad={displayName}
                            />
                          )}
                          <Link
                            href={`/admin/kullanicilar?q=${encodeURIComponent(p.email ?? '')}`}
                            className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 hover:text-danger transition-colors"
                          >
                            Askıya al →
                          </Link>
                        </div>

                        <OnDegerlendirme
                          profilId={p.id}
                          kayit={onDegerlendirmeler.get(p.id) ?? null}
                        />
                      </div>
                    </div>

                    <div className="shrink-0 md:w-72">
                      <ProfilOnayAksiyonlari profileId={p.id} status={p.approval_status} />
                    </div>
                  </div>
                </div>
              );
            })}
          </div>

          {/* Sayfalama */}
          {totalPages > 1 && (
            <div className="flex items-center justify-between gap-4 mt-8">
              <p className="text-xs text-ink-72 font-mono">
                {from + 1}–{Math.min(from + PAGE_SIZE, total)} / {total}
              </p>
              <div className="flex items-center gap-2">
                {page > 1 ? (
                  <Link
                    href={pageHref(page - 1)}
                    className="px-3 py-1.5 rounded-lg border border-line text-ink-72 hover:border-ink font-mono text-[11px] uppercase tracking-[0.1em] transition"
                  >
                    ← Önceki
                  </Link>
                ) : (
                  <span className="px-3 py-1.5 rounded-lg border border-line/50 text-ink-72/40 font-mono text-[11px] uppercase tracking-[0.1em] cursor-not-allowed">
                    ← Önceki
                  </span>
                )}
                <span className="text-xs text-ink-72 font-mono px-1">
                  {page} / {totalPages}
                </span>
                {page < totalPages ? (
                  <Link
                    href={pageHref(page + 1)}
                    className="px-3 py-1.5 rounded-lg border border-line text-ink-72 hover:border-ink font-mono text-[11px] uppercase tracking-[0.1em] transition"
                  >
                    Sonraki →
                  </Link>
                ) : (
                  <span className="px-3 py-1.5 rounded-lg border border-line/50 text-ink-72/40 font-mono text-[11px] uppercase tracking-[0.1em] cursor-not-allowed">
                    Sonraki →
                  </span>
                )}
              </div>
            </div>
          )}
        </>
      )}
    </div>
  );
}
