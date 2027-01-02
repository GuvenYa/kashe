'use client';

import { useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { teklifUcretiOnizlemesi } from '@/app/lib/teklif-ucreti-actions';
import type { TeklifUcretiOnizleme } from '@/app/lib/teklif-ucreti';

/**
 * TEKLIF UCRETI KUTUSU - teklif ver pencerelerinde (Teklif Topla yaniti ve
 * sohbet ici teklif). Saglayici teklifi yazmadan ONCE gorur: kacinci teklif,
 * ucret ne (Asama A'da "olacakti"), kontenjan, musteri hakkinda iki bilgi.
 * Tahsilat aciksa (Asama B) ucretin bakiyeden ayrilacagini ve bakiyenin yetip
 * yetmedigini de soyler.
 *
 * Veri tek RPC'den gelir (`teklif_ucreti_onizle`); burada hesap yapilmaz.
 * Onizleme alinamazsa kutu HIC cizilmez ve teklif akisi etkilenmez.
 */

type Props = {
  /** Teklif Topla alici satiri (`quote_request_recipients.id`). */
  alici?: string;
  /** Sohbet ici teklif. `alici` ile birlikte verilmez. */
  sohbet?: string;
  /** Kontenjan doluysa ya da bakiye yetmiyorsa ust bilesen gonder dugmesini kapatir. */
  onEngel?: (engelli: boolean) => void;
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

/** Tahsilat acik ve bakiye bu teklifin ucretine yetmiyor. */
function bakiyeYetersiz(v: TeklifUcretiOnizleme): boolean {
  return v.tahsilat && !!v.bakiye && !v.bakiye.yeterli;
}

/** Teklif gonderilemez: kontenjan dolu (yeni teklifte) ya da bakiye yetersiz. */
function engelli(v: TeklifUcretiOnizleme): boolean {
  return (v.dolu && !v.mevcut) || bakiyeYetersiz(v);
}

function bakiyeSatiri(v: TeklifUcretiOnizleme): string | null {
  if (!v.tahsilat || !v.bakiye) return null;
  if (v.bakiye.kullanilabilir === null) {
    // Ekip uyesi: hesabin bakiyesi gosterilmez.
    return v.bakiye.yeterli ? null : 'Hesabın bakiyesi bu teklifin ücretine yetmiyor.';
  }
  const bakiye = tl(v.bakiye.kullanilabilir);
  return v.bakiye.yeterli
    ? `Kullanılabilir bakiyen: ${bakiye}.`
    : `Kullanılabilir bakiyen ${bakiye}; bu teklifin ücretine yetmiyor. Teklif verebilmek için bakiye yüklemen gerekiyor.`;
}

function ucretSatiri(v: TeklifUcretiOnizleme): string | null {
  if (v.ucret === null) return null;
  const ucret = tl(v.ucret);
  if (v.tahsilat) {
    return (
      `Bu teklifin ücreti ${ucret}. Teklifi gönderdiğinde bu tutar bakiyenden ayrılır; ` +
      'müşteri teklifini gördüğünde kesilir. Müşteri görmeden teklifin süresi dolarsa ' +
      'ya da teklifi geri çekersen tutar bakiyene döner.'
    );
  }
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

export function TeklifUcretiKutusu({ alici, sohbet, onEngel }: Props) {
  const [veri, setVeri] = useState<TeklifUcretiOnizleme | null>(null);
  const [yuklendi, setYuklendi] = useState(false);
  // Geri cagri etki bagimliligi olmasin: her cizimde yeni fonksiyon gelebilir.
  const bildir = useRef(onEngel);
  useEffect(() => {
    bildir.current = onEngel;
  }, [onEngel]);

  useEffect(() => {
    let iptal = false;
    teklifUcretiOnizlemesi({ alici: alici ?? null, sohbet: sohbet ?? null })
      .then((sonuc) => {
        if (iptal) return;
        setVeri(sonuc);
        setYuklendi(true);
        bildir.current?.(!!sonuc && engelli(sonuc));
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

  const yetersiz = bakiyeYetersiz(veri);
  const bakiye = bakiyeSatiri(veri);
  // Bakiye sayfasi yeni sekmede acilir: teklif formu kaybolmasin. Ekip uyesine
  // (bakiye tutarini gormeyen) gosterilmez.
  const bakiyeBaglantisi =
    veri.tahsilat && veri.bakiye && veri.bakiye.kullanilabilir !== null ? (
      <>
        {' '}
        <Link href="/bakiye" target="_blank" rel="noopener noreferrer" className="underline">
          Bakiye sayfası
        </Link>
      </>
    ) : null;

  if (veri.mevcut) {
    // Asama B: onceki teklif gorulmeden sona erdiyse ucret serbest kalmistir;
    // yeni teklif ucreti yeniden ayirir.
    if (veri.tahsilat && veri.ucret !== null) {
      return (
        <div
          className={
            yetersiz
              ? `${KUTU} border-danger/30 bg-danger-08 text-danger`
              : `${KUTU} border-brand-ink/25 bg-brand-ink-08 text-ink`
          }
          role={yetersiz ? 'alert' : undefined}
        >
          <span className={yetersiz ? `${ETIKET} text-danger` : ETIKET}>Teklif ücreti</span>
          <p>
            Bu işteki önceki teklifin müşteri görmeden sona erdi ve ücreti bakiyene
            döndü. Yeni teklifi gönderdiğinde ücret ({tl(veri.ucret)}) yeniden ayrılır.
          </p>
          {bakiye && (
            <p className="mt-1 font-medium">
              {bakiye}
              {bakiyeBaglantisi}
            </p>
          )}
        </div>
      );
    }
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
      {bakiye && (
        <p
          className={yetersiz ? 'mt-1 font-medium text-danger' : 'mt-1 text-xs text-ink-72'}
          role={yetersiz ? 'alert' : undefined}
        >
          {bakiye}
          {bakiyeBaglantisi}
        </p>
      )}
      {dayanak && <p className="mt-1 text-xs text-ink-72">{dayanak}</p>}
      {musteri && (
        <p className="mt-2 pt-2 border-t border-brand-ink/15 text-xs text-ink-72">
          {musteri}
        </p>
      )}
    </div>
  );
}
