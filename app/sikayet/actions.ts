'use server';

import { createClient } from '@/app/lib/supabase-server';
import { isUserSuspended } from '@/app/lib/check-suspension';
import type { ReportReason, ReportTargetType } from '@/app/lib/types';

export type ReportResult = { success: true } | { success: false; error: string };

const VALID_TARGETS: ReportTargetType[] = ['listing', 'profile', 'review'];
const VALID_REASONS: ReportReason[] = [
  'spam',
  'inappropriate',
  'fake',
  'harassment',
  'other',
];

/**
 * Kullanıcı bir ilanı / profili / yorumu şikayet eder.
 * - Giriş zorunlu, askıdaki kullanıcı şikayet edemez.
 * - Aynı hedefi 2. kez şikayet edemez (UNIQUE → 23505).
 * - Profil hedefinde kendi profilini şikayet edemez.
 */
export async function reportContent(input: {
  targetType: ReportTargetType;
  targetId: string;
  reason: ReportReason;
  details?: string;
}): Promise<ReportResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Şikayet için giriş yapmalısın.' };
  }
  if (await isUserSuspended(user.id)) {
    return { success: false, error: 'Hesabın askıya alındı.' };
  }

  if (!VALID_TARGETS.includes(input.targetType)) {
    return { success: false, error: 'Geçersiz şikayet hedefi.' };
  }
  if (!VALID_REASONS.includes(input.reason)) {
    return { success: false, error: 'Geçersiz şikayet sebebi.' };
  }

  const details = (input.details ?? '').trim();
  if (details.length > 1000) {
    return { success: false, error: 'Açıklama en fazla 1000 karakter olabilir.' };
  }

  // Kendi profilini şikayet edemez
  if (input.targetType === 'profile' && input.targetId === user.id) {
    return { success: false, error: 'Kendi profilini şikayet edemezsin.' };
  }

  const { error } = await supabase.from('reports').insert({
    reporter_id: user.id,
    target_type: input.targetType,
    target_id: input.targetId,
    reason: input.reason,
    details: details || null,
  });

  if (error) {
    // UNIQUE(reporter, target_type, target_id) → zaten şikayet etmiş
    if (error.code === '23505') {
      return {
        success: false,
        error: 'Bu içeriği zaten şikayet ettin. İncelemeye alındı.',
      };
    }
    return { success: false, error: 'Şikayet gönderilemedi: ' + error.message };
  }

  return { success: true };
}

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * SOHBETTEKI BIR MESAJI SIKAYET ET (Duzeltme 40; Fahri Word yaniti 7).
 *
 * Kural DB'de (`fn_duz40_mesaj_sikayet`): cagiran mesaji okuyabiliyor olmali
 * (sohbetin tarafi, atanan profesyonel ya da kurum uyesi), mesaj kendisinin
 * olmamali ve sistem / teklif mesaji olmamali. Mesajin kopyasi sikayete DB
 * tarafinda eklenir (istemci metin gondermez, uyduramaz). Yonetici sohbetin
 * tamamini acamaz; kuyrukta yalniz bu kopyayi gorur.
 */
export async function reportMessage(input: {
  messageId: string;
  reason: ReportReason;
  details?: string;
}): Promise<ReportResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) {
    return { success: false, error: 'Şikayet için giriş yapmalısın.' };
  }
  if (!UUID_KALIBI.test(input.messageId)) {
    return { success: false, error: 'Mesaj bulunamadı.' };
  }
  if (!VALID_REASONS.includes(input.reason)) {
    return { success: false, error: 'Geçersiz şikayet sebebi.' };
  }
  const details = (input.details ?? '').trim();
  if (details.length > 1000) {
    return { success: false, error: 'Açıklama en fazla 1000 karakter olabilir.' };
  }

  const { error } = await supabase.rpc('fn_duz40_mesaj_sikayet', {
    p_mesaj: input.messageId,
    p_neden: input.reason,
    p_aciklama: details || null,
  });

  if (error) {
    if (error.code === '23505') {
      return {
        success: false,
        error: 'Bu mesajı zaten şikayet ettin. İncelemeye alındı.',
      };
    }
    if (error.code === 'P0002') {
      return { success: false, error: 'Mesaj bulunamadı.' };
    }
    if (error.code === '22023') {
      return { success: false, error: 'Bu mesaj şikayet edilemiyor.' };
    }
    if (error.code === '42501') {
      return {
        success: false,
        error: 'Şikayet gönderilemedi: hesabın askıda ya da oturumun kapanmış.',
      };
    }
    console.error('[sikayet] mesaj', error.code, error.message);
    return { success: false, error: 'Şikayet gönderilemedi, lütfen tekrar dene.' };
  }

  return { success: true };
}
