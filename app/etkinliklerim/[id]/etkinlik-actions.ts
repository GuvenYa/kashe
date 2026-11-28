'use server';

import { revalidatePath } from 'next/cache';
import { createClient } from '@/app/lib/supabase-server';

/**
 * ETKINLIGI IPTAL ET (Duzeltme 28-E, Fahri satir 42).
 *
 * "Planladigim etkinligi silmek istedim, dugme yoktu." Etkinlik SILINMEZ:
 * durumu `cancelled` olur ve merkezde "Sonuclanmayan" sekmesine duser
 * (`musteri-isleri.ts` bu durumu zaten taniyor). Fiziksel silme yapilmaz:
 * etkinlige bagli ekip, eslestirme kosusu, teklif ve bildirim kayitlari
 * izlenebilir kalir.
 *
 * Yetkiyi RLS zorlar (`events_update`: etkinlik sahibi ya da kurulusta
 * `events.manage`); yetkisiz guncelleme 0 satir doner.
 *
 * Kapi: onayli rezervasyonu ya da musterinin ONAYLADIGI teklifi olan etkinlik
 * iptal edilmez (once o is kapatilir).
 */
type Sonuc = { success: true } | { success: false; error: string };

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function etkinligiIptalEt(eventId: string): Promise<Sonuc> {
  if (!UUID_KALIBI.test(eventId)) {
    return { success: false, error: 'Etkinlik geçersiz.' };
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { success: false, error: 'Giriş yapmalısın.' };

  const [rezRes, teklifRes] = await Promise.all([
    supabase
      .from('bookings')
      .select('id', { count: 'exact', head: true })
      .eq('event_id', eventId)
      .eq('status', 'confirmed'),
    supabase
      .from('proposals')
      .select('id', { count: 'exact', head: true })
      .eq('event_id', eventId)
      .eq('status', 'approved'),
  ]);
  if ((rezRes.count ?? 0) > 0) {
    return {
      success: false,
      error:
        'Bu etkinliğe bağlı onaylı rezervasyon var. Önce rezervasyonu iptal et.',
    };
  }
  if ((teklifRes.count ?? 0) > 0) {
    return {
      success: false,
      error:
        'Müşterinin onayladığı bir teklif var; bu etkinlik iptal edilemez.',
    };
  }

  const { data, error } = await supabase
    .from('events')
    .update({ status: 'cancelled' })
    .eq('id', eventId)
    .in('status', ['draft', 'confirmed', 'matching', 'booked', 'running'])
    .select('id');
  if (error) {
    console.error('[etkinlik] iptal', error);
    return { success: false, error: 'Etkinlik iptal edilemedi, tekrar dene.' };
  }
  if ((data ?? []).length === 0) {
    return {
      success: false,
      error: 'Bu etkinliği iptal etme yetkin yok ya da etkinlik zaten kapalı.',
    };
  }

  revalidatePath('/etkinliklerim');
  revalidatePath(`/etkinliklerim/${eventId}`);
  revalidatePath('/ajans');
  revalidatePath('/kurumsal');
  return { success: true };
}
