'use client';

import { useEffect, useRef, useState } from 'react';
import { teklifUcretiOnizlemesi } from '@/app/lib/teklif-ucreti-actions';
import type { TeklifUcretiOnizleme } from '@/app/lib/teklif-ucreti';

/**
 * TEKLIF UCRETI KUTUSU - teklif ver pencerelerinde (Teklif Topla yaniti ve
 * sohbet ici teklif). Saglayici teklifi yazmadan ONCE gorur: kacinci teklif,
 * ucret ne (Asama A'da "olacakti"), kontenjan, musteri hakkinda iki bilgi.
 *
 * Veri tek RPC'den gelir (`teklif_ucreti_onizle`); burada hesap yapilmaz.
 * Onizleme alinamazsa kutu HIC cizilmez ve teklif akisi etkilenmez.
 */

type Props = {
  /** Teklif Topla alici satiri (`quote_request_recipients.id`). */
  alici?: string;
  /** Sohbet ici teklif. `alici` ile birlikte verilmez. */
  sohbet?: string;
  /** Kontenjan doluysa ust bilesen gonder dugmesini kapatir. */
  onKontenjan?: (dolu: boolean) => void;
};

const tl = (n: number): string => `${new Intl.NumberFormat('tr-TR').format(n)} TL`;

function gunMetni(iso: string): string | null {
  const t = new Date(iso);
  if (Number.isNaN(t.getTime())) return null;
  return t.toLocaleDateString('tr-TR', {
    timeZone: 'Europe/Istanbul',
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  });
}

function siraSatiri(v: TeklifUcretiOnizleme): string {
  if (v.tur === 'dogrudan') {
    return 'Müşteri sana doğrudan yazdı; bu teklifte sıra ve kontenjan yok.';
  }
  const sinir = v.ustSinir ? ` En çok ${v.ustSinir} teklif kabul edilir.` : '';
  if (!v.verilen) {
    return `Bu talebe henüz teklif verilmedi; seninki ilk teklif olacak.${sinir}`;
  }
  return `Bu talebe ${v.verilen} teklif verildi; seninki ${v.sira ?? v.verilen + 1}. olacak.${sinir}`;
}

function ucretSatiri(v: TeklifUcretiOnizleme): string | null {
  if (v.ucret === null) return null;
  const ucret = tl(v.ucret);
  if (v.neden === 'lansman') {
    const bitis = v.ucretsizBitis ? gunMetni(v.ucretsizBitis) : null;
    return (
      `Bu teklifin ücreti ${ucret} olacaktı. Lansman döneminde teklif vermek ücretsiz.` +
      (bitis ? ` Ücretsiz dönem ${bitis} tarihinde biter.` : '')
    );
  }
  if (v.neden === 'ilk_teklifler') {
    return `Bu teklifin ücreti ${ucret} olacaktı. İlk tekliflerin ücretsiz.`;
  }
  if (v.neden === 'test_hesabi') {
    return `Test hesabı: ücret alınmaz (hesaplanan ${ucret}).`;
  }
  return `Bu teklifin ücreti ${ucret}. Tahsilat henüz başlamadı; şimdilik ücret alınmıyor.`;
}

function dayanakSatiri(v: TeklifUcretiOnizleme): string | null {
  if (v.kaynak === 'butce') {
    return v.tur === 'teklif_topla' && v.tutar !== null
      ? `Ücret, müşterinin bütçesine (${tl(v.tutar)}) göre hesaplandı.`
      : 'Ücret, müşterinin bütçe aralığına göre hesaplandı.';
  }
  if (v.kaynak === 'referans' && v.tutar !== null) {
    return `Bütçe paylaşılmadı; ücret bu kategorinin tipik iş tutarına (${tl(v.tutar)}) göre hesaplandı.`;
  }
  if (v.kaynak === 'taban') {
    return 'Bütçe paylaşılmadı; ücret en alt kademeden hesaplandı.';
  }
  return null;
}

function musteriSatiri(v: TeklifUcretiOnizleme): string | null {
  if (!v.musteri) return null;
  const yil = v.musteri.uyeTarihi?.slice(0, 4);
  const uyelik = yil && /^\d{4}$/.test(yil) ? `Müşteri ${yil} yılından beri üye` : 'Müşteri';
  const isler =
    v.musteri.tamamlananIs > 0
      ? `Kashe'de ${v.musteri.tamamlananIs} işi tamamlandı`
      : "Kashe'de henüz tamamlanan işi yok";
  return `${uyelik} · ${isler}`;
}

const KUTU = 'rounded-lg border px-4 py-3 text-sm leading-relaxed';
const ETIKET =
  'block text-[10px] font-mono uppercase tracking-[0.16em] text-ink-72 mb-1.5';

export function TeklifUcretiKutusu({ alici, sohbet, onKontenjan }: Props) {
  const [veri, setVeri] = useState<TeklifUcretiOnizleme | null>(null);
  const [yuklendi, setYuklendi] = useState(false);
  // Geri cagri etki bagimliligi olmasin: her cizimde yeni fonksiyon gelebilir.
  const bildir = useRef(onKontenjan);
  useEffect(() => {
    bildir.current = onKontenjan;
  }, [onKontenjan]);

  useEffect(() => {
    let iptal = false;
    teklifUcretiOnizlemesi({ alici: alici ?? null, sohbet: sohbet ?? null })
      .then((sonuc) => {
        if (iptal) return;
        setVeri(sonuc);
        setYuklendi(true);
        bildir.current?.(!!sonuc && sonuc.dolu && !sonuc.mevcut);
      })
      .catch(() => {
        if (!iptal) setYuklendi(true);
      });
    return () => {
      iptal = true;
    };
  }, [alici, sohbet]);

  if (!yuklendi) {
    return (
      <div className={`${KUTU} border-line bg-paper text-ink-72`} aria-live="polite">
        <span className={ETIKET}>Teklif ücreti</span>
        Hesaplanıyor…
      </div>
    );
  }
  if (!veri) return null;

  if (veri.mevcut) {
    return (
      <div className={`${KUTU} border-line bg-paper text-ink-72`}>
        <span className={ETIKET}>Teklif ücreti</span>
        Bu işe daha önce teklif verdin. Düzeltilmiş teklif için yeniden ücret
        hesaplanmaz.
        {veri.goruldu ? ' Müşteri önceki teklifini gördü.' : ''}
      </div>
    );
  }

  if (veri.dolu) {
    return (
      <div className={`${KUTU} border-danger/30 bg-danger-08 text-danger`} role="alert">
        <span className={`${ETIKET} text-danger`}>Teklif kontenjanı doldu</span>
        Bu talebe {veri.verilen ?? veri.ustSinir} teklif verildi ve talep yeni
        teklife kapandı.
      </div>
    );
  }

  const ucret = ucretSatiri(veri);
  const dayanak = dayanakSatiri(veri);
  const musteri = musteriSatiri(veri);
  return (
    <div className={`${KUTU} border-brand-ink/25 bg-brand-ink-08 text-ink`}>
      <span className={ETIKET}>Teklif ücreti</span>
      <p>{siraSatiri(veri)}</p>
      {ucret && <p className="mt-1 font-medium">{ucret}</p>}
      {dayanak && <p className="mt-1 text-xs text-ink-72">{dayanak}</p>}
      {musteri && (
        <p className="mt-2 pt-2 border-t border-brand-ink/15 text-xs text-ink-72">
          {musteri}
        </p>
      )}
    </div>
  );
}
