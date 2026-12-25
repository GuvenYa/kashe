/**
 * KULLANIM RAPORU - ortak tipler ve bicimleme (Revizyon R13.2).
 *
 * Veri TEK KAYNAKTAN gelir: `kullanim_raporu(p_hafta)` RPC'si. Test hesaplari
 * ve yonetici hesaplari sayilara GIRMEZ (R13.1, `test_accounts`).
 *
 * SAYI UYDURULMAZ: RPC'nin `null` dondurdugu gosterge "ölçülmedi" yazilir;
 * sifirla KARISTIRILMAZ - biri olculmus, oteki olculememis.
 *
 * Bu dosya `use server` DEGIL: hem sunucu sayfasi hem istemci bileseni okur.
 */

export type KullanimSatiri = {
  hafta_basi: string;
  yeni_saglayici: number;
  yeni_musteri: number;
  onaylanan_profil: number;
  teklif_talebi: number;
  gorusme: number;
  teklif: number;
  kabul: number;
  rezervasyon: number;
  tamamlanan: number;
  iptal: number;
  tahsilat: number | null;
};

export type TestHesabi = {
  id: string;
  ad: string | null;
  rol: string;
  not: string | null;
  eklenme: string;
};

export type KullanimRaporu = {
  hafta: number;
  ilk_hafta: string;
  uretildi: string;
  olculmeyen: string[];
  ozet: {
    gercek_saglayici: number;
    yayinda_saglayici: number;
    gercek_musteri: number;
    test_hesabi: number;
    yonetici: number;
  };
  satirlar: KullanimSatiri[];
  test_hesaplari: TestHesabi[];
};

const ROL_ETIKETI: Record<string, string> = {
  professional: 'Profesyonel',
  agency: 'Ajans',
  client: 'Müşteri',
  business: 'Kurum',
};

export function rolEtiketi(rol: string): string {
  return ROL_ETIKETI[rol] ?? rol;
}

/** '2026-12-21' -> '21.12.2026' (saat dilimi cevirisi YOK: deger zaten gun). */
export function gunMetni(iso: string): string {
  const [yil, ay, gun] = iso.slice(0, 10).split('-');
  if (!yil || !ay || !gun) return iso;
  return `${gun}.${ay}.${yil}`;
}

/** Olculmus sayi oldugu gibi; `null` "ölçülmedi" (sifir DEGIL). */
export function olcum(deger: number | null | undefined): string {
  return deger === null || deger === undefined ? 'ölçülmedi' : String(deger);
}
