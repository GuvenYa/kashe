/**
 * KIMINLE CALISMAK ISTERSIN (Paket 37; Fahri Word yaniti 2, 5 Aralik).
 *
 * Eskiden Adaylar ekrani herkese "Hibrit ekip" ile aciliyordu; "Tum isi ajansa
 * ver" bir secenekti ama soran yoktu. Karar: en basta sorulur, akis ona gore
 * devam eder. Yanit etkinlikle birlikte saklanir (`events.extra`, sihirbaz
 * `spec.extra` uzerinden yazar; `create_event_from_spec` aynen tasir) ve
 * Adaylar ekrani o yolla acilir. Kullanici orada her zaman degistirebilir.
 *
 * Anahtarlar Adaylar ekranindaki yol (segment) anahtarlariyla AYNI.
 * 'use client' YOK: hem sunucu eylemi hem istemci bileseni okur.
 */
export const CALISMA_TERCIHLERI = [
  {
    anahtar: 'ajans',
    baslik: 'Bir ajansla',
    aciklama:
      'Tüm işi tek bir ajans üstlensin: ekip, koordinasyon ve teklif ajanstan gelsin.',
  },
  {
    anahtar: 'tekil',
    baslik: 'Profesyonellerle',
    aciklama: 'Ekibimi kendim kurayım: her rol için profesyoneli ben seçeyim.',
  },
  {
    anahtar: 'hibrit',
    baslik: 'Fark etmez',
    aciklama:
      'İkisini de göster: ajansları ve profesyonelleri birlikte değerlendireyim.',
  },
] as const;

export type CalismaTercihi = (typeof CALISMA_TERCIHLERI)[number]['anahtar'];

/** `events.extra` / `spec.extra` icindeki anahtar. */
export const CALISMA_TERCIHI_ANAHTARI = 'calisma_tercihi';

export function calismaTercihiMi(deger: unknown): deger is CalismaTercihi {
  return CALISMA_TERCIHLERI.some((t) => t.anahtar === deger);
}

export function calismaTercihiBasligi(deger: CalismaTercihi): string {
  return CALISMA_TERCIHLERI.find((t) => t.anahtar === deger)?.baslik ?? '';
}
