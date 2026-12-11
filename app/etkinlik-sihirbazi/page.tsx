import { Suspense } from 'react';
import { createClient } from '@/app/lib/supabase-server';
import { TopNav } from '@/app/components/sections/top-nav';
import { orderCities } from '@/app/lib/city-order';
import { applyDiscoverBase } from '@/app/lib/discover-base';
import { getCachedUser } from '@/app/lib/auth';
import { getCrewContext } from '@/app/lib/org-context';
import { etkinlikTurleri } from '@/app/lib/etkinlik-turleri';
import { SihirbazClient, type SihirbazProfil } from './sihirbaz-client';
import type { ProviderPublic } from '@/app/lib/types';

export const metadata = {
  title: 'Etkinliğini planla — Kashe',
  description:
    'Etkinliğini anlat ya da adım adım kur; onayla, etkinliğin hazır olsun.',
};

/**
 * SAYAÇ VERİSİ — neden istemciye taşınıyor:
 * Her seçim değişiminde ayrı bir count sorgusu atmak yerine, Keşfet'in temel
 * filtrelerinden geçmiş profillerin YALNIZ sayaç için gereken üç alanı bir kez
 * çekilip istemciye veriliyor. Sonuç: sayaç ANINDA güncelleniyor (debounce yok),
 * sunucu action'ı gerekmiyor, RLS yüzeyi genişlemiyor.
 *
 * ÖLÇEK SINIRI: yayındaki profil sayısı birkaç bini aşarsa bu taşıma pahalılaşır;
 * o noktada sayaç sunucu tarafı bir RPC'ye taşınmalı. Bugün yayındaki profil sayısı
 * iki haneli, satır başına ~4 küçük alan → yük ihmal edilebilir.
 *
 * FİLTRE PARİTESİ: temel görünürlük koşulu `applyDiscoverBase` ile TEK KAYNAKTAN
 * geliyor (app/lib/discover-base). Keşfet de aynı fonksiyonu çağırıyor, dolayısıyla
 * iki taraf yapısal olarak ayrışamaz — yorum bağına gerek kalmadı.
 *
 * FAZ 4c/P2: etkinlik türleri artık `event_types` tablosundan geliyor (sabit liste
 * yok); oturum bilgisi "Anlat" ve "Onayla" adımlarının giriş duvarı için gerekli.
 */
export default async function EtkinlikSihirbaziPage() {
  const supabase = await createClient();

  const [
    categoriesRes,
    citiesRes,
    eventTypesRes,
    profilesRes,
    user,
    ekip,
    rolRes,
  ] = await Promise.all([
      supabase
        .from('service_categories')
        .select('id, slug, name_tr')
        .eq('is_active', true)
        .order('sort_order'),
      supabase.from('turkish_cities').select('id, name').order('name'),
      // FAZ 10b: tur listesi TEK KAYNAK katmanindan (bir saat onbellekli).
      etkinlikTurleri(),
      applyDiscoverBase(
        // FAZ 2c: sayac da gorunumden okur; sutun adlari ve temel filtre ayni oldugu icin
        // kesfet ile parite korunur (ikisi de applyDiscoverBase kullanir).
        supabase
          .from('v_providers_public')
          .select('primary_category_id, city_id, role, category_attributes')
      ),
      getCachedUser(),
      // FAZ 7b/P1-ek: etkinligi kurulusa atfetmek icin events.manage yetkili
      // kuruluslar. Girissizde getCrewContext bos dizi doner.
      getCrewContext(),
      // FAZ 9b: pazar butce kutusu rol KIMLIGI ile RPC cagiriyor; slug -> id
      // koprusu burada kurulur (FAZ 3a: rol slug'i kategori slug'iyla birebir).
      supabase.from('service_roles').select('id, slug').eq('is_active', true),
    ]);

  const kuruluslar = ekip.orgs
    .filter((o) => o.canManageEvents)
    // Paket 37: ajans kurulusu adina acilan etkinlikte "Kiminle calismak
    // istersin?" sorulmaz (ajans ekibini kendi kurar).
    .map((o) => ({ id: o.id, name: o.name, ajans: o.accountType === 'agency' }));

  /**
   * Duzeltme 13-D (bulgu 123): ajans ya da kurum hesabinda etkinlik
   * varsayilan olarak kurulus adina acilir (Fahri ajans oturumunda "kimin
   * adina" sorusunda takildi). Bireysel hesapta varsayilan kendi adina.
   */
  let varsayilanKurulus = '';
  if (user && kuruluslar.length > 0) {
    const { data: hesap } = await supabase
      .from('profiles')
      .select('role')
      .eq('id', user.id)
      .maybeSingle();
    if (hesap?.role === 'agency' || hesap?.role === 'business') {
      varsayilanKurulus = kuruluslar[0].id;
    }
  }

  // slug -> rol kimligi (yalniz aktif roller; bulunamayan slug kutuya girmez).
  const rolIdler: Record<string, number> = Object.fromEntries(
    ((rolRes.data ?? []) as { id: number; slug: string }[]).map((r) => [
      r.slug,
      r.id,
    ])
  );

  type SayacSatiri = Pick<
    ProviderPublic,
    'primary_category_id' | 'city_id' | 'role' | 'category_attributes'
  >;

  // Sayaç için gereken minimum şekle indir — category_attributes'ın tamamı taşınmaz.
  const profiller: SihirbazProfil[] = (
    (profilesRes.data ?? []) as unknown as SayacSatiri[]
  ).map((p) => {
    const ca = (p.category_attributes ?? {}) as Record<string, unknown>;
    const et = ca.etkinlik_turleri;
    return {
      kategoriId: p.primary_category_id as number | null,
      sehirId: p.city_id as number | null,
      rol: p.role as string,
      etkinlikTurleri: Array.isArray(et)
        ? et.filter((v): v is string => typeof v === 'string')
        : [],
    };
  });

  return (
    <>
      <TopNav />
      <main className="min-h-screen bg-paper px-6 md:px-12 py-12 md:py-16">
        <div className="max-w-3xl mx-auto">
          {/* useSearchParams istemci bileşende → Suspense sınırı zorunlu. */}
          <Suspense fallback={<div className="h-96" />}>
            <SihirbazClient
              kategoriler={(categoriesRes.data ?? []) as { id: number; slug: string; name_tr: string }[]}
              sehirler={orderCities((citiesRes.data ?? []) as { id: number; name: string }[])}
              turler={eventTypesRes.map((t) => ({
                key: t.key,
                name_tr: t.label,
                group_key: t.group,
              }))}
              profiller={profiller}
              kuruluslar={kuruluslar}
              varsayilanKurulus={varsayilanKurulus}
              oturumVar={!!user}
              rolIdler={rolIdler}
            />
          </Suspense>
        </div>
      </main>
    </>
  );
}
