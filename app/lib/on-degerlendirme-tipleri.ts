/**
 * PROFIL ON DEGERLENDIRMESI - ortak tipler ve etiketler (Duzeltme 40-B).
 *
 * Fahri (tablo satir 50, "Sorular" 7): once yapay zeka yoneticiye bir "on
 * degerlendirme notu" yazar; KARAR yoneticide kalir. Olcutler: mustehcen
 * sayilabilecek fotograf, argo ifade, profilde iletisim bilgisi, ne is yaptigi
 * anlasilmayan profil.
 *
 * Bu dosya `use server` DEGIL: hem sunucu eylemi hem istemci bileseni okur.
 */

export const ON_DEGERLENDIRME_MODELI = 'claude-haiku-4-5';

export type Olcut = 'fotograf' | 'dil' | 'iletisim' | 'aciklik';

/**
 * temiz        : sorun gorunmuyor
 * dikkat       : yoneticinin bakmasi gereken belirsiz / hafif durum
 * ciddi        : acik ihlal gorunuyor
 * incelenemedi : (yalniz fotograf) gorsel yok ya da modele iletilemedi
 */
export type OlcutDurumu = 'temiz' | 'dikkat' | 'ciddi' | 'incelenemedi';

export type OlcutBulgusu = {
  olcut: Olcut;
  durum: OlcutDurumu;
  not: string;
};

export type OnDegerlendirmeSonucu = 'sorun_yok' | 'dikkat' | 'ciddi';

export type OnDegerlendirmeBulgulari = {
  olcutler: OlcutBulgusu[];
  ozet: string;
  /** Kural tabanli (model disi) eslesmeler: iletisim turleri ve sozluk terimleri. */
  kural: { iletisim: string[]; terimler: string[] };
};

/** `profile_prechecks` satiri. */
export type OnDegerlendirmeKaydi = {
  id: string;
  provider_id: string;
  created_at: string;
  model: string;
  sonuc: OnDegerlendirmeSonucu;
  bulgular: OnDegerlendirmeBulgulari;
  girdi_ozeti: string;
  gorsel_sayisi: number;
};

export const OLCUT_SIRASI: readonly Olcut[] = [
  'fotograf',
  'dil',
  'iletisim',
  'aciklik',
];

export const OLCUT_ETIKETI: Record<Olcut, string> = {
  fotograf: 'Fotoğraflar',
  dil: 'Dil ve üslup',
  iletisim: 'İletişim bilgisi',
  aciklik: 'Ne iş yaptığı',
};

export const DURUM_ETIKETI: Record<OlcutDurumu, string> = {
  temiz: 'Sorun görünmüyor',
  dikkat: 'Bakılmalı',
  ciddi: 'Ciddi bulgu',
  incelenemedi: 'İncelenemedi',
};

export const SONUC_ETIKETI: Record<OnDegerlendirmeSonucu, string> = {
  sorun_yok: 'Sorun görünmüyor',
  dikkat: 'Bakılması gereken konu var',
  ciddi: 'Ciddi bulgu var',
};

/** Veritabanindan gelen satiri guvenli bicime indirir (jsonb serbest bicim). */
export function onDegerlendirmeKaydiOku(ham: unknown): OnDegerlendirmeKaydi | null {
  if (!ham || typeof ham !== 'object') return null;
  const s = ham as Record<string, unknown>;
  if (typeof s.id !== 'string' || typeof s.provider_id !== 'string') return null;
  const sonuc: OnDegerlendirmeSonucu =
    s.sonuc === 'ciddi' ? 'ciddi' : s.sonuc === 'dikkat' ? 'dikkat' : 'sorun_yok';
  const b = (s.bulgular && typeof s.bulgular === 'object'
    ? s.bulgular
    : {}) as Record<string, unknown>;
  const olcutler: OlcutBulgusu[] = [];
  if (Array.isArray(b.olcutler)) {
    for (const o of b.olcutler as unknown[]) {
      if (!o || typeof o !== 'object') continue;
      const x = o as Record<string, unknown>;
      if (!OLCUT_SIRASI.includes(x.olcut as Olcut)) continue;
      const durum: OlcutDurumu =
        x.durum === 'ciddi' || x.durum === 'dikkat' || x.durum === 'incelenemedi'
          ? x.durum
          : 'temiz';
      olcutler.push({
        olcut: x.olcut as Olcut,
        durum,
        not: typeof x.not === 'string' ? x.not : '',
      });
    }
  }
  const kural = (b.kural && typeof b.kural === 'object' ? b.kural : {}) as Record<
    string,
    unknown
  >;
  const metinDizisi = (v: unknown): string[] =>
    Array.isArray(v) ? v.filter((y): y is string => typeof y === 'string') : [];
  return {
    id: s.id,
    provider_id: s.provider_id,
    created_at: typeof s.created_at === 'string' ? s.created_at : '',
    model: typeof s.model === 'string' ? s.model : '',
    sonuc,
    bulgular: {
      olcutler,
      ozet: typeof b.ozet === 'string' ? b.ozet : '',
      kural: {
        iletisim: metinDizisi(kural.iletisim),
        terimler: metinDizisi(kural.terimler),
      },
    },
    girdi_ozeti: typeof s.girdi_ozeti === 'string' ? s.girdi_ozeti : '',
    gorsel_sayisi: typeof s.gorsel_sayisi === 'number' ? s.gorsel_sayisi : 0,
  };
}
