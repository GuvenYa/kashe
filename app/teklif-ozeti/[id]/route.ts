// TEKLIF OZETI PDF'i - /teklif-ozeti/<teklif id> (GET) -> kashe-teklif-ozeti-kt-xxxxxxxx.pdf
//
// Duzeltme 32-A (Fahri "Sorular" 2 = C): sohbetteki pazaryeri teklifinin
// ozeti; taraflar, etkinlik, hizmet kapsami, tutar, gecerlilik, iptal
// politikasi. Belge "sozlesme yerine gecmez" notunu tasir.
//
// KIM INDIRIR: teklif kartini gorebilen herkes; kural sohbet sayfasiyla AYNI
// (musteri, saglayici, atanan uye, musteri kurumunun ekip uyesi). Okuma
// kullanicinin kendi oturumuyla yapilir (RLS); ayrica acik kontrol var.
//
// AD KURALI (Duzeltme 05-E): bireysel profesyonelin tam adi yalniz kendisine
// ve onayli / tamamlanmis rezervasyonu olan karsi tarafa yazilir; digerleri
// "Ad S." gorur. PDF ekrandan fazlasini gostermez.
//
// Sunucuda uretim (pdfkit); route handler layout korumasindan GECMEZ, bu
// yuzden oturum ve askiya alma kontrolu BURADA yapilir.

import { NextResponse } from 'next/server';
import { createClient } from '@/app/lib/supabase-server';
import { teklifGoruldu } from '@/app/lib/teklif-ucreti';
import { getTeamContext } from '@/app/lib/business-write';
import { gosterilecekAd } from '@/app/lib/kamu-adi';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { etiketle } from '@/app/lib/etkinlik-turu';
import { pdfBelgesiUret } from '@/app/lib/pdf/belge';
import {
  pazaryeriTeklifBelgesi,
  teklifBelgeNo,
} from '@/app/lib/pdf/teklif-pdf';
import type { QuoteStatus } from '@/app/mesajlar/quotes-data';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type Taraf = {
  id: string;
  full_name: string | null;
  company_name: string | null;
  role: string | null;
};

type TeklifSatiri = {
  id: string;
  conversation_id: string;
  total_amount: number | string;
  currency: string | null;
  services_description: string | null;
  cancellation_policy: string | null;
  expires_at: string;
  status: QuoteStatus;
  created_at: string;
  responded_at: string | null;
  event_date: string | null;
  start_time: string | null;
  end_time: string | null;
  location: string | null;
  request_no: number | null;
};

type KonusmaSatiri = {
  id: string;
  customer_id: string;
  professional_id: string;
  event_date: string | null;
  event_type: string | null;
  location: string | null;
  guest_count: number | null;
  start_time: string | null;
  end_time: string | null;
  request_count: number | null;
  customer: Taraf | null;
  professional: Taraf | null;
};

function yok() {
  return new Response('Teklif bulunamadı.', { status: 404 });
}

/** Kurulus hesabinda ticari unvan; kiside ad (kamu ad kuraliyla). */
function tarafAdi(t: Taraf | null, tamAd: boolean, yedek: string): string {
  if (!t) return yedek;
  const unvan = t.company_name?.trim();
  if ((t.role === 'agency' || t.role === 'business') && unvan) return unvan;
  return gosterilecekAd(t.role, t.full_name, tamAd) || yedek;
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
      new URL(`/giris?redirect=/teklif-ozeti/${id}`, istek.url)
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

  const { data: teklifData } = await supabase
    .from('quotes')
    .select(
      `id, conversation_id, total_amount, currency, services_description,
       cancellation_policy, expires_at, status, created_at, responded_at,
       event_date, start_time, end_time, location, request_no`
    )
    .eq('id', id)
    .maybeSingle();
  const teklif = teklifData as unknown as TeklifSatiri | null;
  if (!teklif) return yok();

  const { data: konusmaData } = await supabase
    .from('conversations')
    .select(
      `id, customer_id, professional_id, event_date, event_type, location,
       guest_count, start_time, end_time, request_count,
       customer:profiles!conversations_customer_id_fkey (id, full_name, company_name, role),
       professional:profiles!conversations_professional_id_fkey (id, full_name, company_name, role)`
    )
    .eq('id', teklif.conversation_id)
    .maybeSingle();
  const konusma = konusmaData as unknown as KonusmaSatiri | null;
  if (!konusma) return yok();

  // Erisim: sohbet sayfasiyla ayni kural (`app/mesajlar/[id]/page.tsx`).
  const [{ teamBusinessIds }, { data: atananlar }, { data: rezervasyonlar }] =
    await Promise.all([
      getTeamContext(),
      supabase
        .from('conversation_assignees')
        .select('professional_id')
        .eq('conversation_id', konusma.id),
      supabase
        .from('bookings')
        .select('id')
        .eq('conversation_id', konusma.id)
        .in('status', ['confirmed', 'completed'])
        .limit(1),
    ]);
  const atanmis = (atananlar ?? []).some((a) => a.professional_id === user.id);
  const kurumUyesi =
    konusma.customer_id !== user.id &&
    teamBusinessIds.includes(konusma.customer_id);
  if (
    konusma.customer_id !== user.id &&
    konusma.professional_id !== user.id &&
    !atanmis &&
    !kurumUyesi
  ) {
    return yok();
  }

  // Tam ad kapisi: onayli / tamamlanmis rezervasyon ya da kisinin kendi
  // tarafi. Karsi tarafin adi ekrandaki gibi yazilir.
  const rezervasyonVar = (rezervasyonlar ?? []).length > 0;
  const saglayiciTarafi = konusma.professional_id === user.id || atanmis;
  const musteriTarafi = konusma.customer_id === user.id || kurumUyesi;
  // Teklif ucreti Asama A: ozet belgesi tutari icerir; musteri actiysa gorulmustur.
  if (musteriTarafi) await teklifGoruldu(supabase, [teklif.id]);
  const saglayiciAdi = tarafAdi(
    konusma.professional,
    rezervasyonVar || saglayiciTarafi,
    'Hizmet veren'
  );
  const musteriAdi = tarafAdi(
    konusma.customer,
    rezervasyonVar || musteriTarafi,
    'Müşteri'
  );
  const saglayiciRolu = konusma.professional?.role ?? null;

  // Duzeltme 32-C: teklife eklenen sozlesme dosyasinin adi (varsa). Dosya
  // teklifin sohbetteki mesaj satirinda durur.
  const { data: teklifMesaji } = await supabase
    .from('messages')
    .select('attachment_path, attachment_name')
    .eq('conversation_id', konusma.id)
    .eq('quote_id', teklif.id)
    .eq('message_type', 'quote')
    .maybeSingle();
  const ek = teklifMesaji as {
    attachment_path: string | null;
    attachment_name: string | null;
  } | null;

  const turler = await etkinlikTurleri({ hepsi: true });
  const simdi = new Date();
  // Gunluk is `expired` yazana kadar suresi gecmis teklif "Bekliyor" kalir;
  // kartla ayni kural: belge "Süresi doldu" der.
  const durum: QuoteStatus =
    teklif.status === 'pending' && new Date(teklif.expires_at) < simdi
      ? 'expired'
      : teklif.status;

  const belge = pazaryeriTeklifBelgesi({
    teklifId: teklif.id,
    durum,
    olusturuldu: teklif.created_at,
    yanitlandi: teklif.responded_at,
    gecerlilikSonu: teklif.expires_at,
    tutar: Number(teklif.total_amount),
    paraBirimi: teklif.currency,
    kapsam: teklif.services_description ?? '',
    iptalKosulu: teklif.cancellation_policy,
    // Rezervasyonla ayni oncelik: teklifin kendi degeri, yoksa sohbetinki
    // (`on_quote_accepted_create_booking`).
    etkinlikGunu: teklif.event_date ?? konusma.event_date,
    baslangic: teklif.start_time ?? konusma.start_time,
    bitis: teklif.end_time ?? konusma.end_time,
    yer: teklif.location ?? konusma.location,
    etkinlikTuru: etiketle(turler, konusma.event_type),
    kisiSayisi: konusma.guest_count,
    saglayiciAdi,
    saglayiciTuru:
      saglayiciRolu === 'agency'
        ? 'Ajans'
        : saglayiciRolu === 'professional'
          ? 'Profesyonel'
          : null,
    musteriAdi,
    talepNo: (konusma.request_count ?? 1) > 1 ? teklif.request_no : null,
    sozlesmeAdi: ek?.attachment_path
      ? ek.attachment_name || 'Sözleşme.pdf'
      : null,
    simdi,
  });

  let pdf: Buffer;
  try {
    pdf = await pdfBelgesiUret(belge);
  } catch (e) {
    console.error('[teklif ozeti] pdf uretimi', e);
    return new Response('PDF şu an oluşturulamadı, tekrar dene.', {
      status: 500,
    });
  }

  const dosyaAdi = `kashe-teklif-ozeti-${teklifBelgeNo(teklif.id).toLowerCase()}.pdf`;
  return new Response(new Uint8Array(pdf), {
    status: 200,
    headers: {
      'Content-Type': 'application/pdf',
      'Content-Disposition': `attachment; filename="${dosyaAdi}"`,
      'Cache-Control': 'private, no-store',
    },
  });
}
