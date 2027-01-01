import { KASHE_SAAT_DILIMI } from '@/app/lib/tarih';
import { redirect } from 'next/navigation';
import Link from 'next/link';
import { SuspendedNotice } from '@/app/components/suspended-notice';
import { PanelKabugu, PanelBaslik } from '@/app/components/panel';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { getCachedUser } from '@/app/lib/auth';
import { createClient } from '@/app/lib/supabase-server';
import { teklifGoruldu } from '@/app/lib/teklif-ucreti';
import { getTeamContext } from '@/app/lib/business-write';
import { gosterilecekAd } from '@/app/lib/kamu-adi';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { etiketle } from '@/app/lib/etkinlik-turu';
import {
  formatQuoteAmount,
  getQuoteStatusLabel,
  teklifTarihiMetni,
  type QuoteStatus,
} from '@/app/mesajlar/quotes-data';

export const metadata = {
  title: 'Gelen teklifler — Kashe',
};

/**
 * Duzeltme 12-D (bulgu 119): sohbetten gelen teklifler de burada. Fahri
 * "talebime iliskin gelen teklifler"i tek yerde gormek istedi; once yalniz
 * teklif topla talepleri listeleniyordu.
 */
type SohbetTeklifi = {
  id: string;
  conversation_id: string;
  total_amount: number;
  currency: string;
  status: QuoteStatus;
  created_at: string;
  expires_at: string;
  event_date: string | null;
  request_no: number | null;
  conversations: {
    customer_id: string;
    professional_id: string;
    event_type: string | null;
    request_count: number | null;
    professional: {
      full_name: string | null;
      company_name: string | null;
      role: string;
    } | null;
  } | null;
};

/** Talep durum etiketleri — tek kaynak; etkinlik detay sayfasi da bunu kullanir. */
export const STATUS_LABELS: Record<string, string> = {
  active: 'Aktif',
  closed: 'Kapatıldı',
  expired: 'Süresi doldu',
  fulfilled: 'Tamamlandı',
};

/**
 * Teklif kartiyla ayni kural (Duzeltme 03-B): gunluk is 'expired' yazana kadar
 * suresi gecmis bekleyen teklif "Suresi doldu" gorunur. Bilesen disinda: saat
 * okumasi render saflik kuralina takilmasin.
 */
function gorunenDurum(status: QuoteStatus, expiresAt: string): QuoteStatus {
  return status === 'pending' && new Date(expiresAt).getTime() < Date.now()
    ? 'expired'
    : status;
}

export default async function TeklifTaleplerimPage() {
  const supabase = await createClient();

  const user = await getCachedUser();
  if (!user) redirect('/giris?redirect=/teklif-taleplerim');

  // Suspension kontrolü — askıdaki kullanıcı teklif taleplerini göremez
  const { data: suspensionCheck } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (suspensionCheck?.suspended_at) return <SuspendedNotice />;

  // Kurumsal ekip bağlamı — tek sorgu (getTeamContext). teamBusinessIds = üyesi
  // olunan tüm kurumlar; talepleri read-only ayrı grupta göstermek için.
  const { teamBusinessIds } = await getTeamContext();

  // Kendi taleplerim + üyesi olunan kurumların talepleri (RLS: sahip + business üye SELECT)
  const customerIds = [user.id, ...teamBusinessIds];
  const { data: requests } = await supabase
    .from('quote_requests')
    .select(
      `
      id, customer_id, status, recipient_count, created_at, response_deadline,
      service_categories (name_tr),
      turkish_cities (name),
      quote_request_recipients (id, status)
    `
    )
    .in('customer_id', customerIds)
    .order('created_at', { ascending: false });

  // Üyesi olunan kurumların adları (kurum taleplerini gruplamak için)
  const businessNames: Record<string, string> = {};
  if (teamBusinessIds.length > 0) {
    const { data: profs } = await supabase
      .from('profiles')
      .select('id, full_name, company_name')
      .in('id', teamBusinessIds);
    (profs ?? []).forEach((p) => {
      businessNames[p.id] = p.company_name || p.full_name || 'Kurum';
    });
  }

  type RequestRow = {
    id: string;
    customer_id: string;
    status: string;
    recipient_count: number;
    created_at: string;
    service_categories: { name_tr: string } | null;
    turkish_cities: { name: string } | null;
    quote_request_recipients: { id: string; status: string }[] | null;
    is_own: boolean;
    owner_business_name: string | null;
  };

  const list = ((requests ?? []) as unknown as Omit<
    RequestRow,
    'is_own' | 'owner_business_name'
  >[]).map((r): RequestRow => {
    const isOwn = r.customer_id === user.id;
    return {
      ...r,
      is_own: isOwn,
      owner_business_name: isOwn ? null : businessNames[r.customer_id] ?? 'Kurum',
    };
  });

  // Sohbetlerden gelen teklifler (RLS: sohbetin tarafi + kurum uyesi okur)
  const { data: sohbetTeklifVerisi } = await supabase
    .from('quotes')
    .select(
      `
      id, conversation_id, total_amount, currency, status, created_at,
      expires_at, event_date, request_no,
      conversations!inner (
        customer_id, professional_id, event_type, request_count,
        professional:profiles!conversations_professional_id_fkey (full_name, company_name, role)
      )
    `
    )
    .in('conversations.customer_id', customerIds)
    .order('created_at', { ascending: false })
    .limit(40);
  const sohbetTeklifleri = ((sohbetTeklifVerisi ?? []) as unknown as SohbetTeklifi[])
    .map((q) => ({
      ...q,
      durum: gorunenDurum(q.status, q.expires_at),
    }))
    // Bekleyenler once, sonra en yeni
    .sort((a, b) =>
      a.durum === 'pending' && b.durum !== 'pending'
        ? -1
        : b.durum === 'pending' && a.durum !== 'pending'
          ? 1
          : 0
    );

  // Teklif ucreti Asama A: bu listede tutari yazan teklifler gorulmus olur.
  await teklifGoruldu(
    supabase,
    sohbetTeklifleri.map((q) => q.id)
  );

  /**
   * Kamu ad kurali (Duzeltme 05-E) KISI bazinda: bu profesyonelle onayli ya
   * da tamamlanmis rezervasyon varsa tum tekliflerinde tam ad (teklif teklif
   * degisirse ayni kisi listede iki farkli adla gorunuyordu). Onaylanan
   * tekliflerin tarihsiz olanlarina rezervasyon tarihi yazilir.
   */
  const tamAdliProlar = new Set<string>();
  const rezervasyonTarihi: Record<string, string | null> = {};
  if (sohbetTeklifleri.length > 0) {
    const { data: rezervasyonlar } = await supabase
      .from('bookings')
      .select('quote_id, professional_id, status, event_date')
      .in('customer_id', customerIds)
      .in('status', ['confirmed', 'completed', 'cancelled']);
    for (const r of rezervasyonlar ?? []) {
      if (r.professional_id && (r.status === 'confirmed' || r.status === 'completed')) {
        tamAdliProlar.add(r.professional_id);
      }
      if (r.quote_id) rezervasyonTarihi[r.quote_id] = r.event_date;
    }
  }

  // Duzeltme 15-A (bulgu 128): teklif satirinda isin adi (tur + tarih + talep no).
  const turler = sohbetTeklifleri.length > 0 ? await etkinlikTurleri({ hepsi: true }) : [];

  const ownRequests = list.filter((r) => r.is_own);
  const teamRequests = list.filter((r) => !r.is_own);

  // Kurum taleplerini kurum adına göre grupla
  const teamGroups: { name: string; items: RequestRow[] }[] = [];
  const teamGroupIndex: Record<string, number> = {};
  teamRequests.forEach((r) => {
    const name = r.owner_business_name ?? 'Kurum';
    if (teamGroupIndex[name] === undefined) {
      teamGroupIndex[name] = teamGroups.length;
      teamGroups.push({ name, items: [] });
    }
    teamGroups[teamGroupIndex[name]].items.push(r);
  });

  // Kendi talep bölümü: kendi talebi varsa ya da hiç kurum talebi yoksa
  // (sahip/normal client davranışı bire bir korunur)
  const showOwnSection = ownRequests.length > 0 || teamRequests.length === 0;

  const renderCard = (req: RequestRow) => {
    const categoryName = req.service_categories?.name_tr;
    const cityName = req.turkish_cities?.name;
    const recipients = req.quote_request_recipients || [];
    const offerCount = recipients.filter((r) => r.status === 'quoted').length;

    return (
      <Link
        key={req.id}
        href={`/teklif-taleplerim/${req.id}`}
        className="block bg-card border border-line rounded-lg p-6 hover:border-brand-ink hover:shadow-[4px_4px_0_var(--color-brand-ink)] transition-all"
      >
        <div className="flex items-start justify-between gap-4 flex-wrap">
          <div>
            <div className="flex items-center gap-2 flex-wrap mb-2">
              {categoryName && (
                <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink bg-brand-ink/8 px-2 py-0.5 rounded">
                  {categoryName}
                </span>
              )}
              {cityName && (
                <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                  {cityName}
                </span>
              )}
              <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                {STATUS_LABELS[req.status] ?? req.status}
              </span>
            </div>
            <p className="text-sm text-ink-72">
              {req.recipient_count} profesyonele gönderildi ·{' '}
              {new Date(req.created_at).toLocaleDateString('tr-TR', {
                timeZone: KASHE_SAAT_DILIMI,
                day: 'numeric',
                month: 'long',
              })}
            </p>
          </div>

          <div className="text-right">
            <p className="font-display text-3xl text-ink leading-none">
              {offerCount}
            </p>
            <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 mt-1">
              teklif
            </p>
          </div>
        </div>
      </Link>
    );
  };

  // D1b-2: calisma sayfasi panel kabugunda; menu ve hesap karti tek
  // yerden (app/lib/panel-kabuk.ts).
  const kabuk = await panelKabukProps();

  return (
    <PanelKabugu {...kabuk}>
      <div className="max-w-3xl">
        <PanelBaslik
          eyebrow="Gelen teklifler"
          altNot="Teklif topla taleplerin ve sohbetlerde gelen teklifler."
          sagAlan={
            <>
              {/* Duzeltme 13-F (bulgu 121): anlat, Kashe AI rolleri ve
                  profesyonelleri bulsun; rol icin teklif topla oradan. */}
              <Link
                href="/kashe-ai"
                className="inline-flex items-center gap-2 px-4 py-2.5 border border-line-strong text-ink rounded-lg font-display font-semibold text-sm hover:border-brand-ink hover:text-brand-ink transition-colors whitespace-nowrap"
              >
                Kashe AI ile anlat
              </Link>
              <Link
              href="/teklif-topla"
              className="inline-flex items-center gap-2 px-5 py-2.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:-translate-x-0.5 hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)] transition-all whitespace-nowrap"
              >
              <span className="text-base leading-none">+</span>
              Yeni talep
              </Link>
            </>
          }
        >
          <em className="not-italic font-medium text-brand-accent">
          Gelen
          </em>{' '}
          teklifler
        </PanelBaslik>

        {/* Sohbetlerden gelen teklifler (Duzeltme 12-D) */}
        {sohbetTeklifleri.length > 0 && (
          <section className="mb-12">
            <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
              Sohbetlerden gelen teklifler
            </p>
            <ul className="bg-card border border-line rounded-lg divide-y divide-line">
              {sohbetTeklifleri.map((q) => {
                const pro = q.conversations?.professional ?? null;
                const proAdi =
                  (pro?.role === 'agency' || pro?.role === 'business') &&
                  pro?.company_name
                    ? pro.company_name
                    : gosterilecekAd(
                        pro?.role ?? null,
                        pro?.full_name ?? null,
                        tamAdliProlar.has(q.conversations?.professional_id ?? '')
                      ) || 'Profesyonel';
                const tarih =
                  teklifTarihiMetni(q.event_date) ??
                  teklifTarihiMetni(rezervasyonTarihi[q.id] ?? null);
                const kurumAdina =
                  q.conversations && q.conversations.customer_id !== user.id
                    ? businessNames[q.conversations.customer_id] ?? 'Kurum'
                    : null;
                // Sohbetin etkinlik turu EN SON talebe aittir; eski talebin
                // teklifine yazilmaz (yanlis is adi olurdu).
                const turAdi =
                  (q.request_no ?? 1) === (q.conversations?.request_count ?? 1)
                    ? etiketle(turler, q.conversations?.event_type ?? null)
                    : null;
                return (
                  <li key={q.id}>
                    <Link
                      href={`/mesajlar/${q.conversation_id}`}
                      className="flex items-center justify-between gap-4 px-5 py-4 hover:bg-paper-2/60 transition-colors"
                    >
                      <div className="min-w-0">
                        <p className="font-display font-semibold text-sm text-ink truncate">
                          {proAdi}
                          {q.request_no && q.request_no > 1 ? (
                            <span className="font-mono text-[10px] uppercase tracking-[0.12em] text-ink-50 ml-2">
                              Talep #{q.request_no}
                            </span>
                          ) : null}
                        </p>
                        <p className="text-xs text-ink-72 mt-0.5">
                          {turAdi ? `${turAdi} · ` : ''}
                          {tarih ?? 'Tarih belirtilmedi'}
                          {kurumAdina ? ` · ${kurumAdina} adına` : ''}
                        </p>
                      </div>
                      <div className="text-right shrink-0">
                        <p className="font-display font-semibold text-base text-ink">
                          {formatQuoteAmount(q.total_amount, q.currency)}
                        </p>
                        <p
                          className={`font-mono text-[10px] uppercase tracking-[0.12em] mt-0.5 ${
                            q.durum === 'pending'
                              ? 'text-brand-accent'
                              : q.durum === 'accepted'
                                ? 'text-moss'
                                : 'text-ink-50'
                          }`}
                        >
                          {getQuoteStatusLabel(q.durum)}
                        </p>
                      </div>
                    </Link>
                  </li>
                );
              })}
            </ul>
          </section>
        )}

        {sohbetTeklifleri.length > 0 && list.length > 0 && (
          <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
            Teklif topla taleplerin
          </p>
        )}

        {list.length === 0 ? (
          <div className="bg-card border border-line rounded-lg p-12 text-center">
            <p className="font-display text-xl text-ink mb-2">
              Henüz teklif talebin yok
            </p>
            <p className="text-ink-72 text-sm mb-6">
              Bir kez ihtiyacını anlat, birden fazla profesyonelden teklif al.
            </p>
            <Link
              href="/teklif-topla"
              className="inline-block px-6 py-3 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:-translate-x-0.5 hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)] transition-all"
            >
              İlk talebini oluştur
            </Link>
          </div>
        ) : (
          <>
            {/* Kendi taleplerin */}
            {showOwnSection && (
              <div className="space-y-4">{ownRequests.map(renderCard)}</div>
            )}

            {/* Kurum talepleri — üyesi olunan kurumlar adına (read-only, gruplu) */}
            {teamGroups.map((group) => (
              <section
                key={group.name}
                className={showOwnSection ? 'mt-12' : ''}
              >
                <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
                  Kurum: {group.name} adına
                </p>
                <div className="space-y-4">{group.items.map(renderCard)}</div>
              </section>
            ))}
          </>
        )}
      </div>
    </PanelKabugu>
  );
}