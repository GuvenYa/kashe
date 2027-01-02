'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { tutarOku } from '@/app/lib/bakiye';
import { tlMetni } from '@/app/lib/teklif-ucreti-ozeti';
import { bakiyeCek, bakiyeDuzelt, bakiyeYukle } from './actions';

/**
 * Yonetici bakiye islemleri: yukleme, geri odeme, duzeltme.
 *
 * IKI ADIM: form once islemin ozetini gosterir ("1.250 TL odenmis bakiye
 * yuklenecek"), ikinci dugme kaydeder. Gerekce: defter satiri degistirilemez;
 * yanlis yazilan tutar ancak ters kayitla duzeltilir. Tutar `tutarOku` ile
 * okunur (ondalik virgul; "1250.50" reddedilir) ve ozet ayni okumadan uretilir.
 *
 * Yetki, bakiye denetimi ve denetim kaydi veritabanindadir (`actions.ts`).
 */
const ALAN = 'rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink';
const ETIKET = 'flex min-w-0 flex-1 basis-40 flex-col gap-1 text-xs text-ink-72';
const BIRINCIL =
  'kashe-tap rounded-lg bg-brand-ink px-4 py-2 text-sm font-medium text-white disabled:opacity-60';
const IKINCIL =
  'kashe-tap rounded-lg border border-line px-4 py-2 text-sm text-ink hover:border-brand-ink/40 disabled:opacity-60';

type Islem = 'yukle' | 'cek' | 'duzelt';

type Sonuc = { success: true; mesaj: string } | { success: false; error: string };

function isaretliMetin(n: number): string {
  return `${n >= 0 ? '+' : '−'}${tlMetni(Math.abs(n))}`;
}

export function BakiyeIslemleri({
  saglayici,
  cekilebilir,
  enAzYukleme,
}: {
  saglayici: string;
  /** Geri odenebilecek tutar (odenmis bakiyenin ayrilmamis kismi). */
  cekilebilir: number;
  enAzYukleme: number;
}) {
  const router = useRouter();
  const [islem, setIslem] = useState<Islem>('yukle');
  const [tutar, setTutar] = useState('');
  const [hediyeMi, setHediyeMi] = useState(false);
  const [odenmis, setOdenmis] = useState('');
  const [hediye, setHediye] = useState('');
  const [referans, setReferans] = useState('');
  const [not, setNot] = useState('');
  const [onay, setOnay] = useState<string | null>(null);
  const [hata, setHata] = useState<string | null>(null);
  const [mesaj, setMesaj] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

  function sifirla(yeni: Islem) {
    setIslem(yeni);
    setTutar('');
    setHediyeMi(false);
    setOdenmis('');
    setHediye('');
    setReferans('');
    setNot('');
    setOnay(null);
    setHata(null);
  }

  /** Islemin ozeti; girdi gecersizse hata yazar ve null doner. */
  function ozet(): string | null {
    if (islem === 'duzelt') {
      const o = odenmis.trim() ? tutarOku(odenmis, true) : 0;
      const h = hediye.trim() ? tutarOku(hediye, true) : 0;
      if (o === null || h === null) {
        setHata('Tutarları 50, -50 ya da 12,50 biçiminde yaz.');
        return null;
      }
      if (o === 0 && h === 0) {
        setHata('En az bir tutar sıfırdan farklı olmalı.');
        return null;
      }
      return `Düzeltme: ödenmiş bakiye ${isaretliMetin(o)}, hediye kredisi ${isaretliMetin(h)}.`;
    }
    const t = tutarOku(tutar);
    if (t === null || t <= 0) {
      setHata('Tutarı 1.250 ya da 1.250,50 biçiminde yaz.');
      return null;
    }
    if (islem === 'cek') {
      return `${tlMetni(t)} geri ödeme kaydedilecek (ödenmiş bakiyeden düşer).`;
    }
    return `${tlMetni(t)} ${hediyeMi ? 'hediye kredisi' : 'ödenmiş bakiye'} yüklenecek.`;
  }

  function devam(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setHata(null);
    setMesaj(null);
    const metin = ozet();
    if (metin) setOnay(metin);
  }

  function kaydet() {
    setHata(null);
    baslat(async () => {
      let sonuc: Sonuc;
      if (islem === 'yukle') {
        sonuc = await bakiyeYukle({ saglayici, tutar, hediye: hediyeMi, referans, not });
      } else if (islem === 'cek') {
        sonuc = await bakiyeCek({ saglayici, tutar, referans, not });
      } else {
        sonuc = await bakiyeDuzelt({ saglayici, odenmis, hediye, not });
      }
      setOnay(null);
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      setMesaj(sonuc.mesaj);
      setTutar('');
      setOdenmis('');
      setHediye('');
      setReferans('');
      setNot('');
      router.refresh();
    });
  }

  const sekme = (ad: Islem, etiket: string) => (
    <button
      type="button"
      onClick={() => sifirla(ad)}
      disabled={bekliyor}
      aria-pressed={islem === ad}
      className={
        islem === ad
          ? 'kashe-tap rounded-lg border border-brand-ink bg-brand-ink/10 px-3 py-1.5 text-xs font-medium text-brand-ink'
          : 'kashe-tap rounded-lg border border-line px-3 py-1.5 text-xs text-ink-72 hover:border-brand-ink/40'
      }
    >
      {etiket}
    </button>
  );

  return (
    <div className="space-y-4">
      <div className="flex flex-wrap gap-2">
        {sekme('yukle', 'Bakiye yükle')}
        {sekme('cek', 'Geri ödeme')}
        {sekme('duzelt', 'Düzeltme')}
      </div>

      <form onSubmit={devam} className="space-y-3">
        {islem === 'yukle' && (
          <>
            <div className="flex flex-wrap items-end gap-3">
              <label className={ETIKET}>
                Tutar (TL)
                <input
                  type="text"
                  inputMode="decimal"
                  value={tutar}
                  onChange={(e) => {
                    setTutar(e.target.value);
                    setOnay(null);
                  }}
                  placeholder="Örn: 1.250"
                  className={ALAN}
                  required
                />
              </label>
              <label className={ETIKET}>
                Tür
                <select
                  value={hediyeMi ? 'hediye' : 'odenmis'}
                  onChange={(e) => {
                    setHediyeMi(e.target.value === 'hediye');
                    setOnay(null);
                  }}
                  className={ALAN}
                >
                  <option value="odenmis">Ödenmiş bakiye (tahsil edildi)</option>
                  <option value="hediye">Hediye kredisi (tahsilat yok)</option>
                </select>
              </label>
              <label className={ETIKET}>
                Referans (dekont no; isteğe bağlı)
                <input
                  type="text"
                  value={referans}
                  onChange={(e) => setReferans(e.target.value)}
                  maxLength={120}
                  className={ALAN}
                />
              </label>
            </div>
            <p className="text-xs text-ink-72">
              Ödenmiş bakiye, sağlayıcıdan gerçekten tahsil edilen tutardır ve
              geri ödenebilir; en az {tlMetni(enAzYukleme)}. Aynı referans ikinci
              kez yazılamaz. Hediye kredisi geri ödenmez ve açıklama ister.
            </p>
          </>
        )}

        {islem === 'cek' && (
          <>
            <div className="flex flex-wrap items-end gap-3">
              <label className={ETIKET}>
                Tutar (TL)
                <input
                  type="text"
                  inputMode="decimal"
                  value={tutar}
                  onChange={(e) => {
                    setTutar(e.target.value);
                    setOnay(null);
                  }}
                  className={ALAN}
                  required
                />
              </label>
              <label className={ETIKET}>
                Referans (isteğe bağlı)
                <input
                  type="text"
                  value={referans}
                  onChange={(e) => setReferans(e.target.value)}
                  maxLength={120}
                  className={ALAN}
                />
              </label>
            </div>
            <p className="text-xs text-ink-72">
              Çekilebilir tutar {tlMetni(cekilebilir)}: ödenmiş bakiyenin bekleyen
              tekliflere ayrılmamış kısmı. Ödemenin kendisi platform dışında
              yapılır; bu işlem yalnız kaydını düşer.
            </p>
          </>
        )}

        {islem === 'duzelt' && (
          <>
            <div className="flex flex-wrap items-end gap-3">
              <label className={ETIKET}>
                Ödenmiş bakiye (+ / −)
                <input
                  type="text"
                  inputMode="text"
                  value={odenmis}
                  onChange={(e) => {
                    setOdenmis(e.target.value);
                    setOnay(null);
                  }}
                  placeholder="Örn: -250"
                  className={ALAN}
                />
              </label>
              <label className={ETIKET}>
                Hediye kredisi (+ / −)
                <input
                  type="text"
                  inputMode="text"
                  value={hediye}
                  onChange={(e) => {
                    setHediye(e.target.value);
                    setOnay(null);
                  }}
                  placeholder="Örn: 100"
                  className={ALAN}
                />
              </label>
            </div>
            <p className="text-xs text-ink-72">
              Yanlış yazılmış bir kaydı ters kayıtla düzeltmek içindir. Bakiye,
              bekleyen tekliflere ayrılmış tutarın altına indirilemez.
            </p>
          </>
        )}

        <label className="flex flex-col gap-1 text-xs text-ink-72">
          Açıklama
          {islem === 'yukle' && !hediyeMi ? ' (isteğe bağlı)' : ' (zorunlu)'}
          <input
            type="text"
            value={not}
            onChange={(e) => setNot(e.target.value)}
            maxLength={500}
            className={ALAN}
            required={!(islem === 'yukle' && !hediyeMi)}
          />
          <span>Sağlayıcı bu açıklamayı bakiye sayfasında görür.</span>
        </label>

        {onay ? (
          <div className="rounded-lg border border-brand-ink/25 bg-brand-ink-08 px-4 py-3 text-sm text-ink">
            <p className="font-medium">{onay}</p>
            <p className="mt-1 text-xs text-ink-72">
              Kayıt geri alınamaz; yanlışsa ancak düzeltme kaydıyla giderilir.
            </p>
            <div className="mt-3 flex flex-wrap gap-2">
              <button type="button" onClick={kaydet} disabled={bekliyor} className={BIRINCIL}>
                {bekliyor ? 'Kaydediliyor…' : 'Onayla ve kaydet'}
              </button>
              <button
                type="button"
                onClick={() => setOnay(null)}
                disabled={bekliyor}
                className={IKINCIL}
              >
                Vazgeç
              </button>
            </div>
          </div>
        ) : (
          <button type="submit" disabled={bekliyor} className={BIRINCIL}>
            Devam
          </button>
        )}
      </form>

      {hata && (
        <p role="alert" className="text-sm text-brand-accent">
          {hata}
        </p>
      )}
      {mesaj && !hata && (
        <p role="status" className="text-sm text-moss">
          {mesaj}
        </p>
      )}
    </div>
  );
}
