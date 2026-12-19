import { redirect } from 'next/navigation';

/**
 * Duzeltme 41: ilanlar bolumu kapandi. Asil yonlendirme `next.config.ts`
 * icinde (HTTP duzeyinde, sayfa calismadan); bu dosya yalniz o kural bir gun
 * kalkarsa adres bos kalmasin diye duruyor. Yonetici ilan kuyrugu kalkti; hedef yonetim ana sayfasi.
 */
export default function IlanlarKapandiYonlendirme() {
  redirect('/admin');
}
