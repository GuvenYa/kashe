// Duzeltme 35 - ana sayfa duvari gorsel adaylarini indirir (Guven kendi bilgisayarinda calistirir).
//
// Kullanim (depo kokunde):  node docs/sahne/duvar-indir.mjs
// Kaynak listesi: docs/sahne/duvar-adaylari.json (Unsplash; 1080 px genislik, JPEG).
// Hedef: docs/sahne/foto/duvar/  (.gitignore kapsaminda; depoya girmez).
// Var olan dosya yeniden indirilmez.
import { mkdir, readFile, writeFile, access } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const kok = path.dirname(fileURLToPath(import.meta.url));
const { adaylar } = JSON.parse(
  await readFile(path.join(kok, 'duvar-adaylari.json'), 'utf8')
);
const hedef = path.join(kok, 'foto', 'duvar');
await mkdir(hedef, { recursive: true });

let tamam = 0;
let hata = 0;
for (const a of adaylar) {
  const dosya = path.join(hedef, a.dosya);
  try {
    await access(dosya);
    tamam += 1;
    console.log('var    ', a.dosya);
    continue;
  } catch {
    // yok: indir
  }
  const adres = `https://images.unsplash.com/${a.foto}?w=1080&q=80&fm=jpg&fit=max`;
  try {
    const yanit = await fetch(adres);
    if (!yanit.ok) throw new Error('HTTP ' + yanit.status);
    const veri = Buffer.from(await yanit.arrayBuffer());
    await writeFile(dosya, veri);
    tamam += 1;
    console.log('indi   ', a.dosya, Math.round(veri.length / 1024) + ' KB');
  } catch (e) {
    hata += 1;
    console.error('HATA   ', a.dosya, e.message);
  }
}
console.log(`\n${tamam} / ${adaylar.length} dosya hazir, ${hata} hata -> ${hedef}`);
