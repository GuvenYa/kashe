'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { talepIade, ucretIade } from './actions';

/**
 * Bir ucret satirinin iade dugmeleri (yonetici).
 *
 *   - "Ucreti iade et": yalniz bu ucret. Kesilmis ucret bakiyeye doner,
 *     ayrilmis ucret serbest kalir; kayit "iade" olur ve yeniden ayrilmaz.
 *   - "Talebi kapat ve butun ucretlerini iade et": sahte, yinelenen ya da
 *     deneme diye kaldirilan talep. O talebe teklif veren HER saglayicinin
 *     ucreti iade edilir ve talep yeni teklife kapanir.
 *
 * Iki islem de aciklama ister ve iki adimlidir; geri alinamaz. Yetki ve
 * denetim kaydi veritabanindadir.
 */
const ALAN = 'w-full rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink';
const DUGME =
  'kashe-tap rounded-lg border border-line px-3 py-1.5 text-xs text-ink hover:border-brand-ink/40 disabled:opacity-60';
const ONAY =
  'kashe-tap rounded-lg bg-brand-ink px-3 py-1.5 text-xs font-medium text-white disabled:opacity-60';

type Secim = 'ucret' | 'talep' | null;

export function UcretIadesi({
  ucretId,
  talepId,
  saglayici,
}: {
  ucretId: string;
  /** Teklif Topla talebi; dogrudan teklifte ya da talep silindiyse bos. */
  talepId: string | null;
  saglayici: string;
}) {
  const router = useRouter();
  const [secim, setSecim] = useState<Secim>(null);
  const [not, setNot] = useState('');
  const [hata, setHata] = useState<string | null>(null);
  const [mesaj, setMesaj] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

  function ac(yeni: Secim) {
    setSecim(yeni);
    setHata(null);
    setMesaj(null);
  }

  function onayla() {
    if (!secim) return;
    setHata(null);
    baslat(async () => {
      const sonuc =
        secim === 'talep' && talepId
          ? await talepIade({ talep: talepId, saglayici, not })
          : await ucretIade({ ucret: ucretId, saglayici, not });
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      setMesaj(sonuc.mesaj);
      setSecim(null);
      setNot('');
      router.refresh();
    });
  }

  if (mesaj) {
    return (
      <p role="status" className="text-xs text-moss">
        {mesaj}
      </p>
    );
  }

  if (!secim) {
    return (
      <div className="flex flex-wrap justify-end gap-2">
        <button type="button" onClick={() => ac('ucret')} className={DUGME}>
          Ücreti iade et
        </button>
        {talepId && (
          <button type="button" onClick={() => ac('talep')} className={DUGME}>
            Talebi kapat, tümünü iade et
          </button>
        )}
      </div>
    );
  }

  return (
    <div className="space-y-2 text-left">
      <p className="text-xs text-ink-72">
        {secim === 'talep'
          ? 'Talep yeni teklife kapanır ve bu talebe teklif veren bütün sağlayıcıların ücreti iade edilir. Geri alınamaz.'
          : 'Bu ücret iade edilir ve yeniden ayrılmaz. Geri alınamaz.'}
      </p>
      <input
        type="text"
        value={not}
        onChange={(e) => setNot(e.target.value)}
        maxLength={500}
        placeholder="İade gerekçesi (sağlayıcı görür)"
        aria-label="İade gerekçesi"
        className={ALAN}
      />
      {hata && (
        <p role="alert" className="text-xs text-brand-accent">
          {hata}
        </p>
      )}
      <div className="flex flex-wrap gap-2">
        <button type="button" onClick={onayla} disabled={bekliyor} className={ONAY}>
          {bekliyor ? 'İşleniyor…' : secim === 'talep' ? 'Talebi kapat ve iade et' : 'İadeyi onayla'}
        </button>
        <button type="button" onClick={() => ac(null)} disabled={bekliyor} className={DUGME}>
          Vazgeç
        </button>
      </div>
    </div>
  );
}
