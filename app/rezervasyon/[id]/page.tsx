import { KASHE_SAAT_DILIMI, istanbulGunu } from '@/app/lib/tarih';
import { etiketle } from '@/app/lib/etkinlik-turu';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { paraBirimliMetin } from '@/app/lib/para';
import { createClient } from '@/app/lib/supabase-server';
import { redirect, notFound } from 'next/navigation';
import Link from 'next/link';
import { PanelKabugu } from '@/app/components/panel';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { Eyebrow } from '@/app/components/ui/eyebrow';
import { DurumKarti, type DurumSatiri } from '@/app/components/panel/durum-karti';
import { RezervasyonAksiyonlari } from './aksiyonlar';
import { getCrewContext } from '@/app/lib/org-context';
import { musteriMerkeziAcik, MERKEZ_YOLU } from '@/app/lib/musteri-merkezi';
import { saticiMerkeziAcik, ISLERIM_YOLU } from '@/app/lib/satici-merkezi';
import { canOwnForBusiness } from '@/app/lib/business-write';
import { SozlesmeBaglantisi } from '@/app/components/teklif/sozlesme-baglantisi';
import {
  tamAdAcanDurum,
  tamAdliKarsiTaraflar,
  tarafAdi,
} from '@/app/lib/kamu-adi';

type Props = {
  params: Promise<{ id: string }>;
};

type BookingDetay = {
  id: string;
  // FAZ 7c: dort eski sutun NULLABLE (teklif sekli); kod null'i acikca ele alir.
  quote_id: string | null;
  conversation_id: string | null;
  customer_id: string | null;
  professional_id: string | null;
  // FAZ 7c teklif sekli
  proposal_version_id: string | null;
  seller_provider_id: string | null;
  buyer_organization_id: string | null;
  event_id: string | null;
  event_date: string | null;
  start_time: string | null;
  end_time: string | null;
  event_type: string | null;
  location: string | null;
  guest_count: number | null;
  total_amount: number;
  currency: string;
  status: 'confirmed' | 'cancelled' | 'completed';
  created_at: string;
  cancelled_at: string | null;
  cancelled_by: string | null;
  cancellation_reason: string | null;
  completed_at: string | null;
  /** Duzeltme 12-F: satici tarihten once tamamlanma onayi istedi. */
  completion_requested_at: string | null;
  customer: {
    id: string;
    full_name: string | null;
    avatar_url: string | null;
    company_name: string | null;
    role: string;
  } | null;
  professional: {
    id: string;
    full_name: string | null;
    avatar_url: string | null;
    company_name: string | null;
    role: string;
    service_categories: { name_tr: string; slug: string } | null;
  } | null;
  quote: {
    id: string;
    services_description: string | null;
    cancellation_policy: string | null;
  } | null;
  /** FAZ 7c: teklif sekli — embed ipucu ZORUNLU (proposals <-> versions iki iliski). */
  surum: {
    version_no: number;
    total_amount: number | string;
    approved_by_name: string | null;
    approved_at: string | null;
    proposal: {
      id: string;
      title: string;
      client_name: string | null;
      client_email: string | null;
      rfp_id: string | null;
      seller_organization_id: string;
      seller: {
        display_name: string | null;
        account_type: string | null;
      } | null;
    } | null;
  } | null;
};

const TONES = [
  { bg: 'rgba(109,79,176,0.12)', fg: '#6D4FB0' }, // mor
  { bg: 'rgba(45,111,184,0.12)', fg: '#2D6FB8' }, // mavi
  { bg: 'rgba(181,133,31,0.12)', fg: '#B5851F' }, // altın
  { bg: 'rgba(250,11,150,0.12)', fg: '#FA0B96' }, // brand-accent
  { bg: 'rgba(31,138,95,0.12)', fg: '#1F8A5F' },  // yeşil
];

function pickTone(id: string) {
  let h = 0;
  for (let i = 0; i < id.length; i++) h = (h * 31 + id.charCodeAt(i)) & 0xffff;
  return TONES[h % TONES.length];
}

// Para bicimi TEK KAYNAK: app/lib/para.ts ("12.000 TL"). Yerel sembol
// eslemesi KALDIRILDI — iki sayfa iki farkli bicim uretiyordu.
function formatPrice(amount: number, currency: string) {
  return paraBirimliMetin(amount, currency);
}

function formatEventDate(iso: string | null): string {
  if (!iso) return 'Tarih belirlenmedi';
  const d = new Date(iso);
  return d.toLocaleDateString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  });
}

function formatEventTime(
  start: string | null,
  end: string | null
): string | null {
  if (!start) return null;
  const s = start.slice(0, 5);
  if (end) return `${s}–${end.slice(0, 5)}`;
  return s;
}

function formatDateTime(iso: string): string {
  const d = new Date(iso);
  return d.toLocaleString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });
}

const STATUS_STYLES = {
  confirmed: {
    label: 'Onaylandı',
    classes: 'bg-moss/10 text-moss border-moss/30',
  },
  completed: {
    label: 'Tamamlandı',
    classes: 'bg-ink-72/10 text-ink-72 border-ink-72/20',
  },
  cancelled: {
    label: 'İptal edildi',
    classes: 'bg-brand-ink/10 text-brand-ink border-brand-ink/30',
  },
} as const;

export async function generateMetadata({ params }: Props) {
  await params;
  return { title: 'Rezervasyon — Kashe' };
}

export default async function RezervasyonDetayPage({ params }: Props) {
  const { id } = await params;
  const supabase = await createClient();
  // FAZ 10b: etkinlik turu etiketleri `event_types` tablosundan
  // (pasif turler dahil; onbellekli tek okuma).
  const turler = await etkinlikTurleri({ hepsi: true });

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect(`/giris?redirect=/rezervasyon/${id}`);
  }

  // Suspension kontrolü — askıdaki kullanıcı rezervasyon detayına giremez
  const { data: suspensionCheck } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (suspensionCheck?.suspended_at) redirect('/askiya-alindi');

  const { data: bookingData } = await supabase
    .from('bookings')
    .select(
      `
      id, quote_id, conversation_id, customer_id, professional_id,
      proposal_version_id, seller_provider_id, buyer_organization_id, event_id,
      event_date, start_time, end_time, event_type, location, guest_count,
      total_amount, currency, status,
      created_at, cancelled_at, cancelled_by, cancellation_reason, completed_at,
      completion_requested_at,
      customer:profiles!bookings_customer_id_fkey (
        id, full_name, avatar_url, company_name, role
      ),
      professional:profiles!bookings_professional_id_fkey (
        id, full_name, avatar_url, company_name, role,
        service_categories!profiles_primary_category_id_fkey (name_tr, slug)
      ),
      quote:quotes!bookings_quote_id_fkey (
        id, services_description, cancellation_policy
      ),
      surum:proposal_versions!bookings_proposal_version_id_fkey (
        version_no, total_amount, approved_by_name, approved_at,
        proposal:proposals!proposal_versions_proposal_id_fkey (
          id, title, client_name, client_email, rfp_id, seller_organization_id,
          seller:organizations_public!proposals_seller_organization_id_fkey (
            display_name, account_type
          )
        )
      )
    `
    )
    .eq('id', id)
    .single();

  const booking = bookingData as unknown as BookingDetay | null;

  if (!booking) {
    notFound();
  }

  const isCustomer = !!booking.customer_id && booking.customer_id === user.id;
  const isProfessional =
    !!booking.professional_id && booking.professional_id === user.id;

  // FAZ 7c — teklif sekli: satici kurulus uyesi de gorebilir (proposals.view);
  // iptal/tamamlama yetkisi proposals.manage. RLS zaten suzuyor; burada taraf
  // tespiti gosterim ve 404 icin.
  const teklifSekli = !!booking.proposal_version_id;
  const saticiOrgId = booking.surum?.proposal?.seller_organization_id ?? null;
  const aliciOrgId = booking.buyer_organization_id ?? null;
  let isSellerOrg = false;
  let sellerOrgManage = false;
  // Tamamlayici 1: ALICI kurulus da gorur (events.view) ve iptal edebilir
  // (events.manage). Satici-only bloklar (ic maliyet, teklif editoru baglantisi)
  // bu dalda GIZLI kalir.
  let isBuyerOrg = false;
  let buyerOrgManage = false;
  let aliciKurulusAdi: string | null = null;
  if (teklifSekli && (saticiOrgId || aliciOrgId)) {
    const { orgs } = await getCrewContext();
    if (saticiOrgId) {
      const org = orgs.find((o) => o.id === saticiOrgId) ?? null;
      isSellerOrg = !!org?.canViewProposals;
      sellerOrgManage = !!org?.canManageProposals;
    }
    if (aliciOrgId) {
      const org = orgs.find((o) => o.id === aliciOrgId) ?? null;
      isBuyerOrg = !!org?.canViewEvents;
      buyerOrgManage = !!org?.canManageEvents;
      if (isBuyerOrg) aliciKurulusAdi = org?.name ?? null;
    }
  }

  if (!isCustomer && !isProfessional && !isSellerOrg && !isBuyerOrg) {
    notFound();
  }

  // Duzeltme 32-C: profesyonelin teklife ekledigi sozlesme dosyasi teklifin
  // sohbetteki mesaj satirinda durur (RLS: sohbeti gorebilen okur).
  let sozlesme: { path: string; name: string } | null = null;
  if (booking.quote_id && booking.conversation_id) {
    const { data: teklifMesaji } = await supabase
      .from('messages')
      .select('attachment_path, attachment_name')
      .eq('conversation_id', booking.conversation_id)
      .eq('quote_id', booking.quote_id)
      .eq('message_type', 'quote')
      .maybeSingle();
    const m = teklifMesaji as {
      attachment_path: string | null;
      attachment_name: string | null;
    } | null;
    if (m?.attachment_path) {
      sozlesme = {
        path: m.attachment_path,
        name: m.attachment_name || 'Sözleşme.pdf',
      };
    }
  }

  const viewer = isCustomer ? 'customer' : 'professional';
  const teklif = booking.surum?.proposal ?? null;
  // Teklif seklinde: satici kurulus uyesine musteri adi, aliciya kurulus adi.
  const otherParty = viewer === 'customer' ? booking.professional : booking.customer;
  // Kamu ad kurali (Duzeltme 05-E / 44): tam ad onayli / tamamlanmis
  // rezervasyonda; iptal satirinda yalniz bu kisiyle baska onayli rezervasyon
  // varsa (iletisim kapisiyla ayni olcut).
  const karsiTamAd =
    tamAdAcanDurum(booking.status) ||
    (!!otherParty?.id &&
      (await tamAdliKarsiTaraflar(supabase)).has(otherParty.id));
  const otherName = teklifSekli
    ? isSellerOrg
      ? teklif?.client_name?.trim() || 'Müşteri'
      : teklif?.seller?.display_name?.trim() || 'Kuruluş'
    : tarafAdi(otherParty, karsiTamAd, 'İsimsiz');

  const initials = otherName
    .split(' ')
    .map((s) => s[0])
    .filter(Boolean)
    .slice(0, 2)
    .join('')
    .toUpperCase();

  const tone = pickTone(otherParty?.id ?? booking.id);
  // Duzeltme 12-F: onayli ama tamamlanma onayi bekleyen is ayri etiketle
  const tamamlamaIstendi =
    booking.status === 'confirmed' && !!booking.completion_requested_at;
  const statusStyle = tamamlamaIstendi
    ? { label: 'Onay bekliyor', classes: 'bg-moss/10 text-moss border-moss/30' }
    : STATUS_STYLES[booking.status];
  const tarihGeldi =
    !!booking.event_date && booking.event_date.slice(0, 10) <= istanbulGunu();
  const cancelledByCustomer = booking.cancelled_by === booking.customer_id;
  // Duzeltme 12-G: saglayici tarafinin iptali musteriye yorum hakki verir.
  // Yalniz sohbet sekli: teklif seklinde iptal eden kurulus uyesi burada
  // ayirt edilemez (yetki veritabaninda: fn_duz03_tamamlanmis_rezervasyon_var).
  const saticiIptali =
    !teklifSekli &&
    booking.status === 'cancelled' &&
    !!booking.cancelled_by &&
    !cancelledByCustomer &&
    booking.cancelled_by === booking.professional_id;
  // Duzeltme 15-A (bulgu 128): musteri hesabinda rezervasyonlar "Etkinliklerim"
  // merkezinde; geri baglantisi rezervasyonun durdugu sekmeye doner.
  // Duzeltme 16-B: teklif sekli rezervasyon da ALICI tarafinda merkezdedir
  // (alici kisi ya da alici kurulusun uyesi); satici kurulus uyesi degil.
  const aliciBakisi = teklifSekli
    ? (isCustomer || isBuyerOrg) && !isSellerOrg
    : viewer === 'customer';
  const merkezeDon = aliciBakisi && (await musteriMerkeziAcik());
  // Duzeltme 15-B (bulgu 129): profesyonelin KENDI rezervasyonu "Islerim"de.
  const islerimeDon =
    !teklifSekli &&
    viewer === 'professional' &&
    booking.professional_id === user.id &&
    (await saticiMerkeziAcik());
  const merkezSekmesi =
    booking.status === 'confirmed'
      ? '?sekme=yaklasan'
      : booking.status === 'completed'
        ? '?sekme=tamamlanan'
        : '';
  const backHref = merkezeDon
    ? `${MERKEZ_YOLU}${merkezSekmesi}`
    : islerimeDon
      ? `${ISLERIM_YOLU}${merkezSekmesi}`
      : teklifSekli || viewer === 'customer'
        ? '/rezervasyonlarim'
        : '/takvimim';
  const backLabel = merkezeDon
    ? 'Etkinliklerim'
    : islerimeDon
      ? 'İşlerim'
      : teklifSekli || viewer === 'customer'
        ? 'Rezervasyonlarım'
        : 'Takvimim';

  /**
   * YORUM CAGRISI (Duzeltme 01 / #28).
   *
   * Is tamamlandiktan sonra musteriyi yoruma goturen tek tiklik yol yoktu;
   * e-posta disinda cagri yoktu. Kosullar:
   *   - rezervasyon `completed`
   *   - bakan kisi MUSTERI (kendi hesabi ya da kurum adina `canOwnForBusiness`)
   *   - saglayici belli (eski sekilde `professional_id`, teklif seklinde
   *     `seller_provider_id`)
   * Yorum zaten varsa cagri "Yorumun yayinda" olur. `reviews`'ta musteri
   * kendi satirini RLS ile okur; baska kimsenin yorumu sorgulanmaz.
   */
  let yorumCagrisi: { href: string; etiket: string } | null = null;
  if (booking.status === 'completed' || saticiIptali) {
    const saglayiciId = booking.professional_id ?? booking.seller_provider_id;
    const musteriId = booking.customer_id;
    const musteriTarafi =
      isCustomer || (!!musteriId && (await canOwnForBusiness(musteriId)));
    if (saglayiciId && musteriId && musteriTarafi) {
      const { data: yorumSatirlari } = await supabase
        .from('reviews')
        .select('id')
        .eq('provider_id', saglayiciId)
        .eq('customer_id', musteriId)
        .limit(1);
      const yorumVar = (yorumSatirlari ?? []).length > 0;
      yorumCagrisi = yorumVar
        ? { href: `/p/${saglayiciId}#yorumlar`, etiket: 'Yorumun yayında →' }
        : {
            href: `/p/${saglayiciId}?yorum=1`,
            etiket: saticiIptali ? 'Deneyimini yorumla →' : 'Yorum bırak →',
          };
    }
  }

  /**
   * ILETISIM (Duzeltme 12-I, bulgu 120). Sohbetteki kilitle ayni kural ve
   * ayni kaynak: `get_contact_info` iki taraf arasinda onayli ya da
   * tamamlanmis BIR rezervasyon varsa satir dondurur, yoksa hic dondurmez.
   * Bu yuzden iptal edilmis bir rezervasyonun sayfasinda da, ayni kisiyle
   * baska aktif is varsa iletisim gorunur (sohbet paneliyle tutarli).
   * Teklif seklinde (sohbetsiz) kurulus iletisimi teklif ekranindadir.
   */
  let karsiIletisim: { email: string | null; phone: string | null } | null = null;
  if (!teklifSekli && otherParty?.id) {
    const { data: iletisimVerisi } = await supabase
      .rpc('get_contact_info', { p_profile_id: otherParty.id })
      .maybeSingle();
    karsiIletisim =
      (iletisimVerisi as { email: string | null; phone: string | null } | null) ?? null;
  }
  const iletisimAcik = !!karsiIletisim;

  // D1b-2: calisma sayfasi panel kabugunda; menu ve hesap karti tek
  // yerden (app/lib/panel-kabuk.ts).
  /**
   * DURUM OZETI (Duzeltme 21-B, gorsel dil; 14-C karari A). Is merkezlerindeki
   * durum kartinin ayni kalibi: rezervasyonun nerede durdugu tek bakista
   * okunur. Yeni veri YOK; satirlar yukarida hesaplanan bayraklardan gelir.
   * Alttaki bloklar (iptal kaydi, tamamlanma, etkinlik, tutar) degismedi.
   */
  const yorumYayinda = yorumCagrisi?.etiket === 'Yorumun yayında →';
  const ozetSatirlari: DurumSatiri[] = [
    { metin: 'Teklif onaylandı, rezervasyon oluştu', tamam: true },
  ];
  if (!teklifSekli) {
    ozetSatirlari.push(
      iletisimAcik
        ? {
            // Iptal edilen rezervasyonda iletisim, ayni iki kisi arasinda
            // baska bir onayli / tamamlanmis is varsa acik kalir (12-I kurali);
            // nedeni yazilmazsa satir celiskili okunuyordu (onizleme turu 21).
            metin:
              booking.status === 'cancelled'
                ? 'İletişim bilgileri açık: aynı kişiyle onaylı ya da tamamlanmış başka bir işin var'
                : 'İletişim bilgileri iki taraf için açık',
            tamam: true,
          }
        : { metin: 'İletişim bilgileri kapalı', tamam: false }
    );
  }
  if (booking.status === 'cancelled') {
    ozetSatirlari.push({ metin: 'Rezervasyon iptal edildi', tamam: false });
  } else {
    ozetSatirlari.push(
      booking.event_date
        ? {
            metin: tarihGeldi
              ? `Etkinlik günü geldi: ${formatEventDate(booking.event_date)}`
              : `Etkinlik günü: ${formatEventDate(booking.event_date)}`,
            // Erken tamamlanan iste (musteri onayiyla) gun gelmemis olsa da
            // adim kapanmistir; yoksa biten is %80 gorunuyordu (tur 21).
            tamam: tarihGeldi || booking.status === 'completed',
          }
        : { metin: 'Etkinlik tarihi henüz belirlenmedi', tamam: false }
    );
    ozetSatirlari.push(
      booking.status === 'completed'
        ? { metin: 'İş tamamlandı', tamam: true }
        : tamamlamaIstendi
          ? {
              metin: aliciBakisi
                ? 'Tamamlandığı bildirildi; onayın bekleniyor'
                : 'Tamamlandığı bildirildi; müşterinin onayı bekleniyor',
              tamam: false,
            }
          : { metin: 'İş tamamlanınca burada işaretlenir', tamam: false }
    );
  }
  if (yorumCagrisi) {
    ozetSatirlari.push(
      yorumYayinda
        ? { metin: 'Yorumun yayında', tamam: true }
        : { metin: 'Yorumun bekleniyor', tamam: false }
    );
  }
  const ozetBasligi =
    booking.status === 'cancelled'
      ? 'Rezervasyon iptal edildi'
      : booking.status === 'completed'
        ? 'İş tamamlandı'
        : tamamlamaIstendi
          ? 'Tamamlanma onayı bekleniyor'
          : tarihGeldi
            ? 'Etkinlik günü geldi'
            : 'Rezervasyon onaylı';
  // Iptal edilen iste ilerleme cizgisi bos kalir (yarim dolu cizgi "suruyor" okunur).
  const ozetIlerleme =
    booking.status === 'cancelled'
      ? 0
      : (ozetSatirlari.filter((s) => s.tamam).length / ozetSatirlari.length) * 100;

  const kabuk = await panelKabukProps();

  return (
    <PanelKabugu {...kabuk}>
      <div className="max-w-3xl">
          {/* Geri linki */}
          <Link
            href={backHref}
            className="inline-flex items-center gap-2 font-mono text-[10px] uppercase tracking-[0.18em] text-ink-72 hover:text-brand-ink transition-colors mb-6"
          >
            <span>←</span>
            {backLabel}
          </Link>

          {/* HEADER */}
          <div className="bg-card border border-line rounded-2xl p-6 md:p-8 mb-6">
            {/* Telefonda dikey: avatar+ad ustte, rozet altinda; sm+ yan yana. */}
            {/* D1b-4: D1b-3 baslik karti deseni — sol sutun 20 rem altina
                inmez, yer kalmayinca durum rozeti ikinci satira sarar. */}
            <div className="flex items-start justify-between gap-4 flex-wrap">
              <div className="flex items-start gap-3 sm:gap-5 min-w-0 flex-1 basis-80">
              <div className="shrink-0">
                {otherParty?.avatar_url ? (
                  /* eslint-disable-next-line @next/next/no-img-element */
                  <img
                    src={otherParty.avatar_url}
                    alt={otherName}
                    className="w-16 h-16 rounded-full object-cover border border-line"
                  />
                ) : (
                  <div
                    className="w-16 h-16 rounded-full flex items-center justify-center font-display font-semibold text-xl"
                    style={{ background: tone.bg, color: tone.fg }}
                  >
                    {initials}
                  </div>
                )}
              </div>
              <div className="min-w-0 flex-1">
                <Eyebrow variant="inline" className="mb-2">
                  {teklifSekli
                    ? isSellerOrg
                      ? 'Müşteri'
                      : 'Kuruluş'
                    : viewer === 'customer'
                      ? 'Profesyonel'
                      : 'Müşteri'}
                </Eyebrow>
                {teklifSekli ? (
                  <div className="flex items-center gap-2 flex-wrap">
                    <p className="font-display font-semibold text-2xl text-ink break-words">
                      {otherName}
                    </p>
                    {/* Hesap turu: alici, karsisindakinin ajans mi kurum mu
                        oldugunu adindan anlamiyordu. */}
                    {!isSellerOrg && teklif?.seller?.account_type && (
                      <span className="font-mono text-[9px] uppercase tracking-[0.12em] text-ink-72 bg-paper-2 border border-line px-2 py-0.5 rounded-full">
                        {teklif.seller.account_type === 'agency'
                          ? 'Ajans'
                          : 'Kurumsal'}
                      </span>
                    )}
                  </div>
                ) : (
                  <Link
                    href={viewer === 'customer' ? `/p/${otherParty?.id}` : '#'}
                    className="font-display font-semibold text-2xl text-ink hover:text-brand-ink transition-colors block"
                  >
                    {otherName}
                  </Link>
                )}
                {teklifSekli && (
                  <>
                    <p className="text-sm text-ink-72 mt-1">
                      {teklif?.title ?? 'Teklif'}
                    </p>
                    {isBuyerOrg && aliciKurulusAdi && (
                      <p className="text-sm text-ink-72">
                        Kuruluşunuz adına · {aliciKurulusAdi}
                      </p>
                    )}
                    {/* Musteri e-postasi YALNIZ kurulus uyesine */}
                    {isSellerOrg && teklif?.client_email && (
                      <p className="text-sm text-ink-72">
                        {teklif.client_email}
                      </p>
                    )}
                    {booking.surum && (
                      <p className="font-mono text-[11px] uppercase tracking-[0.14em] text-ink-72 mt-1">
                        Teklif sürümü {booking.surum.version_no}
                        {booking.surum.approved_at
                          ? ` · Onaylayan: ${booking.surum.approved_by_name ?? 'Müşteri'} · ${formatDateTime(booking.surum.approved_at)}`
                          : ''}
                      </p>
                    )}

                    {/* Kaynaga donus baglantilari — yalniz erisimi olana. */}
                    <div className="mt-2 flex items-center gap-3 flex-wrap text-sm">
                      {isBuyerOrg && teklif?.rfp_id && (
                        <Link
                          href={`/kurumsal/rfp/${teklif.rfp_id}`}
                          className="kashe-tap text-brand-ink hover:underline"
                        >
                          Teklif talebine git →
                        </Link>
                      )}
                      {/* Satici dalinda ayrica baglanti YOK: asagidaki
                          "Teklife git" karti (kalemler, surumler, ic maliyet)
                          zaten ayni yere goturuyor; ikisi birden tekrardi. */}
                    </div>
                  </>
                )}
                {viewer === 'customer' &&
                  booking.professional?.service_categories && (
                    <p className="font-mono text-[11px] uppercase tracking-[0.14em] text-ink-72 mt-1">
                      {booking.professional.service_categories.name_tr}
                    </p>
                  )}
                </div>
              </div>
              <span
                className={`shrink-0 px-3 py-1 rounded-full text-[11px] font-mono uppercase tracking-[0.14em] border ${statusStyle.classes}`}
              >
                {statusStyle.label}
              </span>
            </div>
          </div>

          {/* DURUM OZETI (Duzeltme 21-B) */}
          <div className="mb-6">
            <DurumKarti
              baslik={ozetBasligi}
              tamam={booking.status === 'completed'}
              ilerleme={ozetIlerleme}
              satirlar={ozetSatirlari}
              kutular={[
                {
                  etiket: 'Tutar',
                  // 375 px'te "3.000" ve "TL" iki satira bolunuyordu (tur 21).
                  deger: (
                    <span className="whitespace-nowrap">
                      {formatPrice(booking.total_amount, booking.currency)}
                    </span>
                  ),
                },
              ]}
            />
          </div>

          {/* İPTAL DETAYI (varsa) */}
          {booking.status === 'cancelled' && (
            <div className="bg-brand-ink/[0.04] border border-brand-ink/20 rounded-2xl p-5 md:p-6 mb-6">
              <Eyebrow variant="inline" className="mb-2 text-brand-ink">
                İptal kaydı
              </Eyebrow>
              <p className="text-sm text-ink leading-relaxed">
                {cancelledByCustomer
                  ? 'Müşteri'
                  : teklifSekli
                    ? 'Kuruluş'
                    : 'Profesyonel'}{' '}
                bu rezervasyonu iptal etti.
                {booking.cancelled_at && (
                  <>
                    {' '}
                    <span className="text-ink-72">
                      ({formatDateTime(booking.cancelled_at)})
                    </span>
                  </>
                )}
              </p>
              {booking.cancellation_reason && (
                <p className="text-sm text-ink-72 mt-2 leading-relaxed">
                  <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-50 block mb-1">
                    Sebep
                  </span>
                  {booking.cancellation_reason}
                </p>
              )}
              {/* Duzeltme 12-G: saglayici iptalinde musteri yorumlayabilir */}
              {saticiIptali && yorumCagrisi && (
                <Link
                  href={yorumCagrisi.href}
                  className="kashe-tap inline-block mt-3 font-display font-semibold text-sm text-brand-ink hover:underline"
                >
                  {yorumCagrisi.etiket}
                </Link>
              )}
            </div>
          )}

          {/* TAMAMLANMA KAYDI */}
          {booking.status === 'completed' && booking.completed_at && (
            <div className="bg-moss/[0.06] border border-moss/25 rounded-2xl p-5 md:p-6 mb-6 flex items-start gap-3">
              <svg width="20" height="20" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" className="shrink-0 mt-0.5" aria-hidden="true">
                <circle cx="12" cy="12" r="10" stroke="var(--color-moss)" strokeWidth="1.5" />
                <path d="M8 12.5l3 3 5-6" stroke="var(--color-moss)" strokeWidth="1.8" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
              <div className="min-w-0">
                <p className="text-sm text-ink font-medium">
                  İş tamamlandı.
                </p>
                <p className="text-xs text-ink-72 mt-0.5">
                  {formatDateTime(booking.completed_at)}
                </p>
                {/* Duzeltme 01 (#28): yorum cagrisi yalniz musteri tarafinda. */}
                {yorumCagrisi && (
                  <Link
                    href={yorumCagrisi.href}
                    className="kashe-tap inline-block mt-2 font-display font-semibold text-sm text-brand-ink hover:underline"
                  >
                    {yorumCagrisi.etiket}
                  </Link>
                )}
              </div>
            </div>
          )}

          {/* ETKİNLİK DETAY */}
          <div className="bg-card border border-line rounded-2xl p-6 md:p-8 mb-6">
            <Eyebrow variant="inline" className="mb-5">
              Etkinlik
            </Eyebrow>
            <dl className="grid grid-cols-1 sm:grid-cols-2 gap-x-8 gap-y-5">
              <div>
                <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                  Tarih
                </dt>
                <dd className="text-base text-ink">
                  {formatEventDate(booking.event_date)}
                </dd>
              </div>
              {formatEventTime(booking.start_time, booking.end_time) && (
                <div>
                  <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                    Saat
                  </dt>
                  <dd className="text-base text-ink">
                    {formatEventTime(booking.start_time, booking.end_time)}
                  </dd>
                </div>
              )}
              {booking.event_type && (
                <div>
                  <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                    Tür
                  </dt>
                  <dd className="text-base text-ink">
                    {etiketle(turler, booking.event_type)}
                  </dd>
                </div>
              )}
              {booking.location && (
                <div>
                  <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                    Lokasyon
                  </dt>
                  <dd className="text-base text-ink">{booking.location}</dd>
                </div>
              )}
              {booking.guest_count !== null && (
                <div>
                  <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                    Kişi sayısı
                  </dt>
                  <dd className="text-base text-ink">{booking.guest_count}</dd>
                </div>
              )}
            </dl>

            {/* Revizyon R9.3: takvim dosyasi (.ics). Tarihsiz ya da iptal
                edilmis rezervasyonda gosterilmez. Dosyada kisi adi, tutar
                ve iletisim bilgisi yoktur. */}
            {booking.event_date && booking.status !== 'cancelled' && (
              <p className="mt-6 text-sm text-ink-72">
                <a
                  href={`/rezervasyon/${booking.id}/takvim`}
                  download
                  title="Bu rezervasyonu takvim dosyası olarak indir"
                  className="text-brand-ink hover:text-ink underline"
                >
                  Takvime ekle
                </a>{' '}
                · Google Takvim, Apple Takvim ve Outlook ile açılır.
              </p>
            )}
          </div>

          {/* HİZMET AÇIKLAMASI (quote'tan) */}
          {booking.quote?.services_description && (
            <div className="bg-card border border-line rounded-2xl p-6 md:p-8 mb-6">
              <Eyebrow variant="inline" className="mb-3">
                Hizmet kapsamı
              </Eyebrow>
              <p className="text-sm text-ink leading-relaxed whitespace-pre-wrap">
                {booking.quote.services_description}
              </p>
            </div>
          )}

          {/* İPTAL POLİTİKASI (quote'tan) */}
          {booking.quote?.cancellation_policy && (
            <div className="bg-paper-2 border border-line rounded-2xl p-6 md:p-7 mb-6">
              <Eyebrow variant="inline" className="mb-3">
                İptal politikası
              </Eyebrow>
              <p className="text-sm text-ink-72 leading-relaxed whitespace-pre-wrap">
                {booking.quote.cancellation_policy}
              </p>
            </div>
          )}

          {/* FİYAT */}
          <div className="bg-card border border-line rounded-2xl p-6 md:p-8 mb-6">
            <div className="flex items-center justify-between gap-4">
              <Eyebrow variant="inline">Anlaşılan tutar</Eyebrow>
              <p className="font-display font-semibold text-2xl text-ink">
                {formatPrice(booking.total_amount, booking.currency)}
              </p>
            </div>
            <p className="text-xs text-ink-50 mt-3 leading-relaxed">
              Rezervasyon {formatDateTime(booking.created_at)} tarihinde
              onaylandı.
            </p>
            {/* Duzeltme 32-A: pazaryeri teklifinin ozeti (PDF). Ajans teklif
                dosyasindan acilan rezervasyonda `quote_id` bos; cizilmez.
                Duzeltme 32-C: yaninda profesyonelin sozlesme dosyasi (varsa). */}
            {booking.quote_id && (
              <div className="mt-3 flex items-center gap-x-5 gap-y-2 flex-wrap">
                <a
                  href={`/teklif-ozeti/${booking.quote_id}`}
                  download
                  className="kashe-tap inline-flex items-center gap-1.5 text-sm font-display font-semibold text-brand-ink hover:underline"
                >
                  Teklif özeti (PDF)
                  <span aria-hidden="true">↓</span>
                </a>
                {sozlesme && booking.conversation_id && (
                  <SozlesmeBaglantisi
                    conversationId={booking.conversation_id}
                    path={sozlesme.path}
                    name={sozlesme.name}
                    className="kashe-tap inline-flex items-center gap-1.5 text-sm font-display font-semibold text-brand-ink hover:underline disabled:opacity-50"
                  />
                )}
              </div>
            )}
          </div>

          {/* İLETİŞİM — Duzeltme 12-I (sohbet sekli) */}
          {!teklifSekli && (
            <div className="bg-card border border-line rounded-2xl p-6 md:p-8 mb-6">
              <Eyebrow variant="inline" className="mb-3">
                İletişim
              </Eyebrow>
              {iletisimAcik ? (
                karsiIletisim?.phone || karsiIletisim?.email ? (
                  <dl className="grid grid-cols-1 sm:grid-cols-2 gap-x-8 gap-y-4">
                    {karsiIletisim?.phone && (
                      <div>
                        <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                          Telefon
                        </dt>
                        <dd className="text-base text-ink">
                          <a
                            href={`tel:${karsiIletisim.phone.replace(/\s+/g, '')}`}
                            className="hover:text-brand-ink hover:underline"
                          >
                            {karsiIletisim.phone}
                          </a>
                        </dd>
                      </div>
                    )}
                    {karsiIletisim?.email && (
                      <div className="min-w-0">
                        <dt className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-50 mb-1">
                          E-posta
                        </dt>
                        <dd className="text-base text-ink break-all">
                          <a
                            href={`mailto:${karsiIletisim.email}`}
                            className="hover:text-brand-ink hover:underline"
                          >
                            {karsiIletisim.email}
                          </a>
                        </dd>
                      </div>
                    )}
                  </dl>
                ) : (
                  <p className="text-sm text-ink-72">
                    {otherName} iletişim bilgisi eklememiş; sohbetten yazabilirsin.
                  </p>
                )
              ) : (
                <p className="text-sm text-ink-72 leading-relaxed">
                  {booking.status === 'cancelled'
                    ? 'Rezervasyon iptal edildiği için iletişim bilgileri kapandı. '
                    : ''}
                  Telefon ve e-posta, onaylı bir rezervasyon varken iki taraf için
                  açılır; yeni bir anlaşma için sohbetten devam edebilirsin.
                </p>
              )}
            </div>
          )}

          {/* TEKLİFE GİT — FAZ 7c, yalniz kurulus uyesine */}
          {teklifSekli && isSellerOrg && teklif?.id && (
            <Link
              href={`/ajans/teklifler/${teklif.id}`}
              className="block bg-card border border-line rounded-2xl p-5 mb-6 hover:border-brand-ink transition-colors group"
            >
              <div className="flex items-center justify-between gap-4">
                <div>
                  <p className="font-display font-semibold text-base text-ink group-hover:text-brand-ink transition-colors">
                    Teklife git
                  </p>
                  <p className="text-xs text-ink-72 mt-0.5">
                    Kalemler, sürümler ve iç maliyet
                  </p>
                </div>
                <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink inline-flex items-center gap-1 transition-transform group-hover:translate-x-1">
                  Aç
                  <span>→</span>
                </span>
              </div>
            </Link>
          )}

          {/* KONUŞMAYA GİT — yalniz eski sekil (teklif seklinde sohbet yok) */}
          {booking.conversation_id && (
          <Link
            href={`/mesajlar/${booking.conversation_id}`}
            className="block bg-card border border-line rounded-2xl p-5 mb-6 hover:border-brand-ink transition-colors group"
          >
            <div className="flex items-center justify-between gap-4">
              <div className="flex items-center gap-3">
                <div className="w-10 h-10 rounded-full bg-brand-ink/10 flex items-center justify-center">
                  <svg width="18" height="18" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg" aria-hidden="true">
                    <path d="M21 11.5a8.38 8.38 0 01-.9 3.8 8.5 8.5 0 01-7.6 4.7 8.38 8.38 0 01-3.8-.9L3 21l1.9-5.7a8.38 8.38 0 01-.9-3.8 8.5 8.5 0 014.7-7.6 8.38 8.38 0 013.8-.9h.5a8.48 8.48 0 018 8v.5z" stroke="var(--color-brand-ink)" strokeWidth="1.5" strokeLinecap="round" strokeLinejoin="round" />
                  </svg>
                </div>
                <div>
                  <p className="font-display font-semibold text-base text-ink group-hover:text-brand-ink transition-colors">
                    Konuşmaya git
                  </p>
                  <p className="text-xs text-ink-72 mt-0.5">
                    Mesajlaşma + teklif geçmişi
                  </p>
                </div>
              </div>
              <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink inline-flex items-center gap-1 transition-transform group-hover:translate-x-1">
                Aç
                <span>→</span>
              </span>
            </div>
          </Link>
          )}

          {/* AKSİYONLAR — iptal/tamamlama.
              Teklif seklinde: iptal musteri (customer_id) veya satici kurulus
              proposals.manage; tamamlama yalniz satici kurulus proposals.manage
              (action tarafinda da dogrulanir, RLS asil kapi). */}
          {booking.status === 'confirmed' &&
            (teklifSekli ? (
              sellerOrgManage || isCustomer || buyerOrgManage ? (
                // Tamamlama saticida; alici kurulus ve musteri iptal eder ve
                // (Duzeltme 12-F) saticinin tamamlanma istegini onaylar.
                <RezervasyonAksiyonlari
                  bookingId={booking.id}
                  viewer={sellerOrgManage ? 'professional' : 'customer'}
                  cancellationPolicy={null}
                  tarihGeldi={tarihGeldi}
                  tamamlamaIstendi={tamamlamaIstendi}
                  onaylayabilir={!sellerOrgManage && (isCustomer || buyerOrgManage)}
                />
              ) : null
            ) : (
              <RezervasyonAksiyonlari
                bookingId={booking.id}
                viewer={viewer}
                cancellationPolicy={booking.quote?.cancellation_policy ?? null}
                tarihGeldi={tarihGeldi}
                tamamlamaIstendi={tamamlamaIstendi}
                onaylayabilir={isCustomer}
              />
            ))}
        </div>
    </PanelKabugu>
  );
}
