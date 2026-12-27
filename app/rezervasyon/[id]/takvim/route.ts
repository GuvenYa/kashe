// REZERVASYON TAKVIM DOSYASI - /rezervasyon/<id>/takvim (GET) -> kashe-rezervasyon-<gun>.ics
//
// Revizyon R9.3: rezervasyon sayfasindaki "Takvime ekle". Dosya tek bir olay
// tasir: etkinlik turu, gun, saat (varsa), yer ve rezervasyon sayfasinin
// baglantisi. Kisi adi, tutar ve iletisim bilgisi dosyaya YAZILMAZ.
//
// KIM INDIRIR: rezervasyonu okuyabilen kisi. Okuma kullanicinin oturumuyla
// yapilir (RLS); gizli anahtarli bir baglanti ya da herkese acik bir adres
// YOKTUR. Surekli esitlenen takvim aboneligi bu yolun kapsaminda degil
// (entegrasyon yol haritasi, R9.2).

import { NextResponse } from 'next/server';
import { createClient } from '@/app/lib/supabase-server';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { etiketle } from '@/app/lib/etkinlik-turu';
import { SITE_URL } from '@/app/lib/site';
import { icsMetni } from '@/app/lib/takvim-ics';

export const runtime = 'nodejs';
export const dynamic = 'force-dynamic';

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

type RezervasyonSatiri = {
  id: string;
  status: string;
  event_date: string | null;
  start_time: string | null;
  end_time: string | null;
  event_type: string | null;
  location: string | null;
};

function metinYaniti(metin: string, durum: number) {
  return new NextResponse(metin, {
    status: durum,
    headers: {
      'Content-Type': 'text/plain; charset=utf-8',
      'Cache-Control': 'private, no-store',
    },
  });
}

export async function GET(
  istek: Request,
  { params }: { params: Promise<{ id: string }> }
) {
  const { id } = await params;
  if (!UUID_KALIBI.test(id)) return metinYaniti('Rezervasyon bulunamadı.', 404);

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) {
    return NextResponse.redirect(
      new URL(`/giris?redirect=/rezervasyon/${id}`, istek.url)
    );
  }

  const { data: profil } = await supabase
    .from('profiles')
    .select('suspended_at')
    .eq('id', user.id)
    .maybeSingle();
  if (profil?.suspended_at) {
    return NextResponse.redirect(new URL('/askiya-alindi', istek.url));
  }

  // RLS: satir yalniz rezervasyonu okuyabilen kisiye doner.
  const { data, error } = await supabase
    .from('bookings')
    .select('id, status, event_date, start_time, end_time, event_type, location')
    .eq('id', id)
    .maybeSingle();
  if (error || !data) return metinYaniti('Rezervasyon bulunamadı.', 404);

  const b = data as RezervasyonSatiri;
  if (!b.event_date) {
    return metinYaniti('Bu rezervasyonun tarihi yok; takvime eklenemez.', 404);
  }
  const gun = b.event_date.slice(0, 10);

  const turler = await etkinlikTurleri({ hepsi: true });
  const tur = etiketle(turler, b.event_type);
  const sayfa = `${SITE_URL}/rezervasyon/${b.id}`;

  const metin = icsMetni([
    {
      id: b.id,
      baslik: tur ? `Kashe: ${tur}` : 'Kashe rezervasyonu',
      gun,
      baslangic: b.start_time,
      bitis: b.end_time,
      yer: b.location,
      aciklama: `Rezervasyon ayrıntıları: ${sayfa}`,
      baglanti: sayfa,
      iptal: b.status === 'cancelled',
    },
  ]);
  if (!metin) {
    return metinYaniti('Bu rezervasyon takvime eklenemedi.', 404);
  }

  return new NextResponse(metin, {
    status: 200,
    headers: {
      'Content-Type': 'text/calendar; charset=utf-8',
      'Content-Disposition': `attachment; filename="kashe-rezervasyon-${gun}.ics"`,
      'Cache-Control': 'private, no-store',
    },
  });
}
