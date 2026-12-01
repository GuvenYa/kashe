/**
 * GELEN TALEBI KASHE AI'DA PLANLA - ortak adres kurali.
 *
 * Duzeltme 13-E (bulgu 122) bunu teklif talebi (RFP) ekraninda kurdu;
 * Duzeltme 30-A (Fahri satir 37, bulgu 160) ayni gecisi dogrudan gelen talebin
 * sohbetine (`/mesajlar/[id]`) ekledi. Iki ekran AYNI kurali kullansin diye
 * adres burada uretilir.
 *
 * Nasil calisir: talebin parcalari tek metinde birlestirilir ve sihirbazin
 * "Anlat" kutusuna `metin` parametresiyle gider; `otomatik=1` analizi
 * kendiliginden baslatir (`sihirbaz-client.tsx`, OTOMATIK BASLANGIC). Kashe AI
 * turu, sehri, tarihi, kisi sayisini ve rolleri metinden cikarir; kullanici
 * hicbirini elle yazmaz ve cikarimi ozet kutularindan duzeltebilir.
 *
 * Duzeltme 32-D (Fahri satir 46): sohbetten gelindiyse adres `sohbet`
 * parametresini de tasir; sihirbaz kurdugu etkinligi o talebe baglar ve
 * etkinlikten acilan teklif dosyasinin alicisi talebin musterisi olur.
 *
 * Saf fonksiyon: veri okumaz, hem sunucuda hem istemcide calisir.
 */

/** Sihirbazin "Anlat" kutusunun ust siniri (`maxLength={1000}`). */
export const PLAN_METNI_UST_SINIR = 1000;

/** Analiz en az bu kadar karakter ister (`analizEt`); alti icin gecis yok. */
const PLAN_METNI_ALT_SINIR = 10;

/**
 * Parcalari tek metne cevirir: bos parcalar atilir, her parcanin sonundaki
 * nokta / bosluk temizlenir (birlestirmede ".." cikmasin), ust sinirda kesilir.
 */
export function talepPlanMetni(
  parcalar: readonly (string | null | undefined)[]
): string {
  return parcalar
    .map((v) => (v ?? '').trim().replace(/[.\s]+$/, ''))
    .filter(Boolean)
    .join('. ')
    .slice(0, PLAN_METNI_UST_SINIR);
}

/**
 * Sihirbaz adresi. Metin analiz icin fazla kisaysa `null` doner (cagiran
 * dugmeyi cizmez; sihirbaz o metinle zaten kendiliginden baslamazdi).
 */
export function talepPlanYolu(
  kurulusId: string,
  parcalar: readonly (string | null | undefined)[],
  /** Talebin geldigi sohbet (yalniz dogrudan talepte; RFP ekrani vermez). */
  sohbetId?: string | null
): string | null {
  const metin = talepPlanMetni(parcalar);
  if (metin.length < PLAN_METNI_ALT_SINIR) return null;
  const p = new URLSearchParams({
    kurulus: kurulusId,
    metin,
    otomatik: '1',
  });
  if (sohbetId) p.set('sohbet', sohbetId);
  return `/etkinlik-sihirbazi?${p.toString()}`;
}
