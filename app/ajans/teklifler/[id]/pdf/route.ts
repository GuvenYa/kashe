// AJANS TEKLIF PDF'i - /ajans/teklifler/<id>/pdf (GET) -> teklif-<baslik>-s<surum>.pdf
//
// Duzeltme 32-B (Fahri satir 46): teklif dosyasindaki "PDF indir". Belge,
// editordeki "Musteri gorunumu" ile AYNI veriyi tasir: yalniz musteriye
// gorunen kalemler ve veritabaninda hesaplanmis toplamlar. Ic maliyet ve marj
// bu yola GIRMEZ (kalem sorgusu `is_visible_to_client` ile suzulur; belge
// tarifinin tipinde ic maliyet alani yok).
//
// KIM INDIRIR: satici kurulusun teklifleri gorebilen uyeleri (teklif sayfasini
// acabilen kisi). Okuma kullanicinin oturumuyla yapilir (RLS).
//
// Taslak da indirilebilir (gondermeden once kontrol icin); belgede durum
// "Taslak" yazar. Sayfa kaydi alan birakildiginda yapar; PDF KAYITLI hali
// gosterir.

import { NextResponse } from 'next/server';
import { createClient } from '@/app/lib/supabase-server';
import { getCrewContext } from '@/app/lib/org-context';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { etiketle } from '@/app/lib/etkinlik-turu';
import { pdfBelgesiUret } from '@/app/lib/pdf/belge';
import { ajansTeklifBelgesi, dosyaAdiParcasi } from '@/app/lib/pdf/teklif-pdf';
import { TEKLIF_DURUM_ETIKETLERI } from '../../teklif-data';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type TeklifSatiri = {
  id: string;
  title: string;
  client_name: string | null;
  status: string;
  current_version_id: string | null;
  event_id: string | null;
  rfp_id: string | null;
  seller_organization_id: string;
};

type SurumSatiri = {
  id: string;
  version_no: number;
  subtotal: number | string;
  tax_rate: number | string;
  tax_amount: number | string;
  total_amount: number | string;
  currency: string;
  valid_until: string | null;
  notes: string | null;
  sent_at: string | null;
};

type KalemSatiri = {
  description: string;
  quantity: number | string;
  unit_client_price: number | string;
  total_client_price: number | string;
};

function yok() {
  return new Response('Teklif bulunamadı.', { status: 404 });
}

export async function GET(
  istek: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  const { id } = await params;
  if (!UUID_KALIBI.test(id)) return yok();

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) {
    return NextResponse.redirect(
      new URL(`/giris?redirect=/ajans/teklifler/${id}`, istek.url)
    );
  }

  const { data: askiKontrolu } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (askiKontrolu?.suspended_at) {
    return NextResponse.redirect(new URL('/askiya-alindi', istek.url));
  }

  // RLS: satici kurulusta `proposals.view` / alici (taslak disi) / yonetici.
  const { data: teklifData } = await supabase
    .from('proposals')
    .select(
      `id, title, client_name, status, current_version_id, event_id, rfp_id,
       seller_organization_id`
    )
    .eq('id', id)
    .maybeSingle();
  const teklif = teklifData as unknown as TeklifSatiri | null;
  if (!teklif) return yok();

  // PDF satici kurulusun belgesidir: yalniz o kurulusun uyesi indirir.
  const { orgs } = await getCrewContext();
  const kurulus =
    orgs.find((o) => o.id === teklif.seller_organization_id) ?? null;
  if (!kurulus || !kurulus.canViewProposals) return yok();

  const { data: surumData, error: surumHatasi } = await supabase
    .from('proposal_versions')
    .select(
      `id, version_no, subtotal, tax_rate, tax_amount, total_amount, currency,
       valid_until, notes, sent_at`
    )
    .eq('proposal_id', id)
    .order('version_no', { ascending: false });
  if (surumHatasi) console.error('[teklif pdf] surumler', surumHatasi);
  const surumler = (surumData ?? []) as unknown as SurumSatiri[];
  const surum =
    surumler.find((s) => s.id === teklif.current_version_id) ??
    surumler[0] ??
    null;
  if (!surum) return yok();

  // Yalniz musteriye gorunen kalemler (ekrandaki "Musteri gorunumu" ile ayni).
  const { data: kalemData, error: kalemHatasi } = await supabase
    .from('proposal_items')
    .select('description, quantity, unit_client_price, total_client_price')
    .eq('proposal_version_id', surum.id)
    .eq('is_visible_to_client', true)
    .order('sort_order')
    .order('created_at');
  if (kalemHatasi) {
    // Eksik kalemle belge uretilmez: yanlis bir teklif dosyasi dogardi.
    console.error('[teklif pdf] kalemler', kalemHatasi);
    return new Response('PDF şu an oluşturulamadı, tekrar dene.', {
      status: 500,
    });
  }
  const kalemler = (kalemData ?? []) as unknown as KalemSatiri[];

  // RFP yanitinda alici bir kurulustur; adi talepten gelir (sayfayla ayni).
  let aliciAdi = teklif.client_name;
  if (teklif.rfp_id) {
    const { data: rfpData } = await supabase
      .from('rfps')
      .select(
        'buyer:organizations_public!rfps_organization_id_fkey(display_name)'
      )
      .eq('id', teklif.rfp_id)
      .maybeSingle();
    const r = rfpData as unknown as {
      buyer: { display_name: string | null } | null;
    } | null;
    aliciAdi = r?.buyer?.display_name ?? teklif.client_name;
  }

  // Etkinlik ozeti: satici kurulus etkinligi goremiyorsa bolum hic cizilmez.
  let etkinlik: {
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
        'title, event_type, start_date, participant_count, turkish_cities(name)'
      )
      .eq('id', teklif.event_id)
      .maybeSingle();
    const e = ev as unknown as {
      title: string | null;
      event_type: string | null;
      start_date: string | null;
      participant_count: number | null;
      turkish_cities: { name: string } | null;
    } | null;
    if (e) {
      etkinlik = {
        title: e.title,
        event_type: e.event_type,
        start_date: e.start_date,
        city: e.turkish_cities?.name ?? null,
        participant_count: e.participant_count,
      };
    }
  }

  const turler = etkinlik?.event_type
    ? await etkinlikTurleri({ hepsi: true })
    : [];

  const belge = ajansTeklifBelgesi({
    teklif: {
      seller_name: kurulus.name,
      client_name: aliciAdi,
      title: teklif.title,
      version_no: surum.version_no,
      sent_at: surum.sent_at,
      status: teklif.status,
      durumEtiketi: TEKLIF_DURUM_ETIKETLERI[teklif.status] ?? teklif.status,
      event: etkinlik,
      items: kalemler.map((k) => ({
        description: k.description,
        role: null,
        quantity: k.quantity,
        unit_client_price: k.unit_client_price,
        total_client_price: k.total_client_price,
      })),
      subtotal: surum.subtotal,
      tax_rate: surum.tax_rate,
      tax_amount: surum.tax_amount,
      total_amount: surum.total_amount,
      currency: surum.currency,
      valid_until: surum.valid_until,
      notes: surum.notes,
    },
    etkinlikTuruMetni: etkinlik?.event_type
      ? etiketle(turler, etkinlik.event_type)
      : null,
    simdi: new Date(),
  });

  let pdf: Buffer;
  try {
    pdf = await pdfBelgesiUret(belge);
  } catch (e) {
    console.error('[teklif pdf] pdf uretimi', e);
    return new Response('PDF şu an oluşturulamadı, tekrar dene.', {
      status: 500,
    });
  }

  const ad = dosyaAdiParcasi(teklif.title) || 'teklif';
  const dosyaAdi = `teklif-${ad}-s${surum.version_no}.pdf`;
  return new Response(new Uint8Array(pdf), {
    status: 200,
    headers: {
      'Content-Type': 'application/pdf',
      'Content-Disposition': `attachment; filename="${dosyaAdi}"`,
      'Cache-Control': 'private, no-store',
    },
  });
}
