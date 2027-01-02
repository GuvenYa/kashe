'use client';

import { useState, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import { tlMetni } from '@/app/lib/teklif-ucreti-ozeti';
import { tahsilatAyarKaydet } from './actions';

/**
 * Tahsilat anahtari ve en az yukleme tutari (`offer_fee_settings`).
 *
 * ANAHTAR ACILINCA: ucretsiz donem bittikten sonra verilen her teklifin ucreti
 * saglayicinin bakiyesinden ayrilir; bakiyesi yetmeyen saglayici teklif
 * VEREMEZ. Bu yuzden acmak icin ayri bir onay kutusu istenir. Kapatmak her
 * zaman serbesttir: yeni tekliflerde ayirma durur, ayrilmis ucretler olagan
 * akisla kesilir ya da serbest kalir.
 *
 * Yetki, aralik denetimi ve denetim kaydi veritabanindadir.
 */
const ALAN = 'rounded-lg border border-line bg-card px-3 py-2 text-sm text-ink';

export function TahsilatFormu({
  acik,
  enAzYukleme,
  ucretsizDonem,
}: {
  acik: boolean;
  enAzYukleme: number;
  /** Ucretsiz donem suruyor (bitis tarihi yok ya da gelmedi). */
  ucretsizDonem: boolean;
}) {
  const router = useRouter();
  const [yeniAcik, setYeniAcik] = useState(acik);
  const [enAz, setEnAz] = useState(
    new Intl.NumberFormat('tr-TR', { useGrouping: false }).format(enAzYukleme)
  );
  const [onay, setOnay] = useState(false);
  const [hata, setHata] = useState<string | null>(null);
  const [mesaj, setMesaj] = useState<string | null>(null);
  const [bekliyor, baslat] = useTransition();

  const aciliyor = yeniAcik && !acik;

  function kaydet(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    setHata(null);
    setMesaj(null);
    if (aciliyor && !onay) {
      setHata('Tahsilatı açmak için aşağıdaki kutuyu işaretle.');
      return;
    }
    baslat(async () => {
      const sonuc = await tahsilatAyarKaydet({ acik: yeniAcik, enAzYukleme: enAz });
      if (!sonuc.success) {
        setHata(sonuc.error);
        return;
      }
      setMesaj(sonuc.mesaj);
      setOnay(false);
      router.refresh();
    });
  }

  return (
    <form onSubmit={kaydet} className="space-y-4">
      <p className="text-sm text-ink-72">
        {acik
          ? 'Tahsilat açık.'
          : 'Tahsilat kapalı: hiçbir teklif bakiye istemiyor, ücret ayrılmıyor.'}{' '}
        {ucretsizDonem
          ? 'Ücretsiz dönem sürüyor; anahtar açık olsa da dönem bitene kadar ücret ayrılmaz.'
          : 'Ücretsiz dönem bitti; anahtar açıkken verilen tekliflerin ücreti hemen ayrılır.'}
      </p>

      <div className="flex flex-wrap items-end gap-4">
        <label className="flex items-center gap-2 text-sm text-ink">
          <input
            type="checkbox"
            checked={yeniAcik}
            onChange={(e) => {
              setYeniAcik(e.target.checked);
              setOnay(false);
            }}
          />
          Tahsilat açık
        </label>
        <label className="flex min-w-0 flex-col gap-1 text-xs text-ink-72">
          En az yükleme (TL)
          <input
            type="text"
            inputMode="decimal"
            value={enAz}
            onChange={(e) => setEnAz(e.target.value)}
            className={ALAN}
            required
          />
          <span>Şu an {tlMetni(enAzYukleme)}. Hediye kredisinde aranmaz.</span>
        </label>
      </div>

      {aciliyor && (
        <div className="rounded-lg border border-danger/30 bg-danger-08 px-4 py-3 text-sm text-danger">
          <p className="font-medium">Tahsilatı açmadan önce</p>
          <ul className="mt-1 list-disc space-y-1 pl-5">
            <li>
              Ücretsiz dönem bittiğinde bakiyesi yetmeyen sağlayıcı teklif veremez.
              Sağlayıcıların bakiye yükleyebildiği bir yol hazır olmalı.
            </li>
            <li>Kullanım koşullarındaki teklif ücreti maddesi ve fatura akışı hazır olmalı.</li>
            <li>Sağlayıcılara başlangıç tarihi önceden duyurulmuş olmalı.</li>
          </ul>
          <label className="mt-3 flex items-start gap-2 text-ink">
            <input
              type="checkbox"
              checked={onay}
              onChange={(e) => setOnay(e.target.checked)}
              className="mt-1"
            />
            <span>Bunları doğruladım; tahsilatı açmak istiyorum.</span>
          </label>
        </div>
      )}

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

      <button
        type="submit"
        disabled={bekliyor}
        className="kashe-tap rounded-lg bg-brand-ink px-4 py-2 text-sm font-medium text-white disabled:opacity-60"
      >
        {bekliyor ? 'Kaydediliyor…' : 'Kaydet'}
      </button>
    </form>
  );
}
