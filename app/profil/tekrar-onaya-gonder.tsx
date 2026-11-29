'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { tekrarOnayaGonder } from './duzenle/actions';

/**
 * TEKRAR ONAYA GONDER (Duzeltme 34-E, Fahri satir 51).
 *
 * Revizyon istenen profil yalniz "Duzenle" formu kaydedilince yeniden
 * incelemeye giriyordu; hizmet, portfoy ya da gorsel duzelten kullanicinin
 * basacagi bir dugme yoktu ("yayimlanacak tusu goremedim"). Dugme profili
 * acikca yeniden onaya gonderir; kural sunucu eyleminde (yalniz `revision`
 * durumunda calisir).
 */
export function TekrarOnayaGonder() {
  const router = useRouter();
  const [isPending, startTransition] = useTransition();
  const [hata, setHata] = useState<string | null>(null);

  function gonder() {
    setHata(null);
    startTransition(async () => {
      const sonuc = await tekrarOnayaGonder();
      if (sonuc.success) {
        router.refresh();
      } else {
        setHata(sonuc.error || 'Gönderilemedi, tekrar dene.');
      }
    });
  }

  return (
    <span className="inline-flex flex-col gap-1.5">
      <button
        type="button"
        onClick={gonder}
        disabled={isPending}
        className="kashe-tap px-5 py-2.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors disabled:opacity-50"
      >
        {isPending ? 'Gönderiliyor…' : 'Tekrar onaya gönder'}
      </button>
      {hata && <span className="text-sm text-danger">{hata}</span>}
    </span>
  );
}
