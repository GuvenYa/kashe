'use client';

import { useState } from 'react';
import { getAttachmentUrl } from '@/app/mesajlar/actions';

/**
 * SOZLESME BAGLANTISI (Duzeltme 32-C, Fahri "Sorular" 2 = C).
 *
 * Profesyonelin teklifine ekledigi sozlesme dosyasini (PDF) acar. Dosya ozel
 * depoda durur; baglanti her tiklamada kisa omurlu imzali adres olarak uretilir
 * (`getAttachmentUrl`: teklif mesajini gorebilen acabilir; kural veritabaninda).
 *
 * Iki yerde kullanilir: sohbetteki teklif karti ve rezervasyon sayfasi.
 */
export function SozlesmeBaglantisi({
  conversationId,
  path,
  name,
  className,
}: {
  conversationId: string;
  path: string;
  /** Dosyanin yukleyendeki adi; ipucu olarak gosterilir. */
  name: string;
  className?: string;
}) {
  const [bekliyor, setBekliyor] = useState(false);
  const [hata, setHata] = useState<string | null>(null);

  async function ac() {
    setHata(null);
    setBekliyor(true);
    try {
      const sonuc = await getAttachmentUrl(conversationId, path);
      if ('error' in sonuc) {
        setHata(sonuc.error);
        return;
      }
      window.open(sonuc.url, '_blank', 'noopener,noreferrer');
    } catch {
      setHata('Dosya açılamadı, tekrar dene.');
    } finally {
      setBekliyor(false);
    }
  }

  return (
    <span className="inline-flex items-center gap-2 flex-wrap">
      <button
        type="button"
        onClick={ac}
        disabled={bekliyor}
        title={name}
        className={
          className ??
          'kashe-tap inline-flex items-center gap-1.5 text-xs font-display font-semibold text-brand-ink hover:underline disabled:opacity-50'
        }
      >
        {bekliyor ? 'Açılıyor…' : 'Sözleşme (PDF)'}
        <span aria-hidden="true">↗</span>
      </button>
      {hata && <span className="text-xs text-danger">{hata}</span>}
    </span>
  );
}
