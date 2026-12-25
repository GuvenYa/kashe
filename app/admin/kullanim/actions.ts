'use server';

import { createClient } from '@/app/lib/supabase-server';
import { revalidatePath } from 'next/cache';

/**
 * Revizyon R13.1 - test hesabi isareti.
 *
 * YETKI DENETIMI VERITABANINDA: iki RPC de yonetici degilse 42501 doner ve
 * denetim kaydini (`admin_audit_log`) kendisi yazar. Burada ikinci bir yetki
 * kurali YOK (iki yerde yazilan kural kayar); sayfa korumasi
 * `app/admin/layout.tsx`'te.
 *
 * E-posta gunluge YAZILMAZ; hata durumunda yalniz hata kodu yazilir.
 */

type Sonuc = { success: true } | { success: false; error: string };

function hataMetni(kod: string | undefined): string {
  if (kod === '42501') return 'Bu işlem için yönetici yetkisi gerekir.';
  if (kod === 'P0002') return 'Bu e-posta ile kayıtlı bir hesap yok.';
  if (kod === '21000') return 'Bu e-posta birden çok hesapta kayıtlı.';
  if (kod === '22023') return 'E-posta adresi gerekli.';
  return 'İşlem tamamlanamadı. Biraz sonra yeniden dene.';
}

export async function testHesabiIsaretle(eposta: string, not: string): Promise<Sonuc> {
  const temiz = eposta.trim();
  if (!temiz) return { success: false, error: 'E-posta adresi gerekli.' };

  const supabase = await createClient();
  const { error } = await supabase.rpc('test_hesabi_isaretle', {
    p_eposta: temiz,
    p_not: not.trim() || null,
  });
  if (error) {
    console.error('[admin-kullanim] isaretleme hatasi:', error.code);
    return { success: false, error: hataMetni(error.code) };
  }
  revalidatePath('/admin/kullanim');
  return { success: true };
}

export async function testHesabiKaldir(profilId: string): Promise<Sonuc> {
  const supabase = await createClient();
  const { error } = await supabase.rpc('test_hesabi_kaldir', {
    p_profile_id: profilId,
  });
  if (error) {
    console.error('[admin-kullanim] kaldirma hatasi:', error.code);
    return { success: false, error: hataMetni(error.code) };
  }
  revalidatePath('/admin/kullanim');
  return { success: true };
}
