'use client';

import { useEffect, useRef, useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { profilOnDegerlendir } from '@/app/lib/profil-on-degerlendirme';
import {
  DURUM_ETIKETI,
  OLCUT_ETIKETI,
  SONUC_ETIKETI,
  type OlcutDurumu,
  type OnDegerlendirmeKaydi,
  type OnDegerlendirmeSonucu,
} from '@/app/lib/on-degerlendirme-tipleri';

/**
 * PROFIL ON DEGERLENDIRME NOTU (Duzeltme 40-B; Fahri tablo satir 50,
 * "Sorular" 7).
 *
 * Yapay zekanin dort olcutte yazdigi kisa not. KARAR DEGIL: onay / ret /
 * revizyon dugmeleri yandaki kutuda, oldugu gibi duruyor. Bu kutu yalniz
 * yoneticiye bakilacak yeri soyler.
 */

const SONUC_SINIFI: Record<OnDegerlendirmeSonucu, string> = {
  sorun_yok: 'bg-moss/12 text-moss border-moss/30',
  dikkat: 'bg-amber-500/12 text-amber-700 border-amber-500/30',
  ciddi: 'bg-danger/10 text-danger border-danger/30',
};

const DURUM_NOKTASI: Record<OlcutDurumu, string> = {
  temiz: 'bg-moss',
  dikkat: 'bg-amber-500',
  ciddi: 'bg-danger',
  incelenemedi: 'bg-ink-32',
};

function gecenSure(iso: string): string {
  const fark = Date.now() - new Date(iso).getTime();
  if (!Number.isFinite(fark)) return '';
  const dk = Math.floor(fark / 60000);
  if (dk < 1) return 'az önce';
  if (dk < 60) return `${dk} dk önce`;
  const sa = Math.floor(dk / 60);
  if (sa < 24) return `${sa} sa önce`;
  return `${Math.floor(sa / 24)} gün önce`;
}

export function OnDegerlendirme({
  profilId,
  kayit,
}: {
  profilId: string;
  kayit: OnDegerlendirmeKaydi | null;
}) {
  const router = useRouter();
  const [bekliyor, baslat] = useTransition();
  const [hata, setHata] = useState<string | null>(null);

  function calistir(zorla: boolean) {
    setHata(null);
    baslat(async () => {
      const sonuc = await profilOnDegerlendir(profilId, { zorla });
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      router.refresh();
    });
  }

  if (!kayit) {
    return (
      <div className="mt-3 rounded-lg border border-dashed border-line bg-paper px-3 py-2.5">
        <div className="flex items-center justify-between gap-3 flex-wrap">
          <p className="text-xs text-ink-72">
            Ön değerlendirme yok. Yapay zeka metinlere ve fotoğraflara bakıp not
            yazar; karar yine sende.
          </p>
          <button
            type="button"
            onClick={() => calistir(false)}
            disabled={bekliyor}
            className="kashe-tap shrink-0 px-3 py-1.5 rounded-lg border border-line-strong text-ink font-display font-semibold text-xs hover:border-brand-ink hover:text-brand-ink transition-colors disabled:opacity-50"
          >
            {bekliyor ? 'Değerlendiriliyor…' : 'Ön değerlendirme yap'}
          </button>
        </div>
        {hata && <p className="text-xs text-danger mt-2">{hata}</p>}
      </div>
    );
  }

  return (
    <div className="mt-3 rounded-lg border border-line bg-paper px-3 py-3">
      <div className="flex items-center gap-2 flex-wrap">
        <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
          Yapay zeka ön değerlendirmesi
        </span>
        <span
          className={`font-mono text-[10px] uppercase tracking-[0.12em] px-2 py-0.5 rounded-full border ${SONUC_SINIFI[kayit.sonuc]}`}
        >
          {SONUC_ETIKETI[kayit.sonuc]}
        </span>
      </div>

      {kayit.bulgular.ozet && (
        <p className="text-sm text-ink mt-2 leading-relaxed">
          {kayit.bulgular.ozet}
        </p>
      )}

      <ul className="mt-2.5 space-y-1.5">
        {kayit.bulgular.olcutler.map((o) => (
          <li key={o.olcut} className="flex items-start gap-2 text-xs leading-relaxed">
            <span
              aria-hidden="true"
              className={`mt-1.5 w-1.5 h-1.5 rounded-full shrink-0 ${DURUM_NOKTASI[o.durum]}`}
            />
            <span className="min-w-0">
              <span className="font-semibold text-ink">
                {OLCUT_ETIKETI[o.olcut]}:
              </span>{' '}
              <span className="text-ink-72">{DURUM_ETIKETI[o.durum]}.</span>{' '}
              {o.not && <span className="text-ink">{o.not}</span>}
            </span>
          </li>
        ))}
      </ul>

      <div className="mt-2.5 flex items-center justify-between gap-3 flex-wrap">
        <p className="text-[11px] text-ink-72">
          {gecenSure(kayit.created_at)}
          {kayit.gorsel_sayisi > 0 ? ` · ${kayit.gorsel_sayisi} görsele bakıldı` : ''}
          {' · '}karar değil, bilgi notu
        </p>
        <button
          type="button"
          onClick={() => calistir(true)}
          disabled={bekliyor}
          className="kashe-tap font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:text-ink transition-colors disabled:opacity-50"
        >
          {bekliyor ? 'Değerlendiriliyor…' : 'Yeniden değerlendir'}
        </button>
      </div>
      {hata && <p className="text-xs text-danger mt-2">{hata}</p>}
    </div>
  );
}

/**
 * Onay bekleyen sekmesi acildiginda, notu olmayan profilleri SIRAYLA
 * degerlendirir (sayfa basina en fazla bes; liste sunucuda kesilir). Boylece
 * yonetici notu hazir bulur. Bir sayfa ziyaretinde tek tur calisir.
 */
export function OnDegerlendirmeOtomatik({ idler }: { idler: string[] }) {
  const router = useRouter();
  // Liste ILK cizimdeki haliyle sabitlenir: tur bitince sayfa yenilenir ve
  // sunucu daha kisa bir liste yollar; o liste ikinci bir tur BASLATMAZ.
  const ilkIdler = useRef(idler);
  const [ilerleme, setIlerleme] = useState<{ biten: number; toplam: number } | null>(
    idler.length > 0 ? { biten: 0, toplam: idler.length } : null
  );

  useEffect(() => {
    const liste = ilkIdler.current;
    if (liste.length === 0) return;
    let iptal = false;
    (async () => {
      let biten = 0;
      let yeni = 0;
      for (const id of liste) {
        if (iptal) return;
        try {
          const sonuc = await profilOnDegerlendir(id);
          if (sonuc.success) yeni += 1;
        } catch {
          // Tek profilin hatasi turu durdurmaz; kartindaki dugme duruyor.
        }
        biten += 1;
        if (!iptal) setIlerleme({ biten, toplam: liste.length });
      }
      if (iptal) return;
      setIlerleme(null);
      if (yeni > 0) router.refresh();
    })();
    return () => {
      iptal = true;
    };
  }, [router]);

  if (!ilerleme) return null;
  return (
    <p
      role="status"
      className="mb-4 text-xs text-ink-72 bg-paper border border-line rounded-lg px-3 py-2"
    >
      Ön değerlendirme hazırlanıyor: {ilerleme.biten} / {ilerleme.toplam}. Notlar
      hazır olunca kartlarda görünür.
    </p>
  );
}
