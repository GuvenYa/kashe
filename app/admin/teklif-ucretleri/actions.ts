'use server';

import { createClient } from '@/app/lib/supabase-server';
import { revalidatePath } from 'next/cache';
import { ucretsizBitisAni } from '@/app/lib/teklif-ucreti-ozeti';

/**
 * Teklif ucreti ayarlari ve kategori referans tutarlari.
 *
 * YETKI DENETIMI VERITABANINDA: iki RPC de yonetici degilse 42501 doner ve
 * denetim kaydini (`admin_audit_log`) kendisi yazar. Aralik denetimi de
 * veritabanindadir (CHECK kisitlari, 23514); burada yalniz bicim denetlenir.
 */

type Sonuc = { success: true } | { success: false; error: string };

function hataMetni(kod: string | undefined): string {
  if (kod === '42501') return 'Bu işlem için yönetici yetkisi gerekir.';
  if (kod === '23514') return 'Değer izin verilen aralıkta değil.';
  if (kod === '23502' || kod === '22023' || kod === '22P02' || kod === '22007') {
    return 'Girilen değerlerden biri geçersiz.';
  }
  if (kod === 'P0002') return 'Kategori bulunamadı.';
  return 'İşlem tamamlanamadı. Biraz sonra yeniden dene.';
}

function tamSayi(v: string): number | null {
  const temiz = v.trim();
  if (!/^\d{1,3}$/.test(temiz)) return null;
  return Number(temiz);
}

export type AyarGirdisi = {
  /** Ucretsiz donemin son gunu (YYYY-AA-GG); bos = bitis tarihi belirlenmedi. */
  sonGun: string;
  ustSinir: string;
  genisUstSinir: string;
  genisEsik: string;
  ucretsizTeklif: string;
  /** Sira artisi, yuzde olarak ("15"). */
  artisYuzdesi: string;
};

export async function teklifUcretiAyarKaydet(girdi: AyarGirdisi): Promise<Sonuc> {
  const ustSinir = tamSayi(girdi.ustSinir);
  const genisUstSinir = tamSayi(girdi.genisUstSinir);
  const genisEsik = tamSayi(girdi.genisEsik);
  const ucretsizTeklif = tamSayi(girdi.ucretsizTeklif);
  const artis = Number(girdi.artisYuzdesi.trim().replace(',', '.'));
  if (
    ustSinir === null ||
    genisUstSinir === null ||
    genisEsik === null ||
    ucretsizTeklif === null ||
    !Number.isFinite(artis) ||
    artis < 0 ||
    artis > 100
  ) {
    return { success: false, error: 'Sayı alanlarını rakamla doldur.' };
  }

  const sonGun = girdi.sonGun.trim();
  const bitis = sonGun ? ucretsizBitisAni(sonGun) : null;
  if (sonGun && !bitis) {
    return { success: false, error: 'Ücretsiz dönemin son günü geçerli bir tarih olmalı.' };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('teklif_ucreti_ayar_guncelle', {
    p_ayar: {
      free_until: bitis,
      max_offers: ustSinir,
      max_offers_wide: genisUstSinir,
      wide_recipient_threshold: genisEsik,
      welcome_free_offers: ucretsizTeklif,
      step_pct: Math.round(artis * 100) / 10000,
    },
  });
  if (error) {
    console.error('[admin-teklif-ucreti] ayar hatasi:', error.code);
    return { success: false, error: hataMetni(error.code) };
  }
  revalidatePath('/admin/teklif-ucretleri');
  return { success: true };
}

export async function kategoriReferansYaz(
  kategoriId: number,
  tutar: string,
  not: string
): Promise<Sonuc> {
  if (!Number.isInteger(kategoriId) || kategoriId <= 0) {
    return { success: false, error: 'Kategori seç.' };
  }
  const temiz = tutar.trim().replace(/\./g, '').replace(',', '.');
  const sayi = Number(temiz);
  if (!temiz || !Number.isFinite(sayi) || sayi <= 0) {
    return { success: false, error: 'Tutar sıfırdan büyük bir sayı olmalı.' };
  }

  const supabase = await createClient();
  const { error } = await supabase.rpc('kategori_referans_tutari_yaz', {
    p_kategori: kategoriId,
    p_tutar: sayi,
    p_not: not.trim() || null,
  });
  if (error) {
    console.error('[admin-teklif-ucreti] referans hatasi:', error.code);
    return { success: false, error: hataMetni(error.code) };
  }
  revalidatePath('/admin/teklif-ucretleri');
  return { success: true };
}

export async function kategoriReferansKaldir(kategoriId: number): Promise<Sonuc> {
  if (!Number.isInteger(kategoriId) || kategoriId <= 0) {
    return { success: false, error: 'Kategori seç.' };
  }
  const supabase = await createClient();
  const { error } = await supabase.rpc('kategori_referans_tutari_yaz', {
    p_kategori: kategoriId,
    p_tutar: null,
    p_not: null,
  });
  if (error) {
    console.error('[admin-teklif-ucreti] referans kaldirma hatasi:', error.code);
    return { success: false, error: hataMetni(error.code) };
  }
  revalidatePath('/admin/teklif-ucretleri');
  return { success: true };
}
