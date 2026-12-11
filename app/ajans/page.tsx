import { redirect } from 'next/navigation';
import Link from 'next/link';
import { createClient } from '@/app/lib/supabase-server';
import { getCachedUser } from '@/app/lib/auth';
import { SuspendedNotice } from '@/app/components/suspended-notice';
import { getCrewContext } from '@/app/lib/org-context';
import { panelMenusu } from '@/app/lib/panel-menu';
import { panelKabukProps } from '@/app/lib/panel-kabuk';
import {
  PanelKabugu,
  PanelKart,
  KpiKutu,
  KpiSatir,
  VeriTablosu,
  type VeriSatiri,
} from '@/app/components/panel';
import { selamlama, tarihMetni, zamanMetni } from '@/app/lib/tarih';
import { etiketle } from '@/app/lib/etkinlik-turu';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { formatPrice } from '@/app/lib/profile-helpers';
import { gunMetni, ayAraligi, panelGunBugun } from '@/app/lib/panel-gosterge-data';
import { gorevSayilari, gecikmisGorevler } from '@/app/lib/gorev-data';
import { acikFirsatSayisi } from '@/app/lib/crm-data';
import { tedarikciOzeti } from '@/app/lib/tedarikci-data';
import { guvenDokumu } from '@/app/lib/guven-data';
import { GuvenDokumuKarti } from '@/app/components/guven/guven-dokumu-karti';
import { gorevDurumEtiketi } from '@/app/lib/gorevler';
import { getOwnPrivateProfile } from '@/app/lib/own-profile';
import { OnayDurumuBandi } from '@/app/profil/onay-durumu-bandi';

export const metadata = {
  title: 'Ajans paneli — Kashe',
};

/**
 * AJANS GOSTERGESI (D1a) — ajans kurulusunun calisma merkezi.
 *
 * Yeni bir yetki ya da yazma yolu ACMAZ: tum sayilar RLS'in zaten gosterdigi
 * satirlardan sayilir (`rfp_invites`, `proposals`, `events`, `crews`,
 * `organization_memberships`, `organization_talent_records`). Ic maliyet ve
 * marj OKUNMAZ — `internal.*` bu sayfaya girmez.
 *
 * SAYMA JS'TE: sayilar `count: 'exact', head: true` ile degil, RLS'in dondurdugu
 * satirlar uzerinde hesaplanir. Neden: olcutlerin bir kismi GOMULU kolona bakiyor
 * (davetin bagli oldugu RFP'nin durumu) ve PostgREST'te gomulu kolonla sayim
 * `!inner` + yol suzgeci gerektiriyor; satir sayisi kurulus basina kucuk oldugu
 * icin okunur olani sectik.
 */
type DavetSatiri = {
  id: string;
  status: string;
  proposal_id: string | null;
  provider_id: string;
  rfp: {
    id: string;
    title: string;
    status: string;
    deadline: string | null;
    buyer: { display_name: string | null } | null;
  } | null;
};

type TeklifSatiri = {
  id: string;
  title: string;
  status: string;
  created_at: string;
  rfp_id: string | null;
  client_name: string | null;
  buyer: { display_name: string | null } | null;
  current_version: {
    total_amount: number | null;
    /** Duzeltme 01 (#14): gecerlilik gecmisse teklif "acik is" degildir. */
    valid_until: string | null;
  } | null;
};

type EtkinlikSatiri = {
  id: string;
  title: string | null;
  event_type: string;
  start_date: string | null;
  end_date: string | null;
  event_types: { name_tr: string } | null;
  turkish_cities: { name: string } | null;
};

/** Yanit bekleyen davet: talep acik + ajans henuz yanitlamamis. */
const ACIK_RFP_DURUMU = ['sent', 'collecting'];
const YANITSIZ_DAVET = ['sent', 'viewed'];
/** Gonderilmis ama sonuclanmamis teklif. */
const BEKLEYEN_TEKLIF = ['sent', 'viewed'];

/**
 * Gecerliligi SURMEYEN teklif acik is degildir (Duzeltme 01 / #14).
 *
 * DB gunluk isle (`proposals_expire_stale`, 00:15) bu teklifleri `expired`
 * yapiyor; panel gun icinde de dogru gostersin diye ayni kurali okur
 * (`valid_until` bos ise sure yok, acik kalir). Kural DB'de; buradaki
 * kontrol yalniz GOSTERIM — durum yazimi yapilmaz.
 *
 * Zaman okumasi BU FONKSIYONUN ICINDE: sunucu bilesen govdesinde `Date.now()`
 * `react-hooks/purity` hatasi veriyor (bkz. FAZ 10d notu).
 */
function surumGecerli(surum: { valid_until: string | null } | null): boolean {
  const son = surum?.valid_until;
  if (!son) return true;
  const t = new Date(son).getTime();
  return !Number.isFinite(t) || t >= Date.now();
}

export default async function AjansPanelPage() {
  const supabase = await createClient();
  // FAZ 10b: etkinlik turu etiketleri `event_types` tablosundan
  // (pasif turler dahil; onbellekli tek okuma).
  const turler = await etkinlikTurleri({ hepsi: true });

  const user = await getCachedUser();
  if (!user) redirect('/giris?redirect=/ajans');

  const { data: profil } = await supabase
    .from('profiles')
    .select(
      'suspended_at, full_name, avatar_url, is_admin, role, approval_status, category_attributes'
    )
    .eq('id', user.id)
    .single();
  if (profil?.suspended_at) return <SuspendedNotice />;

  const { orgs } = await getCrewContext();
  const kurulus = orgs.find((o) => o.accountType === 'agency') ?? null;
  // Ajans baglami yoksa panelin gosterecegi bir sey yok.
  if (!kurulus) redirect('/profil');

  /**
   * ONAY DURUMU (bulgu 185): ajans hesabi `/profil`den bu panele yonlenir;
   * onay bekleyen / revizyon istenen ajans durumunu ve yonetici notunu burada
   * gorur. Yalniz ajansin KENDI hesabinda (kurulus uyelerinde degil). Not
   * kapali sutun: `get_own_private_profile` ile okunur.
   */
  let onayDurumu: { durum: string; not: string | null } | null = null;
  if (
    profil?.role === 'agency' &&
    profil.approval_status &&
    profil.approval_status !== 'approved'
  ) {
    const ozel = await getOwnPrivateProfile(supabase);
    onayDurumu = {
      durum: profil.approval_status,
      not: ozel?.approval_note ?? null,
    };
  }

  /**
   * Paket 38 (Fahri Word yaniti 3): ajans "yaptigi etkinlik turleri"ni
   * isaretlememisse hatirlatma karti. Profesyoneldeki "Etkinlik turlerini
   * isaretle" kartinin ajans karsiligi; yalniz ajansin KENDI hesabinda
   * (secim /profil/duzenle formunda, o hesabin profilinde).
   */
  const turBeyaniEksik = (() => {
    if (profil?.role !== 'agency') return false;
    const ham = (profil.category_attributes as Record<string, unknown> | null)
      ?.etkinlik_turleri;
    return !(Array.isArray(ham) && ham.length > 0);
  })();

  const bugun = panelGunBugun();
  const { ilk: ayIlk, son: aySon } = ayAraligi();

  const [
    davetSonuc,
    teklifSonuc,
    ayEtkinlikSonuc,
    yaklasanSonuc,
    ekipSonuc,
    uyeSonuc,
  ] = await Promise.all([
    supabase
      .from('rfp_invites')
      .select(
        `id, status, proposal_id, provider_id,
         rfp:rfps(
           id, title, status, deadline,
           buyer:organizations_public!rfps_organization_id_fkey(display_name)
         )`
      )
      .order('created_at', { ascending: false }),
    supabase
      .from('proposals')
      .select(
        `id, title, status, created_at, rfp_id, client_name,
         buyer:organizations_public!proposals_buyer_organization_id_fkey(display_name),
         current_version:proposal_versions!proposals_current_version_fkey(total_amount, valid_until)`
      )
      .eq('seller_organization_id', kurulus.id)
      .order('created_at', { ascending: false }),
    supabase
      .from('events')
      .select('id')
      .eq('organization_id', kurulus.id)
      .gte('start_date', ayIlk)
      .lte('start_date', aySon),
    supabase
      .from('events')
      .select(
        `id, title, event_type, start_date, end_date,
         event_types(name_tr), turkish_cities(name)`
      )
      .eq('organization_id', kurulus.id)
      .gte('start_date', bugun)
      .order('start_date', { ascending: true })
      .limit(5),
    supabase
      .from('crews')
      .select('id, status')
      .eq('organization_id', kurulus.id),
    supabase
      .from('organization_memberships')
      .select('id')
      .eq('organization_id', kurulus.id)
      .eq('status', 'active'),
  ]);

  if (davetSonuc.error) console.error('[ajans panel] davetler', davetSonuc.error);
  if (teklifSonuc.error) console.error('[ajans panel] teklifler', teklifSonuc.error);

  // D1b notu 2: `rfp_invites` RLS kurulusun saglayicisina gelen davetleri
  // aciyor ama kullanici birden cok kurulusun uyesi olabilir; sayim BU
  // kurulusun saglayici kaydiyla (`legacy_profile_id`) suzulur. Kopru alan
  // yok ise (eski kurulus) suzgec uygulanmaz ve RLS kapsami gecerli kalir.
  const tumDavetler = (davetSonuc.data ?? []) as unknown as DavetSatiri[];
  const davetler = kurulus.legacyProfileId
    ? tumDavetler.filter((d) => d.provider_id === kurulus.legacyProfileId)
    : tumDavetler;
  const teklifler = (teklifSonuc.data ?? []) as unknown as TeklifSatiri[];
  const ekipler = (ekipSonuc.data ?? []) as { id: string; status: string }[];
  const yaklasan = (yaklasanSonuc.data ?? []) as unknown as EtkinlikSatiri[];

  // Havuz sayisi yalniz modul acik ve `talent.view` varsa okunur.
  let havuzSayisi: number | null = null;
  if (kurulus.canViewTalent && kurulus.talentPoolEnabled) {
    const { data: havuz } = await supabase
      .from('organization_talent_records')
      .select('id')
      .eq('organization_id', kurulus.id);
    havuzSayisi = (havuz ?? []).length;
  }

  // FAZ 8a — gorev sayilari ve gecikmis gorevler (modul acikken).
  const gorevSayi = kurulus.tasksEnabled
    ? await gorevSayilari(kurulus.id)
    : null;
  const gecikmisler = kurulus.tasksEnabled
    ? await gecikmisGorevler(kurulus.id, 5)
    : [];

  // FAZ 8b — acik firsat sayisi (modul acik VE `crm.view` iken; tek `count`).
  const acikFirsat =
    kurulus.crmEnabled && kurulus.canViewCrm
      ? await acikFirsatSayisi(kurulus.id)
      : null;

  // FAZ 8c — tedarikci ozeti (modul acik VE `suppliers.view` iken).
  const tedarikciOzetSatiri =
    kurulus.suppliersEnabled && kurulus.canViewSuppliers
      ? await tedarikciOzeti(kurulus.id)
      : null;

  /**
   * FAZ 9c — kurulusun guven dokumu.
   *
   * Kurulus bir saglayici DEGIL; skor kurulusun pazaryeri kaydina
   * (`legacy_profile_id`) ait. Kopru alan yoksa (eski kurulus) okuma hic
   * denenmez. Yetkiyi RPC zorluyor: `settings.manage` olmayan uyede 42501
   * doner, `guvenDokumu` null verir ve kart cizilmez.
   */
  const guvenDokumuVerisi = kurulus.legacyProfileId
    ? await guvenDokumu(kurulus.legacyProfileId)
    : null;

  const acikDavetler = davetler.filter(
    (d) =>
      !!d.rfp &&
      ACIK_RFP_DURUMU.includes(d.rfp.status) &&
      YANITSIZ_DAVET.includes(d.status)
  );
  const bekleyenTeklifler = teklifler.filter(
    (t) =>
      BEKLEYEN_TEKLIF.includes(t.status) && surumGecerli(t.current_version)
  );
  const taslakSayisi = teklifler.filter((t) => t.status === 'draft').length;
  const ayEtkinlikSayisi = (ayEtkinlikSonuc.data ?? []).length;
  const aktifEkipSayisi = ekipler.filter((e) => e.status === 'confirmed').length;
  const uyeSayisi = (uyeSonuc.data ?? []).length;

  // "Acik isler" — gelen davetler ve yanit bekleyen teklifler TEK listede.
  const acikIsler: VeriSatiri[] = [
    ...acikDavetler.map((d) => ({
      anahtar: 'davet-' + d.id,
      href: `/ajans/rfp/${d.rfp!.id}`,
      hucreler: {
        baslik: d.rfp!.title,
        tur: 'Teklif talebi',
        taraf: d.rfp!.buyer?.display_name?.trim() || 'Kuruluş',
        tarih: d.rfp!.deadline ? zamanMetni(d.rfp!.deadline) : '—',
        durum: d.status === 'viewed' ? 'Görüldü' : 'Yeni',
      },
    })),
    ...bekleyenTeklifler.map((t) => ({
      anahtar: 'teklif-' + t.id,
      href: `/ajans/teklifler/${t.id}`,
      hucreler: {
        baslik: t.title,
        tur: t.rfp_id ? 'RFP yanıtı' : 'Teklif',
        taraf:
          t.buyer?.display_name?.trim() || t.client_name?.trim() || 'Müşteri',
        tarih: tarihMetni(t.created_at) ?? '—',
        durum: t.status === 'viewed' ? 'Görüldü' : 'Gönderildi',
      },
    })),
  ];

  const yaklasanSatirlar: VeriSatiri[] = yaklasan.map((e) => ({
    anahtar: e.id,
    href: `/etkinliklerim/${e.id}`,
    hucreler: {
      baslik:
        e.title?.trim() ||
        e.event_types?.name_tr ||
        etiketle(turler, e.event_type) ||
        'Etkinlik',
      tarih: gunMetni(e.start_date, e.end_date),
      sehir: e.turkish_cities?.name ?? '—',
    },
  }));

  const menu = await panelMenusu();
  // Hesap karti TEK KAYNAK (hijyen 04); ekip sayisi gostergeye ozgu ek.
  const { hesap: kurulusHesabi } = await panelKabukProps(kurulus.id);

  return (
    <PanelKabugu
      menu={menu}
      yonetici={!!profil?.is_admin}
      hesap={{
        ...kurulusHesabi,
        altSatir: `${kurulusHesabi.altSatir} · ${uyeSayisi} kişilik ekip`,
      }}
      ustBaslik={{
        eyebrow: 'Ajans paneli · Genel bakış',
        baslik: (
          <>
            {selamlama()},{' '}
            <em className="not-italic text-brand-accent">{kurulus.name}</em>
          </>
        ),
        sagAlan: (
          <p className="font-mono text-[11px] uppercase tracking-[0.14em] text-ink-50">
            {tarihMetni(new Date().toISOString())}
          </p>
        ),
      }}
    >
      {onayDurumu && (
        <div className="max-w-3xl mb-8">
          <OnayDurumuBandi
            durum={onayDurumu.durum}
            not={onayDurumu.not}
            onizlemeHref={null}
          />
        </div>
      )}

      {turBeyaniEksik && (
        <div className="max-w-3xl mb-8 rounded-xl border border-brand-ink/25 bg-brand-ink-08 p-6">
          <p className="font-display text-[11px] font-semibold uppercase tracking-[0.14em] text-brand-ink">
            Görünürlük
          </p>
          <h2 className="font-display font-semibold text-xl text-ink mt-1">
            Yaptığın etkinlik türlerini işaretle
          </h2>
          <p className="text-ink-72 text-sm mt-2 leading-relaxed">
            Keşfet&apos;te &quot;Etkinlik türü&quot; filtresi kullanıldığında
            yalnızca bu alanı doldurmuş profiller listeleniyor. Seçtiklerin
            profilinde ve etkinlik sahiplerinin aday listesinde de görünür.
          </p>
          <Link
            href="/profil/duzenle#etkinlik-turleri"
            className="mt-4 inline-flex items-center gap-2 px-5 py-2.5 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors"
          >
            Etkinlik türlerini seç →
          </Link>
        </div>
      )}

      <KpiSatir>
        <KpiKutu
          etiket="Açık RFP"
          deger={acikDavetler.length}
          altNot="Yanıt bekleyen davet"
          vurgu={acikDavetler.length > 0 ? 'accent' : 'none'}
          href={kurulus.canViewProposals ? '/ajans/rfp' : undefined}
        />
        <KpiKutu
          etiket="Bekleyen teklif"
          deger={bekleyenTeklifler.length}
          altNot={
            taslakSayisi > 0 ? `${taslakSayisi} taslak ayrıca var` : 'Taslak yok'
          }
          href={kurulus.canViewProposals ? '/ajans/teklifler' : undefined}
        />
        <KpiKutu
          etiket="Bu ay etkinlik"
          deger={ayEtkinlikSayisi}
          altNot="Kuruluş adına"
          href={kurulus.canViewEvents ? '/etkinliklerim' : undefined}
        />
        <KpiKutu
          etiket="Aktif ekip"
          deger={aktifEkipSayisi}
          altNot="Onaylı ekip"
          vurgu={aktifEkipSayisi > 0 ? 'moss' : 'none'}
          href={kurulus.canViewCrew ? '/ajans/ekipler' : undefined}
        />
      </KpiSatir>

      {/* FAZ 8a — gorev kutusu ayri satirda: KPI satiri dort kutuluk bir
          desen (DESIGN.md bolum 9), besinci kutu duzeni bozardi. */}
      <div className="grid grid-cols-2 lg:grid-cols-4 gap-4 mb-8">
        {gorevSayi ? (
          <>
            <KpiKutu
              etiket="Açık görev"
              deger={gorevSayi.acik}
              altNot="Tamamlanmamış"
              vurgu={gorevSayi.acik > 0 ? 'accent' : 'none'}
              href={`/kurulus/gorevler?kurulus=${kurulus.id}`}
            />
            <KpiKutu
              etiket="Gecikmiş görev"
              deger={gorevSayi.gecikmis}
              altNot="Son tarihi geçti"
              vurgu={gorevSayi.gecikmis > 0 ? 'accent' : 'none'}
              href={`/kurulus/gorevler?kurulus=${kurulus.id}`}
            />
          </>
        ) : (
          <KpiKutu
            etiket="Görevler"
            deger="Kapalı"
            altNot={
              kurulus.canManageSettings ? (
                <Link
                  href="/kurumsal/ayarlar"
                  className="text-brand-ink hover:underline"
                >
                  Ayarlar →
                </Link>
              ) : (
                'Modül kapalı'
              )
            }
          />
        )}

        {/* FAZ 8b — acik firsat. Modul kapali ya da yetki yoksa kutu HIC
            cizilmez: "Kapalı" yazmak CRM olmayan bir kurulusta kafa
            karistirirdi (gorev modulu kurumda acilabilir, CRM ajansa ozel). */}
        {acikFirsat !== null && (
          <KpiKutu
            etiket="Açık fırsat"
            deger={acikFirsat}
            altNot="Kapanmamış"
            vurgu={acikFirsat > 0 ? 'accent' : 'none'}
            href={`/ajans/musteriler?kurulus=${kurulus.id}`}
          />
        )}
      </div>

      <div className="grid grid-cols-1 lg:grid-cols-3 gap-5">
        <div className="lg:col-span-2 space-y-5">
          <PanelKart
            baslik="Açık işler"
            tumuHref={kurulus.canViewProposals ? '/ajans/teklifler' : undefined}
          >
            <VeriTablosu
              sutunlar={[
                { anahtar: 'baslik', baslik: 'Başlık', kartEtiketiGizle: true },
                { anahtar: 'tur', baslik: 'Tür' },
                { anahtar: 'taraf', baslik: 'Karşı taraf' },
                { anahtar: 'tarih', baslik: 'Son tarih' },
                { anahtar: 'durum', baslik: 'Durum' },
              ]}
              satirlar={acikIsler}
              bosMetin="Açık iş yok. Gelen talepler ve gönderilmiş teklifler burada görünür."
            />
            {/* FAZ 8c — tedarikci ozeti. KPI satirina kutu EKLENMEDI: satir dort
                kutuluk bir desen (DESIGN.md bolum 9), besincisi duzeni bozardi;
                bilgi burada tek satir olarak duruyor. */}
            {tedarikciOzetSatiri && (
              <p className="mt-4 pt-4 border-t border-line text-sm text-ink-72">
                Tedarikçiler: {tedarikciOzetSatiri.aktif} kayıt ·{' '}
                {tedarikciOzetSatiri.aktifAtama} atama{' '}
                <Link
                  href={`/ajans/tedarikciler?kurulus=${kurulus.id}`}
                  className="text-brand-ink hover:underline"
                >
                  →
                </Link>
              </p>
            )}
          </PanelKart>

          <PanelKart
            baslik="Yaklaşan etkinlikler"
            tumuHref={kurulus.canViewEvents ? '/etkinliklerim' : undefined}
          >
            <VeriTablosu
              sutunlar={[
                { anahtar: 'baslik', baslik: 'Etkinlik', kartEtiketiGizle: true },
                { anahtar: 'tarih', baslik: 'Tarih' },
                { anahtar: 'sehir', baslik: 'Şehir' },
              ]}
              satirlar={yaklasanSatirlar}
              bosMetin="Yaklaşan etkinlik yok."
            />
          </PanelKart>
        </div>

        <aside className="space-y-5">
          {/* Duzeltme 13-E (bulgu 122): sihirbaza gostergeden yol. Sihirbazin
              ilk adimi Kashe AI analizi; ayri bir urun gibi gorunmez. */}
          {kurulus.canManageEvents && (
            <PanelKart baslik="Etkinliğini planla">
              <p className="text-sm text-ink-72 leading-relaxed">
                Etkinliği birkaç cümleyle anlat; Kashe AI rolleri, kişi
                sayılarını ve bütçeyi çıkarsın, sen onayla.
              </p>
              <Link
                href={`/etkinlik-sihirbazi?kurulus=${kurulus.id}`}
                className="kashe-tap mt-3 inline-flex items-center gap-1.5 px-4 py-2 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors"
              >
                Kashe AI ile anlat →
              </Link>
            </PanelKart>
          )}

          <PanelKart baslik="Ekip ve havuz">
            <dl className="space-y-3">
              <div className="flex items-baseline justify-between gap-3">
                <dt className="text-sm text-ink-72">Kuruluş üyesi</dt>
                <dd className="font-display text-xl text-ink tabular-nums">
                  {uyeSayisi}
                </dd>
              </div>
              {havuzSayisi !== null && (
                <div className="flex items-baseline justify-between gap-3">
                  <dt className="text-sm text-ink-72">Havuz kaydı</dt>
                  <dd className="font-display text-xl text-ink tabular-nums">
                    {havuzSayisi}
                  </dd>
                </div>
              )}
            </dl>
            <div className="mt-4 pt-4 border-t border-line space-y-1.5">
              {kurulus.canViewTalent && kurulus.talentPoolEnabled && (
                <Link
                  href="/ajans/havuz"
                  className="kashe-tap block text-sm text-brand-ink hover:underline"
                >
                  Yetenek havuzu →
                </Link>
              )}
              {kurulus.canViewCrew && (
                <Link
                  href="/ajans/ekipler"
                  className="kashe-tap block text-sm text-brand-ink hover:underline"
                >
                  Ekip yönetimi →
                </Link>
              )}
            </div>
          </PanelKart>

          {gecikmisler.length > 0 && (
            <PanelKart
              baslik="Gecikmiş görevler"
              tumuHref={`/kurulus/gorevler?kurulus=${kurulus.id}`}
            >
              <ul className="divide-y divide-line">
                {gecikmisler.map((g) => (
                  <li key={g.id} className="py-2 first:pt-0 last:pb-0">
                    <p className="text-sm text-ink truncate">{g.title}</p>
                    <p className="text-[11px] text-danger">
                      {gorevDurumEtiketi(g.status)}
                      {g.assignee?.full_name
                        ? ` · ${g.assignee.full_name}`
                        : g.havuz?.name
                          ? ` · ${g.havuz.name}`
                          : ''}
                    </p>
                  </li>
                ))}
              </ul>
            </PanelKart>
          )}

          {kurulus.canViewFinance && (
            <PanelKart baslik="Kazançlar">
              <p className="text-sm text-ink-72">
                Tamamlanan işlerin geliri ve komisyon dökümü kazançlar
                sayfasında.
              </p>
              <Link
                href="/kazanclarim"
                className="kashe-tap mt-3 inline-block text-sm text-brand-ink hover:underline"
              >
                Kazançlarım →
              </Link>
            </PanelKart>
          )}
        </aside>
      </div>

      {/* Bekleyen teklif tutarlari burada TOPLANMAZ: gonderilmis teklifin
          toplami surumde duruyor, ama "beklenen gelir" gibi bir rakam uretmek
          tahmin olurdu (teklif kabul edilmedi). Tutar teklif sayfasinda. */}
      {bekleyenTeklifler.length > 0 && bekleyenTeklifler[0].current_version && (
        <p className="mt-6 text-xs text-ink-50">
          En son gönderilen teklif:{' '}
          {formatPrice(bekleyenTeklifler[0].current_version.total_amount ?? 0)}{' '}
          (KDV dahil)
        </p>
      )}

      {/* GUVEN DOKUMU (FAZ 9c) — mevcut kartlarin ALTINDA, tam genislik.
          Itiraz yalniz `settings.manage` ile acilir; yetkisiz uye mevcut
          itirazi salt okunur gorur. RPC yetki vermezse kart hic cizilmez. */}
      {guvenDokumuVerisi && (
        <div className="mt-6">
          <GuvenDokumuKarti
            dokum={guvenDokumuVerisi}
            providerId={guvenDokumuVerisi.provider_id}
            itirazEdebilir={kurulus.canManageSettings}
          />
        </div>
      )}
    </PanelKabugu>
  );
}
