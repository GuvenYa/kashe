import Link from 'next/link';
import { formatLastSeen, getLastSeenTone } from '@/app/lib/profile-helpers';
import {
  IPTAL_ROZETI_ACIKLAMASI,
  iptalRozetMetni,
} from '@/app/lib/iptal-gecmisi';

type OtherUser = {
  id: string;
  full_name: string | null;
  avatar_url: string | null;
  company_name: string | null;
  role: string;
  bio: string | null;
  phone: string | null;
  email: string | null;
  city: string | null;
  last_seen_at: string | null;
};

type Props = {
  other: OtherUser;
  viewerRole: 'customer' | 'professional';
  // İletişim gate (komisyon-kritik): true ise telefon/e-posta görünür.
  // false ise other.phone/email zaten null gelir (data katmanı) — burada sadece
  // "neden gizli" notunu çiziyoruz.
  contactUnlocked: boolean;
  /**
   * Duzeltme 12-I (bulgu 120): kilit bir iptal yuzunden mi kapandi? Fahri
   * once rezervasyonu iptal edip sonra telefonu aradi; kilidin neden yeniden
   * kapandigini yazmak icin.
   */
  iptalNedeniyle?: boolean;
  /**
   * Duzeltme 33 (Fahri satir 21 / 23): musterinin son 12 aydaki kendi iptal
   * sayisi. Yalniz saglayici tarafina, musteri talep gonderdiyse dolu gelir;
   * `null` ise satir cizilmez.
   */
  iptalSayisi?: number | null;
};

/**
 * Karsi tarafin rol etiketi (A3) — dort rolun hepsi burada.
 *
 * Eksik 'agency' dali yuzunden ajans karsi tarafta "Musteri" gorunuyordu.
 */
const ROL_ETIKETLERI: Record<string, string> = {
  client: 'Müşteri',
  professional: 'Profesyonel',
  agency: 'Ajans',
  business: 'Kurumsal',
};

/** Halka acik profil sayfasi olan roller (`/p/<id>` bu ucunde aciliyor). */
const ACIK_PROFIL_ROLLERI = ['professional', 'agency', 'business'];

export function KarsiTarafPaneli({
  other,
  viewerRole,
  contactUnlocked,
  iptalNedeniyle = false,
  iptalSayisi = null,
}: Props) {
  const displayName =
    (other.role === 'business' || other.role === 'agency') && other.company_name
      ? other.company_name
      : other.full_name || 'İsimsiz';

  const initials = (displayName || 'K')
    .split(' ')
    .map((s) => s[0])
    .filter(Boolean)
    .slice(0, 2)
    .join('')
    .toUpperCase();

  const roleLabel = ROL_ETIKETLERI[other.role] ?? 'Müşteri';

  // Saglayici tarafa tiklaninca kamu profiline gidebilir; musterinin kamu
  // profili yok. Ajans A3'ten once DISARIDA kalmisti.
  const showProfileLink = ACIK_PROFIL_ROLLERI.includes(other.role);

  return (
    <aside className="bg-card border border-line rounded-lg p-6 md:sticky md:top-24 md:self-start">
      <p className="font-mono text-xs uppercase tracking-[0.16em] text-ink-72 mb-4">
        Konuşulan kişi
      </p>

      {/* Avatar + Ad */}
      <div className="flex flex-col items-center text-center mb-5">
        {other.avatar_url ? (
          // eslint-disable-next-line @next/next/no-img-element
          <img
            src={other.avatar_url}
            alt={displayName}
            className="w-20 h-20 rounded-full object-cover border-2 border-line mb-3"
          />
        ) : (
          <div className="w-20 h-20 rounded-full bg-brand-ink flex items-center justify-center text-paper font-display font-semibold text-2xl mb-3">
            {initials}
          </div>
        )}
        <p className="font-mono text-xs uppercase tracking-[0.16em] text-ink-72 mb-1">
          {roleLabel}
        </p>
        <p className="font-display text-lg text-ink leading-tight">
          {displayName}
        </p>
        {(() => {
          const lastSeenText = formatLastSeen(other.last_seen_at);
          const tone = getLastSeenTone(other.last_seen_at);
          if (!lastSeenText) return null;

          const dotColor =
            tone === 'active'
              ? 'bg-green-500'
              : tone === 'recent'
                ? 'bg-amber-500'
                : 'bg-ink-72/40';

          return (
            <p className="text-xs text-ink-72 mt-2 flex items-center gap-1.5">
              <span
                className={`w-2 h-2 rounded-full ${dotColor}`}
                aria-hidden="true"
              />
              {lastSeenText}
            </p>
          );
        })()}
      </div>

      {/* Duzeltme 33: musterinin iptal gecmisi (yalniz saglayici tarafi). */}
      {viewerRole === 'professional' && iptalSayisi != null && (
        <div className="pt-4 border-t border-line mb-4">
          <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-0.5">
            İptal geçmişi
          </p>
          <p
            className={`text-sm text-ink ${iptalSayisi > 0 ? 'font-semibold' : ''}`}
          >
            {iptalRozetMetni(iptalSayisi)}
          </p>
          <p className="text-xs text-ink-72 leading-relaxed mt-1">
            {IPTAL_ROZETI_ACIKLAMASI}
          </p>
        </div>
      )}

      {/* Şehir + Telefon + E-posta (gate'li) */}
      {(other.city || other.phone || other.email || !contactUnlocked) && (
        <div className="space-y-3 pt-4 border-t border-line">
          {other.city && (
            <div>
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-0.5">
                Şehir
              </p>
              <p className="text-sm text-ink">{other.city}</p>
            </div>
          )}

          {/* Telefon + e-posta: anlaşma onaylanınca açılır. Kilitliyken değerler
              client'a hiç gelmez (null); burada sadece sebebi gösteriyoruz. */}
          {contactUnlocked ? (
            <>
              {other.phone && (
                <div>
                  <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-0.5">
                    Telefon
                  </p>
                  <a
                    href={`tel:${other.phone}`}
                    className="text-sm text-ink hover:text-brand-ink transition-colors"
                  >
                    {other.phone}
                  </a>
                </div>
              )}
              {other.email && (
                <div>
                  <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-0.5">
                    E-posta
                  </p>
                  <a
                    href={`mailto:${other.email}`}
                    className="text-sm text-ink hover:text-brand-ink transition-colors break-all"
                  >
                    {other.email}
                  </a>
                </div>
              )}
            </>
          ) : (
            <div className="rounded-md bg-paper border border-line px-3 py-2.5">
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-1 flex items-center gap-1.5">
                <svg
                  width="11"
                  height="11"
                  viewBox="0 0 24 24"
                  fill="none"
                  stroke="currentColor"
                  strokeWidth="2.5"
                  strokeLinecap="round"
                  strokeLinejoin="round"
                  aria-hidden="true"
                >
                  <rect x="3" y="11" width="18" height="11" rx="2" ry="2" />
                  <path d="M7 11V7a5 5 0 0 1 10 0v4" />
                </svg>
                İletişim kilitli
              </p>
              <p className="text-xs text-ink-72 leading-relaxed">
                {iptalNedeniyle
                  ? 'Rezervasyon iptal edildiği için iletişim bilgileri yeniden kapandı. '
                  : ''}
                Telefon ve e-posta, rezervasyon onaylanınca iki taraf için açılır;
                rezervasyon iptal edilirse kapanır. Anlaşana kadar mesajlaşma
                Kashe üzerinden devam eder.
              </p>
            </div>
          )}
        </div>
      )}

      {/* Bio (varsa) */}
      {other.bio && (
        <div className="pt-4 border-t border-line mt-4">
          <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-1.5">
            Hakkında
          </p>
          <p className="text-sm text-ink-72 leading-relaxed whitespace-pre-wrap line-clamp-6">
            {other.bio}
          </p>
        </div>
      )}

      {/* Profil link (sadece profesyonel/kurumsal için) */}
      {showProfileLink && (
        <Link
          href={`/p/${other.id}`}
          className="block mt-5 px-4 py-2.5 border border-ink text-ink rounded-lg font-display font-medium text-center text-sm hover:bg-ink hover:text-paper transition-colors"
        >
          Profilini gör
        </Link>
      )}
    </aside>
  );
}