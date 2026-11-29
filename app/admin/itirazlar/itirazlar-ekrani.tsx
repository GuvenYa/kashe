'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import { useRouter } from 'next/navigation';
import { createClient } from '@/app/lib/supabase-browser';
import {
  PanelBaslik,
  PanelKart,
  KpiKutu,
  KpiSatir,
  VeriTablosu,
  type VeriSatiri,
  type VeriSutunu,
} from '@/app/components/panel';
import {
  ITIRAZ_DURUMU,
  SAGLAYICI_TURU,
  skorMetni,
  type ItirazDurumu,
} from '@/app/lib/guven';
import { sayi } from '@/app/lib/zeka';
import { tarihMetni } from '@/app/lib/tarih';

/**
 * ITIRAZLAR EKRANI (Duzeltme 34-B).
 *
 * Kuyruk ve karar eskiden `/admin/zeka` icindeydi; kod oradan TASINDI, kural
 * degismedi: veri `trust_score_summary()` (en yeni 50 itiraz, acik olanlar
 * once), karar `trust_appeal_review(p_appeal, p_status, p_note)`. Kararin
 * kurallari DB'de (durum yalniz `reviewed` / `closed`, not en cok 2000
 * karakter); burada tekrar edilmez.
 *
 * SAYI UYDURULMAZ: ozet gelmediyse sayaclar "—" gorunur.
 */
type ItirazSayilari = { open: number; reviewed: number; closed: number };

type Itiraz = {
  id: string;
  provider_id: string;
  provider_name: string | null;
  provider_type: string | null;
  status: string;
  message: string;
  admin_note: string | null;
  created_at: string;
  reviewed_at: string | null;
  snapshot_score: number | string | null;
  current_score: number | string | null;
};

type Ozet = { appeals: ItirazSayilari; appeal_queue: Itiraz[] };

type Suzgec = ItirazDurumu | 'all';

const SUZGECLER: { anahtar: Suzgec; etiket: string }[] = [
  { anahtar: 'open', etiket: 'Açık' },
  { anahtar: 'reviewed', etiket: 'İncelendi' },
  { anahtar: 'closed', etiket: 'Kapatıldı' },
  { anahtar: 'all', etiket: 'Tümü' },
];

const SEKME_TABAN =
  'kashe-tap px-4 py-2 rounded-lg font-mono text-[11px] uppercase tracking-[0.1em] border transition';
const SEKME_AKTIF = 'bg-ink text-paper border-ink';
const SEKME_PASIF =
  'bg-transparent text-ink-72 border-line hover:border-ink';

const SUTUNLAR: VeriSutunu[] = [
  { anahtar: 'saglayici', baslik: 'Sağlayıcı', kartEtiketiGizle: true },
  { anahtar: 'puan', baslik: 'Puan', dar: true },
  { anahtar: 'itiraz', baslik: 'İtiraz' },
  { anahtar: 'islem', baslik: 'Karar' },
];

function puanSayisi(v: number | string | null): number | null {
  return v === null || v === undefined ? null : Number(v);
}

/** 42501 beklenen durum (yonetici degil); ham DB metni sizdirilmaz. */
function hataMetni(
  e: { code?: string | null; message?: string | null } | null
): string {
  if (e?.code === '42501') {
    return 'Bu sayfa yalnızca platform yöneticisine açık.';
  }
  return `Veriler yüklenemedi: ${e?.message ?? 'bilinmeyen hata'}`;
}

export function ItirazlarEkrani() {
  const router = useRouter();
  const [ozet, setOzet] = useState<Ozet | null>(null);
  const [yukleniyor, setYukleniyor] = useState(true);
  const [hata, setHata] = useState<string | null>(null);
  const [suzgec, setSuzgec] = useState<Suzgec>('open');
  /** Karar: islenen satir ve o satirin not kutusu. */
  const [islemde, setIslemde] = useState<string | null>(null);
  const [notlar, setNotlar] = useState<Record<string, string>>({});
  const [kararHatasi, setKararHatasi] = useState<string | null>(null);

  useEffect(() => {
    let iptal = false;
    const supabase = createClient();
    supabase.rpc('trust_score_summary').then(({ data, error }) => {
      if (iptal) return;
      if (error) setHata(hataMetni(error));
      else setOzet(data as unknown as Ozet);
      setYukleniyor(false);
    });
    return () => {
      iptal = true;
    };
  }, []);

  const karar = useCallback(
    async (itirazId: string, durum: 'reviewed' | 'closed') => {
      setIslemde(itirazId);
      setKararHatasi(null);
      const supabase = createClient();
      const not = (notlar[itirazId] ?? '').trim();
      const { error } = await supabase.rpc('trust_appeal_review', {
        p_appeal: itirazId,
        p_status: durum,
        p_note: not === '' ? null : not,
      });
      if (error) {
        setKararHatasi(hataMetni(error));
        setIslemde(null);
        return;
      }
      const { data, error: ozetHatasi } =
        await supabase.rpc('trust_score_summary');
      if (!ozetHatasi) setOzet(data as unknown as Ozet);
      setNotlar((o) => {
        const y = { ...o };
        delete y[itirazId];
        return y;
      });
      setIslemde(null);
      // Yan menudeki "acik itiraz" rozeti sunucuda sayilir; yenilensin.
      router.refresh();
    },
    [notlar, router]
  );

  const gorunen = useMemo(
    () =>
      (ozet?.appeal_queue ?? []).filter(
        (a) => suzgec === 'all' || a.status === suzgec
      ),
    [ozet, suzgec]
  );

  const satirlar: VeriSatiri[] = useMemo(
    () =>
      gorunen.map((a) => {
        const durum = ITIRAZ_DURUMU[a.status as ItirazDurumu] ?? null;
        const dokumPuani = puanSayisi(a.snapshot_score);
        const guncelPuan = puanSayisi(a.current_score);
        return {
          anahtar: a.id,
          hucreler: {
            saglayici: (
              <span className="block min-w-0">
                <span className="block text-ink truncate">
                  {a.provider_name ?? 'Adsız sağlayıcı'}
                </span>
                <span className="block text-[11px] text-ink-50">
                  {SAGLAYICI_TURU[a.provider_type ?? ''] ??
                    (a.provider_type ?? '')}
                  {durum ? ` · ${durum.etiket}` : ''} ·{' '}
                  {tarihMetni(a.created_at) ?? ''}
                </span>
                <a
                  href={`/p/${a.provider_id}`}
                  target="_blank"
                  rel="noopener noreferrer"
                  className="inline-block mt-1 font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink hover:underline"
                >
                  Profili aç ↗
                </a>
              </span>
            ),
            puan: (
              <span className="tabular-nums">
                {dokumPuani === null ? '—' : skorMetni(dokumPuani)}
                <span className="block text-[11px] text-ink-50">
                  güncel {guncelPuan === null ? '—' : skorMetni(guncelPuan)}
                </span>
              </span>
            ),
            itiraz: (
              <span className="block min-w-0">
                <span className="block text-sm text-ink whitespace-pre-wrap break-words">
                  {a.message}
                </span>
                {a.admin_note && (
                  <span className="block text-[11px] text-ink-50 mt-1 whitespace-pre-wrap break-words">
                    Kashe notu: {a.admin_note}
                  </span>
                )}
              </span>
            ),
            islem:
              a.status === 'closed' ? (
                <span className="text-[11px] text-ink-50">
                  {tarihMetni(a.reviewed_at) ?? 'Kapatıldı'}
                </span>
              ) : (
                <span className="block min-w-0">
                  <textarea
                    value={notlar[a.id] ?? ''}
                    onChange={(e) =>
                      setNotlar((o) => ({ ...o, [a.id]: e.target.value }))
                    }
                    rows={2}
                    maxLength={2000}
                    placeholder="Kashe notu (isteğe bağlı)"
                    aria-label="İtiraz notu"
                    className="w-full bg-card border border-line rounded-lg px-2 py-1.5 text-xs text-ink placeholder:text-ink-50 focus:outline-none focus:border-brand-ink"
                  />
                  <span className="flex items-center gap-2 mt-1.5">
                    <button
                      type="button"
                      onClick={() => karar(a.id, 'reviewed')}
                      disabled={islemde === a.id}
                      className="kashe-tap px-2.5 py-1 bg-brand-ink text-paper rounded-lg font-display font-semibold text-[11px] hover:bg-brand-ink-deep transition-colors disabled:opacity-50"
                    >
                      İncelendi
                    </button>
                    <button
                      type="button"
                      onClick={() => karar(a.id, 'closed')}
                      disabled={islemde === a.id}
                      className="kashe-tap px-2.5 py-1 border border-line text-ink rounded-lg font-display font-semibold text-[11px] hover:border-brand-ink transition-colors disabled:opacity-50"
                    >
                      Kapat
                    </button>
                  </span>
                </span>
              ),
          },
        };
      }),
    [gorunen, notlar, islemde, karar]
  );

  const sayilar = ozet?.appeals ?? null;
  const listedeki = ozet?.appeal_queue.length ?? 0;
  const toplam = sayilar
    ? sayilar.open + sayilar.reviewed + sayilar.closed
    : 0;

  return (
    <>
      <PanelBaslik
        eyebrow="Admin · Güven puanı"
        altNot="Sağlayıcıların güven puanı dökümüne yaptığı itirazlar. Yazdığın not sağlayıcının panelinde “Kashe notu” olarak görünür."
      >
        Sağlayıcı{' '}
        <em className="not-italic font-medium text-brand-accent">itirazları</em>
      </PanelBaslik>

      {hata ? (
        <PanelKart baslik="İtirazlar">
          <p className="text-sm text-ink-72">{hata}</p>
        </PanelKart>
      ) : yukleniyor ? (
        <div className="h-56 bg-card border border-line rounded-xl animate-pulse" />
      ) : (
        <div className="space-y-6">
          <KpiSatir>
            <KpiKutu
              etiket="Açık itiraz"
              deger={sayilar ? sayi(sayilar.open) : '—'}
              altNot="Karar bekliyor"
              vurgu={(sayilar?.open ?? 0) > 0 ? 'accent' : 'none'}
            />
            <KpiKutu
              etiket="İncelendi"
              deger={sayilar ? sayi(sayilar.reviewed) : '—'}
              altNot="Not yazıldı, kapatılabilir"
            />
            <KpiKutu
              etiket="Kapatıldı"
              deger={sayilar ? sayi(sayilar.closed) : '—'}
              altNot="Dosya kapandı"
            />
          </KpiSatir>

          <PanelKart baslik="İtiraz kuyruğu">
            <div className="flex gap-2 mb-4 flex-wrap">
              {SUZGECLER.map((s) => (
                <button
                  key={s.anahtar}
                  type="button"
                  onClick={() => setSuzgec(s.anahtar)}
                  aria-pressed={suzgec === s.anahtar}
                  className={
                    suzgec === s.anahtar
                      ? `${SEKME_TABAN} ${SEKME_AKTIF}`
                      : `${SEKME_TABAN} ${SEKME_PASIF}`
                  }
                >
                  {s.etiket}
                </button>
              ))}
            </div>

            {kararHatasi && (
              <p className="text-sm text-danger mb-3">{kararHatasi}</p>
            )}
            <VeriTablosu
              sutunlar={SUTUNLAR}
              satirlar={satirlar}
              bosMetin={
                suzgec === 'open' ? 'Açık itiraz yok.' : 'Bu durumda itiraz yok.'
              }
            />

            <p className="mt-4 text-xs text-ink-50 leading-relaxed">
              “İncelendi” itirazı değerlendirilmiş olarak işaretler; notu
              sonradan güncelleyebilir ya da dosyayı kapatabilirsin. “Kapat”
              dosyayı kapatır, sonrasında değişmez. Puan sütununda üstteki
              sayı itirazın yapıldığı dökümün, alttaki sağlayıcının güncel
              puanıdır.
              {toplam > listedeki &&
                ` Listede en yeni ${sayi(listedeki)} itiraz var (toplam ${sayi(toplam)}; açık olanlar önce).`}
            </p>
          </PanelKart>
        </div>
      )}
    </>
  );
}
