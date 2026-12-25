import { createClient } from '@/app/lib/supabase-server';
import {
  PanelBaslik,
  PanelKart,
  KpiKutu,
  KpiSatir,
  VeriTablosu,
  type VeriSatiri,
  type VeriSutunu,
} from '@/app/components/panel';
import { gunMetni, olcum, type KullanimRaporu } from '@/app/lib/kullanim-raporu';
import { TestHesabiYonetimi } from './test-hesabi-yonetimi';

/**
 * Revizyon R13.2 - kullanim raporu (`/admin/kullanim`).
 *
 * TEK VERI KAYNAGI `kullanim_raporu(p_hafta)` RPC'sidir; tablolar buradan
 * DOGRUDAN sorgulanmaz. Test hesaplari ve yonetici hesaplari sayilara girmez.
 *
 * ERISIM KORUMASI `app/admin/layout.tsx`'te; burada ikinci bir kontrol YOK.
 * RPC de yonetici degilse 42501 doner ve o durum asagida anlasilir bir
 * cumleye cevrilir.
 */

export const dynamic = 'force-dynamic';

export const metadata = { title: 'Kullanım raporu — Kashe' };

const HAFTA_SAYISI = 8;

const SUTUNLAR: VeriSutunu[] = [
  { anahtar: 'hafta', baslik: 'Hafta başı', kartEtiketiGizle: true },
  { anahtar: 'yeni_saglayici', baslik: 'Yeni sağlayıcı', sayisal: true },
  { anahtar: 'yeni_musteri', baslik: 'Yeni müşteri', sayisal: true },
  { anahtar: 'onaylanan_profil', baslik: 'Onaylanan profil', sayisal: true, dar: true },
  { anahtar: 'teklif_talebi', baslik: 'Teklif talebi', sayisal: true },
  { anahtar: 'gorusme', baslik: 'Görüşme', sayisal: true, dar: true },
  { anahtar: 'teklif', baslik: 'Teklif', sayisal: true },
  { anahtar: 'kabul', baslik: 'Kabul', sayisal: true },
  { anahtar: 'rezervasyon', baslik: 'Rezervasyon', sayisal: true },
  { anahtar: 'tamamlanan', baslik: 'Tamamlanan', sayisal: true },
  { anahtar: 'iptal', baslik: 'İptal', sayisal: true, dar: true },
  { anahtar: 'tahsilat', baslik: 'Tahsilat', sayisal: true, dar: true },
];

export default async function KullanimRaporuSayfasi() {
  const supabase = await createClient();
  const { data, error } = await supabase.rpc('kullanim_raporu', {
    p_hafta: HAFTA_SAYISI,
  });

  if (error || !data) {
    return (
      <div>
        <PanelBaslik eyebrow="Denetim">Kullanım raporu</PanelBaslik>
        <p className="text-sm text-ink-72">
          {error?.code === '42501'
            ? 'Bu sayfa için yönetici yetkisi gerekir.'
            : 'Rapor alınamadı. Biraz sonra yeniden dene.'}
        </p>
      </div>
    );
  }

  const rapor = data as KullanimRaporu;

  // En yeni hafta ustte.
  const satirlar: VeriSatiri[] = [...rapor.satirlar].reverse().map((s) => ({
    anahtar: s.hafta_basi,
    hucreler: {
      hafta: gunMetni(s.hafta_basi),
      yeni_saglayici: olcum(s.yeni_saglayici),
      yeni_musteri: olcum(s.yeni_musteri),
      onaylanan_profil: olcum(s.onaylanan_profil),
      teklif_talebi: olcum(s.teklif_talebi),
      gorusme: olcum(s.gorusme),
      teklif: olcum(s.teklif),
      kabul: olcum(s.kabul),
      rezervasyon: olcum(s.rezervasyon),
      tamamlanan: olcum(s.tamamlanan),
      iptal: olcum(s.iptal),
      tahsilat: olcum(s.tahsilat),
    },
  }));

  return (
    <div className="space-y-6">
      <PanelBaslik
        eyebrow="Denetim"
        altNot="Test hesapları ve yönetici hesapları sayılmaz. Haftalar Pazartesi başlar."
      >
        Kullanım raporu
      </PanelBaslik>

      <KpiSatir>
        <KpiKutu etiket="Gerçek sağlayıcı" deger={rapor.ozet.gercek_saglayici} />
        <KpiKutu etiket="Yayında sağlayıcı" deger={rapor.ozet.yayinda_saglayici} />
        <KpiKutu etiket="Gerçek müşteri" deger={rapor.ozet.gercek_musteri} />
        <KpiKutu etiket="Test hesabı" deger={rapor.ozet.test_hesabi} />
      </KpiSatir>

      <PanelKart baslik={`Son ${rapor.hafta} hafta`}>
        <VeriTablosu sutunlar={SUTUNLAR} satirlar={satirlar} bosMetin="Kayıt yok." />
        <p className="mt-3 text-xs text-ink-72">
          Sıfır, o hafta hiç kayıt olmadığını gösterir. Tahsilat henüz ölçülmüyor;
          ölçülmeyen gösterge sıfır yazılmaz.
        </p>
      </PanelKart>

      <PanelKart baslik="Test hesapları">
        <TestHesabiYonetimi hesaplar={rapor.test_hesaplari} />
      </PanelKart>
    </div>
  );
}
