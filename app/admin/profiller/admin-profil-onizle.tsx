'use client';

import { useCallback, useState } from 'react';
import { ProfilHizliBakisPenceresi } from '@/app/components/profil-hizli-bakis';

/**
 * YONETICI PROFIL ONIZLEME (Duzeltme 34-F, Fahri satir 50).
 *
 * Onay listesindeki "Onizle" baglantisi profili AYNI sekmede aciyordu; yonetici
 * listeyi ve bulundugu sayfayi kaybediyordu. Simdi iki yol var: listeden
 * cikmadan hizli bakis penceresi (Duzeltme 28-D'deki pencere; yoneticide
 * yayinda olmayan profil de acilir) ve tam profil icin yeni sekme.
 */
export function AdminProfilOnizle({
  providerId,
  ad,
}: {
  providerId: string;
  ad: string;
}) {
  const [acik, setAcik] = useState(false);
  const kapat = useCallback(() => setAcik(false), []);

  return (
    <>
      <button
        type="button"
        onClick={() => setAcik(true)}
        className="kashe-tap font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:text-ink transition-colors"
      >
        Hızlı bakış
      </button>
      <a
        href={`/p/${providerId}`}
        target="_blank"
        rel="noopener noreferrer"
        className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:text-ink transition-colors"
      >
        Yeni sekmede aç ↗
      </a>
      {acik && (
        <ProfilHizliBakisPenceresi
          providerId={providerId}
          ad={ad}
          onKapat={kapat}
          yonetici
        />
      )}
    </>
  );
}
