'use client';

import { SecimCipleri, type Secenek } from '@/app/components/ui/secim';
import type { GorusmeTercihi } from '@/app/lib/brief-anahtarlari';

/**
 * GORUSME TERCIHI SECICISI (Duzeltme 43; Fahri: Sorular 16-B).
 *
 * Musteri teklif isterken nasil gorusmek istedigini soyler; teklif veren bunu
 * talebin ozetinde gorur. YALNIZ TERCIHTIR: numara acmaz. Telefon ve e-posta
 * eskisi gibi onayli rezervasyonla iki tarafa acilir.
 *
 * Iki yuzeyde ayni bilesen: Teklif Topla formu ve profildeki "Teklif Al".
 * Secim KOD olarak gider; brief'e yazilan metni sunucu uretir
 * (`app/lib/brief-anahtarlari.ts`, `gorusmeTercihiMetni`).
 */
const SECENEKLER: Secenek<GorusmeTercihi>[] = [
  { deger: 'kashe', etiket: 'Kashe mesajları' },
  { deger: 'telefon', etiket: 'Telefon' },
  { deger: 'whatsapp', etiket: 'WhatsApp' },
];

export function GorusmeTercihiSecici({
  deger,
  onDegis,
}: {
  deger: GorusmeTercihi;
  onDegis: (deger: GorusmeTercihi) => void;
}) {
  return (
    <div>
      <p className="block text-xs font-mono uppercase tracking-[0.16em] text-ink-72 mb-2">
        Nasıl görüşmek istersin?
      </p>
      <SecimCipleri
        etiket="Nasıl görüşmek istersin?"
        secenekler={SECENEKLER}
        deger={deger}
        onDegis={onDegis}
      />
      <p className="text-xs text-ink-72 mt-1.5">
        Tercihini teklif veren görür. Telefon numaraları yalnız rezervasyon
        onaylanınca iki tarafa açılır.
      </p>
    </div>
  );
}
