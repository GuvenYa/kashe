import { GostergeNotu } from './zeka/gosterge-notu';

/**
 * DONUSUM OZETI (Duzeltme 31 / 34-D, Fahri satir 48).
 *
 * Yonetici dashboard'inda uc oran: 24 saatte teklif alan talep, teklif alan
 * talebin anlasmaya donusumu, talebin anlasmaya donusumu. Sayilar
 * `admin_conversion_summary` RPC'sinden gelir (yonetici sohbetleri ve
 * teklifleri RLS geregi dogrudan okuyamaz). Burada yalniz bolme ve bicim var.
 *
 * SAYI UYDURULMAZ: veri yoksa ya da payda sifirsa "—" gorunur.
 */
export type DonusumOzeti = {
  window_days: number;
  requests: number;
  base_24h: number;
  quoted_24h: number;
  quoted: number;
  deals: number;
  by_channel?: Record<string, { requests?: number } | undefined>;
};

/** RPC ciktisini dogrular; bicim beklenen gibi degilse null. */
export function donusumOzetiOku(ham: unknown): DonusumOzeti | null {
  if (!ham || typeof ham !== 'object') return null;
  const h = ham as Record<string, unknown>;
  const alanlar = ['window_days', 'requests', 'base_24h', 'quoted_24h', 'quoted', 'deals'];
  const sayilar: Record<string, number> = {};
  for (const a of alanlar) {
    const n = Number(h[a]);
    if (!Number.isFinite(n)) return null;
    sayilar[a] = n;
  }
  return {
    window_days: sayilar.window_days,
    requests: sayilar.requests,
    base_24h: sayilar.base_24h,
    quoted_24h: sayilar.quoted_24h,
    quoted: sayilar.quoted,
    deals: sayilar.deals,
    by_channel:
      h.by_channel && typeof h.by_channel === 'object'
        ? (h.by_channel as DonusumOzeti['by_channel'])
        : undefined,
  };
}

function yuzde(pay: number, payda: number): string {
  if (payda <= 0) return '—';
  return `%${Math.round((pay / payda) * 100).toLocaleString('tr-TR')}`;
}

function sayi(n: number): string {
  return n.toLocaleString('tr-TR');
}

function Kutu({
  etiket,
  deger,
  altNot,
}: {
  etiket: string;
  deger: string;
  altNot: string;
}) {
  return (
    <div className="rounded-2xl border border-line bg-paper-2/60 p-4 md:p-5">
      <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-brand-ink mb-1.5">
        {etiket}
      </p>
      <p className="font-display font-light text-3xl md:text-4xl text-ink tabular-nums leading-none">
        {deger}
      </p>
      <p className="text-[11px] text-ink-72 mt-1.5 leading-snug">{altNot}</p>
    </div>
  );
}

export function DonusumOzetiKarti({ veri }: { veri: DonusumOzeti | null }) {
  const gun = veri?.window_days ?? 30;
  const dogrudan = Number(veri?.by_channel?.direct?.requests ?? 0);
  const toplu = Number(veri?.by_channel?.quote_request?.requests ?? 0);

  return (
    <section className="bg-card border border-line rounded-2xl p-5 md:p-6 mb-10">
      <div className="flex items-baseline justify-between gap-3 flex-wrap mb-4">
        <h2 className="font-display font-medium text-lg text-ink">
          Talepten anlaşmaya
        </h2>
        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-50">
          Son {gun} gün
          {veri ? ` · ${sayi(veri.requests)} talep` : ''}
        </p>
      </div>

      {veri === null ? (
        <p className="text-sm text-ink-72 mb-4">
          Dönüşüm sayıları şu an okunamadı.
        </p>
      ) : (
        <div className="grid grid-cols-1 sm:grid-cols-3 gap-3 md:gap-4 mb-5">
          <Kutu
            etiket="24 saatte teklif alan talep"
            deger={yuzde(veri.quoted_24h, veri.base_24h)}
            altNot={`${sayi(veri.quoted_24h)} / ${sayi(veri.base_24h)} talep (24 saatini dolduranlar)`}
          />
          <Kutu
            etiket="Teklif alan talebin anlaşmaya dönüşümü"
            deger={yuzde(veri.deals, veri.quoted)}
            altNot={`${sayi(veri.deals)} anlaşma / ${sayi(veri.quoted)} teklif alan talep`}
          />
          <Kutu
            etiket="Talebin anlaşmaya dönüşümü"
            deger={yuzde(veri.deals, veri.requests)}
            altNot={`${sayi(veri.deals)} anlaşma / ${sayi(veri.requests)} talep`}
          />
        </div>
      )}

      <GostergeNotu
        olcer="Müşteri taleplerinin ne kadarının hızlı teklif aldığını ve ne kadarının anlaşmayla sonuçlandığını."
        kaynak={
          veri
            ? `Pazaryeri talepleri: doğrudan talep (müşterinin bir sağlayıcıyla açtığı sohbet; ${sayi(dogrudan)}) ve teklif topla talebi (${sayi(toplu)}). Ajans teklif dosyaları ve kurumsal RFP bu sayıma girmez.`
            : 'Pazaryeri talepleri: doğrudan talep (müşterinin bir sağlayıcıyla açtığı sohbet) ve teklif topla talebi. Ajans teklif dosyaları ve kurumsal RFP bu sayıma girmez.'
        }
        hesap={`Son ${gun} günde açılan talepler sayılır. "Teklif aldı" = talebe en az bir teklif geldi; 24 saat oranında payda yalnız 24 saatini doldurmuş taleplerdir. "Anlaşma" = müşterinin kabul ettiği teklif. Aynı sohbette açılan sonraki talepler ve bir teklif topla talebinin alıcıları ayrı ayrı sayılmaz.`}
      />
    </section>
  );
}
