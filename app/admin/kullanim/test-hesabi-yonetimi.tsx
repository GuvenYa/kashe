'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { gunMetni, rolEtiketi, type TestHesabi } from '@/app/lib/kullanim-raporu';
import { testHesabiIsaretle, testHesabiKaldir } from './actions';

/**
 * Revizyon R13.1 - test hesaplarinin listesi, ekleme ve kaldirma.
 *
 * Ekleme E-POSTA ile yapilir: e-posta kapali bir sutun oldugu icin eslestirme
 * veritabaninda (`test_hesabi_isaretle`) yapilir, istemciye e-posta listesi
 * tasinmaz.
 */
export function TestHesabiYonetimi({ hesaplar }: { hesaplar: TestHesabi[] }) {
  const router = useRouter();
  const [eposta, setEposta] = useState('');
  const [not, setNot] = useState('');
  const [hata, setHata] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

  function ekle(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setHata(null);
    baslat(async () => {
      const sonuc = await testHesabiIsaretle(eposta, not);
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      setEposta('');
      setNot('');
      router.refresh();
    });
  }

  function kaldir(id: string) {
    setHata(null);
    baslat(async () => {
      const sonuc = await testHesabiKaldir(id);
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      router.refresh();
    });
  }

  return (
    <div className="space-y-4">
      <form onSubmit={ekle} className="flex flex-wrap items-end gap-3">
        <label className="flex min-w-0 flex-1 basis-64 flex-col gap-1 text-xs text-ink-72">
          Hesabın e-posta adresi
          <input
            type="email"
            required
            value={eposta}
            onChange={(e) => setEposta(e.target.value)}
            className="rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink"
            autoComplete="off"
          />
        </label>
        <label className="flex min-w-0 flex-1 basis-64 flex-col gap-1 text-xs text-ink-72">
          Not (isteğe bağlı)
          <input
            type="text"
            value={not}
            onChange={(e) => setNot(e.target.value)}
            maxLength={200}
            className="rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink"
          />
        </label>
        <button
          type="submit"
          disabled={bekliyor}
          className="kashe-tap rounded-lg bg-brand-ink px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
        >
          {bekliyor ? 'İşleniyor…' : 'Test hesabı olarak işaretle'}
        </button>
      </form>

      {hata && (
        <p role="alert" className="text-sm text-brand-accent">
          {hata}
        </p>
      )}

      {hesaplar.length === 0 ? (
        <p className="py-2 text-sm text-ink-72">İşaretli test hesabı yok.</p>
      ) : (
        <ul className="divide-y divide-line">
          {hesaplar.map((h) => (
            <li key={h.id} className="flex flex-wrap items-center justify-between gap-3 py-3">
              <div className="min-w-0">
                <p className="break-words text-sm text-ink">{h.ad || 'Adsız hesap'}</p>
                <p className="text-xs text-ink-72">
                  {rolEtiketi(h.rol)} · {gunMetni(h.eklenme)}
                  {h.not ? ` · ${h.not}` : ''}
                </p>
              </div>
              <button
                type="button"
                onClick={() => kaldir(h.id)}
                disabled={bekliyor}
                className="kashe-tap shrink-0 rounded-lg border border-line px-3 py-1.5 text-xs text-ink hover:border-brand-ink/40 disabled:opacity-60"
              >
                İşareti kaldır
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
