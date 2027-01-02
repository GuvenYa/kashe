import Link from 'next/link';
import { createClient } from '@/app/lib/supabase-server';
import { yoneticiKapisi } from '@/app/lib/yonetici-kapisi';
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
  durumEtiketi,
  kaynakEtiketi,
  oranMetni,
  sayiMetni,
  tlMetni,
  turEtiketi,
  ucretsizDonemSuruyor,
  type TeklifUcretiOzeti,
} from '@/app/lib/teklif-ucreti-ozeti';
import { AyarFormu } from './ayar-formu';
import { ReferansFormu, type ReferansSatiri } from './referans-formu';

/**
 * Teklif ucreti - yonetici sayfasi (`/admin/teklif-ucretleri`). Asama A (golge)
 * ve Asama B'nin bakiye ozeti (salt okunur; yukleme, iade ve tahsilat
 * anahtari `/admin/bakiyeler` sayfasindadir).
 *
 * VERI KAYNAGI: ozet `teklif_ucreti_ozeti(p_gun)` RPC'sinden gelir; ucret
 * kayitlari buradan DOGRUDAN sorgulanmaz. Kademeler ve elle yazilmis referans
 * tutarlari tablolardan okunur (RLS: kademeleri uyeler, referanslari yalniz
 * yonetici okur). Yazma yalniz iki RPC ile (`actions.ts`).
 *
 * ERISIM: ilk satir `yoneticiKapisi()` (Guvenlik 09 kurali); RPC'ler de
 * yonetici degilse 42501 doner.
 */

export const dynamic = 'force-dynamic';

export const metadata = { title: 'Teklif ücretleri — Kashe' };

const GUN = 30;

const SIRA_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'Teklif sırası', kartEtiketiGizle: true },
  { anahtar: 'kayit', baslik: 'Teklif', sayisal: true },
  { anahtar: 'ucret', baslik: 'Hesaplanan ücret', sayisal: true },
];

const KADEME_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'İlk teklif ücreti', kartEtiketiGizle: true },
  { anahtar: 'kayit', baslik: 'Teklif', sayisal: true },
  { anahtar: 'ucret', baslik: 'Hesaplanan ücret', sayisal: true },
];

const DURUM_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'Durum', kartEtiketiGizle: true },
  { anahtar: 'kayit', baslik: 'Teklif', sayisal: true },
  { anahtar: 'ucret', baslik: 'Hesaplanan ücret', sayisal: true },
];

const TUR_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'Teklif türü', kartEtiketiGizle: true },
  { anahtar: 'kayit', baslik: 'Teklif', sayisal: true },
  { anahtar: 'goruldu', baslik: 'Müşteri gördü', sayisal: true },
  { anahtar: 'kabul', baslik: 'Kabul', sayisal: true },
  { anahtar: 'ucret', baslik: 'Hesaplanan ücret', sayisal: true },
];

const KAYNAK_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'Ücretin dayanağı', kartEtiketiGizle: true },
  { anahtar: 'kayit', baslik: 'Teklif', sayisal: true },
];

const TARIFE_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'ad', baslik: 'İş tutarı', kartEtiketiGizle: true },
  { anahtar: 'ucret', baslik: 'İlk teklif ücreti', sayisal: true },
];

type KademeSatiri = { upper_amount: number | string | null; first_offer_fee: number | string };
type ReferansVerisi = {
  category_id: number;
  amount: number | string;
  note: string | null;
  updated_at: string | null;
};

export default async function TeklifUcretleriSayfasi() {
  await yoneticiKapisi();
  const supabase = await createClient();

  const [ozetSonuc, kademeSonuc, referansSonuc, kategoriSonuc] = await Promise.all([
    supabase.rpc('teklif_ucreti_ozeti', { p_gun: GUN }),
    supabase
      .from('offer_fee_bands')
      .select('upper_amount, first_offer_fee')
      .order('upper_amount', { ascending: true, nullsFirst: false }),
    supabase
      .from('category_reference_amounts')
      .select('category_id, amount, note, updated_at'),
    supabase
      .from('service_categories')
      .select('id, name_tr')
      .eq('is_active', true)
      .order('name_tr'),
  ]);

  if (ozetSonuc.error || !ozetSonuc.data) {
    return (
      <div>
        <PanelBaslik eyebrow="Denetim">Teklif ücretleri</PanelBaslik>
        <p className="text-sm text-ink-72">
          {ozetSonuc.error?.code === '42501'
            ? 'Bu sayfa için yönetici yetkisi gerekir.'
            : 'Özet alınamadı. Teklif ücreti göçü bu ortama uygulanmamış olabilir.'}
        </p>
      </div>
    );
  }

  const ozet = ozetSonuc.data as TeklifUcretiOzeti;
  const kategoriler = ((kategoriSonuc.data ?? []) as { id: number; name_tr: string }[]).map(
    (k) => ({ id: k.id, ad: k.name_tr })
  );
  const kategoriAdi = new Map(kategoriler.map((k) => [k.id, k.ad]));
  const referanslar: ReferansSatiri[] = ((referansSonuc.data ?? []) as ReferansVerisi[])
    .map((r) => ({
      kategoriId: r.category_id,
      kategoriAdi: kategoriAdi.get(r.category_id) ?? `Kategori ${r.category_id}`,
      tutar: Number(r.amount),
      not: r.note,
      guncelleme: r.updated_at,
    }))
    .sort((a, b) => a.kategoriAdi.localeCompare(b.kategoriAdi, 'tr'));

  // Kademe tablosu: "10.000 TL'ye kadar", "10.000 - 25.000 TL", "250.000 TL uzeri".
  const kademeler = (kademeSonuc.data ?? []) as KademeSatiri[];
  const tarife: VeriSatiri[] = kademeler.map((k, i) => {
    const ust = k.upper_amount == null ? null : Number(k.upper_amount);
    const alt = i > 0 && kademeler[i - 1].upper_amount != null
      ? Number(kademeler[i - 1].upper_amount)
      : null;
    const ad =
      ust === null
        ? `${tlMetni(alt)} üzeri`
        : alt === null
          ? `${tlMetni(ust)} ve altı`
          : `${sayiMetni(alt + 1)} – ${tlMetni(ust)}`;
    return {
      anahtar: `kademe-${i}`,
      hucreler: { ad, ucret: tlMetni(Number(k.first_offer_fee)) },
    };
  });

  const t = ozet.toplam;
  const ucretsizDonem = ucretsizDonemSuruyor(ozet.ayar?.free_until ?? null);
  const tahsilatAcik = ozet.ayar?.charging_enabled === true;
  const bakiye = ozet.bakiye ?? null;

  return (
    <div className="space-y-6">
      <PanelBaslik
        eyebrow="Denetim"
        altNot={
          tahsilatAcik
            ? `Son ${ozet.gun} gün. Test hesaplarının teklifleri sayılmaz. Tahsilat açık: “ayrıldı”, “kesildi” ve “iade edildi” satırları gerçek bakiye hareketidir.`
            : `Son ${ozet.gun} gün. Test hesaplarının teklifleri sayılmaz. Para hareketi yok: tutarlar, tahsilat başlasaydı alınacak ücrettir.`
        }
      >
        Teklif ücretleri
      </PanelBaslik>

      <KpiSatir>
        <KpiKutu etiket="Ücret kaydı" deger={sayiMetni(t.kayit)} altNot="İlk teklifler" />
        <KpiKutu etiket="Hesaplanan ücret" deger={tlMetni(t.ucret)} />
        <KpiKutu
          etiket="Müşteri gördü"
          deger={oranMetni(t.goruldu, t.kayit)}
          altNot={`${sayiMetni(t.goruldu)} teklif`}
        />
        <KpiKutu
          etiket="Kabul edildi"
          deger={oranMetni(t.kabul, t.kayit)}
          altNot={`${sayiMetni(t.kabul)} teklif`}
        />
      </KpiSatir>

      <PanelKart baslik="Talepler">
        <p className="text-sm text-ink-72">
          Teklif alan talep: <span className="text-ink">{sayiMetni(ozet.talep.talep)}</span>
          {' · '}talep başına ortalama teklif:{' '}
          <span className="text-ink">
            {ozet.talep.teklif_ortalama == null
              ? '—'
              : new Intl.NumberFormat('tr-TR', { maximumFractionDigits: 2 }).format(
                  Number(ozet.talep.teklif_ortalama)
                )}
          </span>
          {' · '}kontenjanı dolan talep:{' '}
          <span className="text-ink">{sayiMetni(ozet.talep.dolu)}</span>
          {' · '}test hesabı kaydı: <span className="text-ink">{sayiMetni(t.test)}</span>
        </p>
      </PanelKart>

      <PanelKart baslik="Ücretsiz dönem ve ayarlar">
        <p className="mb-4 text-sm text-ink-72">
          {ucretsizDonem
            ? 'Ücretsiz dönem sürüyor: teklifler “lansman” olarak kaydediliyor.'
            : 'Ücretsiz dönem bitti: tahsilat devreye alınana kadar teklifler “tahsil edilecekti” olarak kaydediliyor.'}{' '}
          Değişiklikler denetim kaydına yazılır.
        </p>
        {ozet.ayar ? (
          <AyarFormu ayar={ozet.ayar} />
        ) : (
          <p className="text-sm text-ink-72">Ayar satırı okunamadı.</p>
        )}
      </PanelKart>

      <PanelKart baslik="Bakiye ve tahsilat">
        <p className="text-sm text-ink-72">
          {tahsilatAcik
            ? 'Tahsilat açık: ücretsiz dönem bittikten sonra verilen tekliflerin ücreti sağlayıcının bakiyesinden ayrılıyor.'
            : 'Tahsilat kapalı: hiçbir teklif bakiye istemiyor, ücret ayrılmıyor.'}
        </p>
        {bakiye ? (
          <p className="mt-2 text-sm text-ink-72">
            Bakiyesi olan sağlayıcı: <span className="text-ink">{sayiMetni(bakiye.cuzdan)}</span>
            {' · '}ödenmiş bakiye: <span className="text-ink">{tlMetni(bakiye.odenmis)}</span>
            {' · '}hediye kredisi: <span className="text-ink">{tlMetni(bakiye.hediye)}</span>
            {' · '}bekleyen tekliflere ayrılan:{' '}
            <span className="text-ink">{tlMetni(bakiye.ayrilan)}</span>
          </p>
        ) : null}
        <p className="mt-2 text-xs text-ink-72">
          Bakiye yükleme, geri ödeme, iade ve tahsilat anahtarı{' '}
          <Link href="/admin/bakiyeler" className="text-brand-ink hover:underline">
            Bakiyeler
          </Link>{' '}
          sayfasındadır.
        </p>
      </PanelKart>

      <PanelKart baslik="Sıra ve kademe dağılımı">
        <VeriTablosu
          sutunlar={SIRA_SUTUNLARI}
          satirlar={ozet.sira.map((s) => ({
            anahtar: `sira-${s.sira}`,
            hucreler: {
              ad: `${s.sira}. teklif`,
              kayit: sayiMetni(s.kayit),
              ucret: tlMetni(s.ucret),
            },
          }))}
          bosMetin="Teklif Topla yanıtı yok."
        />
        <div className="mt-6">
          <VeriTablosu
            sutunlar={KADEME_SUTUNLARI}
            satirlar={ozet.kademe.map((k) => ({
              anahtar: `kademe-${k.ilk_ucret}`,
              hucreler: {
                ad: tlMetni(k.ilk_ucret),
                kayit: sayiMetni(k.kayit),
                ucret: tlMetni(k.ucret),
              },
            }))}
            bosMetin="Kayıt yok."
          />
        </div>
      </PanelKart>

      <PanelKart baslik="Tür, durum ve dayanak">
        <VeriTablosu
          sutunlar={TUR_SUTUNLARI}
          satirlar={ozet.tur.map((x) => ({
            anahtar: `tur-${x.tur}`,
            hucreler: {
              ad: turEtiketi(x.tur),
              kayit: sayiMetni(x.kayit),
              goruldu: sayiMetni(x.goruldu),
              kabul: sayiMetni(x.kabul),
              ucret: tlMetni(x.ucret),
            },
          }))}
          bosMetin="Kayıt yok."
        />
        <div className="mt-6">
          <VeriTablosu
            sutunlar={DURUM_SUTUNLARI}
            satirlar={ozet.durum.map((x) => ({
              anahtar: `durum-${x.durum}-${x.neden}`,
              hucreler: {
                ad: durumEtiketi(x.durum, x.neden),
                kayit: sayiMetni(x.kayit),
                ucret: tlMetni(x.ucret),
              },
            }))}
            bosMetin="Kayıt yok."
          />
        </div>
        <div className="mt-6">
          <VeriTablosu
            sutunlar={KAYNAK_SUTUNLARI}
            satirlar={ozet.kaynak.map((x) => ({
              anahtar: `kaynak-${x.kaynak}`,
              hucreler: { ad: kaynakEtiketi(x.kaynak), kayit: sayiMetni(x.kayit) },
            }))}
            bosMetin="Kayıt yok."
          />
        </div>
      </PanelKart>

      <PanelKart baslik="Kademeler">
        <VeriTablosu sutunlar={TARIFE_SUTUNLARI} satirlar={tarife} bosMetin="Kademe okunamadı." />
        <p className="mt-3 text-xs text-ink-72">
          Sonraki tekliflerin ücreti sıra artışıyla hesaplanır ve 5 TL’ye
          yuvarlanır. Kademeler bu sayfadan değişmez; değişiklik veritabanı
          göçüyle yapılır.
        </p>
      </PanelKart>

      <PanelKart baslik="Kategori referans tutarları">
        <ReferansFormu kategoriler={kategoriler} satirlar={referanslar} />
      </PanelKart>
    </div>
  );
}
