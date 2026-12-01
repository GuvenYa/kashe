import Link from 'next/link';
import { TekrarOnayaGonder } from './tekrar-onaya-gonder';

/**
 * ONAY DURUMU BANDI (bulgu 185, 187).
 *
 * Profili henuz onaylanmamis saglayiciya durumunu soyler: "onay bekliyor",
 * "revizyon istendi" (yonetici notu ve "Tekrar onaya gonder" dugmesiyle) ya da
 * "reddedildi". Onayli profilde hicbir sey cizmez.
 *
 * Iki yerde kullanilir, ikisinde de sayfanin EN USTUNDE:
 *   1. `/profil` - eskiden "Pazar araligi" ve "Guven dokumu" kartlarinin
 *      altindaydi; ilk ekranda gorunmuyordu (bulgu 187).
 *   2. `/ajans` - ajans hesabi `/profil`den panele yonlendigi icin bandi hic
 *      gormuyordu (bulgu 185).
 *
 * Metinler ve dugme eskisiyle AYNI; yalniz yer ve kullanim degisti.
 * 'use client' YOKTUR; dugme kendi istemci bileseninde.
 */
export function OnayDurumuBandi({
  durum,
  not,
  onizlemeHref,
}: {
  /** `profiles.approval_status` */
  durum: string | null | undefined;
  /** Yoneticinin notu (`approval_note`; yalniz hesap sahibi okur). */
  not: string | null | undefined;
  /** Kendi profilinin onizlemesi; onizleme yoksa null. */
  onizlemeHref: string | null;
}) {
  if (durum === 'pending') {
    return (
      <div className="bg-card border border-line rounded-lg p-5 flex items-start gap-3">
        <span className="mt-0.5 w-2.5 h-2.5 rounded-full bg-brand-ink shrink-0 animate-pulse" />
        <div>
          <p className="font-display text-base text-ink">
            Profilin onay bekliyor
          </p>
          <p className="text-sm text-ink-72 mt-1">
            Ekibimiz profilini inceliyor. Onaylandığında otomatik olarak
            yayına alınacak. Bu sırada bilgilerini düzenlemeye devam
            edebilirsin.
          </p>
          {onizlemeHref && (
            <Link
              href={onizlemeHref}
              className="kashe-tap inline-block mt-2 text-sm font-display font-semibold text-brand-ink hover:underline"
            >
              İncelenen profili önizle →
            </Link>
          )}
        </div>
      </div>
    );
  }

  if (durum === 'revision') {
    return (
      <div className="bg-danger-08 border border-danger/30 rounded-lg p-5">
        <p className="font-display text-base text-ink mb-1">Revizyon istendi</p>
        <p className="text-sm text-ink-72">
          Profilin yayına alınabilmesi için bazı düzenlemeler gerekiyor:
        </p>
        {not && (
          <p className="text-sm text-ink mt-2 p-3 bg-card border border-line rounded">
            {not}
          </p>
        )}
        {/* Duzeltme 34-E (Fahri satir 51): acik "onaya gonder" dugmesi +
            onizleme. Duzenle formunu kaydetmek de ayni isi yapar. */}
        <p className="text-sm text-ink-72 mt-3">
          Düzenlemeleri bitirince “Tekrar onaya gönder”e bas; profilin
          yeniden incelenir. Profil bilgilerini (Düzenle) kaydettiğinde
          de kendiliğinden gönderilir.
        </p>
        <div className="mt-4 flex items-start gap-x-5 gap-y-3 flex-wrap">
          <TekrarOnayaGonder />
          {onizlemeHref && (
            <Link
              href={onizlemeHref}
              className="kashe-tap mt-2.5 text-sm font-display font-semibold text-brand-ink hover:underline"
            >
              Profilimi önizle →
            </Link>
          )}
        </div>
      </div>
    );
  }

  if (durum === 'rejected') {
    return (
      <div className="bg-danger-08 border border-danger/30 rounded-lg p-5">
        <p className="font-display text-base text-ink mb-1">Profil reddedildi</p>
        {not && (
          <p className="text-sm text-ink mt-2 p-3 bg-card border border-line rounded">
            {not}
          </p>
        )}
        <p className="text-sm text-ink-72 mt-3">
          Sorularınız için destek ekibiyle iletişime geçebilirsin.
        </p>
      </div>
    );
  }

  return null;
}
