'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { etkinligiIptalEt } from './etkinlik-actions';

/**
 * ETKINLIGI IPTAL ET dugmesi (Duzeltme 28-E, Fahri satir 42).
 *
 * Iki adim: dugme -> acik onay kutusu ("Vazgec" / "Evet, iptal et"). Basarida
 * merkeze doner; etkinlik "Sonuclanmayan" sekmesinde kalir.
 */
export function EtkinlikIptal({ eventId }: { eventId: string }) {
  const router = useRouter();
  const [acik, setAcik] = useState(false);
  const [hata, setHata] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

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

  if (!acik) {
    return (
      <button
        type="button"
        onClick={() => setAcik(true)}
        className="kashe-tap text-xs text-ink-72 hover:text-danger underline underline-offset-2 transition-colors"
      >
        Etkinliği iptal et
      </button>
    );
  }

  return (
    <div
      role="alertdialog"
      aria-label="Etkinliği iptal et"
      className="w-full basis-full bg-card border border-line-strong rounded-lg p-4 text-left"
    >
      <p className="font-display font-semibold text-sm text-ink">
        Bu etkinlik iptal edilsin mi?
      </p>
      <p className="text-sm text-ink-72 mt-1">
        Etkinlik listenden kalkar ve &quot;Sonuçlanmayan&quot; sekmesine
        taşınır. Müşteriye gönderdiğin bir teklif varsa onu ayrıca kapatman
        gerekir. Bu işlem geri alınmaz.
      </p>
      {hata && (
        <p className="text-sm text-danger bg-danger-08 border border-danger/30 rounded-lg px-3 py-2 mt-3">
          {hata}
        </p>
      )}
      <div className="flex items-center gap-2 flex-wrap mt-3">
        <button
          type="button"
          onClick={() => {
            setAcik(false);
            setHata(null);
          }}
          disabled={bekliyor}
          className="kashe-tap px-3 py-1.5 border border-line-strong text-ink rounded-lg font-display font-semibold text-xs hover:border-brand-ink hover:text-brand-ink transition-colors disabled:opacity-50"
        >
          Vazgeç
        </button>
        <button
          type="button"
          onClick={iptalEt}
          disabled={bekliyor}
          className="kashe-tap px-3 py-1.5 bg-danger text-paper rounded-lg font-display font-semibold text-xs hover:opacity-90 transition-opacity disabled:opacity-50"
        >
          {bekliyor ? 'İptal ediliyor…' : 'Evet, iptal et'}
        </button>
      </div>
    </div>
  );
}
