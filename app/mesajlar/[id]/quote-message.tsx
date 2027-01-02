'use client';

import { KASHE_SAAT_DILIMI } from '@/app/lib/tarih';
import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import Link from 'next/link';
import {
  type Quote,
  type TeklifSozlesmesi,
  formatQuoteAmount,
  formatExpiresIn,
  canAcceptQuote,
  canWithdrawQuote,
  getQuoteStatusLabel,
  getQuoteStatusTone,
  teklifTarihiMetni,
  teklifSaatiMetni,
} from '../quotes-data';
import { acceptQuote, declineQuote, withdrawQuote } from '../quote-actions';
import { SozlesmeBaglantisi } from '@/app/components/teklif/sozlesme-baglantisi';

type QuoteCardProps = {
  quote: Quote;
  currentUserId: string;
  /** Görüntüleyen bu teklife aksiyon alabilir mi? Pasif kurum üyesi (isTeam &&
   *  !canWrite) için false → kabul/red butonu gizlenir (aksiyonu action'da zaten
   *  alamaz; butonu görüp hata alması kötü UX). Varsayılan true (sahip/pro/manager). */
  canAct?: boolean;
  /** Kabul edilmiş teklife bağlı booking id (varsa) → rezervasyona köprü (her iki koltuk) */
  bookingId?: string | null;
  /**
   * Duzeltme 12-B: sohbette birden fazla talep varsa kartta "Talep #n"
   * yazilir (tek talepli sohbette gereksiz gurultu olmasin).
   */
  talepNoGoster?: boolean;
  /** Duzeltme 32-C: sozlesme baglantisi icin (imzali adres sohbet uzerinden uretilir). */
  conversationId?: string;
  /** Profesyonelin teklife ekledigi sozlesme dosyasi (yoksa null). */
  sozlesme?: TeklifSozlesmesi | null;
  /** Teklif ucreti Asama A: saglayici tarafinda "Musteri gordu" yazilir. */
  saticiGorunumu?: boolean;
};

export function QuoteCard({
  quote,
  currentUserId,
  canAct = true,
  bookingId = null,
  talepNoGoster = false,
  conversationId,
  sozlesme = null,
  saticiGorunumu = false,
}: QuoteCardProps) {
  const router = useRouter();
  const [isPending, startTransition] = useTransition();
  const [error, setError] = useState<string | null>(null);
  const [confirmingAction, setConfirmingAction] = useState<
    'accept' | 'decline' | 'withdraw' | null
  >(null);

  const canAccept = canAcceptQuote(quote, currentUserId);
  // Pasif üye kabul/red butonunu görmesin (action zaten reddeder)
  const showAccept = canAccept && canAct;
  const canWithdraw = canWithdrawQuote(quote, currentUserId);
  // Duzeltme 03-B: gunluk is (quotes_expire_stale, 00:20 UTC) 'expired' yazana kadar
  // suresi gecmis 'pending' teklif kartta "Suresi doldu" gorunur (sunucu kabulu zaten reddeder).
  const durum =
    quote.status === 'pending' && new Date(quote.expires_at) < new Date()
      ? 'expired'
      : quote.status;
  const isPendingStatus = durum === 'pending';
  const tone = getQuoteStatusTone(durum);
  const isMine = quote.sender_id === currentUserId;
  // Duzeltme 12-A: teklifin kendi tarihi / saati / yeri
  const tarihMetni = teklifTarihiMetni(quote.event_date);
  const saatMetni = teklifSaatiMetni(quote.start_time, quote.end_time);
  const yerMetni = quote.location?.trim() || null;

  function handleAccept() {
    if (confirmingAction !== 'accept') {
      setConfirmingAction('accept');
      return;
    }
    setError(null);
    startTransition(async () => {
      const result = await acceptQuote(quote.id);
      if (!result.success) {
        setError(result.error);
        setConfirmingAction(null);
      } else {
        router.refresh();
      }
    });
  }

  function handleDecline() {
    if (confirmingAction !== 'decline') {
      setConfirmingAction('decline');
      return;
    }
    setError(null);
    startTransition(async () => {
      const result = await declineQuote(quote.id);
      if (!result.success) {
        setError(result.error);
        setConfirmingAction(null);
      } else {
        router.refresh();
      }
    });
  }

  function handleWithdraw() {
    if (confirmingAction !== 'withdraw') {
      setConfirmingAction('withdraw');
      return;
    }
    setError(null);
    startTransition(async () => {
      const result = await withdrawQuote(quote.id);
      if (!result.success) {
        setError(result.error);
        setConfirmingAction(null);
      } else {
        router.refresh();
      }
    });
  }

  // Status rozeti — Kashe paletinde
  const badgeStyles: Record<typeof tone, string> = {
    pending:
      'bg-brand-ink-08 text-brand-ink border-brand-ink/30',
    success: 'bg-moss/10 text-moss border-moss/30',
    danger: 'bg-ink-72/10 text-ink-72 border-ink-72/20',
    neutral: 'bg-ink-72/10 text-ink-72 border-ink-72/20',
  };

  const expiresDate = new Date(quote.expires_at);
  const expiresFormatted = expiresDate.toLocaleDateString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    day: 'numeric',
    month: 'short',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });

  return (
    <div className="my-4 mx-auto max-w-[480px]">
      <div className="bg-card border border-line rounded-2xl overflow-hidden shadow-[0_4px_18px_-8px_rgba(26,18,14,0.15)]">
        {/* Header — Kashe brand-ink accent */}
        <div className="bg-brand-ink-08 border-b border-brand-ink/15 px-5 py-3 flex items-center justify-between">
          <p className="font-mono text-[10px] uppercase tracking-[0.18em] text-brand-ink font-semibold">
            Teklif
            {talepNoGoster && quote.request_no ? (
              <span className="text-ink-72 font-medium"> · Talep #{quote.request_no}</span>
            ) : null}
          </p>
          <span
            className={`px-2.5 py-0.5 rounded-full text-[10px] font-mono uppercase tracking-[0.12em] font-medium border ${badgeStyles[tone]}`}
          >
            {getQuoteStatusLabel(durum)}
          </span>
        </div>

        {/* Fiyat */}
        <div className="px-5 pt-5 pb-3">
          <p className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-1">
            Toplam
          </p>
          <div className="flex items-center gap-2 flex-wrap">
            <p className="font-display text-3xl text-ink font-medium tracking-tight">
              {formatQuoteAmount(quote.total_amount, quote.currency)}
            </p>
            {quote.over_budget && (
              <span className="font-mono text-[10px] uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border text-brand-accent bg-brand-accent/10 border-brand-accent/30">
                Bütçe üstü
              </span>
            )}
          </div>
        </div>

        {saticiGorunumu && quote.first_viewed_at && (
          <p className="px-5 pb-3 -mt-1 font-mono text-[10px] uppercase tracking-[0.12em] text-moss">
            Müşteri gördü
          </p>
        )}

        {/* Tarih / saat / yer (Duzeltme 12-A) */}
        {(tarihMetni || saatMetni || yerMetni) && (
          <dl className="px-5 pb-4 grid grid-cols-2 gap-x-4 gap-y-2">
            {tarihMetni && (
              <div>
                <dt className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-0.5">
                  Tarih
                </dt>
                <dd className="text-sm text-ink">{tarihMetni}</dd>
              </div>
            )}
            {saatMetni && (
              <div>
                <dt className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-0.5">
                  Saat
                </dt>
                <dd className="text-sm text-ink">{saatMetni}</dd>
              </div>
            )}
            {yerMetni && (
              <div className="col-span-2">
                <dt className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-0.5">
                  Yer
                </dt>
                <dd className="text-sm text-ink break-words">{yerMetni}</dd>
              </div>
            )}
          </dl>
        )}

        {/* Saglayicinin notu: teklif topla yanitinda teklifle birlikte yazilir */}
        {quote.note && (
          <div className="px-5 pb-4">
            <p className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-1.5">
              Not
            </p>
            <p className="text-sm text-ink leading-relaxed whitespace-pre-wrap">
              {quote.note}
            </p>
          </div>
        )}

        {/* Hizmet kapsamı */}
        <div className="px-5 pb-4">
          <p className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-1.5">
            Hizmet kapsamı
          </p>
          <p className="text-sm text-ink leading-relaxed whitespace-pre-wrap">
            {quote.services_description}
          </p>
        </div>

        {/* İptal politikası (varsa) */}
        {quote.cancellation_policy && (
          <details className="px-5 pb-4 group">
            <summary className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 cursor-pointer hover:text-brand-ink transition list-none flex items-center gap-1.5">
              <span className="group-open:rotate-90 transition-transform inline-block">
                ▸
              </span>
              İptal politikası
            </summary>
            <p className="text-xs text-ink-72 leading-relaxed mt-2 pl-3.5 whitespace-pre-wrap">
              {quote.cancellation_policy}
            </p>
          </details>
        )}

        {/* Geçerlilik */}
        <div className="px-5 pb-4 border-t border-line pt-3">
          <p className="text-[11px] font-mono uppercase tracking-[0.14em] text-ink-72 mb-1">
            Geçerlilik
          </p>
          {isPendingStatus ? (
            <>
              {/* Kalan sure sunucu ve tarayicida dakika siniri asilirsa farkli
                  cikabilir (bulgu 111); metin tarayicida yenilenir. */}
              <p className="text-base text-ink font-medium" suppressHydrationWarning>
                {formatExpiresIn(quote.expires_at)}
              </p>
              <p className="text-[10px] text-ink-50 font-mono mt-0.5">
                {expiresFormatted}
              </p>
            </>
          ) : (
            <p className="text-xs text-ink-50 font-mono">{expiresFormatted}</p>
          )}
        </div>

        {/* Teklif ozeti PDF'i (Duzeltme 32-A): sunucuda uretilir
            (`app/teklif-ozeti/[id]/route.ts`); karti goren iki taraf da indirir.
            Duz `a`: dosya indirir, sayfa gecisi degildir. */}
        <div className="px-5 pb-4 flex items-center gap-x-5 gap-y-2 flex-wrap">
          <a
            href={`/teklif-ozeti/${quote.id}`}
            download
            className="kashe-tap inline-flex items-center gap-1.5 text-xs font-display font-semibold text-brand-ink hover:underline"
          >
            Teklif özeti (PDF)
            <span aria-hidden="true">↓</span>
          </a>
          {/* Duzeltme 32-C: profesyonelin kendi sozlesme dosyasi (varsa). */}
          {sozlesme && conversationId && (
            <SozlesmeBaglantisi
              conversationId={conversationId}
              path={sozlesme.path}
              name={sozlesme.name}
            />
          )}
        </div>

        {error && (
          <div className="mx-5 mb-3 bg-danger-08 border border-danger/30 text-danger text-xs rounded-lg px-3 py-2">
            {error}
          </div>
        )}

        {/* Aksiyonlar */}
        {(showAccept || canWithdraw) && (
          <div className="border-t border-line p-3 bg-paper-2/60">
            {showAccept && (
              <div className="flex gap-2">
                <button
                  onClick={handleDecline}
                  disabled={isPending}
                  className={`kashe-tap flex-1 px-4 py-2.5 border rounded-xl font-display font-semibold text-sm transition ${
                    confirmingAction === 'decline'
                      ? 'bg-brand-ink text-paper border-brand-ink'
                      : 'bg-card border-line text-ink-72 hover:border-brand-ink hover:text-brand-ink'
                  } disabled:opacity-50 disabled:cursor-not-allowed`}
                >
                  {confirmingAction === 'decline'
                    ? 'Eminsen tekrar tıkla'
                    : 'Reddet'}
                </button>
                <button
                  onClick={handleAccept}
                  disabled={isPending}
                  className={`kashe-tap flex-1 px-4 py-2.5 rounded-xl font-display font-semibold text-sm text-paper transition ${
                    confirmingAction === 'accept'
                      ? 'bg-ink hover:bg-ink/90 shadow-[3px_3px_0_var(--color-brand-ink-12)]'
                      : 'bg-ink hover:bg-ink/90'
                  } disabled:opacity-50 disabled:cursor-not-allowed`}
                >
                  {isPending && confirmingAction === 'accept'
                    ? 'Onaylanıyor...'
                    : confirmingAction === 'accept'
                      ? 'Eminsen tekrar tıkla'
                      : 'Onayla'}
                </button>
              </div>
            )}

            {canWithdraw && !showAccept && (
              <button
                onClick={handleWithdraw}
                disabled={isPending}
                className={`kashe-tap w-full px-4 py-2.5 border rounded-xl font-display font-semibold text-sm transition ${
                  confirmingAction === 'withdraw'
                    ? 'bg-brand-ink text-paper border-brand-ink'
                    : 'bg-card border-line text-ink-72 hover:border-brand-ink hover:text-brand-ink'
                } disabled:opacity-50 disabled:cursor-not-allowed`}
              >
                {isPending && confirmingAction === 'withdraw'
                  ? 'Geri çekiliyor...'
                  : confirmingAction === 'withdraw'
                    ? 'Eminsen tekrar tıkla'
                    : 'Teklifi geri çek'}
              </button>
            )}
          </div>
        )}

        {/* Status açıklaması — emoji yok, sade */}
        {!isPendingStatus && (
          <div className="border-t border-line px-5 py-3 bg-paper-2/60">
            <p className="text-xs text-ink-72 text-center flex items-center justify-center gap-1.5">
              {quote.status === 'accepted' && (
                <>
                  <svg
                    width="12"
                    height="12"
                    viewBox="0 0 24 24"
                    fill="none"
                    xmlns="http://www.w3.org/2000/svg"
                    aria-hidden="true"
                  >
                    <path
                      d="M5 12l4 4 10-10"
                      stroke="var(--color-moss)"
                      strokeWidth="2.5"
                      strokeLinecap="round"
                      strokeLinejoin="round"
                    />
                  </svg>
                  <span className="text-moss font-medium">
                    {isMine ? 'Müşteri teklifi onayladı' : 'Bu teklifi onayladın'}
                  </span>
                </>
              )}
              {quote.status === 'declined' && (
                <span>
                  {isMine
                    ? 'Müşteri teklifi reddetti'
                    : 'Bu teklifi reddettin'}
                </span>
              )}
              {durum === 'expired' && (
                <span>Teklif onaylanmadan süresi doldu</span>
              )}
              {quote.status === 'withdrawn' && (
                <span>
                  {isMine
                    ? 'Teklifi geri çektin'
                    : 'Profesyonel teklifi geri çekti'}
                </span>
              )}
            </p>
          </div>
        )}

        {/* Kabul edilmiş teklif → rezervasyon köprüsü (her iki koltuk) */}
        {quote.status === 'accepted' && bookingId && (
          <div className="border-t border-line px-5 py-3">
            <Link
              href={`/rezervasyon/${bookingId}`}
              className="kashe-tap flex items-center justify-center gap-1.5 w-full px-4 py-2.5 rounded-xl bg-moss/10 text-moss border border-moss/30 font-display font-semibold text-sm hover:bg-moss/15 transition"
            >
              Rezervasyonu görüntüle
              <span aria-hidden="true">→</span>
            </Link>
          </div>
        )}
      </div>
    </div>
  );
}

/**
 * TEKLIF DOSYASI KARTI (Duzeltme 32-D; Fahri satir 46).
 *
 * Ajansin gonderdigi teklif dosyasi sohbete bir sistem satiri olarak duser
 * (`messages.proposal_id` dolu; yalniz veritabani yazar). O satir pill yerine
 * bu kartla cizilir. Metin veritabanindan geldigi gibi yazilir (ayristirilmaz).
 *
 * `href` cagirandan gelir: musteri tarafinda `/teklif-ac/<id>` (alici kendi
 * oturumuyla portal baglantisi uretir), ajansin kendi hesabinda teklif editoru.
 * `null` ise (salt goruntuleyen kurum uyesi, atanan profesyonel) dugme cizilmez.
 *
 * MUSTERI BAGLANTISI DUZ `a`: `Link` on yukleme yapar, on yukleme de her
 * seferinde yeni baglanti uretirdi. Yeni sekmede acilir: portal ayri yuzey,
 * sohbet acik kalir.
 */
export function TeklifDosyasiKarti({
  body,
  createdAt,
  href,
  musteri,
}: {
  body: string;
  createdAt: string;
  href: string | null;
  /** Musteri tarafi mi (yeni sekme + aciklama satiri). */
  musteri: boolean;
}) {
  const time = new Date(createdAt).toLocaleTimeString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    hour: '2-digit',
    minute: '2-digit',
  });
  const dugme =
    'kashe-tap mt-3 inline-flex items-center gap-1.5 px-4 py-2 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors';

  return (
    <div className="my-4 mx-auto max-w-[480px]">
      <div className="bg-card border border-line rounded-2xl overflow-hidden shadow-[0_4px_18px_-8px_rgba(26,18,14,0.15)]">
        <div className="bg-brand-ink-08 border-b border-brand-ink/15 px-5 py-3 flex items-center justify-between gap-3">
          <p className="font-mono text-[10px] uppercase tracking-[0.18em] text-brand-ink font-semibold">
            Teklif
          </p>
          <span className="text-[10px] text-ink-50 font-mono">{time}</span>
        </div>
        <div className="px-5 py-4">
          <p className="text-sm text-ink leading-relaxed break-words">{body}</p>
          {href &&
            (musteri ? (
              <a
                href={href}
                target="_blank"
                rel="noopener noreferrer"
                className={dugme}
              >
                Teklifi aç
                <span aria-hidden="true">↗</span>
              </a>
            ) : (
              <Link href={href} className={dugme}>
                Teklif dosyasını aç
                <span aria-hidden="true">→</span>
              </Link>
            ))}
          {href && musteri && (
            <p className="mt-2 text-xs text-ink-72 leading-relaxed">
              Kalemleri, toplamı ve teklifin durumunu görürsün; onay ve
              revizyon isteği de oradan.
            </p>
          )}
        </div>
      </div>
    </div>
  );
}

/**
 * Sistem mesajları — zarif pill, ortalı
 */
type SystemMessageProps = {
  body: string;
  createdAt: string;
};

export function SystemMessage({ body, createdAt }: SystemMessageProps) {
  const date = new Date(createdAt);
  const time = date.toLocaleTimeString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    hour: '2-digit',
    minute: '2-digit',
  });

  return (
    <div className="flex justify-center my-3">
      <span className="inline-flex items-center gap-2 bg-line/50 border border-line/60 px-3.5 py-1.5 rounded-full text-[10px] font-mono uppercase tracking-[0.14em] text-ink-72">
        <span className="text-ink">{body}</span>
        <span className="w-1 h-1 rounded-full bg-ink-50" aria-hidden="true" />
        <span>{time}</span>
      </span>
    </div>
  );
}
