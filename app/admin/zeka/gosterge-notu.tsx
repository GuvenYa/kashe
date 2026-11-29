/**
 * GOSTERGE NOTU (Duzeltme 34-C, Fahri satir 54).
 *
 * Zeka sayfasindaki bloklarin altinda "ne olcer / nereden gelir / nasil
 * hesaplanir" aciklamasi. Fahri gostergelerin ne anlama geldigini ve neye
 * dayandigini sayfadan anlayamadi. Metinler hesabin KAYNAGINDAN yazildi
 * (goc dosyalarinin basliklari: faz9a olay zinciri, faz9b fiyat kiyaslari,
 * faz9c guven puani); hesap degisirse bu notlar da guncellenir.
 *
 * Durum tasimaz; sunucuda da istemcide de cizilebilir.
 */
const SATIR = 'flex flex-col sm:flex-row gap-0.5 sm:gap-3';
const ETIKET =
  'shrink-0 sm:w-28 font-mono text-[10px] uppercase tracking-[0.12em] text-ink-50 sm:pt-0.5';

export function GostergeNotu({
  olcer,
  kaynak,
  hesap,
}: {
  /** Ne olcer: gostergenin soyledigi sey, tek cumle. */
  olcer: string;
  /** Nereden gelir: hangi kayitlardan beslenir. */
  kaynak: string;
  /** Nasil hesaplanir: pencere, oran, esik. */
  hesap: string;
}) {
  return (
    <dl className="mb-5 rounded-lg border border-line bg-paper-2/60 px-3.5 py-3 text-xs leading-relaxed text-ink-72 space-y-1.5">
      <div className={SATIR}>
        <dt className={ETIKET}>Ne ölçer</dt>
        <dd className="min-w-0">{olcer}</dd>
      </div>
      <div className={SATIR}>
        <dt className={ETIKET}>Nereden gelir</dt>
        <dd className="min-w-0">{kaynak}</dd>
      </div>
      <div className={SATIR}>
        <dt className={ETIKET}>Nasıl hesaplanır</dt>
        <dd className="min-w-0">{hesap}</dd>
      </div>
    </dl>
  );
}
