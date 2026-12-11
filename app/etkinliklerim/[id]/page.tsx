import { notFound, redirect } from 'next/navigation';
import Link from 'next/link';
import { BaglantiBekleme } from '@/app/components/ui/baglanti-bekleme';
import { SuspendedNotice } from '@/app/components/suspended-notice';
import { TopNav } from '@/app/components/sections/top-nav';
import { getCachedUser } from '@/app/lib/auth';
import { createClient } from '@/app/lib/supabase-server';
import { STATUS_LABELS as TALEP_DURUMLARI } from '@/app/teklif-taleplerim/page';
import { LISTING_STATUS_OPTIONS } from '@/app/ilanlar/listings-data';
import { getCrewContext } from '@/app/lib/org-context';
import {
  REZERVASYON_DURUM_ETIKETLERI,
  TEKLIF_DURUM_ETIKETLERI,
  paraMetni,
} from '@/app/ajans/teklifler/teklif-data';
import { formatPrice } from '@/app/lib/profile-helpers';
import { panelMenusu } from '@/app/lib/panel-menu';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import { PanelKabugu } from '@/app/components/panel';
import { GorevListesi } from '@/app/components/gorevler/gorev-listesi';
import { GorevModuluKapali } from '@/app/components/gorevler/gorev-modul-kapali';
import { EtkinlikTedarikcileri } from '@/app/components/tedarikci/etkinlik-tedarikcileri';
import {
  etkinlikTedarikcileri,
  tedarikciSecenekleri,
} from '@/app/lib/tedarikci-data';
import { tedarikciMaliyetListele } from '@/app/lib/tedarikci-actions';
import { AKTIF_DURUMLAR } from '@/app/lib/tedarikci';
import { AktiviteAkisi } from '@/app/components/gorevler/aktivite-akisi';
import { gorevleriGetir, atanabilirler } from '@/app/lib/gorev-data';
import { zamanMetni } from '@/app/lib/tarih';
import { kamuAdi } from '@/app/lib/kamu-adi';
import { RFP_DURUM_ETIKETLERI } from '@/app/kurumsal/rfp/rfp-data';

/** Butce araligi — ham sayi degil, formatPrice ile Kashe para bicimi. */
function butceMetni(
  min: number | null,
  max: number | null
): string {
  const a = min != null ? formatPrice(min) : '';
  const b = max != null ? formatPrice(max) : '';
  if (a && b) return a === b ? a : `${a} – ${b}`;
  return a || b || 'Belirtilmedi';
}
import { AdayPaneli } from './aday-paneli';
import { EkipPaneli } from './ekip-paneli';
import { EtkinlikIptal } from './etkinlik-iptal';
import {
  CALISMA_TERCIHI_ANAHTARI,
  calismaTercihiMi,
} from '@/app/lib/calisma-tercihi';
import type {
  EkipRolBloku,
  EkipSatiri,
  EkipUyesi,
  KapsamSatiri,
  UyeKarti,
} from './ekip-data';
import { getWritableBusinesses } from '@/app/lib/business-write';
import {
  baslangicFiyati,
  gerekceEtiketleri,
  turBeyaniVar,
  TUR_BEYANI_ETIKETI,
  kapsamYuzdesi,
  kisaGunEtiketi,
  uyumYuzdesi,
  type AdayKarti,
  type AdayKosu,
  type AdayRolGrubu,
  type AdaySaglayici,
  type AdaySatiri,
} from './aday-data';

export const metadata = {
  title: 'Etkinlik — Kashe',
};

const DURUM_ETIKETLERI: Record<string, string> = {
  draft: 'Taslak',
  confirmed: 'Onaylandı',
  matching: 'Eşleştiriliyor',
  booked: 'Rezerve',
  running: 'Devam ediyor',
  completed: 'Tamamlandı',
  cancelled: 'İptal',
};

const MEKAN_ETIKETLERI: Record<string, string> = {
  confirmed: 'Mekan belli',
  searching: 'Mekan aranıyor',
  not_needed: 'Mekan gerekmiyor',
};

const ACILIYET_ETIKETLERI: Record<string, string> = {
  urgent: 'Acil',
  flexible: 'Esnek',
};

/**
 * Ilan durum etiketleri. Kaynak `listings-data.ts` — ilan alan adlarinin ve
 * sabitlerinin yasadigi, istemciye bagli OLMAYAN modul. (Sekme listesi
 * `ilanlarim-listesi.tsx` icinde ama o dosya `'use client'`; oradan sunucu
 * bilesenine import etmek sayfa verisi toplamayi kiriyor.)
 */
const ILAN_DURUMLARI: Record<string, string> = Object.fromEntries(
  LISTING_STATUS_OPTIONS.map((o) => [o.key, o.label])
);

type Gereksinim = {
  id: string;
  quantity: number;
  is_required: boolean;
  sort_order: number | null;
  notes: string | null;
  service_roles: {
    id: number;
    slug: string;
    name_tr: string;
    legacy_category_id: number | null;
  } | null;
};

type Etkinlik = {
  id: string;
  /** FAZ 6/P1: eslestirmeyi yalniz sahip calistirir. */
  owner_user_id: string;
  /** FAZ 7b: kurulusa ait etkinlikte "Teklif talebi ac" (RFP) baglantisi. */
  organization_id: string | null;
  title: string | null;
  event_type: string;
  start_date: string | null;
  end_date: string | null;
  is_date_flexible: boolean;
  city_id: number | null;
  district: string | null;
  venue_status: string | null;
  participant_count: number | null;
  budget_min: number | null;
  budget_max: number | null;
  urgency: string | null;
  status: string;
  extra: Record<string, unknown> | null;
  spec_version_id: string | null;
  event_types: { name_tr: string } | null;
  turkish_cities: { name: string } | null;
  event_requirements: Gereksinim[] | null;
  event_spec_versions: { version_no: number } | null;
};

/**
 * Duzeltme 29-E: sayfanin her sunucu ciziminde degisen damga. Istemci
 * panelleri, eylem sonrasi yeni agacin gelip gelmedigini bununla anlar
 * (`useTazelemeBekcisi`).
 */
function sunucuDamgasiUret(): string {
  return Date.now().toString(36);
}

function gunMetni(g: string): string {
  return new Date(g + 'T00:00:00Z').toLocaleDateString('tr-TR', {
    day: 'numeric',
    month: 'long',
    year: 'numeric',
    timeZone: 'UTC',
  });
}

/** Bos parametreler atlanarak sorgu dizesi kurar. */
function sorguDizesi(girdiler: [string, string | number | null | undefined][]) {
  const p = new URLSearchParams();
  for (const [k, v] of girdiler) {
    if (v === null || v === undefined || v === '') continue;
    p.set(k, String(v));
  }
  const qs = p.toString();
  return qs ? `?${qs}` : '';
}

export default async function EtkinlikDetayPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<{ sekme?: string; eslestir?: string }>;
}) {
  const { id } = await params;
  const { sekme: sekmeParam, eslestir: eslestirParam } = await searchParams;
  const supabase = await createClient();

  const user = await getCachedUser();
  if (!user) redirect(`/giris?redirect=/etkinliklerim/${id}`);

  // `role` D3 ile eklendi: ajans adayindaki "Teklif Al" dugmesi
  // `currentUserIsProfessional` bekliyor. Yeni sorgu acilmadi.
  //
  // Duzeltme 22-B: sayfanin okumalari uc DALGA halinde ES ZAMANLI gider
  // (olcum ve gerekce: `docs/sahne/duzeltme-22-plan.md`). Onceden otuza yakin
  // sorgu SIRAYLA bekleniyordu; sekme degisimi 5 - 6 saniye suruyordu.
  // Dalga 1: aski kontrolu + etkinlik (ikisi de yalniz oturuma bagli).
  const [{ data: suspensionCheck }, { data }] = await Promise.all([
    supabase
      .from('profiles')
      .select('suspended_at, role')
      .eq('id', user.id)
      .single(),
    // RLS: sahip / kurulus events.view / admin. Yetkisiz kullanici icin satir gelmez.
    supabase
      .from('events')
      .select(
        `
        *,
        event_types (name_tr),
        turkish_cities (name),
        event_spec_versions (version_no),
        event_requirements (
          id, quantity, is_required, sort_order, notes,
          service_roles (id, slug, name_tr, legacy_category_id)
        )
      `
      )
      .eq('id', id)
      .maybeSingle(),
  ]);
  if (suspensionCheck?.suspended_at) return <SuspendedNotice />;

  if (!data) notFound();
  const etkinlik = data as unknown as Etkinlik;

  const turAdi = etkinlik.event_types?.name_tr ?? etkinlik.event_type;
  const sehirAdi = etkinlik.turkish_cities?.name ?? null;
  const gereksinimler = [...(etkinlik.event_requirements ?? [])].sort(
    (a, b) => (a.sort_order ?? 0) - (b.sort_order ?? 0)
  );

  // FAZ 4c/P3 — bagli kayitlar. RLS ne gosteriyorsa o (kendi/kurulus/admin);
  // bag kurulmamis kayitlar burada gorunmez.
  type BagliTalep = {
    id: string;
    status: string;
    created_at: string;
    recipient_count: number;
    category_id: number | null;
    service_categories: { name_tr: string } | null;
  };
  type BagliIlan = {
    id: string;
    title: string;
    status: string;
    created_at: string;
  };
  type BagliSohbet = {
    id: string;
    professional_id: string;
    last_message_at: string | null;
    profiles: { full_name: string | null; company_name: string | null } | null;
  };
  // Tamamlayici 1: etkinlige bagli rezervasyon (teklif sekli). RLS suzer —
  // satici kurulus, alici kurulus ve musteri gorur.
  type BagliRezervasyon = {
    id: string;
    status: string;
    total_amount: number | string;
    currency: string;
    surum: {
      proposal: {
        seller: { display_name: string | null } | null;
      } | null;
    } | null;
  };

  // Dalga 2 (Duzeltme 22-B): yalniz etkinlik kimligine bagli okumalar birlikte:
  // bagli kayitlar, eslestirme kosulari, kurulus baglami ve ekip.
  const [
    talepRes,
    ilanRes,
    sohbetRes,
    rezervasyonRes,
    kosuRes,
    ekipBaglami,
    ekipRes,
  ] = await Promise.all([
    supabase
      .from('quote_requests')
      .select(
        'id, status, created_at, recipient_count, category_id, service_categories(name_tr)'
      )
      .eq('event_id', id)
      .order('created_at', { ascending: false }),
    supabase.from('listings').select('id, title, status, created_at').eq('event_id', id),
    supabase
      .from('conversations')
      .select(
        'id, professional_id, last_message_at, profiles!conversations_professional_id_fkey(full_name, company_name)'
      )
      .eq('event_id', id),
    // Embed ipucu ZORUNLU: proposals <-> proposal_versions iki iliski tasir.
    supabase
      .from('bookings')
      .select(
        `id, status, total_amount, currency,
         surum:proposal_versions!bookings_proposal_version_id_fkey (
           proposal:proposals!proposal_versions_proposal_id_fkey (
             seller:organizations_public!proposals_seller_organization_id_fkey (display_name)
           )
         )`
      )
      .eq('event_id', id)
      .order('created_at', { ascending: false }),
    supabase
      .from('match_runs')
      .select(
        'id, strategy, algorithm_version, candidate_count, latency_ms, created_at'
      )
      .eq('event_id', id)
      .order('created_at', { ascending: false }),
    getCrewContext(),
    supabase
      .from('crews')
      .select(
        'id, event_id, organization_id, name, status, source_policy, objective, created_at'
      )
      .eq('event_id', id)
      .order('created_at'),
  ]);

  const talepler = (talepRes.data ?? []) as unknown as BagliTalep[];
  const ilanlar = (ilanRes.data ?? []) as unknown as BagliIlan[];
  const sohbetler = (sohbetRes.data ?? []) as unknown as BagliSohbet[];
  const bagliRezervasyonlar = (rezervasyonRes.data ??
    []) as unknown as BagliRezervasyon[];
  const bagliVar =
    talepler.length > 0 ||
    ilanlar.length > 0 ||
    sohbetler.length > 0 ||
    bagliRezervasyonlar.length > 0;

  // ---- FAZ 6/P1 — eslestirme kosulari ve adaylar ----
  // Skor/siralama DB'de uretildi; burada YALNIZ okuma + gosterim birlestirmesi var.
  // `match_*` tablolarina yazma YOK (yetki de yok); kosu `run_event_match` ile.
  const sahip = etkinlik.owner_user_id === user.id;
  const sunucuDamgasi = sunucuDamgasiUret();
  const durumUygun =
    etkinlik.status === 'confirmed' || etkinlik.status === 'matching';

  const { data: kosuData, error: kosuHatasi } = kosuRes;
  if (kosuHatasi) console.error('[match] kosu listesi', kosuHatasi);

  const kosular = (kosuData ?? []) as unknown as AdayKosu[];
  const sonKosu = kosular[0] ?? null;
  const oncekiKosular = kosular.slice(1);

  /**
   * Aday verisi. Duzeltme 22-B: fonksiyona alindi; ekip ve kurulus
   * okumalariyla ES ZAMANLI calisir (dalga 3). Icerde de birbirini beklemeyen
   * okumalar birlikte gider: saglayici bilgisi + hizmet fiyati + ajans rol
   * kapsami, ardindan sehir + kategori adlari. Kurallar ve cikti AYNI.
   */
  const adayBlogu = async (): Promise<{
    ajansAdaylari: AdayKarti[];
    rolGruplari: AdayRolGrubu[];
  }> => {
    if (!sonKosu) return { ajansAdaylari: [], rolGruplari: [] };

    const { data: adayData, error: adayHatasi } = await supabase
      .from('match_candidates')
      .select(
        `id, provider_id, role_id, match_score, coverage_ratio,
         full_service_eligible, final_rank, reason_codes, was_shown, was_clicked`
      )
      .eq('match_run_id', sonKosu.id)
      .order('final_rank');
    if (adayHatasi) console.error('[match] aday listesi', adayHatasi);

    const adaylar = (adayData ?? []) as unknown as AdaySatiri[];
    const saglayiciIdleri = [...new Set(adaylar.map((a) => a.provider_id))];

    // D3 — baslangic fiyati: kesfet kartiyla AYNI kural (yayindaki,
    // talep-uzerine olmayan hizmetlerin en dusuk `price_min`i). TEK toplu
    // okuma; kart basina sorgu YOK.
    type HizmetFiyati = {
      price_min: number | string | null;
      price_on_request: boolean | null;
    };
    // Ajans rol kapsami (13-C) yalniz ajans adayi varken sorulur.
    const ajansAdayiVar = adaylar.some((a) => a.role_id === null);

    const [sagRes, hizmetRes, kapsamRes] = await Promise.all([
      // Pazaryeri bilgisi gorunumden (FAZ 2c sozlesmesi), profiles'tan DEGIL.
      saglayiciIdleri.length > 0
        ? supabase
            .from('v_providers_public')
            .select(
              'id, display_name, provider_slug, city_id, avatar_url, provider_type, headline, primary_category_id, category_attributes'
            )
            .in('id', saglayiciIdleri)
        : null,
      saglayiciIdleri.length > 0
        ? supabase
            .from('services')
            .select('provider_id, price_min, price_on_request')
            .eq('is_active', true)
            .in('provider_id', saglayiciIdleri)
        : null,
      ajansAdayiVar
        ? supabase.rpc('fn_duz13_ajans_rol_kapsami', { p_run: sonKosu.id })
        : null,
    ]);
    if (sagRes?.error) console.error('[match] saglayici bilgisi', sagRes.error);
    if (hizmetRes?.error) console.error('[match] hizmet fiyati', hizmetRes.error);
    if (kapsamRes?.error) console.error('[match] ajans rol kapsami', kapsamRes.error);

    const saglayicilar = (sagRes?.data ?? []) as unknown as AdaySaglayici[];
    const saglayiciMap = new Map(saglayicilar.map((s) => [s.id, s]));

    const hizmetMap = new Map<string, HizmetFiyati[]>();
    for (const h of (hizmetRes?.data ?? []) as unknown as ({
      provider_id: string;
    } & HizmetFiyati)[]) {
      const liste = hizmetMap.get(h.provider_id) ?? [];
      liste.push({
        price_min: h.price_min,
        price_on_request: h.price_on_request,
      });
      hizmetMap.set(h.provider_id, liste);
    }

    const sehirIdleri = [
      ...new Set(
        saglayicilar
          .map((s) => s.city_id)
          .filter((v): v is number => typeof v === 'number')
      ),
    ];
    // Ajans kartindaki "Teklif Al" brief formunu kategori belirler.
    const kategoriIdleri = [
      ...new Set(
        saglayicilar
          .map((sg) => sg.primary_category_id)
          .filter((v): v is number => typeof v === 'number')
      ),
    ];
    const [sehirRes, katRes] = await Promise.all([
      sehirIdleri.length > 0
        ? supabase.from('turkish_cities').select('id, name').in('id', sehirIdleri)
        : null,
      kategoriIdleri.length > 0
        ? supabase
            .from('service_categories')
            .select('id, slug')
            .in('id', kategoriIdleri)
        : null,
    ]);
    const sehirMap = new Map<number, string>();
    for (const s of (sehirRes?.data ?? []) as { id: number; name: string }[]) {
      sehirMap.set(s.id, s.name);
    }
    const kategoriSlugMap = new Map<number, string>();
    for (const k of (katRes?.data ?? []) as { id: number; slug: string }[]) {
      kategoriSlugMap.set(k.id, k.slug);
    }

    // "14 MAYIS" — rozet etiketi SUNUCUDA bicimlenir (kart tarih hesaplamaz).
    const gunEtiketi = kisaGunEtiketi(etkinlik.start_date);

    const kart = (a: AdaySatiri): AdayKarti => {
      const s = saglayiciMap.get(a.provider_id);
      /**
       * Paket 38: adayin profilindeki "etkinlik turleri" beyani bu etkinligin
       * turunu iceriyorsa bilgi rozeti. YALNIZ gosterim (motor bu alani
       * okumaz; sira ve puan ayni). Ajansta ONE yazilir (dar kartta ilk iki
       * gerekce gorunur ve paketin konusu ajans), profesyonelde sona.
       */
      const motorGerekceleri = gerekceEtiketleri(a.reason_codes);
      const turBeyani = turBeyaniVar(s?.category_attributes, etkinlik.event_type);
      const gerekceler = !turBeyani
        ? motorGerekceleri
        : s?.provider_type === 'organization'
          ? [TUR_BEYANI_ETIKETI, ...motorGerekceleri]
          : [...motorGerekceleri, TUR_BEYANI_ETIKETI];
      return {
        id: a.id,
        providerId: a.provider_id,
        /**
         * Duzeltme 05-E: aday listesi REZERVASYON ONCESI bir yuzey — bireysel
         * profesyonelin adi "Ad S." gorunur. Kurulus adayinda ticari unvan
         * (provider_type = 'organization') oldugu gibi kalir.
         */
        ad:
          (s?.provider_type === 'professional'
            ? kamuAdi(s?.display_name)
            : s?.display_name?.trim()) || 'İsimsiz profil',
        sehir: s?.city_id != null ? (sehirMap.get(s.city_id) ?? null) : null,
        headline: s?.headline?.trim() || null,
        uyum: uyumYuzdesi(a.match_score),
        kapsam: kapsamYuzdesi(a.coverage_ratio),
        tamHizmet: a.full_service_eligible,
        gerekceler,
        wasShown: a.was_shown,
        baslangicFiyati: baslangicFiyati(hizmetMap.get(a.provider_id) ?? []),
        avatarUrl: s?.avatar_url ?? null,
        kategoriSlug:
          s?.primary_category_id != null
            ? (kategoriSlugMap.get(s.primary_category_id) ?? null)
            : null,
        // Rozet yalniz GERCEK sinyalden: `date_available` kodu yoksa yazilmaz
        // (kod ancak etkinlik tarihi biliniyorsa ve aday musaitlik elemesini
        // gectiyse uretilir — bkz. faz6_01 migration).
        musaitlikEtiketi: (a.reason_codes ?? []).includes('date_available')
          ? gunEtiketi
          : null,
        onerilen: a.final_rank === 1,
        ajans: s?.provider_type === 'organization',
      };
    };

    // Siralama DB'den (`final_rank`); filtreleme sirayi korur.
    const ajansAdaylari = adaylar.filter((a) => a.role_id === null).map(kart);

    /**
     * Duzeltme 13-C (bulgu 125): hangi ajansin hangi rolu kapsadigi —
     * eslestirmenin kuraliyla ayni (kendi hizmeti ya da aktif ekip uyesi).
     * Uye listesi baska kurulusa kapali; definer RPC yalniz (saglayici, rol)
     * ciftini dondurur. Hata olursa rol sutunlarinda ajans gorunmez (akis
     * kesilmez, "Tum isi ajansa ver" listesi yine var).
     */
    const ajansRolleri = new Map<number, Set<string>>();
    for (const k of (kapsamRes?.data ?? []) as {
      provider_id: string;
      role_id: number;
    }[]) {
      const kume = ajansRolleri.get(k.role_id) ?? new Set<string>();
      kume.add(k.provider_id);
      ajansRolleri.set(k.role_id, kume);
    }

    const rolGruplari: AdayRolGrubu[] = gereksinimler
      .filter((g) => g.service_roles != null)
      .map((g) => ({
        roleId: g.service_roles!.id,
        rolAdi: g.service_roles!.name_tr,
        ihtiyac: g.quantity,
        zorunlu: g.is_required,
        adaylar: adaylar
          .filter((a) => a.role_id === g.service_roles!.id)
          .map(kart),
        ajanslar: ajansAdaylari.filter((a) =>
          ajansRolleri.get(g.service_roles!.id)?.has(a.providerId)
        ),
      }));

    return { ajansAdaylari, rolGruplari };
  };

  // ---- FAZ 6/P2 — ekip ----
  // Yazim RLS ile (action'lar); burada yalniz okuma. Ekip yoksa ve sahip degilse
  // bolum render edilmez. V0: etkinlik basina TEK ekip (DB coklu ekibe izin verir).
  const { orgs: ekipKuruluslari } = ekipBaglami;

  const { data: ekipData, error: ekipHatasi } = ekipRes;
  if (ekipHatasi) console.error('[ekip] liste', ekipHatasi);

  const ekip = ((ekipData ?? []) as unknown as EkipSatiri[])[0] ?? null;

  const rolSlugAdlari: Record<string, string> = {};
  for (const g of gereksinimler) {
    if (g.service_roles) rolSlugAdlari[g.service_roles.slug] = g.service_roles.name_tr;
  }

  const ekipKurulusu = ekip?.organization_id
    ? (ekipKuruluslari.find((o) => o.id === ekip.organization_id) ?? null)
    : null;
  // Havuz / ic maliyet / teklif yazimi yalniz AJANS ekibinde: alici kurulus
  // (business) ekip kurabilir ama ajansin ic yuzeylerini gormez (K1).
  const ekipKurulusAjans =
    !!ekip?.organization_id && ekipKurulusu?.accountType === 'agency';

  // Havuzdan ekleme: yalniz kurulus ekibi + talent.view + modul acik (RLS de kisitlar).
  const havuzAcik =
    !!ekip?.organization_id &&
    !!ekipKurulusu?.canViewTalent &&
    !!ekipKurulusu?.talentPoolEnabled;

  type HavuzKayitSatiri = {
    id: string;
    name: string;
    status: string;
    /** Dolu = kayit bir Kashe uyesine bagli (Duzeltme 29-A). */
    talent_id: string | null;
    organization_talent_record_roles: { role_id: number }[] | null;
  };

  /**
   * Ekip verisi. Duzeltme 22-B: fonksiyona alindi; aday ve kurulus
   * okumalariyla ES ZAMANLI calisir (dalga 3). Uye listesi ile havuz kayitlari
   * birbirini beklemez; uyelerin saglayici ve havuz adlari da birlikte okunur.
   * `rolBloklari` aday verisine de bagli oldugu icin dalga bittikten SONRA
   * kurulur (asagida). Kurallar ve cikti AYNI.
   */
  const ekipBlogu = async (): Promise<{
    uyeSatirlari: EkipUyesi[];
    ekipUyeleri: UyeKarti[];
    kapsam: KapsamSatiri[];
    havuzKayitlari: HavuzKayitSatiri[];
    /** Kayitlardaki rollerin Turkce adlari (etkinlikte olmayan roller dahil). */
    havuzRolAdlari: Map<number, string>;
  }> => {
    if (!ekip) {
      return {
        uyeSatirlari: [],
        ekipUyeleri: [],
        kapsam: [],
        havuzKayitlari: [],
        havuzRolAdlari: new Map(),
      };
    }

    const [uyeRes, havuzRes] = await Promise.all([
      supabase
        .from('crew_members')
        .select(
          `id, crew_id, role_id, talent_record_id, provider_id, pool_origin, status,
           is_locked, sort_order, note, match_candidate_id, created_at`
        )
        .eq('crew_id', ekip.id)
        .order('sort_order')
        .order('created_at'),
      havuzAcik
        ? supabase
            .from('organization_talent_records')
            .select(
              'id, name, status, talent_id, organization_talent_record_roles(role_id)'
            )
            .eq('organization_id', ekip.organization_id!)
            .neq('status', 'blocked')
            .order('name')
        : null,
    ]);
    if (uyeRes.error) console.error('[ekip] uyeler', uyeRes.error);
    if (havuzRes?.error) console.error('[ekip] havuz listesi', havuzRes.error);

    const uyeSatirlari = (uyeRes.data ?? []) as unknown as EkipUyesi[];
    const havuzKayitlari = (havuzRes?.data ??
      []) as unknown as HavuzKayitSatiri[];

    // Kisi bilgisi: pazaryeri saglayicisi gorunumden, havuz kaydi adi RLS ile.
    const uyeSaglayiciIdleri = [
      ...new Set(
        uyeSatirlari
          .map((u) => u.provider_id)
          .filter((v): v is string => !!v)
      ),
    ];
    const uyeKayitIdleri = [
      ...new Set(
        uyeSatirlari
          .map((u) => u.talent_record_id)
          .filter((v): v is string => !!v)
      ),
    ];

    // Duzeltme 29-A (Fahri satir 44): kayitli kisinin "isi" (rolleri) listede
    // yazilir; etkinlikte olmayan rollerin adi da gerekir.
    const havuzRolIdleri = [
      ...new Set(
        havuzKayitlari.flatMap((k) =>
          (k.organization_talent_record_roles ?? []).map((r) => r.role_id)
        )
      ),
    ];

    const [uyeSagRes, uyeKayitRes, havuzRolRes] = await Promise.all([
      uyeSaglayiciIdleri.length > 0
        ? supabase
            .from('v_providers_public')
            .select('id, display_name, city_id')
            .in('id', uyeSaglayiciIdleri)
        : null,
      uyeKayitIdleri.length > 0
        ? supabase
            .from('organization_talent_records')
            .select('id, name')
            .in('id', uyeKayitIdleri)
        : null,
      havuzRolIdleri.length > 0
        ? supabase
            .from('service_roles')
            .select('id, name_tr')
            .in('id', havuzRolIdleri)
        : null,
    ]);
    if (havuzRolRes?.error) console.error('[ekip] rol adlari', havuzRolRes.error);

    const havuzRolAdlari = new Map<number, string>();
    for (const r of (havuzRolRes?.data ?? []) as {
      id: number;
      name_tr: string;
    }[]) {
      havuzRolAdlari.set(r.id, r.name_tr);
    }

    const uyeSaglayiciMap = new Map<
      string,
      { display_name: string | null; city_id: number | null }
    >();
    for (const s of (uyeSagRes?.data ?? []) as {
      id: string;
      display_name: string | null;
      city_id: number | null;
    }[]) {
      uyeSaglayiciMap.set(s.id, {
        display_name: s.display_name,
        city_id: s.city_id,
      });
    }

    const uyeKayitMap = new Map<string, string>();
    for (const k of (uyeKayitRes?.data ?? []) as { id: string; name: string }[]) {
      uyeKayitMap.set(k.id, k.name);
    }

    const uyeSehirIdleri = [
      ...new Set(
        [...uyeSaglayiciMap.values()]
          .map((s) => s.city_id)
          .filter((v): v is number => typeof v === 'number')
      ),
    ];
    const uyeSehirMap = new Map<number, string>();
    if (uyeSehirIdleri.length > 0) {
      const { data: sehirData } = await supabase
        .from('turkish_cities')
        .select('id, name')
        .in('id', uyeSehirIdleri);
      for (const s of (sehirData ?? []) as { id: number; name: string }[]) {
        uyeSehirMap.set(s.id, s.name);
      }
    }

    const rolAdiById = new Map<number, string>();
    for (const g of gereksinimler) {
      if (g.service_roles) rolAdiById.set(g.service_roles.id, g.service_roles.name_tr);
    }

    const ekipUyeleri: UyeKarti[] = uyeSatirlari.map((u) => {
      const sag = u.provider_id ? uyeSaglayiciMap.get(u.provider_id) : null;
      const kayitAdi = u.talent_record_id
        ? uyeKayitMap.get(u.talent_record_id)
        : null;
      // Iki kaynagi da silinmis uye kalabilir (FK SET NULL; asama14 K7).
      const ad =
        kayitAdi?.trim() ||
        sag?.display_name?.trim() ||
        (u.provider_id || u.talent_record_id
          ? 'İsimsiz üye'
          : 'Kaynağı silinmiş üye');
      return {
        id: u.id,
        roleId: u.role_id,
        rolAdi: rolAdiById.get(u.role_id) ?? 'Rol',
        ad,
        sehir:
          sag?.city_id != null ? (uyeSehirMap.get(sag.city_id) ?? null) : null,
        kaynak: u.pool_origin,
        durum: u.status,
        kilitli: u.is_locked,
        not: u.note,
        providerId: u.provider_id,
        havuzKaydiVar: !!u.talent_record_id,
        // Saglayici uzerinden "ekibinden" bilgisi dalga bitince eklenir
        // (`ekipUyeKartlari`).
        ekibinden: !!u.talent_record_id,
      };
    });

    const kapsam: KapsamSatiri[] = gereksinimler
      .filter((g) => g.service_roles != null)
      .map((g) => ({
        roleId: g.service_roles!.id,
        rolAdi: g.service_roles!.name_tr,
        gereken: g.quantity,
        onaylanan: uyeSatirlari.filter(
          (u) => u.role_id === g.service_roles!.id && u.status === 'confirmed'
        ).length,
        onerilen: uyeSatirlari.filter(
          (u) => u.role_id === g.service_roles!.id && u.status === 'proposed'
        ).length,
        zorunlu: g.is_required,
      }));

    return { uyeSatirlari, ekipUyeleri, kapsam, havuzKayitlari, havuzRolAdlari };
  };

  // FAZ 7a/P1 — ekipten acilmis ilk teklif (varsa dugme yerine baglanti).
  // RLS: teklif yalniz satici kurulusta proposals.view olana gorunur.
  const teklifBlogu = async (): Promise<{
    id: string;
    title: string;
    durum: string;
  } | null> => {
    if (!ekip) return null;
    const { data: teklifData } = await supabase
      .from('proposals')
      .select('id, title, status, created_at')
      .eq('crew_id', ekip.id)
      .order('created_at')
      .limit(1);
    const satir = ((teklifData ?? []) as {
      id: string;
      title: string;
      status: string;
    }[])[0];
    if (!satir) return null;
    return {
      id: satir.id,
      title: satir.title,
      durum: TEKLIF_DURUM_ETIKETLERI[satir.status] ?? satir.status,
    };
  };

  // Duzeltme 29-B (Fahri satir 47): bu etkinlik icin verilen teklif(ler) etkinlik
  // sayfasinin ustunde gorunur (onceden yalniz Ekip sekmesinin icinde bir
  // baglantiydi). RLS: yalniz satici kurulusta `proposals.view` olana satir gelir.
  type EtkinlikTeklifi = {
    id: string;
    baslik: string;
    durum: string;
    alici: string | null;
    tutar: string | null;
  };
  const etkinlikTeklifleriBlogu = async (): Promise<EtkinlikTeklifi[]> => {
    const { data, error } = await supabase
      .from('proposals')
      .select(
        `id, title, status, client_name, created_at,
         buyer:organizations_public!proposals_buyer_organization_id_fkey (display_name),
         current_version:proposal_versions!proposals_current_version_fkey (id, total_amount, currency)`
      )
      .eq('event_id', id)
      .order('created_at', { ascending: false })
      .limit(5);
    if (error) {
      console.error('[etkinlik] teklifler', error);
      return [];
    }
    return (
      (data ?? []) as unknown as {
        id: string;
        title: string;
        status: string;
        client_name: string | null;
        buyer: { display_name: string | null } | null;
        current_version: {
          id: string;
          total_amount: number | string | null;
          currency: string | null;
        } | null;
      }[]
    ).map((t) => {
      const toplam = Number(t.current_version?.total_amount ?? 0);
      return {
        id: t.id,
        baslik: t.title,
        durum: TEKLIF_DURUM_ETIKETLERI[t.status] ?? t.status,
        alici:
          t.buyer?.display_name?.trim() || t.client_name?.trim() || null,
        tutar:
          Number.isFinite(toplam) && toplam > 0
            ? paraMetni(toplam, t.current_version?.currency ?? 'TRY')
            : null,
      };
    });
  };

  // FAZ 7b/P1 — etkinlik bir kurulusa aitse ve kullanici `events.manage` ise
  // ust bilgi satirinda "Teklif talebi ac" baglantisi (RFP formu o etkinlikle acilir).
  const rfpAcilabilir =
    !!etkinlik.organization_id &&
    ekipKuruluslari.some(
      (o) => o.id === etkinlik.organization_id && o.canManageEvents
    );

  // ---- D3 — Adaylar paneli baglami ----
  //
  // Ekip kurulacak kurulus: ONCE etkinligin kendi kurulusu (kullanici orada
  // `crew.manage` ise), yoksa yetkili ilk kurulus. EkipPaneli'nin "ilk
  // yetkili kurulus" varsayilani, Adaylar sekmesinde yanlis kurulusa ekip
  // acabilirdi — etkinligin kendi kurulusu once gelir.
  const ekipKurmaKurulusu =
    (etkinlik.organization_id
      ? (ekipKuruluslari.find(
          (o) => o.id === etkinlik.organization_id && o.canManageCrew
        )?.id ?? null)
      : null) ??
    (ekipKuruluslari.find((o) => o.canManageCrew)?.id ?? null);

  const adayEkipYazilir = ekip
    ? sahip || !!ekipKurulusu?.canManageCrew
    : sahip || ekipKurmaKurulusu !== null;

  // Duzeltme 13-B: "Bu rolden kac kisi?" — gereksinim yazma kurali (RLS):
  // etkinlik sahibi ya da etkinligin kurulusunda events.manage.
  const ihtiyacDuzenlenir = sahip || rfpAcilabilir;
  // Duzeltme 28-E (Fahri satir 42): etkinligi iptal etme. Yazma kurali ayni
  // (RLS `events_update`); kapali etkinlikte dugme cizilmez.
  const etkinlikKapali =
    etkinlik.status === 'cancelled' || etkinlik.status === 'completed';
  const iptalEdilebilir = ihtiyacDuzenlenir && !etkinlikKapali;

  // Duzeltme 29-A (Fahri satir 43, 44): ajansin KENDI kisileri. Kurulus kaydi
  // bir Kashe uyesine bagliysa (`talent_id`) saglayici kimligi buradan bulunur;
  // adaydaki "Ekibinden" isareti ve Ekip sekmesindeki kaynak ayrimi (Kashe'de
  // acik profili olan / yalniz kurulusta kayitli) bu eslemeye dayanir. Ekip
  // henuz yokken de (Adaylar) calisir: ekip kurulacak kurulusa bakilir.
  const kendiEkipKurulusId = ekip ? ekip.organization_id : ekipKurmaKurulusu;
  const kendiEkipKurulusu = kendiEkipKurulusId
    ? (ekipKuruluslari.find((o) => o.id === kendiEkipKurulusId) ?? null)
    : null;
  const kendiEkipAcik =
    !!kendiEkipKurulusu &&
    kendiEkipKurulusu.accountType === 'agency' &&
    !!kendiEkipKurulusu.canViewTalent &&
    !!kendiEkipKurulusu.talentPoolEnabled;

  const kendiEkipBlogu = async (): Promise<{
    /** talent_id -> profesyonel saglayici kimligi. */
    talentSaglayici: Map<string, string>;
    /** Kashe'de YAYINDA profili olan saglayicilar. */
    acikProfiller: Set<string>;
  }> => {
    const talentSaglayici = new Map<string, string>();
    const acikProfiller = new Set<string>();
    if (!kendiEkipAcik || !kendiEkipKurulusu) {
      return { talentSaglayici, acikProfiller };
    }

    const { data: kayitlar, error: kayitHatasi } = await supabase
      .from('organization_talent_records')
      .select('talent_id')
      .eq('organization_id', kendiEkipKurulusu.id)
      .neq('status', 'blocked')
      .not('talent_id', 'is', null);
    if (kayitHatasi) console.error('[ekip] kendi kisiler', kayitHatasi);
    const talentIdleri = [
      ...new Set(
        ((kayitlar ?? []) as { talent_id: string | null }[])
          .map((k) => k.talent_id)
          .filter((v): v is string => !!v)
      ),
    ];
    if (talentIdleri.length === 0) return { talentSaglayici, acikProfiller };

    const { data: saglayicilar, error: saglayiciHatasi } = await supabase
      .from('providers')
      .select('id, talent_id')
      .eq('provider_type', 'professional')
      .in('talent_id', talentIdleri);
    if (saglayiciHatasi) {
      console.error('[ekip] kendi kisiler saglayici', saglayiciHatasi);
    }
    for (const s of (saglayicilar ?? []) as {
      id: string;
      talent_id: string | null;
    }[]) {
      if (s.talent_id) talentSaglayici.set(s.talent_id, s.id);
    }
    if (talentSaglayici.size === 0) return { talentSaglayici, acikProfiller };

    const { data: yayindakiler, error: yayinHatasi } = await supabase
      .from('v_providers_public')
      .select('id')
      .in('id', [...talentSaglayici.values()])
      .eq('is_published', true);
    if (yayinHatasi) console.error('[ekip] kendi kisiler yayin', yayinHatasi);
    for (const y of (yayindakiler ?? []) as { id: string }[]) {
      acikProfiller.add(y.id);
    }
    return { talentSaglayici, acikProfiller };
  };

  // Duzeltme 13-C: "Havuzdan ekle" — havuz yalniz ajans kurulusu ekibinde
  // (Ekip sekmesindeki ile ayni kosul); kisisel etkinlikte baglanti yok.
  const havuzYolu =
    etkinlik.organization_id &&
    ekipKuruluslari.some(
      (o) =>
        o.id === etkinlik.organization_id &&
        o.canViewTalent &&
        o.talentPoolEnabled
    )
      ? `/etkinliklerim/${etkinlik.id}?sekme=ekip`
      : null;

  const ekstra = (etkinlik.extra ?? {}) as Record<string, unknown>;
  const tarihNotu =
    typeof ekstra.date_note === 'string' ? ekstra.date_note : null;
  const sehirNotu =
    typeof ekstra.city_note === 'string' ? ekstra.city_note : null;
  // Paket 37: sihirbazdaki "Kiminle calismak istersin?" yaniti (varsa).
  const calismaTercihi = calismaTercihiMi(ekstra[CALISMA_TERCIHI_ANAHTARI])
    ? ekstra[CALISMA_TERCIHI_ANAHTARI]
    : null;

  const baslik =
    etkinlik.title || [turAdi, sehirAdi].filter(Boolean).join(' · ') || turAdi;

  const satirlar: { etiket: string; deger: string }[] = [
    { etiket: 'Tür', deger: turAdi },
    {
      etiket: 'Tarih',
      deger: etkinlik.start_date
        ? // Bitis = baslangic ise tek tarih gosterilir (ok isareti yok).
          [
            gunMetni(etkinlik.start_date),
            etkinlik.end_date && etkinlik.end_date !== etkinlik.start_date
              ? gunMetni(etkinlik.end_date)
              : null,
          ]
            .filter(Boolean)
            .join(' → ') + (etkinlik.is_date_flexible ? ' (esnek)' : '')
        : etkinlik.is_date_flexible
          ? 'Esnek'
          : 'Belirtilmedi',
    },
    {
      etiket: 'Şehir',
      deger: [sehirAdi ?? 'Belirtilmedi', etkinlik.district]
        .filter(Boolean)
        .join(' / '),
    },
    {
      etiket: 'Katılımcı',
      deger: etkinlik.participant_count
        ? `${etkinlik.participant_count} kişi`
        : 'Belirtilmedi',
    },
    {
      etiket: 'Bütçe',
      deger:
        etkinlik.budget_min != null || etkinlik.budget_max != null
          ? butceMetni(etkinlik.budget_min, etkinlik.budget_max)
          : 'Belirtilmedi',
    },
    {
      etiket: 'Mekan',
      deger: etkinlik.venue_status
        ? MEKAN_ETIKETLERI[etkinlik.venue_status] ?? etkinlik.venue_status
        : 'Belirtilmedi',
    },
  ];
  if (etkinlik.urgency && etkinlik.urgency !== 'normal') {
    satirlar.push({
      etiket: 'Aciliyet',
      deger: ACILIYET_ETIKETLERI[etkinlik.urgency] ?? etkinlik.urgency,
    });
  }

  // ---- FAZ 8a / D1b-1 — sekmeli duzen ----
  //
  // Kurulus etkinligi panel kabugunda ve SEKMELI; kisisel etkinlik
  // (organization_id NULL) bugunku TopNav duzeninde ve sekmesiz kalir. Kisisel
  // etkinlikte gorev/aktivite YOKTUR (ikisi de kurulus verisi), Adaylar ve Ekip
  // ise bugun oldugu gibi calismaya devam eder: uretimde kullanicisi olan bir
  // akis kapatilmaz (CLAUDE.md degismez kural 7).
  const etkinlikKurulusu = etkinlik.organization_id
    ? (ekipKuruluslari.find((o) => o.id === etkinlik.organization_id) ?? null)
    : null;
  const kurulusEtkinligi = !!etkinlikKurulusu;
  const ajansEtkinligi = etkinlikKurulusu?.accountType === 'agency';

  // K3 — bu etkinligin teklif talepleri (Genel sekmesi).
  type EtkinlikRfp = {
    id: string;
    title: string;
    status: string;
    deadline: string | null;
    davetler: { id: string; status: string }[] | null;
  };
  const rfpBlogu = async (): Promise<EtkinlikRfp[]> => {
    if (!kurulusEtkinligi) return [];
    const { data: rfpData, error: rfpHatasi } = await supabase
      .from('rfps')
      .select('id, title, status, deadline, davetler:rfp_invites(id, status)')
      .eq('event_id', id)
      .order('created_at', { ascending: false });
    if (rfpHatasi) console.error('[etkinlik] rfp', rfpHatasi.code, rfpHatasi.message);
    return (rfpData ?? []) as unknown as EtkinlikRfp[];
  };

  // Gorevler — modul kapisi kurulus basina.
  const gorevModulAcik = !!etkinlikKurulusu?.tasksEnabled;

  /**
   * FAZ 8c — tedarikci sekmesi.
   *
   * Sekme YALNIZ ajans kurulusunun etkinliginde ve modul + `suppliers.view`
   * varken cizilir: defter ajansa ozel (business etkinliginde yok).
   *
   * TUTAR: `tedarikciMaliyetListele` RPC cagirir ve yetki yoksa `null`
   * doner — sutun hic cizilmez. `internal` semasina dogrudan sorgu YOK.
   */
  const tedarikciSekmesi =
    !!etkinlikKurulusu &&
    etkinlikKurulusu.accountType === 'agency' &&
    etkinlikKurulusu.suppliersEnabled &&
    etkinlikKurulusu.canViewSuppliers;

  /**
   * Dalga 3 (Duzeltme 22-B): aday, ekip ve kurulus okumalari ES ZAMANLI.
   * Hicbiri digerinin sonucunu beklemez; tek istisna "kimin adina" listesi
   * (aday verisine bakar, bu yuzden aday sozune zincirlenir).
   *
   * Kosullar eskisiyle AYNI:
   *  - "Teklif Al" (IletisimButton) yalniz RFP yolu YOKKEN cizilir; "kimin
   *    adina" listesi de yalniz o durumda okunur (gereksiz sorgu acilmaz).
   *  - Gorevler yalniz modul acikken; tedarikci listeleri yalniz sekme varken.
   *  - Tutarlar yalniz `commercial.view` varken istenir; aksi halde RPC hic
   *    cagrilmaz (gereksiz 42501 ve denetim kaydi olusmasin).
   *  - Hesap karti TEK KAYNAK (hijyen 04): kisi adi ustte, kurulus alt satirda.
   */
  const adaySozu = adayBlogu();
  const [
    { ajansAdaylari, rolGruplari },
    yazilabilirIsletmeler,
    { uyeSatirlari, ekipUyeleri, kapsam, havuzKayitlari, havuzRolAdlari },
    mevcutTeklif,
    etkinlikRfpleri,
    gorevler,
    gorevAtananlari,
    [etkinlikTedarikcileriListesi, tedarikciSecenekListesi],
    tedarikciMaliyetleri,
    menu,
    kurulusHesabi,
    kendiEkip,
    etkinlikTeklifleri,
  ] = await Promise.all([
    adaySozu,
    adaySozu.then((a) =>
      a.ajansAdaylari.length > 0 && !rfpAcilabilir
        ? getWritableBusinesses()
        : []
    ),
    ekipBlogu(),
    teklifBlogu(),
    rfpBlogu(),
    etkinlikKurulusu && gorevModulAcik
      ? gorevleriGetir({ orgId: etkinlikKurulusu.id, eventId: id })
      : [],
    etkinlikKurulusu && gorevModulAcik
      ? atanabilirler(
          etkinlikKurulusu.id,
          etkinlikKurulusu.canViewTalent && etkinlikKurulusu.talentPoolEnabled
        )
      : [],
    tedarikciSekmesi && etkinlikKurulusu
      ? Promise.all([
          etkinlikTedarikcileri(etkinlikKurulusu.id, id),
          etkinlikKurulusu.canManageSuppliers
            ? tedarikciSecenekleri(etkinlikKurulusu.id)
            : Promise.resolve([]),
        ])
      : [[], []],
    tedarikciSekmesi && etkinlikKurulusu?.canSeeRates
      ? tedarikciMaliyetListele(id)
      : null,
    kurulusEtkinligi ? panelMenusu() : [],
    kurulusEtkinligi
      ? panelKabukProps(etkinlikKurulusu!.id).then((k) => k.hesap)
      : { ad: '', altSatir: '' },
    kendiEkipBlogu(),
    ajansEtkinligi ? etkinlikTeklifleriBlogu() : Promise.resolve([]),
  ]);

  /** Ajansin kendi kisilerinden olan saglayicilar ("Ekibinden" isareti). */
  const ekibindenSaglayicilar = new Set(kendiEkip.talentSaglayici.values());

  // Uye karti: adaylardan eklenen kisi de ajansin kendi kisisi olabilir
  // (onizleme turu: Can Uysal adaylardan eklenmisti, kartta "Kashe'den"
  // yaziyordu; oneri listesinde ise "Ekibinden").
  const ekipUyeKartlari: UyeKarti[] = ekipUyeleri.map((u) => ({
    ...u,
    ekibinden:
      u.ekibinden ||
      (!!u.providerId && ekibindenSaglayicilar.has(u.providerId)),
  }));

  // Rol bloklari iki kaynagi birlestirir: aday gruplari + ekip uyeleri / havuz.
  let rolBloklari: EkipRolBloku[] = [];
  if (ekip) {
    rolBloklari = gereksinimler
      .filter((g) => g.service_roles != null)
      .map((g) => {
        const roleId = g.service_roles!.id;
        const grup = rolGruplari.find((r) => r.roleId === roleId);
        return {
          roleId,
          rolAdi: g.service_roles!.name_tr,
          gereken: g.quantity,
          zorunlu: g.is_required,
          adaylar: (grup?.adaylar ?? []).map((a) => ({
            candidateId: a.id,
            providerId: a.providerId,
            ad: a.ad,
            uyum: a.uyum,
            ekipte: uyeSatirlari.some(
              (u) => u.role_id === roleId && u.provider_id === a.providerId
            ),
            ekibinden: ekibindenSaglayicilar.has(a.providerId),
          })),
          // Rolu atanmis kayitlar once, digerleri altta (kapali grupta).
          havuz: [...havuzKayitlari]
            .map((k) => {
              const saglayiciId = k.talent_id
                ? (kendiEkip.talentSaglayici.get(k.talent_id) ?? null)
                : null;
              const kayitRolleri = k.organization_talent_record_roles ?? [];
              return {
                recordId: k.id,
                ad: k.name,
                roldeVar: kayitRolleri.some((r) => r.role_id === roleId),
                roller: kayitRolleri
                  .map((r) => havuzRolAdlari.get(r.role_id))
                  .filter((v): v is string => !!v),
                providerId:
                  saglayiciId !== null &&
                  kendiEkip.acikProfiller.has(saglayiciId)
                    ? saglayiciId
                    : null,
                ekipte: uyeSatirlari.some(
                  (u) =>
                    u.role_id === roleId &&
                    (u.talent_record_id === k.id ||
                      (saglayiciId !== null && u.provider_id === saglayiciId))
                ),
              };
            })
            .sort((a, b) => Number(b.roldeVar) - Number(a.roldeVar)),
        };
      });
  }

  const aktifTedarikciAtamasi = etkinlikTedarikcileriListesi.filter((a) =>
    AKTIF_DURUMLAR.includes(a.status)
  ).length;

  // Sekmeler: Adaylar/Ekip HER kurulus etkinliginde (D3 karari, Guven 21 Ekim):
  // alici kurulus da "Uc yol"u gorur — tekil ekip kurar ya da RFP acar. K1'in
  // ozu korunur: havuz ve ic maliyet UI'i yalniz AJANS kurulusunda (asagida
  // `ekipKurulusAjans` kapisi).
  const sekmeler: { anahtar: string; etiket: string; sayi?: number }[] = [
    { anahtar: 'genel', etiket: 'Genel' },
  ];
  if (kurulusEtkinligi) {
    sekmeler.push({ anahtar: 'adaylar', etiket: 'Adaylar' });
    sekmeler.push({ anahtar: 'ekip', etiket: 'Ekip' });
  }
  if (tedarikciSekmesi) {
    sekmeler.push({
      anahtar: 'tedarikciler',
      etiket: 'Tedarikçiler',
      sayi: aktifTedarikciAtamasi,
    });
  }
  sekmeler.push({
    anahtar: 'gorevler',
    etiket: 'Görevler',
    sayi: gorevler.length,
  });
  sekmeler.push({ anahtar: 'aktivite', etiket: 'Aktivite' });

  const sekme = sekmeler.some((t) => t.anahtar === sekmeParam)
    ? (sekmeParam as string)
    : 'genel';

  // Bolum JSX bloklari SABITLERE cikarildi: kisisel ve kurulus dallari ayni
  // icerigi iki kez YAZMAZ (brief: Ihtiyaclar/Adaylar/Ekip kopyalanmaz).
  const genelBloklariJsx = (
    <>
          {/* Alanlar */}
          <div className="bg-card border border-line rounded-lg p-6">
            <dl className="space-y-3">
              {satirlar.map((s) => (
                <div
                  key={s.etiket}
                  className="flex items-start justify-between gap-4 flex-wrap"
                >
                  <dt className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                    {s.etiket}
                  </dt>
                  <dd className="text-sm text-ink text-right">{s.deger}</dd>
                </div>
              ))}
            </dl>
          </div>

          {/* Notlar — AI'nin cikardigi ama alana donusmeyen ipuclari */}
          {(tarihNotu || sehirNotu) && (
            <div className="mt-6 bg-card border border-line rounded-lg p-6">
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
                Notlar
              </p>
              <ul className="space-y-2 text-sm text-ink-72">
                {tarihNotu && <li>Tarih: {tarihNotu}</li>}
                {sehirNotu && <li>Şehir: {sehirNotu}</li>}
              </ul>
            </div>
          )}

          {/* İhtiyaçlar */}
          <div className="mt-6">
            <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
              İhtiyaçlar
            </p>
            {gereksinimler.length === 0 ? (
              <div className="bg-card border border-line rounded-lg p-6 text-sm text-ink-72">
                Bu etkinlikte ihtiyaç kaydı yok.
              </div>
            ) : (
              <div className="space-y-3">
                {gereksinimler.map((g) => {
                  const rol = g.service_roles;
                  const kategoriId = rol?.legacy_category_id ?? null;
                  // FAZ 4c/P3: baglar — `etkinlik` kesfet'te TUR demek oldugu icin
                  // orada `etkinlik_id` kullanilir.
                  const kesfetLinki =
                    '/kesfet' +
                    sorguDizesi([
                      ['kategori', kategoriId],
                      ['sehir', etkinlik.city_id],
                      ['etkinlik', etkinlik.event_type],
                      ['etkinlik_id', etkinlik.id],
                    ]);
                  const teklifLinki =
                    '/teklif-topla' +
                    sorguDizesi([
                      ['tur', etkinlik.event_type],
                      ['sehir', etkinlik.city_id],
                      ['tarih', etkinlik.start_date],
                      ['kategori', kategoriId],
                      ['etkinlik', etkinlik.id],
                      ['butce_min', etkinlik.budget_min],
                      ['butce_max', etkinlik.budget_max],
                    ]);
                  const ilanLinki =
                    '/ilanlar/yeni' +
                    sorguDizesi([
                      ['etkinlik', etkinlik.id],
                      ['kategori', kategoriId],
                    ]);
                  return (
                    <div
                      key={g.id}
                      className="bg-card border border-line rounded-lg p-5"
                    >
                      <div className="flex items-start justify-between gap-4 flex-wrap mb-3">
                        <div>
                          <p className="font-display font-semibold text-ink">
                            {rol?.name_tr ?? 'Rol'}
                          </p>
                          <p className="text-sm text-ink-72 mt-0.5">
                            {g.quantity} kişi ·{' '}
                            {g.is_required ? 'zorunlu' : 'isteğe bağlı'}
                          </p>
                          {g.notes && (
                            <p className="text-sm text-ink-72 mt-1">{g.notes}</p>
                          )}
                        </div>
                      </div>
                      <div className="flex items-center gap-3 flex-wrap">
                        <Link
                          href={kesfetLinki}
                          className="kashe-tap text-sm text-brand-ink hover:underline"
                        >
                          Keşfet
                        </Link>
                        <Link
                          href={teklifLinki}
                          className="kashe-tap text-sm text-brand-ink hover:underline"
                        >
                          Teklif topla
                        </Link>
                        <Link
                          href={ilanLinki}
                          className="kashe-tap text-sm text-brand-ink hover:underline"
                        >
                          İlan aç
                        </Link>
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>

          {/* Bagli kayitlar — etkinlikten baslatilan talep / ilan / sohbet */}
          <div className="mt-6">
            <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
              Bağlı kayıtlar
            </p>
            {!bagliVar ? (
              <div className="bg-card border border-line rounded-lg p-6 text-sm text-ink-72">
                Henüz bağlı talep/ilan/sohbet yok.
              </div>
            ) : (
              <div className="space-y-3">
                {bagliRezervasyonlar.map((r) => (
                  <Link
                    key={r.id}
                    href={`/rezervasyon/${r.id}`}
                    className="block bg-card border border-line rounded-lg p-4 hover:border-brand-ink transition-colors"
                  >
                    <div className="flex items-center justify-between gap-3 flex-wrap">
                      <span className="text-sm text-ink">
                        Rezervasyon
                        {r.surum?.proposal?.seller?.display_name
                          ? ` · ${r.surum.proposal.seller.display_name}`
                          : ''}
                      </span>
                      <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                        {paraMetni(r.total_amount, r.currency) ?? '—'} ·{' '}
                        {REZERVASYON_DURUM_ETIKETLERI[r.status] ?? r.status}
                      </span>
                    </div>
                  </Link>
                ))}
                {talepler.map((t) => (
                  <Link
                    key={t.id}
                    href={`/teklif-taleplerim/${t.id}`}
                    className="block bg-card border border-line rounded-lg p-4 hover:border-brand-ink transition-colors"
                  >
                    <div className="flex items-center justify-between gap-3 flex-wrap">
                      <span className="text-sm text-ink">
                        Teklif talebi
                        {t.service_categories?.name_tr
                          ? ` · ${t.service_categories.name_tr}`
                          : ''}
                      </span>
                      <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                        {TALEP_DURUMLARI[t.status] ?? t.status} ·{' '}
                        {t.recipient_count} profesyonel
                      </span>
                    </div>
                  </Link>
                ))}
                {ilanlar.map((i) => (
                  <Link
                    key={i.id}
                    href={`/ilanlar/${i.id}`}
                    className="block bg-card border border-line rounded-lg p-4 hover:border-brand-ink transition-colors"
                  >
                    <div className="flex items-center justify-between gap-3 flex-wrap">
                      <span className="text-sm text-ink">İlan · {i.title}</span>
                      <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                        {ILAN_DURUMLARI[i.status] ?? i.status}
                      </span>
                    </div>
                  </Link>
                ))}
                {sohbetler.map((s) => (
                  <Link
                    key={s.id}
                    href={`/mesajlar/${s.id}`}
                    className="block bg-card border border-line rounded-lg p-4 hover:border-brand-ink transition-colors"
                  >
                    <span className="text-sm text-ink">
                      Sohbet ·{' '}
                      {s.profiles?.company_name ||
                        s.profiles?.full_name ||
                        'Profesyonel'}
                    </span>
                  </Link>
                ))}
              </div>
            )}
          </div>

          {/* K3 — bu etkinligin teklif talepleri */}
          {etkinlikRfpleri.length > 0 && (
            <div className="mt-6">
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
                Teklif talepleri
              </p>
              <div className="space-y-3">
                {etkinlikRfpleri.map((r) => {
                  const davet = (r.davetler ?? []).length;
                  const yanit = (r.davetler ?? []).filter(
                    (d) => d.status === 'responded'
                  ).length;
                  return (
                    <Link
                      key={r.id}
                      href={`/kurumsal/rfp/${r.id}`}
                      className="block bg-card border border-line rounded-lg p-4 hover:border-brand-ink transition-colors"
                    >
                      <div className="flex items-center justify-between gap-3 flex-wrap">
                        <span className="text-sm text-ink">{r.title}</span>
                        <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                          {RFP_DURUM_ETIKETLERI[r.status] ?? r.status} ·{' '}
                          {davet} davet · {yanit} yanıt
                          {r.deadline
                            ? ` · ${zamanMetni(r.deadline)}`
                            : ''}
                        </span>
                      </div>
                    </Link>
                  );
                })}
              </div>
            </div>
          )}

          {etkinlik.event_spec_versions?.version_no != null && (
            <p className="mt-8 font-mono text-[10px] uppercase tracking-[0.14em] text-ink-50">
              Etkinlik tanımı · sürüm {etkinlik.event_spec_versions.version_no}
            </p>
          )}
    </>
  );

  const adaylarJsx = (
    <>
          {/* Adaylar — FAZ 6/P1. Kosu yoksa ve sahip degilse bolum HIC render edilmez. */}
          {(sonKosu || sahip) && (
            <div className="mt-6">
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
                Adaylar
              </p>
              <AdayPaneli
                eventId={etkinlik.id}
                sunucuDamgasi={sunucuDamgasi}
                sahip={sahip}
                durumUygun={durumUygun}
                sonKosu={sonKosu}
                oncekiKosular={oncekiKosular}
                ajansAdaylari={ajansAdaylari}
                rolGruplari={rolGruplari}
                eslestirIstegi={eslestirParam === '1'}
                ilkYol={calismaTercihi}
                kisitlar={{
                  tarihEtiketi: etkinlik.start_date
                    ? gunMetni(etkinlik.start_date)
                    : null,
                  sehirVar: etkinlik.city_id != null,
                  butceMin: etkinlik.budget_min,
                  butceMax: etkinlik.budget_max,
                }}
                mevcutEkipId={ekip?.id ?? null}
                ekiptekiler={uyeSatirlari
                  .filter((u) => !!u.provider_id)
                  .map((u) => `${u.role_id}:${u.provider_id}`)}
                ekibindenler={[...ekibindenSaglayicilar]}
                ekipKurulusId={ekipKurmaKurulusu}
                ekipYazilir={adayEkipYazilir && !etkinlikKapali}
                ihtiyacDuzenlenir={ihtiyacDuzenlenir && !etkinlikKapali}
                kapali={etkinlikKapali}
                havuzYolu={etkinlikKapali ? null : havuzYolu}
                rfpYolu={
                  rfpAcilabilir
                    ? `/kurumsal/rfp?etkinlik=${etkinlik.id}`
                    : null
                }
                teklifBaglami={{
                  girisYapildi: true,
                  kullaniciProfesyonel:
                    suspensionCheck?.role === 'professional',
                  kullaniciId: user.id,
                  yazilabilirIsletmeler,
                }}
                panelKabugunda={kurulusEtkinligi}
              />
            </div>
          )}
    </>
  );

  const ekipJsx = (
    <>
          {/* Ekip — FAZ 6/P2. Ekip yoksa ve sahip degilse bolum HIC render edilmez. */}
          {(ekip || sahip) && (
            <div className="mt-6">
              <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
                Ekip
              </p>
              <EkipPaneli
                eventId={etkinlik.id}
                sunucuDamgasi={sunucuDamgasi}
                sahip={sahip}
                kapali={etkinlikKapali}
                ajansAdi={
                  ekipKurulusAjans ? (ekipKurulusu?.name ?? null) : null
                }
                ekip={ekip}
                uyeler={ekipUyeKartlari}
                kapsam={kapsam}
                rolBloklari={rolBloklari}
                rolAdlari={rolSlugAdlari}
                kurulusSecenekleri={ekipKuruluslari
                  .filter((o) => o.canManageCrew)
                  .map((o) => ({ id: o.id, name: o.name }))}
                yazabilir={
                  !etkinlikKapali && (sahip || !!ekipKurulusu?.canManageCrew)
                }
                havuzdanEklenebilir={
                  ekipKurulusAjans &&
                  !!ekipKurulusu?.canViewTalent &&
                  !!ekipKurulusu?.talentPoolEnabled
                }
                maliyetGorulur={ekipKurulusAjans && !!ekipKurulusu?.canSeeRates}
                teklifYazilir={
                  !etkinlikKapali &&
                  ekipKurulusAjans &&
                  !!ekipKurulusu?.canManageProposals
                }
                mevcutTeklif={mevcutTeklif}
                rfpAcilabilir={rfpAcilabilir}
                etkinlikBasligi={baslik}
                maliyetYazilir={
                  !etkinlikKapali &&
                  ekipKurulusAjans &&
                  !!ekipKurulusu?.canManageRates
                }
              />
            </div>
          )}
    </>
  );
  // ---- Kisisel etkinlik: bugunku duzen, sekme YOK ----
  if (!kurulusEtkinligi) {
    return (
      <>
        <TopNav />
        <div className="bg-paper min-h-screen">
          <div className="max-w-3xl mx-auto px-6 md:px-12 py-12">
            <Link
              href="/etkinliklerim"
              className="kashe-tap text-sm text-brand-ink hover:underline"
            >
              ← Etkinliklerim
            </Link>

            <div className="mt-4 mb-8">
              <div className="flex items-center gap-2 flex-wrap mb-3">
                <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink bg-brand-ink/8 px-2 py-0.5 rounded">
                  {turAdi}
                </span>
                <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
                  {DURUM_ETIKETLERI[etkinlik.status] ?? etkinlik.status}
                </span>
                {iptalEdilebilir && <EtkinlikIptal eventId={etkinlik.id} />}
              </div>
              <h1 className="font-display text-4xl text-ink leading-tight">
                {baslik}
              </h1>
            </div>

            {genelBloklariJsx}
            {adaylarJsx}
            {ekipJsx}
          </div>
        </div>
      </>
    );
  }

  // ---- Kurulus etkinligi: panel kabugu + sekmeler ----
  return (
    <PanelKabugu
      menu={menu}
      hesap={kurulusHesabi}
      ustBaslik={{
        eyebrow: 'Etkinlik',
        baslik: baslik,
        sagAlan: (
          <div className="flex flex-wrap items-center gap-2 sm:justify-end">
            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-brand-ink bg-brand-ink/8 px-2 py-0.5 rounded">
              {turAdi}
            </span>
            <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
              {DURUM_ETIKETLERI[etkinlik.status] ?? etkinlik.status}
            </span>
            {iptalEdilebilir && <EtkinlikIptal eventId={etkinlik.id} />}
            {/* Alici (kurum) etkinliginde birincil eylem teklif talebi acmaktir;
                ajans etkinliginde eslestirme akisi Adaylar sekmesinde. */}
            {rfpAcilabilir &&
              !etkinlikKapali &&
              (ajansEtkinligi ? (
                <Link
                  href={`/kurumsal/rfp?etkinlik=${etkinlik.id}`}
                  className="kashe-tap text-sm text-brand-ink hover:underline"
                >
                  Teklif talebi aç (RFP)
                </Link>
              ) : (
                <Link
                  href={`/kurumsal/rfp?etkinlik=${etkinlik.id}`}
                  className="px-4 py-2 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors"
                >
                  Teklif talebi aç
                </Link>
              ))}
          </div>
        ),
      }}
    >
      <div className="max-w-4xl">
        <Link
          href="/etkinliklerim"
          className="kashe-tap text-sm text-brand-ink hover:underline"
        >
          ← Etkinliklerim
        </Link>

        {/* Duzeltme 29-C: kapali etkinlik salt okunur. */}
        {etkinlikKapali && (
          <p className="mt-4 text-sm text-ink-72 bg-paper-2 border border-line rounded-lg px-4 py-3">
            {etkinlik.status === 'cancelled'
              ? 'Bu etkinlik iptal edildi. Kayıtlar görüntülenir; aday seçimi, ekip ve ihtiyaçlar değiştirilemez.'
              : 'Bu etkinlik tamamlandı. Kayıtlar görüntülenir; aday seçimi, ekip ve ihtiyaçlar değiştirilemez.'}
          </p>
        )}

        {/* Duzeltme 29-B (Fahri satir 47): bu etkinlik icin verilen teklif. */}
        {etkinlikTeklifleri.length > 0 && (
          <section
            aria-label="Teklif"
            className="mt-4 bg-card border border-line rounded-lg px-5 py-4"
          >
            <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 mb-2">
              {etkinlikTeklifleri.length > 1 ? 'Teklifler' : 'Teklif'}
            </p>
            <ul className="divide-y divide-line">
              {etkinlikTeklifleri.map((t) => (
                <li
                  key={t.id}
                  className="py-2.5 first:pt-0 last:pb-0 flex items-center justify-between gap-3 flex-wrap"
                >
                  <div className="min-w-0 flex-1 basis-64">
                    <p className="font-display font-semibold text-ink break-words">
                      {t.baslik}
                    </p>
                    <p className="text-sm text-ink-72 mt-0.5">
                      {t.durum} · {t.tutar ?? 'Tutar girilmedi'} · Alıcı:{' '}
                      {t.alici ?? 'belirtilmedi'}
                    </p>
                  </div>
                  <Link
                    href={`/ajans/teklifler/${t.id}`}
                    className="kashe-tap shrink-0 px-3 py-1.5 border border-line-strong text-ink rounded-lg font-display font-semibold text-xs hover:border-brand-ink hover:text-brand-ink transition-colors"
                  >
                    Teklifi aç →
                    <BaglantiBekleme />
                  </Link>
                </li>
              ))}
            </ul>
          </section>
        )}

        {/* Sekme seridi — telefonda yatay kaydirilir */}
        <div
          role="tablist"
          aria-label="Etkinlik bölümleri"
          className="mt-4 flex items-center gap-1 overflow-x-auto border-b border-line mb-6"
        >
          {sekmeler.map((t) => {
            const secili = t.anahtar === sekme;
            return (
              <Link
                key={t.anahtar}
                role="tab"
                aria-selected={secili}
                href={`/etkinliklerim/${etkinlik.id}?sekme=${t.anahtar}`}
                className={
                  secili
                    ? 'shrink-0 flex items-center gap-1.5 px-3 py-2.5 border-b-2 border-brand-ink font-mono text-[11px] uppercase tracking-[0.14em] text-brand-ink'
                    : 'shrink-0 flex items-center gap-1.5 px-3 py-2.5 border-b-2 border-transparent font-mono text-[11px] uppercase tracking-[0.14em] text-ink-50 hover:text-ink transition-colors'
                }
              >
                {t.etiket}
                {!!t.sayi && t.sayi > 0 && (
                  <span className="font-mono text-[10px] text-ink-72 bg-paper-2 border border-line px-1.5 rounded-full">
                    {t.sayi}
                  </span>
                )}
                {/* Duzeltme 21-A: sekme degisimi sayfayi sunucudan yeniden
                    ceker; gelene kadar tiklanan sekmede donen halka. */}
                <BaglantiBekleme />
              </Link>
            );
          })}
        </div>

        {sekme === 'genel' && <div>{genelBloklariJsx}</div>}
        {sekme === 'adaylar' && kurulusEtkinligi && <div>{adaylarJsx}</div>}
        {sekme === 'ekip' && kurulusEtkinligi && <div>{ekipJsx}</div>}

        {sekme === 'tedarikciler' && tedarikciSekmesi && etkinlikKurulusu && (
          <div className="mt-6">
            <EtkinlikTedarikcileri
              organizationId={etkinlikKurulusu.id}
              eventId={etkinlik.id}
              atamalar={etkinlikTedarikcileriListesi}
              secenekler={tedarikciSecenekListesi}
              maliyetler={tedarikciMaliyetleri}
              yazabilir={etkinlikKurulusu.canManageSuppliers}
              maliyetYazilir={etkinlikKurulusu.canManageRates}
            />
          </div>
        )}

        {sekme === 'gorevler' && (
          <div>
            {!gorevModulAcik ? (
              <GorevModuluKapali
                ayarlarAcilabilir={!!etkinlikKurulusu?.canManageSettings}
              />
            ) : (
              <GorevListesi
                organizationId={etkinlikKurulusu!.id}
                gorevler={gorevler}
                yazabilir={!!etkinlikKurulusu?.canManageEvents}
                sabitEventId={etkinlik.id}
                atanabilirler={gorevAtananlari}
                etkinlikSecenekleri={[]}
                kullaniciId={user.id}
              />
            )}
          </div>
        )}

        {sekme === 'aktivite' && (
          <div>
            <AktiviteAkisi
              orgId={etkinlikKurulusu!.id}
              eventId={etkinlik.id}
            />
          </div>
        )}
      </div>
    </PanelKabugu>
  );
}
