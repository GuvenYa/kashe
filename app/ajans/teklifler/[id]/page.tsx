import { notFound, redirect } from 'next/navigation';
import Link from 'next/link';
import { PanelKabugu } from '@/app/components/panel';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { SuspendedNotice } from '@/app/components/suspended-notice';
import { createClient } from '@/app/lib/supabase-server';
import { getCachedUser } from '@/app/lib/auth';
import { getCrewContext } from '@/app/lib/org-context';
import { TeklifEditoru } from './teklif-editoru';
import type { KisiBagi, RehberKisisi } from './teklif-baslik';
import { pazarKiyaslari } from '@/app/lib/fiyat-kiyas-data';
import type { PazarKiyasi } from '@/app/lib/fiyat-kiyas';
import type {
  KalemSatiri,
  RfpBaglami,
  TeklifRezervasyonu,
  PortalBaglantisi,
  SurumSatiri,
  TeklifSatiri,
} from '../teklif-data';

export const metadata = {
  title: 'Teklif — Kashe',
};

export default async function TeklifDetayPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const supabase = await createClient();

  const user = await getCachedUser();
  if (!user) redirect(`/giris?redirect=/ajans/teklifler/${id}`);

  const { data: suspensionCheck } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (suspensionCheck?.suspended_at) return <SuspendedNotice />;

  // RLS: satici kurulusta proposals.view / alici (draft disi) / admin.
  const { data: teklifData } = await supabase
    .from('proposals')
    .select(
      `id, title, client_name, client_email, status, current_version_id,
       event_id, crew_id, rfp_id, seller_organization_id, buyer_contact_id,
       source_conversation_id, buyer_user_id,
       created_at, updated_at,
       contacts(full_name)`
    )
    .eq('id', id)
    .maybeSingle();

  if (!teklifData) notFound();
  const teklif = teklifData as unknown as TeklifSatiri;
  // Embed yalniz ad icin okundu; `TeklifSatiri` tipine girmiyor.
  const kisiAdi =
    (teklifData as unknown as { contacts: { full_name: string } | null })
      .contacts?.full_name ?? null;

  const { orgs } = await getCrewContext();
  const kurulus =
    orgs.find((o) => o.id === teklif.seller_organization_id) ?? null;

  // Duzeltme 32-D: gonderilmis teklifi alici da okuyabiliyor (RLS). Bu adrese
  // gelirse satici editoru yerine kendi gorunumune (portal) gider.
  if (!kurulus && teklif.buyer_user_id === user.id) {
    redirect(`/teklif-ac/${id}`);
  }

  const { data: surumData, error: surumHatasi } = await supabase
    .from('proposal_versions')
    .select(
      `id, proposal_id, version_no, subtotal, tax_rate, tax_amount, total_amount,
       currency, valid_until, notes, client_note, sent_at, approved_by_name,
       approved_at, created_at`
    )
    .eq('proposal_id', id)
    .order('version_no', { ascending: false });
  if (surumHatasi) console.error('[teklif] surumler', surumHatasi);

  const surumler = (surumData ?? []) as unknown as SurumSatiri[];
  const gecerliSurum =
    surumler.find((s) => s.id === teklif.current_version_id) ??
    surumler[0] ??
    null;

  let kalemler: KalemSatiri[] = [];
  if (gecerliSurum) {
    const { data: kalemData, error: kalemHatasi } = await supabase
      .from('proposal_items')
      .select(
        `id, proposal_version_id, role_id, crew_member_id, description, quantity,
         unit_client_price, total_client_price, is_visible_to_client, sort_order`
      )
      .eq('proposal_version_id', gecerliSurum.id)
      .order('sort_order')
      .order('created_at');
    if (kalemHatasi) console.error('[teklif] kalemler', kalemHatasi);
    kalemler = (kalemData ?? []) as unknown as KalemSatiri[];
  }

  // FAZ 7c: gecerli surumun rezervasyonu (surum basina tek satir; RLS kurulus
  // politikasi gosterir). Rezervasyon yalniz `booking_from_proposal` ile acilir.
  let rezervasyon: TeklifRezervasyonu | null = null;
  if (gecerliSurum) {
    const { data: rezData, error: rezHatasi } = await supabase
      .from('bookings')
      .select('id, status, created_at')
      .eq('proposal_version_id', gecerliSurum.id)
      .maybeSingle();
    if (rezHatasi) console.error('[teklif] rezervasyon okuma', rezHatasi);
    rezervasyon = (rezData as TeklifRezervasyonu | null) ?? null;
  }

  // FAZ 7b: RFP yaniti ise talebi oku (RLS: satici davetli kurulus uyesi gorur).
  // Embed ipucu: rfps -> organizations FK adiyla verilir.
  let rfpBaglami: RfpBaglami | null = null;
  if (teklif.rfp_id) {
    const { data: rfpData, error: rfpHatasi } = await supabase
      .from('rfps')
      .select(
        'id, title, status, deadline, buyer:organizations_public!rfps_organization_id_fkey(display_name)'
      )
      .eq('id', teklif.rfp_id)
      .maybeSingle();
    if (rfpHatasi) console.error('[teklif] rfp baglami', rfpHatasi);
    const r = rfpData as {
      id: string;
      title: string;
      status: string;
      deadline: string | null;
      buyer: { display_name: string | null } | null;
    } | null;
    if (r) {
      rfpBaglami = {
        id: r.id,
        title: r.title,
        status: r.status,
        deadline: r.deadline,
        buyerName: r.buyer?.display_name ?? null,
      };
    }
  }
  // `token_hash` SECILMEZ — sutun yetkisi yok (secilirse 42501).
  const { data: baglantiData, error: baglantiHatasi } = await supabase
    .from('portal_access_links')
    .select(
      `id, scope, recipient_email, expires_at, max_views, view_count,
       first_viewed_at, last_viewed_at, revoked_at, created_at, buyer_user_id`
    )
    .eq('resource_type', 'proposal')
    .eq('resource_id', id)
    .order('created_at', { ascending: false });
  if (baglantiHatasi) console.error('[teklif] baglantilar', baglantiHatasi);

  const baglantilar = (baglantiData ?? []) as unknown as PortalBaglantisi[];

  // Etkinlige erisim (RLS): satici kurulus cogu zaman gormez — o durumda
  // "Etkinlige git" satiri hic basilmaz.
  let etkinlikErisimi = false;
  // FAZ 9b: kiyas RPC parametreleri (etkinlige erisim yoksa null kalir ve
  // RPC `role` duzeyine duser).
  let etkinlikSehirId: number | null = null;
  let etkinlikTuru: string | null = null;
  let etkinlikOzeti: {
    title: string | null;
    event_type: string | null;
    start_date: string | null;
    city: string | null;
    participant_count: number | null;
  } | null = null;
  if (teklif.event_id) {
    const { data: ev } = await supabase
      .from('events')
      .select(
        // FAZ 9b: `city_id` pazar kiyasi RPC'sine gider (sehir bazli hucre).
        'id, title, event_type, start_date, participant_count, city_id, turkish_cities(name)'
      )
      .eq('id', teklif.event_id)
      .maybeSingle();
    etkinlikErisimi = !!ev;
    const e = ev as unknown as {
      title: string | null;
      event_type: string | null;
      start_date: string | null;
      participant_count: number | null;
      city_id: number | null;
      turkish_cities: { name: string } | null;
    } | null;
    if (e) {
      etkinlikOzeti = {
        title: e.title,
        event_type: e.event_type,
        start_date: e.start_date,
        city: e.turkish_cities?.name ?? null,
        participant_count: e.participant_count,
      };
      etkinlikSehirId = e.city_id;
      etkinlikTuru = e.event_type;
    }
  }

  /**
   * FAZ 9b — kalem fiyat ipuclari.
   *
   * YALNIZ `proposals.manage` yetkisi varken okunur: fiyat yazma yetkisi
   * olmayan satici ekibi uyesi pazar kiyasi da gormez (ipucu fiyat kararinin
   * yanindaki bilgi; karar yetkisi yoksa bilgi de gerekmiyor).
   *
   * Etkinlige erisim yoksa `city_id`/`event_type` null kalir ve RPC `role`
   * duzeyine duser — o da gosterilir, etiketi "Türkiye genelinde" olur.
   *
   * Yayinli satir olmayan rol haritada YER ALMAZ; tablo o kalemde hicbir sey
   * cizmez ("veri yok" yazisi konmaz).
   */
  const kalemRolleri = [
    ...new Set(
      kalemler
        .map((k) => k.role_id)
        .filter((v): v is number => typeof v === 'number')
    ),
  ];
  const kiyasHaritasi = kurulus?.canManageProposals
    ? await pazarKiyaslari(kalemRolleri, etkinlikSehirId, etkinlikTuru)
    : new Map<number, PazarKiyasi>();
  // `Map` istemci bilesenine SERILESTIRILEMEZ; duz nesneye cevrilir.
  const pazarKiyasiKayitlari: Record<number, PazarKiyasi> =
    Object.fromEntries(kiyasHaritasi);

  // D1b-2: calisma sayfasi panel kabugunda; menu ve hesap karti tek
  // yerden (app/lib/panel-kabuk.ts).
  /**
   * FAZ 8b — alici satirindaki CRM kisi bagi.
   *
   * RFP YANITINDA GOSTERILMEZ: orada alici bir KURULUSTUR (adi talepten
   * gelir), CRM kisisi degil; "kisi olarak ekle" orada anlamsiz olurdu.
   * Modul kapali ya da `crm.view` yoksa da hic cizilmez.
   */
  const kisiBagi: KisiBagi =
    teklif.rfp_id || !kurulus?.crmEnabled || !kurulus?.canViewCrm
      ? null
      : teklif.buyer_contact_id
        ? {
            tur: 'bagli',
            kisiId: teklif.buyer_contact_id,
            ad: kisiAdi ?? 'Kişi',
          }
        : teklif.client_email && kurulus.canManageCrm
          ? { tur: 'eklenebilir', organizationId: kurulus.id }
          : null;

  /**
   * Duzeltme 34-H (Fahri satir 46; Sorular 11 = B) — dogrudan teklifte alici
   * rehberden secilir / degistirilir. Liste yalniz rehberi gorebilen ve teklifi
   * yonetebilen uyeye yuklenir; RFP yanitinda ve talepten acilan teklifte alici
   * sabittir (liste yok).
   */
  let rehber: RehberKisisi[] | null = null;
  if (
    !teklif.rfp_id &&
    !teklif.source_conversation_id &&
    kurulus?.crmEnabled &&
    kurulus.canViewCrm &&
    kurulus.canManageProposals
  ) {
    const { data: kisiData, error: kisiHatasi } = await supabase
      .from('contacts')
      .select('id, full_name, company_name, email')
      .eq('organization_id', kurulus.id)
      .order('full_name')
      .limit(500);
    if (kisiHatasi) {
      console.error('[teklif] rehber', kisiHatasi.code, kisiHatasi.message);
    }
    rehber = (
      (kisiData ?? []) as {
        id: string;
        full_name: string;
        company_name: string | null;
        email: string | null;
      }[]
    )
      .map((k) => ({
        id: k.id,
        ad: k.full_name,
        sirket: k.company_name,
        eposta: k.email,
      }))
      .sort((a, b) => a.ad.localeCompare(b.ad, 'tr'));
  }

  /**
   * Duzeltme 32-D — gelen talepten acilan teklif: alici talebin musterisidir,
   * teklif ona sohbetten iletilir. "Sohbete git" yalniz sohbeti gorebilen
   * hesaba cizilir (kurulusun kendi hesabi ya da sohbete atanan uye); sohbet
   * okumasi RLS'e birakilir.
   */
  let talepSohbeti: { id: string; erisim: boolean } | null = null;
  if (teklif.source_conversation_id) {
    const { data: sohbet } = await supabase
      .from('conversations')
      .select('id')
      .eq('id', teklif.source_conversation_id)
      .maybeSingle();
    talepSohbeti = { id: teklif.source_conversation_id, erisim: !!sohbet };
  }

  const kabuk = await panelKabukProps(kurulus?.id);

  return (
    <PanelKabugu {...kabuk}>
      <div className="max-w-4xl">
          <Link
            href="/ajans/teklifler"
            className="kashe-tap text-sm text-brand-ink hover:underline"
          >
            ← Teklifler
          </Link>

          <div className="mt-4">
            <TeklifEditoru
              teklif={teklif}
              gecerliSurum={gecerliSurum}
              surumler={surumler}
              kalemler={kalemler}
              pazarKiyaslari={pazarKiyasiKayitlari}
              baglantilar={baglantilar}
              canManage={!!kurulus?.canManageProposals}
              maliyetGorulur={!!kurulus?.canSeeRates}
              maliyetYazilir={!!kurulus?.canManageRates}
              rfpBaglami={rfpBaglami}
              etkinlikOzeti={etkinlikOzeti}
              kurulusAdi={kurulus?.name ?? null}
              kisiBagi={kisiBagi}
              rehber={rehber}
              talepSohbeti={talepSohbeti}
              rezervasyon={rezervasyon}
              silinebilir={
                !!kurulus?.canManageProposals &&
                teklif.status === 'draft' &&
                surumler.every((s) => !s.sent_at)
              }
            />
          </div>

          {/* Etkinlige erisim YOKSA satir hic basilmaz: "gorunmez" uyarisi
             yerine calismayan bir baglanti gostermek daha kotuydu. */}
          {etkinlikErisimi && teklif.event_id && (
            <p className="mt-6 text-sm text-ink-72">
              <Link
                href={`/etkinliklerim/${teklif.event_id}`}
                className="text-brand-ink hover:underline"
              >
                Etkinliğe git →
              </Link>
            </p>
          )}
        </div>
    </PanelKabugu>
  );
}
