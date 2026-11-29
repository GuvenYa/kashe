'use client';

import { useEffect, useState } from 'react';
import {
  profilHizliBakis,
  type ProfilHizliBakis,
} from '@/app/lib/profil-hizli-bakis';
import { formatTLAralik } from '@/app/lib/para';

/**
 * PROFIL HIZLI BAKIS PENCERESI (Duzeltme 28-D, Fahri satir 39).
 *
 * Aday listesinde "Profili gor" sayfadan cikariyordu; ajans sonuc ekranini
 * kaybediyordu. Bu pencere profilin ozetini ayni sayfada gosterir; tam profil
 * isteyen "Profili yeni sekmede ac" ile acar (liste yerinde kalir).
 *
 * Veri pencere ACILINCA okunur (tek sunucu eylemi); ad cagirandan gelir.
 *
 * `yonetici` (Duzeltme 34-F): yonetici onay listesinden acildiginda yayinda
 * olmayan profil de okunur (yetki sunucu eyleminde dogrulanir) ve baslikta
 * "Yayında değil" isareti cikar.
 */
export function ProfilHizliBakisPenceresi({
  providerId,
  ad,
  onKapat,
  yonetici = false,
}: {
  providerId: string;
  ad: string;
  onKapat: () => void;
  yonetici?: boolean;
}) {
  const [veri, setVeri] = useState<ProfilHizliBakis | null>(null);
  const [hata, setHata] = useState<string | null>(null);

  useEffect(() => {
    let iptal = false;
    profilHizliBakis(providerId, yonetici ? { yayinsizDahil: true } : undefined)
      .then((sonuc) => {
        if (iptal) return;
        if (sonuc.success) setVeri(sonuc.data);
        else setHata(sonuc.error);
      })
      .catch(() => {
        if (!iptal) setHata('Profil yüklenemedi, tekrar dene.');
      });
    return () => {
      iptal = true;
    };
  }, [providerId, yonetici]);

  useEffect(() => {
    document.body.style.overflow = 'hidden';
    function tus(e: KeyboardEvent) {
      if (e.key === 'Escape') onKapat();
    }
    window.addEventListener('keydown', tus);
    return () => {
      document.body.style.overflow = '';
      window.removeEventListener('keydown', tus);
    };
  }, [onKapat]);

  const basHarf = ad.trim().charAt(0).toUpperCase() || '?';
  const altSatir = veri
    ? [veri.ajans ? 'Ajans' : null, veri.kategori, veri.sehir]
        .filter(Boolean)
        .join(' · ')
    : '';

  return (
    <div
      className="fixed inset-0 z-50 flex items-center justify-center p-4 overflow-y-auto"
      onClick={onKapat}
    >
      <div
        className="fixed inset-0 bg-ink/40 backdrop-blur-sm"
        aria-hidden="true"
      />

      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby="hizli-bakis-baslik"
        className="relative bg-paper rounded-lg shadow-xl max-w-lg w-full my-8 max-h-[90vh] overflow-y-auto"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="sticky top-0 bg-paper border-b border-line px-5 py-4 flex items-start justify-between gap-3 z-10">
          <div className="flex items-center gap-3 min-w-0">
            {veri?.avatarUrl ? (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={veri.avatarUrl}
                alt=""
                className="w-12 h-12 rounded-full object-cover border border-line shrink-0"
              />
            ) : (
              <div
                className="w-12 h-12 rounded-full bg-brand-ink text-paper flex items-center justify-center font-display font-semibold shrink-0"
                aria-hidden="true"
              >
                {basHarf}
              </div>
            )}
            <div className="min-w-0">
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72">
                Hızlı bakış
              </p>
              <h2
                id="hizli-bakis-baslik"
                className="font-display text-lg text-ink leading-tight break-words"
              >
                {ad}
              </h2>
              {altSatir && (
                <p className="text-xs text-ink-72 mt-0.5">{altSatir}</p>
              )}
              {veri && !veri.yayinda && (
                <p className="mt-1.5">
                  <span className="font-mono text-[10px] uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border bg-amber-500/12 text-amber-700 border-amber-500/30">
                    Yayında değil
                  </span>
                </p>
              )}
            </div>
          </div>
          <button
            type="button"
            onClick={onKapat}
            aria-label="Kapat"
            className="kashe-tap text-ink-72 hover:text-ink p-2 -mr-2 -mt-1 transition-colors shrink-0"
          >
            ✕
          </button>
        </div>

        <div className="px-5 py-4 space-y-5">
          {!veri && !hata && (
            <p className="text-sm text-ink-72">Profil yükleniyor…</p>
          )}
          {hata && (
            <p className="text-sm text-danger bg-danger-08 border border-danger/30 rounded-lg px-3 py-2">
              {hata}
            </p>
          )}

          {veri && (
            <>
              <p className="text-sm text-ink">
                {veri.puan ? (
                  <>
                    <span className="text-brand-accent" aria-hidden="true">
                      ★
                    </span>{' '}
                    <span className="font-display font-semibold">
                      {veri.puan.ortalama.toLocaleString('tr-TR', {
                        minimumFractionDigits: 1,
                        maximumFractionDigits: 1,
                      })}
                    </span>{' '}
                    <span className="text-ink-72">
                      ({veri.puan.adet} yorum)
                    </span>
                  </>
                ) : (
                  <span className="text-ink-72">Henüz yorum yok</span>
                )}
              </p>

              {veri.bio && (
                <div>
                  <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 mb-1.5">
                    Hakkında
                  </p>
                  <p className="text-sm text-ink leading-relaxed whitespace-pre-line line-clamp-6">
                    {veri.bio}
                  </p>
                </div>
              )}

              <div>
                <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 mb-1.5">
                  Hizmetler
                </p>
                {veri.hizmetler.length === 0 ? (
                  <p className="text-sm text-ink-72">
                    Yayında hizmet kaydı yok.
                  </p>
                ) : (
                  <ul className="divide-y divide-line border border-line rounded-lg">
                    {veri.hizmetler.map((h) => (
                      <li
                        key={h.id}
                        className="flex items-baseline justify-between gap-3 px-3 py-2"
                      >
                        <span className="text-sm text-ink min-w-0 break-words">
                          {h.baslik}
                        </span>
                        <span className="text-xs text-ink-72 tabular-nums shrink-0">
                          {h.fiyatSorulur
                            ? 'Fiyat sorulur'
                            : formatTLAralik(h.fiyatMin, h.fiyatMax) ||
                              'Fiyat sorulur'}
                        </span>
                      </li>
                    ))}
                  </ul>
                )}
                {veri.kalanHizmet > 0 && (
                  <p className="text-xs text-ink-72 mt-1.5">
                    +{veri.kalanHizmet} hizmet daha profilde.
                  </p>
                )}
              </div>

              {veri.gorseller.length > 0 && (
                <div>
                  <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 mb-1.5">
                    Portföyden
                  </p>
                  <div className="grid grid-cols-3 gap-2">
                    {veri.gorseller.map((g) => (
                      /* eslint-disable-next-line @next/next/no-img-element */
                      <img
                        key={g.id}
                        src={g.url}
                        alt=""
                        loading="lazy"
                        className="w-full aspect-square object-cover rounded-md border border-line"
                      />
                    ))}
                  </div>
                </div>
              )}
            </>
          )}
        </div>

        <div className="sticky bottom-0 bg-paper border-t border-line px-5 py-3 flex items-center justify-between gap-3 flex-wrap">
          <a
            href={`/p/${providerId}`}
            target="_blank"
            rel="noopener noreferrer"
            className="kashe-tap text-sm font-display font-semibold text-brand-ink hover:underline"
          >
            Profili yeni sekmede aç ↗
          </a>
          <button
            type="button"
            onClick={onKapat}
            className="kashe-tap px-4 py-2 border border-line-strong text-ink rounded-lg font-display font-semibold text-sm hover:border-brand-ink hover:text-brand-ink transition-colors"
          >
            Kapat
          </button>
        </div>
      </div>
    </div>
  );
}
