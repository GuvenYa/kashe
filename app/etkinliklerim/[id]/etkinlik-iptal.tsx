'use client';

import { useEffect, useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { etkinligiIptalEt } from './etkinlik-actions';

/**
 * ETKINLIGI IPTAL ET dugmesi (Duzeltme 28-E, Fahri satir 42).
 *
 * Iki adim: dugme -> onay PENCERESI ("Vazgec" / "Evet, iptal et"). Basarida
 * merkeze doner; etkinlik "Sonuclanmayan" sekmesinde kalir.
 *
 * Onay kutusu ilk surumde basligin icinde aciliyordu; panel basliginin sag
 * alaninda satiri tasiriyordu (onizleme turu, 28 Kas). Pencere yerlesimden
 * bagimsizdir: iki baslik bicimde ve dar ekranda ayni durur.
 */
export function EtkinlikIptal({ eventId }: { eventId: string }) {
  const router = useRouter();
  const [acik, setAcik] = useState(false);
  const [hata, setHata] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

  useEffect(() => {
    if (!acik) return;
    function tus(e: KeyboardEvent) {
      if (e.key === 'Escape') setAcik(false);
    }
    window.addEventListener('keydown', tus);
    return () => window.removeEventListener('keydown', tus);
  }, [acik]);

  function kapat() {
    if (bekliyor) return;
    setAcik(false);
    setHata(null);
  }

  function iptalEt() {
    setHata(null);
    baslat(async () => {
      const sonuc = await etkinligiIptalEt(eventId);
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      router.push('/etkinliklerim');
    });
  }

  return (
    <>
      <button
        type="button"
        onClick={() => setAcik(true)}
        className="kashe-tap text-xs text-ink-72 hover:text-danger underline underline-offset-2 transition-colors"
      >
        Etkinliği iptal et
      </button>

      {acik && (
        <div
          className="fixed inset-0 z-50 flex items-center justify-center p-4"
          onClick={kapat}
        >
          <div
            className="fixed inset-0 bg-ink/40 backdrop-blur-sm"
            aria-hidden="true"
          />
          <div
            role="alertdialog"
            aria-modal="true"
            aria-labelledby="etkinlik-iptal-baslik"
            className="relative bg-paper rounded-lg shadow-xl max-w-md w-full p-5 text-left"
            onClick={(e) => e.stopPropagation()}
          >
            <p
              id="etkinlik-iptal-baslik"
              className="font-display font-semibold text-lg text-ink"
            >
              Bu etkinlik iptal edilsin mi?
            </p>
            <p className="text-sm text-ink-72 mt-2 leading-relaxed">
              Etkinlik listenden kalkar ve &quot;Sonuçlanmayan&quot; sekmesine
              taşınır. Müşteriye gönderdiğin bir teklif varsa onu ayrıca
              kapatman gerekir. Bu işlem geri alınmaz.
            </p>
            {hata && (
              <p className="text-sm text-danger bg-danger-08 border border-danger/30 rounded-lg px-3 py-2 mt-3">
                {hata}
              </p>
            )}
            <div className="flex items-center justify-end gap-2 flex-wrap mt-5">
              <button
                type="button"
                onClick={kapat}
                disabled={bekliyor}
                className="kashe-tap px-4 py-2 border border-line-strong text-ink rounded-lg font-display font-semibold text-sm hover:border-brand-ink hover:text-brand-ink transition-colors disabled:opacity-50"
              >
                Vazgeç
              </button>
              <button
                type="button"
                onClick={iptalEt}
                disabled={bekliyor}
                className="kashe-tap px-4 py-2 bg-danger border border-danger text-paper rounded-lg font-display font-semibold text-sm hover:opacity-90 transition-opacity disabled:opacity-50"
              >
                {bekliyor ? 'İptal ediliyor…' : 'Evet, iptal et'}
              </button>
            </div>
          </div>
        </div>
      )}
    </>
  );
}
