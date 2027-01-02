import { createClient } from '@/app/lib/supabase-server';
import { gosterilecekAd } from '@/app/lib/kamu-adi';
import { redirect, notFound } from 'next/navigation';
import Link from 'next/link';
import { TopNav } from '@/app/components/sections/top-nav';
import { KonusmaDetay } from './konusma-detay';
import { KarsiTarafPaneli } from './karsi-taraf-paneli';
import { iptalGecmisleri } from '@/app/lib/iptal-gecmisi';
import {
  SOHBET_KAPALI_BILGISI,
  sohbetKapaliMi,
  teklifGoruldu,
} from '@/app/lib/teklif-ucreti';
import type { Message } from '@/app/lib/types';
import type { Quote } from '../quotes-data';
import { getTeamContext } from '@/app/lib/business-write';
import { kurulusumunId, OWNER_SEED } from '@/app/lib/uyelik';
import { briefSatirlari } from '@/app/lib/brief-ozet';
import {
  BRIEF_OZEL_ETIKETLER,
  BRIEF_TERCIH_UYE_ADI,
} from '@/app/lib/brief-anahtarlari';
import { DurumKarti } from '@/app/components/panel/durum-karti';
import { simdiMs } from '@/app/lib/premium';
import { istanbulGunu, tarihMetni } from '@/app/lib/tarih';
import { etiketle } from '@/app/lib/etkinlik-turu';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { talepPlanYolu } from '@/app/lib/talep-plan';
import { getBudgetRangeLabel } from '../data';
import { VurguEtiketi } from '@/app/components/ui/vurgu-etiketi';
import {
  sohbetDurumu,
  teklifDosyasiOzeti,
  type SohbetRezervasyonu,
} from '@/app/lib/sohbet-durumu';

type ConversationParticipant = {
  id: string;
  full_name: string | null;
  avatar_url: string | null;
  company_name: string | null;
  role: string;
  bio: string | null;
  last_seen_at: string | null;
  turkish_cities: { name: string } | null;
  service_categories: { slug: string } | null;
};

type ConversationRow = {
  id: string;
  customer_id: string;
  professional_id: string;
  event_date: string | null;
  event_type: string | null;
  location: string | null;
  guest_count: number | null;
  budget_range: string | null;
  start_time: string | null;
  end_time: string | null;
  /** Duzeltme 12-B: sohbetteki talep sayisi. */
  request_count: number | null;
  /** A2: kategoriye ozel brief cevaplari (jsonb; `brief-config.ts` anahtarlari). */
  brief_data: Record<string, unknown> | null;
  customer: ConversationParticipant | null;
  professional: ConversationParticipant | null;
};

/**
 * GUNCEL TALEBIN NOTU (Duzeltme 30-A): musteri tarafinin, saglayici tarafi
 * yanit vermeden ONCE yazdigi metinler (talep formundaki serbest metin sohbetin
 * ilk mesaji olarak gonderilir; `app/mesajlar/actions.ts`).
 *
 * Ayni sohbette yeni talep acildiysa not o talebin satirindan SONRA baslar.
 * Sinir iki sistem satirindan taninir; ikisini de yalniz `sistem_mesaji_ekle`
 * yazar (goc 20261106160000): "Yeni talep #n ..." ve takvim simgesiyle
 * baslayan "Rezervasyon talebi" satiri.
 * Metin degisirse sonuc bozulmaz, yalniz ilk talebin notuna duser.
 *
 * En cok uc mesaj, 600 karakter. Teklif karti ya da saglayici tarafinin
 * mesaji blogu bitirir; sonraki yazisma talep notu sayilmaz.
 */
const TALEP_SINIRI_ONEKLERI = ['Yeni talep #', '📅 Rezervasyon talebi'];
function guncelTalepNotu(
  mesajlar: Message[],
  saglayiciTarafi: Set<string>
): string | null {
  let bas = 0;
  mesajlar.forEach((m, i) => {
    if (
      m.message_type === 'system' &&
      TALEP_SINIRI_ONEKLERI.some((o) => (m.body ?? '').startsWith(o))
    ) {
      bas = i + 1;
    }
  });
  const parcalar: string[] = [];
  for (const m of mesajlar.slice(bas)) {
    if (m.message_type === 'system' || m.message_type === 'file') continue;
    if (m.message_type === 'quote' || saglayiciTarafi.has(m.sender_id)) break;
    const metin = (m.body ?? '').trim();
    if (metin) parcalar.push(metin);
    if (parcalar.length === 3) break;
  }
  const not = parcalar.join(' ').slice(0, 600).trim();
  return not || null;
}

/**
 * SEKME BASLIGI (Duzeltme 01 / #26).
 *
 * Birkac konusma sekmesi acikken hepsi ayni "Mesajlar — Kashe" basligini
 * tasiyordu. Baslik karsi tarafin ADIYLA yazilir; e-posta/telefon gibi PII
 * SORGULANMAZ (yalniz ad ve sirket adi okunur). Erisimi olmayan ya da
 * bulunamayan konusmada genel baslik kalir (sayfa zaten 404 verir).
 */
export async function generateMetadata({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const genel = { title: 'Mesajlar — Kashe' };
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return genel;

  const { data } = await supabase
    .from('conversations')
    .select(
      `customer_id, professional_id,
       customer:profiles!conversations_customer_id_fkey (full_name, company_name, role),
       professional:profiles!conversations_professional_id_fkey (full_name, company_name, role)`
    )
    .eq('id', id)
    .maybeSingle();

  type KonusmaTarafi = {
    full_name: string | null;
    company_name: string | null;
    role: string | null;
  };
  const konusma = data as unknown as {
    customer_id: string;
    professional_id: string;
    customer: KonusmaTarafi | null;
    professional: KonusmaTarafi | null;
  } | null;
  if (!konusma) return genel;

  // Musteri tarafindaysa karsi taraf profesyonel, degilse musteri. Kurum ekip
  // uyeligi burada cozulmez (ek sorgu olurdu); o durumda da musteri KENDISI
  // olmadigi icin profesyonel adi dogru karsi taraftir.
  const karsi =
    konusma.customer_id === user.id ? konusma.professional : konusma.customer;

  /**
   * Duzeltme 11-F1 (bulgu 85): sekme basligi TAM ADI yaziyordu
   * ("Mesaj — Eda Bozkurt — Kashe") ama sayfa basligi "Eda B." idi.
   * Kamu ad kurali (Duzeltme 05-E) baslikta da gecerli: ayni yardimci ve
   * AYNI kapi — onayli / tamamlanmis rezervasyon varsa tam ad.
   */
  const { data: rezervasyonlar } = await supabase
    .from('bookings')
    .select('id')
    .eq('conversation_id', id)
    .in('status', ['confirmed', 'completed'])
    .limit(1);
  const tamAd = (rezervasyonlar ?? []).length > 0;

  const ad =
    karsi?.company_name?.trim() ||
    gosterilecekAd(karsi?.role ?? null, karsi?.full_name ?? null, tamAd) ||
    null;
  return ad ? { title: `Mesaj — ${ad} — Kashe` } : genel;
}

export default async function KonusmaPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const { id } = await params;
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    redirect(`/giris?redirect=/mesajlar/${id}`);
  }

  // Suspension kontrolü — askıdaki kullanıcı mesajlaşamaz
  const { data: suspensionCheck } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .single();
  if (suspensionCheck?.suspended_at) redirect('/askiya-alindi');

  // Kurumsal ekip bağlamı — tek sorgu. teamBusinessIds = tüm üyelikler (görünürlük);
  // canWriteSet = owner+manager (kurum adına yazma → pasiflik kalkar).
  const { teamBusinessIds, canWriteSet } = await getTeamContext();

  const { data: convData } = await supabase
    .from('conversations')
    .select(
      `
      id, customer_id, professional_id,
      event_date, event_type, location, guest_count, budget_range, brief_data,
      start_time, end_time, request_count,
      customer:customer_id (
        id, full_name, avatar_url, company_name, role, bio, last_seen_at,
        turkish_cities(name),
        service_categories!profiles_primary_category_id_fkey(slug)
      ),
      professional:professional_id (
        id, full_name, avatar_url, company_name, role, bio, last_seen_at,
        turkish_cities(name),
        service_categories!profiles_primary_category_id_fkey(slug)
      )
      `
    )
    .eq('id', id)
    .single();

  if (!convData) {
    notFound();
  }

  const conv = convData as unknown as ConversationRow;

  // Bu konuşmaya atanmış profesyoneller (junction)
  const { data: assigneeRows } = await supabase
    .from('conversation_assignees')
    .select('professional_id')
    .eq('conversation_id', id);

  const assignedIds = (assigneeRows ?? []).map((r) => r.professional_id);
  const isAssignedPro = assignedIds.includes(user.id);
  const isTeam =
    conv.customer_id !== user.id &&
    teamBusinessIds.includes(conv.customer_id);
  // owner/manager üye → kurum adına yazma yetkisi (pasiflik kalkar)
  const canWrite = isTeam && canWriteSet.has(conv.customer_id);

  // Erişim kontrolü — sahibi ajans, müşteri, atanan profesyonel VEYA kurum ekip üyesi
  if (
    conv.customer_id !== user.id &&
    conv.professional_id !== user.id &&
    !isAssignedPro &&
    !isTeam
  ) {
    notFound();
  }

  const isCustomer = conv.customer_id === user.id;
  // Kurum üyesi müşteri-tarafı sayılır → karşı taraf = profesyonel (kendi kurumu değil)
  const isCustomerSide = isCustomer || isTeam;
  const other = isCustomerSide ? conv.professional : conv.customer;
  const teamBusinessName = isTeam
    ? conv.customer?.company_name || conv.customer?.full_name || 'Kurum'
    : null;

  if (!other) {
    notFound();
  }

  // Mesajları çek
  const { data: messagesData } = await supabase
    .from('messages')
    .select('*')
    .eq('conversation_id', id)
    .order('created_at', { ascending: true });

  const messages = (messagesData || []) as Message[];

  // Gönderen isim haritası — mesajlarda GERÇEKTEN görünen tüm gönderenleri kapsar
  // (geçmişte atanmış ama sonradan ayrılmış profesyoneller dahil).
  // Değer: { name, agencyTag } — agencyTag, ajans adına yazan pro'larda dolu.
  const senderNames: Record<
    string,
    { name: string; agencyTag: string | null }
  > = {};

  function profileName(p: {
    full_name: string | null;
    company_name: string | null;
    role: string;
  }): string {
    return p.role === 'business' && p.company_name
      ? p.company_name
      : p.full_name || 'İsimsiz';
  }

  // Konuşma sahibi ajans mı? Etiket olarak adını kullanacağız.
  const ownerIsAgency = conv.professional?.role === 'agency';
  const agencyLabel = ownerIsAgency ? profileName(conv.professional!) : null;

  // Duzeltme 44: gonderenlerin ham profilleri; ad kurali rezervasyon kapisi
  // bilindikten sonra (asagida) uygulanir.
  const gonderenProfilleri: {
    id: string;
    full_name: string | null;
    company_name: string | null;
    role: string;
  }[] = [];

  // Önce elimizdeki katılımcıları ekle (ekstra sorgu gerektirmez)
  for (const p of [conv.customer, conv.professional]) {
    if (p) {
      senderNames[p.id] = { name: profileName(p), agencyTag: null };
      gonderenProfilleri.push(p);
    }
  }

  // Mesajlardaki benzersiz gönderenlerden haritada olmayanları topla
  const missingSenderIds = Array.from(
    new Set(
      messages
        .filter((m) => m.message_type !== 'system')
        .map((m) => m.sender_id)
    )
  ).filter((sid) => !senderNames[sid]);

  if (missingSenderIds.length > 0) {
    const { data: extraProfiles } = await supabase
      .from('profiles')
      .select('id, full_name, company_name, role')
      .in('id', missingSenderIds);

    (extraProfiles ?? []).forEach((p) => {
      senderNames[p.id] = { name: profileName(p), agencyTag: null };
      gonderenProfilleri.push(p);
    });
  }

  // Ajans etiketi (Seçenek A): konuşma sahibi ajanssa, müşteri ve ajansın
  // kendisi dışındaki tüm gönderenler ajans adına yazan pro'lardır.
  if (ownerIsAgency && agencyLabel) {
    for (const sid of Object.keys(senderNames)) {
      if (sid !== conv.customer_id && sid !== conv.professional_id) {
        senderNames[sid].agencyTag = agencyLabel;
      }
    }
  }

  // Attribution (kurum-DIŞI görünüm): viewer PRO ise, kurum ekip üyelerinin (müşteri
  // tarafı, katılımcı olmayan gönderenler) adı KURUM adıyla gösterilir — üye adı sızmaz.
  // Kurum-içi görünümde (owner + üyeler) üyenin gerçek adı görünmeye devam eder.
  const viewerIsProfessional = conv.professional_id === user.id || isAssignedPro;
  const customerIsBusiness = conv.customer?.role === 'business';
  if (viewerIsProfessional && customerIsBusiness && !ownerIsAgency && conv.customer) {
    const orgName = profileName(conv.customer);
    for (const sid of Object.keys(senderNames)) {
      if (sid !== conv.customer_id && sid !== conv.professional_id) {
        senderNames[sid] = { name: orgName, agencyTag: null };
      }
    }
  }

  // Quote'ları çek — sadece bu konuşmadaki, message_type='quote' olanlar zaten quote_id taşıyor
  const quoteIds = messages
    .filter((m) => m.message_type === 'quote' && m.quote_id)
    .map((m) => m.quote_id as string);

  const quotesById: Record<string, Quote> = {};
  if (quoteIds.length > 0) {
    const { data: quotesData } = await supabase
      .from('quotes')
      .select('*')
      .in('id', quoteIds);

    (quotesData || []).forEach((q) => {
      quotesById[q.id] = q as Quote;
    });
  }

  // Teklif ucreti Asama A: musteri tarafi sohbeti acinca teklif tutarlarini
  // gormus olur (veritabani yalniz musteri tarafinin cagrisini isaretler).
  if (!viewerIsProfessional && quoteIds.length > 0) {
    await teklifGoruldu(supabase, quoteIds);
  }

  // Yazisma kapisi: saglayici tarafina, musteri teklifi gorene ya da yazana
  // kadar mesaj gonderemeyecegi soylenir (kurali veritabani uygular).
  const yazismaKapali = viewerIsProfessional
    ? await sohbetKapaliMi(supabase, conv.id)
    : false;

  // İLETİŞİM GATE (komisyon-kritik) — telefon yalnızca gerçek anlaşmada açılır.
  // Anlaşma = bu konuşmaya bağlı onaylı/tamamlanmış rezervasyon (bookings).
  // Kilitliyken telefon client'a HİÇ gitmez (data katmanı, görsel gizleme değil).
  // Bu konuşmadaki tüm rezervasyonlar (id + quote_id + status):
  //  - contactUnlocked (iletişim gate): confirmed/completed varsa açılır
  //  - bookingIdByQuoteId (köprü): kabul edilmiş teklif kartından /rezervasyon/[id]
  // Duzeltme 32-E: ajansin teklif dosyasi (sohbetin guncel talebine bagli) ve
  // ondan dogan rezervasyon RPC'den gelir: musteri taslak surumu RLS ile
  // okuyamaz, RPC son GONDERILEN surumun ozetini doner. Goc uygulanmamis
  // ortamda RPC hata verir; ozet bos kalir, sayfa eskisi gibi davranir.
  // Duzeltme 33: musterinin iptal gecmisi yalniz saglayici tarafinda sorulur
  // (veritabani da yalniz musterinin talep gonderdigi saglayiciya yanit verir).
  const [{ data: convBookings }, { data: dosyaVerisi }, iptaller] = await Promise.all([
    supabase
      .from('bookings')
      .select(
        'id, quote_id, status, completed_at, cancelled_at, cancelled_by, customer_id, professional_id, completion_requested_at, created_at, event_date'
      )
      .eq('conversation_id', id),
    supabase.rpc('conversation_proposal_state', { p_conversation_id: id }),
    isCustomerSide
      ? Promise.resolve(new Map<string, number>())
      : iptalGecmisleri(supabase, [conv.customer_id]),
  ]);
  const iptalSayisi = isCustomerSide
    ? null
    : (iptaller.get(conv.customer_id) ?? null);
  const dosyaOzeti = teklifDosyasiOzeti(dosyaVerisi);

  // Teklif dosyasinin onayli / tamamlanmis rezervasyonu da iletisimi acar
  // (`get_contact_info` ayni kurali veritabaninda uygular).
  const contactUnlocked =
    (convBookings ?? []).some(
      (b) => b.status === 'confirmed' || b.status === 'completed'
    ) || dosyaOzeti.iletisimAcik;
  /**
   * Duzeltme 05-E: tam ad ayni kapiyla acilir. Rezervasyon yoksa bireysel
   * profesyonel "Ad S." gorunur (panel basligi, sohbet basligi, avatar alt
   * metni — hepsi bu tek degerden beslenir).
   */
  const karsiTarafAdi =
    gosterilecekAd(other.role, other.full_name, contactUnlocked) ||
    other.full_name;
  /**
   * Duzeltme 44: balonlarin ustundeki GONDEREN adlari da ayni kapiya baglanir.
   * Rezervasyon yokken KARSI taraftan yazan kisinin adi "Ad S." olur (musteri,
   * kurum yetkilisi, profesyonel); bakanin kendi tarafindaki adlar (kendisi,
   * ekip arkadaslari) ve kurulus unvanlari degismez. Kurum adiyla degistirilmis
   * satirlar (yukaridaki "attribution") oldugu gibi kalir.
   */
  if (!contactUnlocked) {
    for (const p of gonderenProfilleri) {
      if (p.id === user.id) continue;
      const musteriTarafindan =
        p.id === conv.customer_id ||
        (p.id !== conv.professional_id && !ownerIsAgency && customerIsBusiness);
      if (musteriTarafindan === isCustomerSide) continue;
      const mevcut = senderNames[p.id];
      if (mevcut && mevcut.name === profileName(p)) {
        senderNames[p.id] = {
          ...mevcut,
          name: gosterilecekAd(p.role, p.full_name, false) || mevcut.name,
        };
      }
    }
  }
  // Telefon/e-posta embed'den değil RPC'den gelir: profiles.email/phone authenticated
  // rolüne kapalı (PII adım 2b). get_contact_info aynı kuralı (onaylı/tamamlanmış
  // rezervasyon) veritabanında da uygular; kilitliyken hiç çağrılmaz.
  let otherContact: { email: string | null; phone: string | null } | null = null;
  if (contactUnlocked) {
    const { data: contactData } = await supabase
      .rpc('get_contact_info', { p_profile_id: other.id })
      .maybeSingle();
    otherContact = (contactData as { email: string | null; phone: string | null } | null) ?? null;
  }
  const bookingIdByQuoteId: Record<string, string> = {};
  for (const b of convBookings ?? []) {
    if (b.quote_id) bookingIdByQuoteId[b.quote_id] = b.id;
  }

  /**
   * A2 — kategoriye ozel brief alanlari. Etiketler `brief-config.ts`ten;
   * seritte zaten olan bes alan ve `message` atlanir. Istemciye HAZIR
   * satirlar gider (sunucu modulu istemciye girmez).
   */
  // Kategori her zaman PROFESYONELIN kategorisidir (brief o kategorinin
  // formuyla dolduruldu); karsi tarafa gore secilirse profesyonel kendi
  // ekraninda ham anahtar gorur (musteri kategorisiz).
  const briefAlanlari = briefSatirlari(
    conv.brief_data,
    conv.professional?.service_categories?.slug ?? null
  );

  /**
   * YORUM CAGRISI (Duzeltme 01 / #28) — yalniz MUSTERI tarafinda.
   *
   * Tespit METIN ESLESTIRMEYLE DEGIL rezervasyon satiriyla yapilir: konusmanin
   * `completed` rezervasyonu varsa, cagri o rezervasyonun `completed_at`
   * zamanindan SONRAKI ilk sistem mesajinin altina cizilir (tamamlama
   * mesajini yazan eylem ayni islemde ekliyor). Musteri kendi rezervasyonunu
   * ve kendi yorumunu RLS ile okur.
   *
   * Duzeltme 12-G (bulgu 117): profesyonelin IPTAL ettigi onayli is de yorum
   * hakki verir (veritabani kurali fn_duz03_tamamlanmis_rezervasyon_var);
   * cagri iptal sistem satirinin altina asilir.
   */
  let yorumCagrisi: { href: string; etiket: string } | null = null;
  // Duzeltme 23-A: durum ozetindeki yorum satiri ayni karardan beslenir.
  let yorumDurumu: 'yok' | 'bekliyor' | 'yayinda' = 'yok';
  let tamamlanmaZamani: string | null = null;
  type YorumluRezervasyon = {
    status: string;
    completed_at: string | null;
    cancelled_at: string | null;
    cancelled_by: string | null;
    customer_id: string | null;
    professional_id: string | null;
  };
  const yorumluRezervasyonlar = (convBookings ?? []) as YorumluRezervasyon[];
  const tamamlanan =
    yorumluRezervasyonlar.find((b) => b.status === 'completed' && b.completed_at) ??
    yorumluRezervasyonlar.find(
      (b) =>
        b.status === 'cancelled' &&
        !!b.cancelled_at &&
        !!b.cancelled_by &&
        b.cancelled_by === (b.professional_id ?? conv.professional_id)
    );
  if (isCustomerSide && tamamlanan) {
    const saglayiciId = tamamlanan.professional_id ?? conv.professional_id;
    const musteriId = tamamlanan.customer_id;
    // Kurum adina bakan uye yalniz yazma yetkisi varsa yorum birakabilir.
    const yorumYazabilir = isCustomer || canWrite;
    if (saglayiciId && musteriId && yorumYazabilir) {
      const { data: yorumSatirlari } = await supabase
        .from('reviews')
        .select('id')
        .eq('provider_id', saglayiciId)
        .eq('customer_id', musteriId)
        .limit(1);
      const yorumVar = (yorumSatirlari ?? []).length > 0;
      yorumDurumu = yorumVar ? 'yayinda' : 'bekliyor';
      tamamlanmaZamani =
        tamamlanan.status === 'completed'
          ? tamamlanan.completed_at
          : tamamlanan.cancelled_at;
      yorumCagrisi = yorumVar
        ? { href: `/p/${saglayiciId}#yorumlar`, etiket: 'Yorumun yayında →' }
        : {
            href: `/p/${saglayiciId}?yorum=1`,
            etiket:
              tamamlanan.status === 'completed'
                ? 'Yorum bırak →'
                : 'Deneyimini yorumla →',
          };
    }
  }

  /**
   * ISIN DURUMU (Duzeltme 23-A; gorsel dil, bulgu 151). Sohbetin guncel isi
   * dort adimda: talep, teklif, rezervasyon, tamamlanma. YENI SORGU YOK:
   * teklifler ve rezervasyonlar yukarida zaten okundu (rezervasyon sorgusuna
   * iki kolon eklendi). Kural is merkezleriyle ayni (`app/lib/sohbet-durumu.ts`).
   */
  const durum = sohbetDurumu({
    sohbetId: conv.id,
    talepSayisi: conv.request_count,
    teklifler: Object.values(quotesById),
    rezervasyonlar: (convBookings ?? []) as unknown as SohbetRezervasyonu[],
    musteriTarafi: isCustomerSide,
    yorum: yorumDurumu,
    simdi: simdiMs(),
    bugun: istanbulGunu(),
    teklifDosyasi: dosyaOzeti.dosya,
  });

  // Profesyonel mi tespit et (teklif gönderme yetkisi — owner kalıyor)
  const isProfessional = conv.professional_id === user.id;

  // Duzeltme 18-B: teklif formundaki "Yer" il + ilce + mekan secicisi; il
  // listesi yalniz teklif verebilen tarafa yuklenir.
  const { data: illerData } =
    isProfessional || isAssignedPro
      ? await supabase.from('turkish_cities').select('id, name').order('name')
      : { data: null };
  const iller = (illerData ?? []) as { id: number; name: string }[];

  // Sahibi ajans mı? (atama dropdown'ı sadece ona görünür)
  const isOwnerAgency =
    conv.professional_id === user.id && conv.professional?.role === 'agency';

  // Owner ajansın ekip üyeleri (atama dropdown'ı için).
  // FAZ 10a: uyelik `organization_memberships`'ten okunur. Kurulusun kendi
  // hesabi (`owner_seed`) listede YOK; atama yalniz PROFESYONEL uyeye yapilir
  // (`assignConversation` ayni kumeyi dogrular).
  let teamMembers: { id: string; full_name: string | null }[] = [];
  /**
   * BU TALEBI KASHE AI'DA PLANLA (Duzeltme 30-A; Fahri satir 37, bulgu 160).
   * Dogrudan gelen talebin ayrintilari (tur, tarih, yer, kisi, saat, butce,
   * brief alanlari, musterinin notu) sihirbaza metin olarak gider ve analiz
   * kendiliginden baslar; ajans hicbirini yeniden yazmaz. Adres kurali teklif
   * talebi (RFP) ekranindakiyle ayni (`app/lib/talep-plan.ts`).
   *
   * Yalniz talebi alan AJANS hesabinda ve kurulusta `events.manage` varken
   * (sihirbaz etkinligi kurulus adina acar). Musteri tarafinda, atanan
   * profesyonelde ve isi tamamlanmis sohbette cizilmez. Yeni okuma: tek yetki
   * sorusu (uye listesiyle es zamanli); tur etiketleri onbellekli.
   */
  let planlaYolu: string | null = null;
  if (isOwnerAgency) {
    const orgId = await kurulusumunId(supabase, user.id);
    if (orgId) {
      const [{ data: membersData }, { data: etkinlikYonetir }] =
        await Promise.all([
          supabase
            .from('organization_memberships')
            .select(
              `legacy_source,
           uye:profiles!organization_memberships_user_id_fkey (id, full_name, role)`
            )
            .eq('organization_id', orgId)
            .eq('status', 'active'),
          supabase.rpc('has_org_permission', {
            p_org_id: orgId,
            p_permission: 'events.manage',
          }),
        ]);

      if (etkinlikYonetir === true && !durum.tamam) {
        const turler = await etkinlikTurleri({ hepsi: true });
        const talepNotu = guncelTalepNotu(
          messages,
          new Set<string>([conv.professional_id, ...assignedIds])
        );
        planlaYolu = talepPlanYolu(orgId, [
          [
            etiketle(turler, conv.event_type),
            tarihMetni(conv.event_date),
            conv.location,
            conv.guest_count ? `${conv.guest_count} kişi` : null,
          ]
            .filter(Boolean)
            .join(', '),
          conv.start_time
            ? `Saat: ${conv.start_time.slice(0, 5)}${
                conv.end_time ? `–${conv.end_time.slice(0, 5)}` : ''
              }`
            : null,
          conv.budget_range
            ? `Bütçe: ${getBudgetRangeLabel(conv.budget_range) ?? conv.budget_range}`
            : null,
          // "Tercih edilen ekip uyesi" bir KISI adidir; planlama metnine
          // (Kashe AI analizine) girmez. Sohbetteki seritte gorunmeye devam eder.
          ...briefAlanlari
            .filter((a) => a.etiket !== BRIEF_OZEL_ETIKETLER[BRIEF_TERCIH_UYE_ADI])
            .slice(0, 8)
            .map((a) => `${a.etiket}: ${a.deger}`),
          talepNotu ? `Müşterinin notu: ${talepNotu}` : null,
        ], conv.id);
      }

      teamMembers = ((membersData ?? []) as unknown as {
        legacy_source: string | null;
        uye: { id: string; full_name: string | null; role: string } | null;
      }[])
        .filter((m) => m.legacy_source !== OWNER_SEED)
        .map((m) => m.uye)
        .filter(
          (u): u is { id: string; full_name: string | null; role: string } =>
            !!u && u.role === 'professional'
        )
        .map((u) => ({ id: u.id, full_name: u.full_name }));
    }
  }

  /**
   * BU TALEPTEN KURULAN IS (Duzeltme 32-D; Fahri satir 46). Talep sihirbazda
   * planlaninca etkinlik bu sohbete baglanir; etkinlikten acilan teklif
   * dosyasinin alicisi da bu sohbetin musterisi olur. Ajans hesabi buradan
   * etkinlige ve teklif dosyasina doner. RLS kurulusun yetkisine gore suzer
   * (yetki yoksa bos doner, satir cizilmez).
   *
   * Duzeltme 32-E: yalniz sohbetin GUNCEL talebinden kurulanlar gosterilir
   * (`source_request_no`). Teklif dosyasiyla yanitlanan talepten sonra gelen
   * yeni talepte onceki isin etkinligi "bu talep icin kuruldu" diye gorunmez.
   */
  const guncelTalepNo = conv.request_count ?? 1;
  let talepIsi: {
    etkinlik: { id: string; baslik: string | null } | null;
    teklif: { id: string; durum: string } | null;
  } | null = null;
  if (isOwnerAgency) {
    const [{ data: etkinlikSatiri }, { data: teklifSatiri }] = await Promise.all([
      supabase
        .from('events')
        .select('id, title')
        .eq('source_conversation_id', conv.id)
        .eq('source_request_no', guncelTalepNo)
        .order('created_at', { ascending: false })
        .limit(1)
        .maybeSingle(),
      supabase
        .from('proposals')
        .select('id, status')
        .eq('source_conversation_id', conv.id)
        .eq('source_request_no', guncelTalepNo)
        .order('created_at', { ascending: false })
        .limit(1)
        .maybeSingle(),
    ]);
    const e = etkinlikSatiri as { id: string; title: string | null } | null;
    const t = teklifSatiri as { id: string; status: string } | null;
    if (e || t) {
      talepIsi = {
        etkinlik: e ? { id: e.id, baslik: e.title } : null,
        teklif: t ? { id: t.id, durum: t.status } : null,
      };
    }
  }

  return (
    <>
      <TopNav />
      <main className="min-h-screen bg-paper px-4 md:px-12 py-4 md:py-8">
        <div className="max-w-6xl mx-auto">
          <Link
            href="/mesajlar"
            className="font-mono text-xs uppercase tracking-[0.16em] text-ink-72 hover:text-brand-ink transition-colors inline-flex items-center gap-1.5 mb-3 md:mb-4"
          >
            ← Tüm mesajlar
          </Link>

          {yazismaKapali && (
            <p className="mb-4 rounded-lg border border-line bg-card px-4 py-3 text-sm text-ink-72">
              {SOHBET_KAPALI_BILGISI}
            </p>
          )}

          <div className="grid grid-cols-1 md:grid-cols-[1fr_280px] gap-6">
            <div className="min-w-0">
              <KonusmaDetay
                conversationId={conv.id}
                currentUserId={user.id}
                isProfessional={isProfessional}
                isAssignedPro={isAssignedPro}
                isOwnerAgency={isOwnerAgency}
                isTeam={isTeam}
                canWrite={canWrite}
                teamBusinessName={teamBusinessName}
                assignedIds={assignedIds}
                teamMembers={teamMembers}
                senderNames={senderNames}
                other={{
                  id: other.id,
                  full_name: karsiTarafAdi,
                  avatar_url: other.avatar_url,
                  company_name: other.company_name,
                  role: other.role,
                }}
                categorySlug={other.service_categories?.slug ?? null}
                viewerRole={isCustomerSide ? 'customer' : 'professional'}
                eventDate={conv.event_date}
                eventType={conv.event_type}
                location={conv.location}
                guestCount={conv.guest_count}
                budgetRange={conv.budget_range}
                briefAlanlari={briefAlanlari}
                initialMessages={messages}
                initialQuotes={quotesById}
                bookingIdByQuoteId={bookingIdByQuoteId}
                yorumCagrisi={yorumCagrisi}
                tamamlanmaZamani={tamamlanmaZamani}
                teklifVarsayilanlari={{
                  eventDate: conv.event_date,
                  startTime: conv.start_time,
                  endTime: conv.end_time,
                  location: conv.location,
                }}
                talepSayisi={conv.request_count ?? 1}
                iller={iller}
                planlaYolu={planlaYolu}
                talepIsi={talepIsi}
                durumOzeti={{
                  baslik: durum.baslik,
                  tamam: durum.tamam,
                  vurgu: durum.vurgu,
                  rezervasyonId: durum.rezervasyonId,
                }}
              />
            </div>

            {/* Sag sutun (dar ekranda sohbetin altinda): once isin durumu,
                sonra konusulan kisi. Dar ekranda durum basligi ayrica sohbetin
                ustundeki ince seritte (KonusmaDetay). */}
            <div className="space-y-4 md:sticky md:top-24 md:self-start min-w-0">
              <section aria-label="İşin durumu">
                <VurguEtiketi>
                  {durum.talepNo > 1
                    ? `İşin durumu · talep #${durum.talepNo}`
                    : 'İşin durumu'}
                </VurguEtiketi>
                <div className="mt-2.5">
                  <DurumKarti
                    baslik={durum.baslik}
                    tamam={durum.tamam}
                    ilerleme={durum.ilerleme}
                    satirlar={durum.satirlar}
                    altAlan={
                      durum.rezervasyonId ? (
                        <Link
                          href={`/rezervasyon/${durum.rezervasyonId}`}
                          className="kashe-tap text-sm font-medium text-brand-ink hover:underline"
                        >
                          Rezervasyonu aç →
                        </Link>
                      ) : undefined
                    }
                  />
                </div>
              </section>

              <KarsiTarafPaneli
                other={{
                  id: other.id,
                  full_name: karsiTarafAdi,
                  avatar_url: other.avatar_url,
                  company_name: other.company_name,
                  role: other.role,
                  bio: other.bio,
                  phone: otherContact?.phone ?? null,
                  email: otherContact?.email ?? null,
                  city: other.turkish_cities?.name ?? null,
                  last_seen_at: other.last_seen_at,
                }}
                viewerRole={isCustomerSide ? 'customer' : 'professional'}
                contactUnlocked={contactUnlocked}
                iptalNedeniyle={
                  !contactUnlocked &&
                  (convBookings ?? []).some((b) => b.status === 'cancelled')
                }
                iptalSayisi={iptalSayisi}
              />
            </div>
          </div>
        </div>
      </main>
    </>
  );
}