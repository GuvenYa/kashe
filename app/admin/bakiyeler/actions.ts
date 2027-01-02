'use server';

import { createClient } from '@/app/lib/supabase-server';
import { revalidatePath } from 'next/cache';
import { UUID_KALIBI, tutarOku } from '@/app/lib/bakiye';
import { tlMetni } from '@/app/lib/teklif-ucreti-ozeti';

/**
 * Yonetici bakiye islemleri (teklif ucreti Asama B).
 *
 * YETKI DENETIMI VERITABANINDA: RPC'lerin hepsi yonetici degilse 42501 doner
 * ve denetim kaydini (`admin_audit_log`) kendisi yazar. Tutar ve bakiye
 * denetimi de veritabanindadir; burada yalniz bicim denetlenir ve veritabani
 * hata kodu anlasilir bir cumleye cevrilir.
 *
 * Defter satiri degistirilemez: yanlis bir islem geri alinamaz, ancak ters
 * kayitla (duzeltme) duzeltilir.
 */

type Sonuc = { success: true; mesaj: string } | { success: false; error: string };

const ACIKLAMA_EN_AZ = 5;
const ACIKLAMA_EN_COK = 500;
const REFERANS_EN_COK = 120;

function ortakHata(kod: string | undefined): string | null {
  if (kod === '42501') return 'Bu işlem için yönetici yetkisi gerekir.';
  if (kod === 'TU002' || kod === '23514') return 'Bakiye bu işlem için yeterli değil.';
  return null;
}

const BILINMEYEN = 'İşlem tamamlanamadı. Biraz sonra yeniden dene.';

function aciklamaHatasi(not: string): string | null {
  if (not.length < ACIKLAMA_EN_AZ) return `Açıklama yaz (en az ${ACIKLAMA_EN_AZ} karakter).`;
  if (not.length > ACIKLAMA_EN_COK) return `Açıklama en çok ${ACIKLAMA_EN_COK} karakter olabilir.`;
  return null;
}

function yenile(saglayici?: string) {
  revalidatePath('/admin/bakiyeler');
  revalidatePath('/admin/teklif-ucretleri');
  if (saglayici) revalidatePath(`/admin/bakiyeler/${saglayici}`);
}

/** Odenmis bakiye ya da hediye kredisi yukler. */
export async function bakiyeYukle(girdi: {
  saglayici: string;
  tutar: string;
  hediye: boolean;
  referans: string;
  not: string;
}): Promise<Sonuc> {
  if (!UUID_KALIBI.test(girdi.saglayici)) return { success: false, error: 'Sağlayıcı bulunamadı.' };
  const tutar = tutarOku(girdi.tutar);
  if (tutar === null || tutar <= 0) {
    return { success: false, error: 'Tutarı 1.250 ya da 1.250,50 biçiminde yaz.' };
  }
  const referans = girdi.referans.trim();
  const not = girdi.not.trim();
  if (referans.length > REFERANS_EN_COK) {
    return { success: false, error: `Referans en çok ${REFERANS_EN_COK} karakter olabilir.` };
  }
  if (girdi.hediye) {
    const h = aciklamaHatasi(not);
    if (h) return { success: false, error: `Hediye kredisi için açıklama gerekir. ${h}` };
  } else if (not.length > ACIKLAMA_EN_COK) {
    return { success: false, error: `Açıklama en çok ${ACIKLAMA_EN_COK} karakter olabilir.` };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('bakiye_yukle', {
    p_saglayici: girdi.saglayici,
    p_tutar: tutar,
    p_hediye: girdi.hediye,
    p_ref: referans || null,
    p_not: not || null,
  });
  if (error) {
    console.error('[admin-bakiye] yukleme hatasi:', error.code);
    const ortak = ortakHata(error.code);
    if (ortak) return { success: false, error: ortak };
    if (error.code === 'P0002') {
      return { success: false, error: 'Bu hesap bir sağlayıcı (profesyonel ya da ajans) değil.' };
    }
    if (error.code === '23505') {
      return { success: false, error: 'Bu referansla bir yükleme zaten kayıtlı; ikinci kez yazılmadı.' };
    }
    if (error.code === '22023') {
      return { success: false, error: 'Tutar geçersiz ya da en az yükleme tutarının altında.' };
    }
    return { success: false, error: BILINMEYEN };
  }
  yenile(girdi.saglayici);
  return {
    success: true,
    mesaj: `${tlMetni(tutar)} ${girdi.hediye ? 'hediye kredisi' : 'ödenmiş bakiye'} yüklendi.`,
  };
}

/** Kullanilmayan odenmis bakiyenin geri odendigini kaydeder. */
export async function bakiyeCek(girdi: {
  saglayici: string;
  tutar: string;
  referans: string;
  not: string;
}): Promise<Sonuc> {
  if (!UUID_KALIBI.test(girdi.saglayici)) return { success: false, error: 'Sağlayıcı bulunamadı.' };
  const tutar = tutarOku(girdi.tutar);
  if (tutar === null || tutar <= 0) {
    return { success: false, error: 'Tutarı 1.250 ya da 1.250,50 biçiminde yaz.' };
  }
  const referans = girdi.referans.trim();
  const not = girdi.not.trim();
  if (referans.length > REFERANS_EN_COK) {
    return { success: false, error: `Referans en çok ${REFERANS_EN_COK} karakter olabilir.` };
  }
  const h = aciklamaHatasi(not);
  if (h) return { success: false, error: h };

  const supabase = await createClient();
  const { error } = await supabase.rpc('bakiye_cek', {
    p_saglayici: girdi.saglayici,
    p_tutar: tutar,
    p_ref: referans || null,
    p_not: not,
  });
  if (error) {
    console.error('[admin-bakiye] cekim hatasi:', error.code);
    const ortak = ortakHata(error.code);
    if (ortak) return { success: false, error: ortak };
    if (error.code === 'P0002') return { success: false, error: 'Bu sağlayıcının bakiyesi yok.' };
    if (error.code === '22023') {
      return {
        success: false,
        error: 'Tutar, çekilebilir ödenmiş bakiyeyi aşıyor. Ayrılmış tutar ve hediye kredisi çekilemez.',
      };
    }
    return { success: false, error: BILINMEYEN };
  }
  yenile(girdi.saglayici);
  return { success: true, mesaj: `${tlMetni(tutar)} geri ödeme kaydedildi.` };
}

/** Isaretli duzeltme (ters kayit). Iki tutardan en az biri sifirdan farkli olmali. */
export async function bakiyeDuzelt(girdi: {
  saglayici: string;
  odenmis: string;
  hediye: string;
  not: string;
}): Promise<Sonuc> {
  if (!UUID_KALIBI.test(girdi.saglayici)) return { success: false, error: 'Sağlayıcı bulunamadı.' };
  const odenmis = girdi.odenmis.trim() ? tutarOku(girdi.odenmis, true) : 0;
  const hediye = girdi.hediye.trim() ? tutarOku(girdi.hediye, true) : 0;
  if (odenmis === null || hediye === null) {
    return { success: false, error: 'Tutarları 50, -50 ya da 12,50 biçiminde yaz.' };
  }
  if (odenmis === 0 && hediye === 0) {
    return { success: false, error: 'En az bir tutar sıfırdan farklı olmalı.' };
  }
  const not = girdi.not.trim();
  const h = aciklamaHatasi(not);
  if (h) return { success: false, error: h };

  const supabase = await createClient();
  const { error } = await supabase.rpc('bakiye_duzelt', {
    p_saglayici: girdi.saglayici,
    p_odenmis: odenmis,
    p_hediye: hediye,
    p_not: not,
  });
  if (error) {
    console.error('[admin-bakiye] duzeltme hatasi:', error.code);
    const ortak = ortakHata(error.code);
    if (ortak) return { success: false, error: ortak };
    if (error.code === 'P0002') {
      return { success: false, error: 'Bu hesap bir sağlayıcı (profesyonel ya da ajans) değil.' };
    }
    if (error.code === '22023') {
      return {
        success: false,
        error: 'Düzeltme, bakiyeyi bekleyen tekliflere ayrılmış tutarın altına indiremez.',
      };
    }
    return { success: false, error: BILINMEYEN };
  }
  yenile(girdi.saglayici);
  return { success: true, mesaj: 'Düzeltme kaydedildi.' };
}

/** Tek bir ucretin iadesi. */
export async function ucretIade(girdi: {
  ucret: string;
  saglayici: string;
  not: string;
}): Promise<Sonuc> {
  if (!UUID_KALIBI.test(girdi.ucret)) return { success: false, error: 'Ücret kaydı bulunamadı.' };
  const not = girdi.not.trim();
  const h = aciklamaHatasi(not);
  if (h) return { success: false, error: h };

  const supabase = await createClient();
  const { data, error } = await supabase.rpc('teklif_ucreti_iade', {
    p_ucret: girdi.ucret,
    p_not: not,
  });
  if (error) {
    console.error('[admin-bakiye] iade hatasi:', error.code);
    const ortak = ortakHata(error.code);
    if (ortak) return { success: false, error: ortak };
    if (error.code === 'P0002') return { success: false, error: 'Ücret kaydı bulunamadı.' };
    return { success: false, error: BILINMEYEN };
  }
  const sonuc = (data as { sonuc?: string; ucret?: number | string } | null) ?? {};
  yenile(UUID_KALIBI.test(girdi.saglayici) ? girdi.saglayici : undefined);
  if (sonuc.sonuc === 'iade') {
    return { success: true, mesaj: `${tlMetni(Number(sonuc.ucret))} bakiyeye iade edildi.` };
  }
  if (sonuc.sonuc === 'serbest') {
    return { success: true, mesaj: 'Ayrılmış tutar serbest bırakıldı; ücret kesilmeyecek.' };
  }
  return { success: false, error: 'Bu kayıtta iade edilecek bir para hareketi yok.' };
}

/** Bir talebin butun ucretlerinin iadesi; talep aktifse kapatilir. */
export async function talepIade(girdi: {
  talep: string;
  saglayici: string;
  not: string;
}): Promise<Sonuc> {
  if (!UUID_KALIBI.test(girdi.talep)) return { success: false, error: 'Talep bulunamadı.' };
  const not = girdi.not.trim();
  const h = aciklamaHatasi(not);
  if (h) return { success: false, error: h };

  const supabase = await createClient();
  const { data, error } = await supabase.rpc('teklif_talebi_iade', {
    p_talep: girdi.talep,
    p_not: not,
  });
  if (error) {
    console.error('[admin-bakiye] talep iadesi hatasi:', error.code);
    const ortak = ortakHata(error.code);
    if (ortak) return { success: false, error: ortak };
    if (error.code === 'P0002') return { success: false, error: 'Talep bulunamadı.' };
    return { success: false, error: BILINMEYEN };
  }
  const s =
    (data as {
      kapatildi?: boolean;
      iade?: number;
      serbest?: number;
      tutar?: number | string;
    } | null) ?? {};
  yenile(UUID_KALIBI.test(girdi.saglayici) ? girdi.saglayici : undefined);
  const parcalar = [
    s.kapatildi ? 'Talep kapatıldı.' : 'Talep zaten kapalıydı.',
    `${Number(s.iade ?? 0)} kesilmiş ücret iade edildi (${tlMetni(Number(s.tutar ?? 0))}).`,
    `${Number(s.serbest ?? 0)} ayrılmış ücret serbest bırakıldı.`,
  ];
  return { success: true, mesaj: parcalar.join(' ') };
}

/** Tahsilat anahtari ve en az yukleme tutari. */
export async function tahsilatAyarKaydet(girdi: {
  acik: boolean;
  enAzYukleme: string;
}): Promise<Sonuc> {
  const enAz = tutarOku(girdi.enAzYukleme);
  if (enAz === null || enAz < 1) {
    return { success: false, error: 'En az yükleme tutarını 250 ya da 250,50 biçiminde yaz.' };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('teklif_ucreti_ayar_guncelle', {
    p_ayar: { charging_enabled: girdi.acik, min_topup: enAz },
  });
  if (error) {
    console.error('[admin-bakiye] tahsilat ayari hatasi:', error.code);
    if (error.code === '42501') {
      return { success: false, error: 'Bu işlem için yönetici yetkisi gerekir.' };
    }
    if (error.code === '23514' || error.code === '22023') {
      return { success: false, error: 'En az yükleme tutarı 1 ile 100.000 TL arasında olmalı.' };
    }
    return { success: false, error: BILINMEYEN };
  }
  yenile();
  return {
    success: true,
    mesaj: girdi.acik ? 'Tahsilat açık olarak kaydedildi.' : 'Tahsilat kapalı olarak kaydedildi.',
  };
}
