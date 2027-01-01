'use server';

import { createClient } from '@/app/lib/supabase-server';
import {
  teklifUcretiOnizle,
  type TeklifUcretiOnizleme,
} from '@/app/lib/teklif-ucreti';

/**
 * Teklif ver pencerelerinin ucret kutusu icin (istemciden cagrilir).
 * Yetki veritabaninda: RPC yalniz alici satirinin ya da sohbetin saglayicisina
 * yanit verir. Hata ve yetkisizlikte null doner; kutu cizilmez.
 */
export async function teklifUcretiOnizlemesi(girdi: {
  alici?: string | null;
  sohbet?: string | null;
}): Promise<TeklifUcretiOnizleme | null> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return null;
  return teklifUcretiOnizle(supabase, {
    alici: girdi?.alici ?? null,
    sohbet: girdi?.sohbet ?? null,
  });
}
