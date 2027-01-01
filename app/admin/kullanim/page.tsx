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
import { gunMetni, olcum, type KullanimRaporu } from '@/app/lib/kullanim-raporu';
import {
  kaynakEtiketi,
  type KayitKaynagiRaporu,
  type KaynakSatiri,
} from '@/app/lib/kayit-kaynagi';
import { TestHesabiYonetimi } from './test-hesabi-yonetimi';

/**
 * Revizyon R13.2 - kullanim raporu (`/admin/kullanim`).
 *
 * VERI KAYNAGI iki RPC'dir: `kullanim_raporu(p_hafta)` ve (Revizyon R12.2)
 * `kayit_kaynagi_raporu()`; tablolar buradan DOGRUDAN sorgulanmaz. Test hesaplari ve yonetici hesaplari sayilara girmez.
 *
 * ERISIM: ilk satir `yoneticiKapisi()` (Guvenlik 09 kurali: her admin sayfasi).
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

/** Revizyon R12.2: kayit kaynagi tablolari (beyan ve kampanya etiketi ortak sutunlar). */
const KAYNAK_SUTUNLARI: VeriSutunu[] = [
  { anahtar: 'kaynak', baslik: 'Kaynak', kartEtiketiGizle: true },
  { anahtar: 'kayit', baslik: 'Kayıt', sayisal: true },
  { anahtar: 'saglayici', baslik: 'Sağlayıcı', sayisal: true },
  { anahtar: 'yayinda', baslik: 'Yayında sağlayıcı', sayisal: true, dar: true },
  { anahtar: 'musteri', baslik: 'Müşteri', sayisal: true },
  { anahtar: 'talep', baslik: 'Talep açan müşteri', sayisal: true, dar: true },
];

function kaynakSatirlari(
  liste: KaynakSatiri[],
  ad: (s: KaynakSatiri) => string
): VeriSatiri[] {
  return liste.map((s, i) => ({
    anahtar: `${ad(s)}-${i}`,
    hucreler: {
      kaynak: ad(s),
      kayit: olcum(s.kayit),
      saglayici: olcum(s.saglayici),
      yayinda: olcum(s.yayinda_saglayici),
      musteri: olcum(s.musteri),
      talep: olcum(s.talep_acan_musteri),
    },
  }));
}

export default async function KullanimRaporuSayfasi() {
  await yoneticiKapisi();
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

  // Revizyon R12.2: kayit kaynagi. Rapor alinamazsa (or. goc henuz
  // uygulanmadiysa) sayfanin kalani yine gosterilir.
  const kaynakSonuc = await supabase.rpc('kayit_kaynagi_raporu');
  const kaynak =
    kaynakSonuc.error || !kaynakSonuc.data
      ? null
      : (kaynakSonuc.data as KayitKaynagiRaporu);
  const beyanSatirlari = kaynak
    ? kaynakSatirlari(kaynak.beyan, (s) => kaynakEtiketi(s.kaynak))
    : [];
  const etiketSatirlari = kaynak
    ? kaynakSatirlari(
        kaynak.utm,
        (s) =>
          [s.kaynak, s.ortam, s.kampanya].filter(Boolean).join(' · ') || '—'
      )
    : [];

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

      <PanelKart baslik="Kayıt kaynağı">
        {kaynak ? (
          <>
            <p className="mb-3 text-xs text-ink-72">
              {olcum(kaynak.toplam_kayit)} kayıttan {olcum(kaynak.kaynagi_olan)}{' '}
              tanesinde kaynak bilgisi var. Kaynak, üyenin kayıt sırasında
              isteğe bağlı verdiği yanıttır; bu özellikten önceki kayıtlar
              “Belirtilmedi” satırındadır.
            </p>
            <VeriTablosu
              sutunlar={KAYNAK_SUTUNLARI}
              satirlar={beyanSatirlari}
              bosMetin="Kayıt yok."
            />
            <p className="font-display text-sm text-ink mt-6 mb-1">
              Kampanya etiketleri
            </p>
            <p className="mb-3 text-xs text-ink-72">
              Kayıt bağlantısına eklenen etiketler (kaynak · ortam · kampanya).
              Örnek bağlantı: /uye-ol?utm_source=instagram&amp;utm_medium=reklam&amp;utm_campaign=ocak
            </p>
            <VeriTablosu
              sutunlar={KAYNAK_SUTUNLARI}
              satirlar={etiketSatirlari}
              bosMetin="Kampanya etiketiyle gelen kayıt yok."
            />
          </>
        ) : (
          <p className="text-sm text-ink-72">Kayıt kaynağı raporu alınamadı.</p>
        )}
      </PanelKart>

      <PanelKart baslik="Test hesapları">
        <TestHesabiYonetimi hesaplar={rapor.test_hesaplari} />
      </PanelKart>
    </div>
  );
}
