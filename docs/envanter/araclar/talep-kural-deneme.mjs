// Revizyon R3.2 - kural tabanli cozucunun ve olcum fonksiyonunun denemesi.
// Calistirma (depo kokunden):  node docs/envanter/araclar/talep-kural-deneme.mjs
// Node 22.18+ gerekir (.ts dosyalarini dogrudan okur). Beklenen son satir: "... GECTI / ..., 0 KALDI".
import { talepKuralCoz } from '../../../app/lib/talep-kural-cozucu.ts';
import { alanKarsilastir, olcumOzeti } from '../../../app/lib/talep-olcum.ts';

const BUGUN = '2026-12-27';
const iller = ['İstanbul', 'Ankara', 'İzmir', 'Van', 'Antalya', 'Bursa'];
const turler = [
  { anahtar: 'wedding', kelimeler: ['düğün', 'nikah'] },
  { anahtar: 'corporate', kelimeler: ['kurumsal', 'lansman', 'şirket'] },
  { anahtar: 'birthday', kelimeler: ['doğum günü'] },
];
const roller = [
  { anahtar: 'dj', kelimeler: ['dj'] },
  { anahtar: 'fotografci', kelimeler: ['fotoğrafçı'] },
  { anahtar: 'muzisyen', kelimeler: ['müzisyen', 'orkestra'] },
  { anahtar: 'sunucu', kelimeler: ['sunucu', 'mc'] },
];
const coz = (metin) => talepKuralCoz(metin, { bugun: BUGUN, iller, turler, roller });

let gecti = 0;
let kaldi = 0;
function bekle(ad, gercek, beklenen) {
  const a = JSON.stringify(gercek ?? null);
  const b = JSON.stringify(beklenen ?? null);
  if (a === b) gecti += 1;
  else {
    kaldi += 1;
    console.log(`KALDI ${ad}: beklenen ${b}, gercek ${a}`);
  }
}

// ---- tarih
bekle('tarih: gun ve ay, yil yok (gelecek yil)', coz('15 Haziran için DJ arıyoruz').start_date, '2027-06-15');
bekle('tarih: yil yok, bu yil icinde kalan gun', coz('30 Aralık akşamı').start_date, '2026-12-30');
bekle('tarih: gun ay yil', coz('Etkinlik 3 Mart 2027 tarihinde').start_date, '2027-03-03');
bekle('tarih: sayisal', coz('Tarih 05.02.2027').start_date, '2027-02-05');
bekle('tarih: aralik baslangic', coz('12-14 Mayıs 2027 arası kongre').start_date, '2027-05-12');
bekle('tarih: aralik bitis', coz('12-14 Mayıs 2027 arası kongre').end_date, '2027-05-14');
bekle('tarih: yalniz ay tarih degil', coz('Haziranda bir etkinlik düşünüyoruz').start_date, undefined);
bekle('tarih: yalniz ay not olur', coz('Haziranda bir etkinlik düşünüyoruz').date_note, 'haziranda');
bekle('tarih: gecersiz gun yazilmaz', coz('31 Şubat 2027').start_date, undefined);
bekle('tarih: tek gunde bitis yok', coz('15 Haziran 2027').end_date, undefined);
// ---- saat
bekle('saat: aralik baslangic', coz('saat 19:00-23:00 arası').start_time, '19:00');
bekle('saat: aralik bitis', coz('saat 19:00-23:00 arası').end_time, '23:00');
bekle('saat: aksam 7', coz('akşam 7 gibi başlar').start_time, '19:00');
bekle('saat: saat 14', coz('saat 14 te toplanacağız').start_time, '14:00');
bekle('saat: yalniz aksam saat degil', coz('akşam yemeği olacak').start_time, undefined);
bekle('saat: tarih saat sanilmaz', coz('Tarih 05.02.2027').start_time, undefined);
// ---- katilimci
bekle('katilimci: tek sayi', coz('120 kişilik davet').participant_count, 120);
bekle('katilimci: aralikta ust sinir', coz('100-150 kişi bekliyoruz').participant_count, 150);
bekle('katilimci: binlik nokta', coz('1.200 katılımcı').participant_count, 1200);
bekle('katilimci: sayi yoksa bos', coz('kalabalık bir grup').participant_count, undefined);
// ---- butce
bekle('butce: aralik alt', coz('Bütçemiz 50-80 bin TL').budget_min, 50000);
bekle('butce: aralik ust', coz('Bütçemiz 50-80 bin TL').budget_max, 80000);
bekle('butce: tek tutar ust sinir', coz('Bütçemiz 50 bin TL').budget_max, 50000);
bekle('butce: tek tutarda alt bos', coz('Bütçemiz 50 bin TL').budget_min, undefined);
bekle('butce: en fazla', coz('en fazla 75.000 TL ayırabiliriz').budget_max, 75000);
bekle('butce: en az', coz('en az 20 bin lira').budget_min, 20000);
bekle('butce: civari ikisi de', [coz('40 bin TL civarı').budget_min, coz('40 bin TL civarı').budget_max], [40000, 40000]);
bekle('butce: para birimi yok, butce kelimesi var', coz('bütçe 30 bin').budget_max, 30000);
bekle('butce: yabanci para sayilmaz', coz('bütçemiz 2.000 dolar').budget_max, undefined);
bekle('butce: uygun fiyat butce degil', coz('uygun fiyatlı olsun').budget_max, undefined);
bekle('butce: katilimci sayisi butce sanilmaz', coz('bütçe konuşuruz, 200 kişi').budget_max, undefined);
bekle('butce: milyon ve virgul', coz('1,5 milyon TL').budget_max, 1500000);
// ---- durumlar
bekle('esnek tarih', coz('tarihimiz esnek').is_date_flexible, true);
bekle('esneklik soylenmezse bos', coz('15 Haziran').is_date_flexible, undefined);
bekle('aciliyet: acil', coz('ACİL fotoğrafçı lazım').urgency, 'urgent');
bekle('aciliyet: esnek', coz('tarihimiz esnek').urgency, 'flexible');
bekle('aciliyet: belirtilmezse bos', coz('15 Haziran düğün').urgency, undefined);
bekle('mekan: belli', coz('mekanımız hazır').venue_status, 'confirmed');
bekle('mekan: araniyor', coz('mekan da arıyoruz').venue_status, 'searching');
bekle('mekan: gerekmiyor', coz('mekan gerekmiyor').venue_status, 'not_needed');
bekle('mekan: evde', coz('evde küçük bir kutlama').venue_status, 'confirmed');
bekle('mekan: sapkali yazim', coz('Mekânımız belli').venue_status, 'confirmed');
bekle('mekan: soz edilmezse bos', coz('DJ arıyoruz').venue_status, undefined);
// ---- il
bekle('il: ekli', coz("İstanbul'da düğün").city_name, 'İstanbul');
bekle('il: bitisik ek', coz('izmirde lansman').city_name, 'İzmir');
bekle('il: baska kelimenin basi il sanilmaz', coz('vantilatör kiralamak istiyoruz').city_name, undefined);
bekle('il: yer yoksa bos', coz('DJ arıyoruz').city_name, undefined);
// ---- tur ve roller
bekle('tur: ekli kelime', coz('Düğünümüz için').event_type, 'wedding');
bekle('tur: iki kelimeli', coz('oğlumun doğum günü').event_type, 'birthday');
bekle('roller: iki rol ve adet', coz('2 fotoğrafçı ve bir DJ').suggested_roles, [{ slug: 'dj' }, { slug: 'fotografci', quantity: 2 }]);
bekle('roller: kisa kelime baska kelimenin basi olamaz', coz('djembe çalan biri').suggested_roles, undefined);
bekle('roller: gecmiyorsa bos', coz('15 Haziran').suggested_roles, undefined);
bekle('bos metin', coz('   '), {});
// ---- butun bir talep
bekle('butun talep', coz("15 Haziran 2027'de İstanbul'da 120 kişilik kurumsal lansman. Saat 19:00-23:00. Bütçe 50-80 bin TL, mekanımız hazır. DJ ve sunucu lazım."), {
  start_date: '2027-06-15', start_time: '19:00', end_time: '23:00', participant_count: 120,
  budget_min: 50000, budget_max: 80000, venue_status: 'confirmed', city_name: 'İstanbul',
  event_type: 'corporate', suggested_roles: [{ slug: 'dj' }, { slug: 'sunucu' }],
});

// ---- olcum
bekle('olcum: dogru', alanKarsilastir('İstanbul', 'istanbul'), 'dogru');
bekle('olcum: yanlis', alanKarsilastir(100, 150), 'yanlis');
bekle('olcum: eksik', alanKarsilastir(null, 150), 'eksik');
bekle('olcum: fazla', alanKarsilastir(150, undefined), 'fazla');
bekle('olcum: bos', alanKarsilastir('', null), 'bos');
const ozet = olcumOzeti([
  { tahmin: { city_name: 'İstanbul', participant_count: 100, suggested_roles: [{ slug: 'dj' }, { slug: 'sunucu' }] },
    etiket: { city_name: 'İstanbul', participant_count: 150, suggested_roles: [{ slug: 'dj' }, { slug: 'fotografci' }] } },
  { tahmin: { city_name: 'Ankara', budget_max: 5000 }, etiket: { city_name: 'İzmir' } },
  { tahmin: {}, etiket: { city_name: 'Bursa' } },
]);
bekle('ozet: il sayimlari', [ozet.city_name.dogru, ozet.city_name.yanlis, ozet.city_name.eksik, ozet.city_name.fazla], [1, 1, 1, 0]);
bekle('ozet: il kesinlik 1/2', ozet.city_name.kesinlik, 0.5);
bekle('ozet: il duyarlilik 1/3', Math.round(ozet.city_name.duyarlilik * 1000), 333);
bekle('ozet: il f1 0,4', Math.round(ozet.city_name.f1 * 1000), 400);
bekle('ozet: butce yalniz fazla -> kesinlik 0, duyarlilik olculmedi', [ozet.budget_max.kesinlik, ozet.budget_max.duyarlilik, ozet.budget_max.f1], [0, null, null]);
bekle('ozet: hic gorulmeyen alan olculmedi', [ozet.urgency.kesinlik, ozet.urgency.bos], [null, 3]);
bekle('ozet: roller kume olarak', [ozet.suggested_roles.dogru, ozet.suggested_roles.fazla, ozet.suggested_roles.eksik, ozet.suggested_roles.bos], [1, 1, 1, 2]);

console.log(`${gecti} GECTI / ${gecti + kaldi}, ${kaldi} KALDI`);
process.exit(kaldi === 0 ? 0 : 1);
