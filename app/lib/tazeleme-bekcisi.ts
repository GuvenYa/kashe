'use client';

import { useCallback, useEffect, useRef } from 'react';
import { useRouter } from 'next/navigation';

/**
 * TAZELEME BEKCISI (Duzeltme 29-E).
 *
 * Sunucu eylemi `revalidatePath` yazinca sayfanin yeni hali ayni yanitla gelir
 * ve ekran kendiliginden tazelenir. Sahne'de (29 Kas) bu tazelemenin ARA SIRA
 * hic uygulanmadigi goruldu: eylem sunucuda basarili ve yanit eksiksiz geliyor,
 * ama ekran eski halinde, dugmeler pasif kaliyor (gecis bitmiyor) ve sayfa
 * yenilenene kadar duzelmiyor. Kok neden bulunamadi (istemci yonlendiricisi
 * yeni agaci isleme koymuyor; uygulama kodunda tetikleyici yok).
 *
 * Olculen kurtarma: AYNI adrese `router.replace`. Bekleyen eylemi birakip
 * sayfayi yeniden okutur; ekran tazelenir ve dugmeler acilir (4 / 4).
 * `router.refresh()` bu durumda her zaman ise yaramadi (3 denemede 1 kez
 * calismadi).
 *
 * Kullanim: eylemin SONUCU geldikten sonra donen fonksiyon cagrilir. Sunucudan
 * yeni agac gelirse (`sunucuDamgasi` degisir) bekci kendiliginden iptal olur;
 * sure icinde gelmezse sayfa ayni adreste yeniden okunur. Bos yere calismasi
 * zararsizdir (bir kez fazladan okuma); istemci durumu (acik form, secim)
 * korunur.
 */
const SURE_MS = 2500;

export function useTazelemeBekcisi(sunucuDamgasi: string): () => void {
  const router = useRouter();
  const zamanlayici = useRef<ReturnType<typeof setTimeout> | null>(null);

  // Sunucudan yeni agac geldi: bekleyen kurtarma gereksiz.
  useEffect(() => {
    if (zamanlayici.current) {
      clearTimeout(zamanlayici.current);
      zamanlayici.current = null;
    }
  }, [sunucuDamgasi]);

  useEffect(
    () => () => {
      if (zamanlayici.current) clearTimeout(zamanlayici.current);
    },
    []
  );

  return useCallback(() => {
    if (zamanlayici.current) clearTimeout(zamanlayici.current);
    zamanlayici.current = setTimeout(() => {
      zamanlayici.current = null;
      router.replace(window.location.pathname + window.location.search, {
        scroll: false,
      });
    }, SURE_MS);
  }, [router]);
}
