'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { gunAyYil, tlMetni } from '@/app/lib/teklif-ucreti-ozeti';
import { kategoriReferansKaldir, kategoriReferansYaz } from './actions';

/**
 * Kategori referans tutarlari: musteri butce paylasmadiginda ucret kademesini
 * belirleyen tutar. Burada yalniz yoneticinin ELLE yazdiklari listelenir;
 * satiri olmayan kategoride veritabani o kategorinin teklif medyanini kullanir
 * (en az 15 is, 5 saglayici), o da yoksa en alt kademeyi.
 */
export type ReferansSatiri = {
  kategoriId: number;
  kategoriAdi: string;
  tutar: number;
  not: string | null;
  guncelleme: string | null;
};

const ALAN = 'rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink';
const ETIKET = 'flex min-w-0 flex-1 basis-48 flex-col gap-1 text-xs text-ink-72';

export function ReferansFormu({
  kategoriler,
  satirlar,
}: {
  kategoriler: { id: number; ad: string }[];
  satirlar: ReferansSatiri[];
}) {
  const router = useRouter();
  const [kategori, setKategori] = useState('');
  const [tutar, setTutar] = useState('');
  const [not, setNot] = useState('');
  const [hata, setHata] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

  function yaz(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setHata(null);
    baslat(async () => {
      const sonuc = await kategoriReferansYaz(Number(kategori), tutar, not);
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      setKategori('');
      setTutar('');
      setNot('');
      router.refresh();
    });
  }

  function kaldir(id: number) {
    setHata(null);
    baslat(async () => {
      const sonuc = await kategoriReferansKaldir(id);
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      router.refresh();
    });
  }

  return (
    <div className="space-y-4">
      <form onSubmit={yaz} className="flex flex-wrap items-end gap-3">
        <label className={ETIKET}>
          Kategori
          <select
            value={kategori}
            onChange={(e) => setKategori(e.target.value)}
            className={ALAN}
            required
          >
            <option value="">Seç…</option>
            {kategoriler.map((k) => (
              <option key={k.id} value={k.id}>
                {k.ad}
              </option>
            ))}
          </select>
        </label>
        <label className={ETIKET}>
          Tipik iş tutarı (TL)
          <input
            type="text"
            inputMode="numeric"
            value={tutar}
            onChange={(e) => setTutar(e.target.value)}
            placeholder="Örn: 25.000"
            className={ALAN}
            required
          />
        </label>
        <label className={ETIKET}>
          Not (isteğe bağlı)
          <input
            type="text"
            value={not}
            onChange={(e) => setNot(e.target.value)}
            maxLength={300}
            className={ALAN}
          />
        </label>
        <button
          type="submit"
          disabled={bekliyor}
          className="kashe-tap rounded-lg bg-brand-ink px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
        >
          {bekliyor ? 'İşleniyor…' : 'Referans tutarı yaz'}
        </button>
      </form>

      {hata && (
        <p role="alert" className="text-sm text-brand-accent">
          {hata}
        </p>
      )}

      {satirlar.length === 0 ? (
        <p className="py-2 text-sm text-ink-72">
          Elle yazılmış referans tutarı yok. Bütçe paylaşılmayan taleplerde
          kategorinin teklif medyanı, o da yoksa en alt kademe kullanılıyor.
        </p>
      ) : (
        <ul className="divide-y divide-line">
          {satirlar.map((s) => (
            <li
              key={s.kategoriId}
              className="flex flex-wrap items-center justify-between gap-3 py-3"
            >
              <div className="min-w-0">
                <p className="break-words text-sm text-ink">
                  {s.kategoriAdi} · {tlMetni(s.tutar)}
                </p>
                <p className="text-xs text-ink-72">
                  {gunAyYil(s.guncelleme)}
                  {s.not ? ` · ${s.not}` : ''}
                </p>
              </div>
              <button
                type="button"
                onClick={() => kaldir(s.kategoriId)}
                disabled={bekliyor}
                className="kashe-tap shrink-0 rounded-lg border border-line px-3 py-1.5 text-xs text-ink hover:border-brand-ink/40 disabled:opacity-60"
              >
                Kaldır
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
