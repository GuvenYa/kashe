import { ItirazlarEkrani } from './itirazlar-ekrani';
import { yoneticiKapisi } from '@/app/lib/yonetici-kapisi';

export const metadata = {
  title: 'İtirazlar — Kashe Admin',
};

/**
 * ITIRAZLAR (Duzeltme 34-B, Fahri satir 53).
 *
 * Guven puani itirazlari yalniz `/admin/zeka` sayfasinin ortasinda bir
 * tabloydu; Fahri bulmakta zorlandi ("geri bildirim onemli"). Ayri sayfa ve
 * menu maddesi (acik itiraz sayisi rozetiyle).
 *
 * ERISIM KORUMASI `app/admin/layout.tsx`'te; veri ve karar admin RPC'leriyle
 * (`trust_score_summary`, `trust_appeal_review`) - ikisi de yonetici degilse
 * 42501 doner. Yeni veritabani nesnesi YOK.
 */
export default async function AdminItirazlarPage() {
  await yoneticiKapisi();
  return <ItirazlarEkrani />;
}
