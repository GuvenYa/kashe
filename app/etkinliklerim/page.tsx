import { redirect } from 'next/navigation';
import Link from 'next/link';
import { SuspendedNotice } from '@/app/components/suspended-notice';
import { PanelKabugu, PanelBaslik } from '@/app/components/panel';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { getCachedUser } from '@/app/lib/auth';
import { createClient } from '@/app/lib/supabase-server';
import {
  ajansPanelindeEtkinlikMerkezi,
  kurumPanelindeMerkez,
  musteriMerkeziAcik,
} from '@/app/lib/musteri-merkezi';
import { musteriIsleri } from './musteri-isleri';
import { MusteriMerkezi, merkezdeGorulenTeklifler } from './musteri-merkezi';
import { teklifGoruldu } from '@/app/lib/teklif-ucreti';

export const metadata = {
  title: 'Etkinliklerim — Kashe',
};

/** `event_status` enum'unun tamami (7 deger). */
const DURUM_ETIKETLERI: Record<string, string> = {
  draft: 'Taslak',
  confirmed: 'Onaylandı',
  matching: 'Eşleştiriliyor',
  booked: 'Rezerve',
  running: 'Devam ediyor',
  completed: 'Tamamlandı',
  cancelled: 'İptal',
};

type EtkinlikSatiri = {
  id: string;
  title: string | null;
  event_type: string;
  start_date: string | null;
  end_date: string | null;
  is_date_flexible: boolean;
  city_id: number | null;
  participant_count: number | null;
  status: string;
  confirmed_at: string | null;
  created_at: string;
  event_types: { name_tr: string } | null;
  turkish_cities: { name: string } | null;
  event_requirements: { id: string }[] | null;
};

function tarihMetni(satir: EtkinlikSatiri): string {
  if (!satir.start_date) return satir.is_date_flexible ? 'Tarih esnek' : 'Tarih belirtilmedi';
  const bicim = (g: string) =>
    new Date(g + 'T00:00:00Z').toLocaleDateString('tr-TR', {
      day: 'numeric',
      month: 'long',
      year: 'numeric',
      timeZone: 'UTC',
    });
  const bas = bicim(satir.start_date);
  // Ayni gune denk gelen aralik tek tarih gosterilir ("27 Eylul 2026 -> 27 Eylul 2026" degil).
  const son =
    satir.end_date && satir.end_date !== satir.start_date
      ? ` → ${bicim(satir.end_date)}`
      : '';
  return bas + son;
}

export default async function EtkinliklerimPage({
  searchParams,
}: {
  searchParams: Promise<{ sekme?: string }>;
}) {
  const { sekme } = await searchParams;
  const supabase = await createClient();

  const user = await getCachedUser();
  if (!user) redirect('/giris?redirect=/etkinliklerim');

  // Suspension kontrolü — askıdaki kullanıcı etkinliklerini göremez
  const { data: suspensionCheck } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (suspensionCheck?.suspended_at) return <SuspendedNotice />;

  // Duzeltme 15-A (bulgu 128): musteri hesabinda bu sayfa IS MERKEZI - talepler,
  // gelen teklifler ve rezervasyonlar tek listede (olcut:
  // `app/lib/musteri-merkezi.ts`). Ajans ve kurum panellerinde etkinlik
  // listesi oldugu gibi kalir.
  if (await musteriMerkeziAcik()) {
    const [veri, merkezKabugu, kurum, ajans] = await Promise.all([
      musteriIsleri(supabase, user.id),
      panelKabukProps(),
      // Duzeltme 16-B: kurumun kendi hesabi (kurum panelinden acildi).
      kurumPanelindeMerkez(),
      // Duzeltme 19-A: ajansin kendi hesabi (ajans panelinden acildi).
      ajansPanelindeEtkinlikMerkezi(),
    ]);
    // Teklif ucreti Asama A: secili sekmede tutari cizilen teklifler gorulmus olur.
    await teklifGoruldu(supabase, merkezdeGorulenTeklifler(veri, sekme));
    return (
      <PanelKabugu {...merkezKabugu}>
        <MusteriMerkezi veri={veri} sekme={sekme} kurum={kurum} ajans={ajans} />
      </PanelKabugu>
    );
  }

  // RLS: kendi etkinlikleri + kurulus events.view + admin
  const { data: events } = await supabase
    .from('events')
    .select(
      `
      id, title, event_type, start_date, end_date, is_date_flexible, city_id,
      participant_count, status, confirmed_at, created_at,
      event_types (name_tr),
      turkish_cities (name),
      event_requirements (id)
    `
    )
    .order('start_date', { ascending: true, nullsFirst: false })
    .order('created_at', { ascending: false });

  const liste = (events ?? []) as unknown as EtkinlikSatiri[];

  // D1b-2: calisma sayfasi panel kabugunda; menu ve hesap karti tek
  // yerden (app/lib/panel-kabuk.ts).
  const kabuk = await panelKabukProps();

  return (
    <PanelKabugu {...kabuk}>
      <div className="max-w-3xl">
          <PanelBaslik
            eyebrow="Etkinliklerim"
            altNot="Onayladığın etkinlikler ve ihtiyaç listeleri."
            sagAlan={
              <>
                <Link
                href="/etkinlik-sihirbazi"
                className="inline-flex items-center gap-2 px-5 py-2.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:-translate-x-0.5 hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)] transition-all whitespace-nowrap"
                >
                <span className="text-base leading-none">+</span>
                Etkinliğini planla
                </Link>
              </>
            }
          >
            <em className="not-italic font-medium text-brand-accent">
            Planladığın
            </em>{' '}
            etkinlikler
          </PanelBaslik>

          {liste.length === 0 ? (
            <div className="bg-card border border-line rounded-lg p-12 text-center">
              <p className="font-display text-xl text-ink mb-2">
                Henüz etkinlik yok
              </p>
              <p className="text-ink-72 text-sm mb-6">
                Etkinliğini anlat ya da adım adım kur; ihtiyaç listesi hazır
                gelsin.
              </p>
              <Link
                href="/etkinlik-sihirbazi"
                className="inline-block px-6 py-3 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:-translate-x-0.5 hover:-translate-y-0.5 hover:shadow-[4px_4px_0_var(--color-ink)] transition-all"
              >
                Etkinliğini planla
              </Link>
            </div>
          ) : (
            <div className="space-y-4">
              {liste.map((e) => {
                const turAdi = e.event_types?.name_tr ?? e.event_type;
                const sehirAdi = e.turkish_cities?.name ?? null;
                const rolSayisi = (e.event_requirements ?? []).length;
                const gosterilenBaslik =
                  e.title ||
                  [turAdi, sehirAdi].filter(Boolean).join(' · ') ||
                  turAdi;
                return (
                  <Link
                    key={e.id}
                    href={`/etkinliklerim/${e.id}`}
                    className="block bg-card border border-line rounded-lg p-6 hover:border-brand-ink hover:shadow-[4px_4px_0_var(--color-brand-ink)] transition-all"
                  >
                    <div className="flex items-start justify-between gap-4 flex-wrap">
                      <div className="min-w-0">
                        <div className="flex items-center gap-2 flex-wrap mb-2">
                          <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink bg-brand-ink/8 px-2 py-0.5 rounded">
                            {turAdi}
                          </span>
                          {sehirAdi && (
                            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                              {sehirAdi}
                            </span>
                          )}
                          <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                            {DURUM_ETIKETLERI[e.status] ?? e.status}
                          </span>
                          {e.is_date_flexible && (
                            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                              esnek
                            </span>
                          )}
                        </div>
                        <p className="font-display font-semibold text-lg text-ink mb-1">
                          {gosterilenBaslik}
                        </p>
                        <p className="text-sm text-ink-72">
                          {[
                            tarihMetni(e),
                            e.participant_count
                              ? `${e.participant_count} kişi`
                              : null,
                          ]
                            .filter(Boolean)
                            .join(' · ')}
                        </p>
                      </div>

                      <div className="text-right">
                        <p className="font-display text-3xl text-ink leading-none">
                          {rolSayisi}
                        </p>
                        <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 mt-1">
                          ihtiyaç
                        </p>
                      </div>
                    </div>
                  </Link>
                );
              })}
            </div>
          )}
        </div>
    </PanelKabugu>
  );
}
