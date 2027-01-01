'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import {
  gunAyYil,
  ucretsizSonGun,
  type TeklifUcretiAyari,
} from '@/app/lib/teklif-ucreti-ozeti';
import { teklifUcretiAyarKaydet } from './actions';

/**
 * Teklif ucreti ayarlari. Kaydetme `teklif_ucreti_ayar_guncelle` RPC'sine
 * gider; yetki, aralik denetimi ve denetim kaydi veritabanindadir.
 *
 * Ucretsiz donem "son gun" olarak girilir; veritabani bitis anini (ertesi gun
 * 00:00, Istanbul) tutar. Alan bossa bitis tarihi yoktur: ucretsiz donem surer.
 */
const ALAN = 'rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink';
const ETIKET = 'flex min-w-0 flex-col gap-1 text-xs text-ink-72';

export function AyarFormu({ ayar }: { ayar: TeklifUcretiAyari }) {
  const router = useRouter();
  const [sonGun, setSonGun] = useState(ucretsizSonGun(ayar.free_until));
  const [ustSinir, setUstSinir] = useState(String(ayar.max_offers));
  const [genisUstSinir, setGenisUstSinir] = useState(String(ayar.max_offers_wide));
  const [genisEsik, setGenisEsik] = useState(String(ayar.wide_recipient_threshold));
  const [ucretsizTeklif, setUcretsizTeklif] = useState(String(ayar.welcome_free_offers));
  const [artis, setArtis] = useState(
    String(Math.round(Number(ayar.step_pct) * 10000) / 100).replace('.', ',')
  );
  const [hata, setHata] = useState<string | null>(null);
  const [kaydedildi, setKaydedildi] = useState(false);
  const [bekliyor, baslat] = useTransition();

  function kaydet(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setHata(null);
    setKaydedildi(false);
    baslat(async () => {
      const sonuc = await teklifUcretiAyarKaydet({
        sonGun,
        ustSinir,
        genisUstSinir,
        genisEsik,
        ucretsizTeklif,
        artisYuzdesi: artis,
      });
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      setKaydedildi(true);
      router.refresh();
    });
  }

  return (
    <form onSubmit={kaydet} className="space-y-4">
      <div className="grid gap-3 sm:grid-cols-2">
        <label className={ETIKET}>
          Ücretsiz dönemin son günü
          <input
            type="date"
            value={sonGun}
            onChange={(e) => setSonGun(e.target.value)}
            className={ALAN}
          />
          <span>
            Dönem bu günün sonunda biter. Boş bırakılırsa bitiş tarihi kaldırılır
            ve ücretsiz dönem sürer.
            {ayar.free_until ? '' : ' Şu an kayıtlı bitiş tarihi yok.'}
          </span>
        </label>
        <label className={ETIKET}>
          Sıra artışı (%)
          <input
            type="text"
            inputMode="decimal"
            value={artis}
            onChange={(e) => setArtis(e.target.value)}
            className={ALAN}
            required
          />
          <span>Her sonraki teklif, ilk teklif ücretinin bu kadarı pahalıdır.</span>
        </label>
        <label className={ETIKET}>
          Talep başına en çok teklif
          <input
            type="number"
            min={1}
            max={50}
            value={ustSinir}
            onChange={(e) => setUstSinir(e.target.value)}
            className={ALAN}
            required
          />
        </label>
        <label className={ETIKET}>
          Geniş talepte en çok teklif
          <input
            type="number"
            min={1}
            max={50}
            value={genisUstSinir}
            onChange={(e) => setGenisUstSinir(e.target.value)}
            className={ALAN}
            required
          />
        </label>
        <label className={ETIKET}>
          Geniş talep eşiği (alıcı sayısı)
          <input
            type="number"
            min={1}
            max={50}
            value={genisEsik}
            onChange={(e) => setGenisEsik(e.target.value)}
            className={ALAN}
            required
          />
          <span>Bu sayıdan çok sağlayıcıya giden talep geniş sayılır.</span>
        </label>
        <label className={ETIKET}>
          Yeni sağlayıcının ücretsiz teklif sayısı
          <input
            type="number"
            min={0}
            max={100}
            value={ucretsizTeklif}
            onChange={(e) => setUcretsizTeklif(e.target.value)}
            className={ALAN}
            required
          />
          <span>Ücretsiz dönem bittikten sonra onaylanan sağlayıcılar için.</span>
        </label>
      </div>

      {hata && (
        <p role="alert" className="text-sm text-brand-accent">
          {hata}
        </p>
      )}
      {kaydedildi && !hata && (
        <p role="status" className="text-sm text-moss">
          Ayarlar kaydedildi.
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <button
          type="submit"
          disabled={bekliyor}
          className="kashe-tap rounded-lg bg-brand-ink px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
        >
          {bekliyor ? 'Kaydediliyor…' : 'Ayarları kaydet'}
        </button>
        {ayar.updated_at && (
          <span className="text-xs text-ink-72">
            Son değişiklik: {gunAyYil(ayar.updated_at)}
          </span>
        )}
      </div>
    </form>
  );
}
