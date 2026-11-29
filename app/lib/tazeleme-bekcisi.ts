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
 *
 * IKINCI KADEME: onizlemede (29 Kas) sekiz takilmanin yedisini ilk kademe
 * kurtardi; birinde ayni adrese gezinme de islenmedi. Ilk kademeden sonra yeni
 * agac hala gelmediyse sayfa bastan yuklenir (`location.reload`). Donmus ekran
 * (pasif dugmeler) yeniden yuklemeden kotudur. Sahne adresinde (29 Kas) iki
 * kosuda da goruldu: ekran yaklasik 13 sn donuk kaldi, sonra yeniden yuklendi.
 * Ilk kademenin kurtardigi durumlarda agac gezinmeden 0,7 - 1,4 sn sonra
 * isleniyor; bu yuzden ikinci kademe 10 sn'den 5 sn'ye indirildi.
 */
const SURE_MS = 2500;
const YENIDEN_YUKLE_MS = 5000;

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
      router.replace(window.location.pathname + window.location.search, {
        scroll: false,
      });
      // Ikinci kademe: gezinme de islenmezse sayfa bastan yuklenir. Yeni agac
      // gelirse yukaridaki etki bu zamanlayiciyi da iptal eder.
      zamanlayici.current = setTimeout(() => {
        zamanlayici.current = null;
        window.location.reload();
      }, YENIDEN_YUKLE_MS);
    }, SURE_MS);
  }, [router]);
}
