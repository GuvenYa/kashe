import Link from 'next/link';
import { TopNav } from '@/app/components/sections/top-nav';

/**
 * TEKLIF DOSYASI ACILAMADI - /teklif-ac?neden=<kod>
 *
 * Duzeltme 32-D: `/teklif-ac/<id>` (route handler) baglanti uretemezse buraya
 * yonlenir. Yalniz metin: veri okumaz, teklif kimligi tasimaz. `neden` listede
 * yoksa genel mesaj gosterilir (adres elle yazilsa da baska bir sey cizilmez).
 */
export const metadata = {
  title: 'Teklif — Kashe',
  robots: { index: false, follow: false },
};

const MESAJLAR: Record<string, { baslik: string; aciklama: string }> = {
  yok: {
    baslik: 'Teklif bulunamadı',
    aciklama:
      'Bu teklif sana gönderilmemiş ya da kaldırılmış olabilir. Doğru hesapla giriş yaptığından emin ol.',
  },
  taslak: {
    baslik: 'Teklif henüz gönderilmedi',
    aciklama: 'Kuruluş teklifi gönderdiğinde sohbette görünür.',
  },
  kapali: {
    baslik: 'Bu teklif kapatıldı',
    aciklama:
      'Teklifi gönderen kuruluş teklifi kapattı. Yeni bir teklif için sohbetten yazabilirsin.',
  },
  hata: {
    baslik: 'Teklif şu an açılamıyor',
    aciklama: 'Bir sorun oldu. Sohbete dönüp yeniden dene.',
  },
};

export default async function TeklifAcilamadiPage({
  searchParams,
}: {
  searchParams: Promise<{ neden?: string }>;
}) {
  const { neden } = await searchParams;
  const mesaj = MESAJLAR[neden ?? ''] ?? MESAJLAR.yok;

  return (
    <>
      <TopNav />
      <main className="min-h-screen bg-paper px-6 md:px-12 py-16 md:py-24">
        <div className="max-w-xl mx-auto text-center">
          <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-ink-72 mb-3">
            Teklif dosyası
          </p>
          <h1 className="font-display text-2xl md:text-3xl text-ink leading-tight">
            {mesaj.baslik}
          </h1>
          <p className="mt-4 text-sm text-ink-72 leading-relaxed">
            {mesaj.aciklama}
          </p>
          <Link
            href="/mesajlar"
            className="kashe-tap mt-8 inline-flex items-center px-4 py-2 border border-brand-ink text-brand-ink rounded-lg font-display font-semibold text-sm hover:bg-brand-ink hover:text-paper transition-colors"
          >
            Mesajlara dön →
          </Link>
        </div>
      </main>
    </>
  );
}
