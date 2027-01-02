import type { createClient } from '@/app/lib/supabase-server';

type SunucuIstemcisi = Awaited<ReturnType<typeof createClient>>;

/**
 * TEKLIF UCRETI - Asama A (golge) ve Asama B'nin bakiye cekirdegi.
 * Tasarim: docs/envanter/59.
 *
 * Kural VERITABANINDADIR (gocler 20270101100000 ve 20270102100000): ucret
 * kaydi, sira, kontenjan ve (tahsilat aciksa) bakiyeden ayirma `quotes`
 * tablosundaki tetikleyiciyle uygulanir. Bu dosya yalniz uc RPC'yi sarar;
 * burada ikinci bir ucret, kontenjan ya da bakiye hesabi YOKTUR.
 *
 * Tahsilat anahtari kapali gelir (`offer_fee_settings.charging_enabled`).
 * Kapaliyken onizlemede `tahsilat` false, `bakiye` bos doner.
 *
 *   teklif_ucreti_onizle  - saglayici teklif yazmadan once ne odeyecegini gorur
 *   teklif_kontenjanlari  - talep kartlarinda "2/5 teklif verildi"
 *   teklif_goruldu        - musteri tutari gordugunde isaretlenir
 *
 * Uc cagri da hatada SESSIZ kalir (gunluge yalniz hata kodu yazilir): goc
 * uygulanmamis ortamda ya da RPC hatasinda teklif akisi durmaz, ucret kutusu
 * cizilmez.
 */

/** Veritabaninin "kontenjan doldu" hata kodu (fn_tu_teklif). */
export const KONTENJAN_DOLU_KODU = 'TU001';

export const KONTENJAN_DOLU_METNI =
  'Bu talebin teklif kontenjanı doldu; yeni teklif kabul edilmiyor.';

/** Veritabaninin "bakiye yetersiz" hata kodu (fn_tu_ayir; yalniz tahsilat acikken). */
export const BAKIYE_YETERSIZ_KODU = 'TU002';

export const BAKIYE_YETERSIZ_METNI =
  'Bakiyen bu teklifin ücretine yetmiyor. Teklif verebilmek için bakiye yüklemen gerekiyor.';

/**
 * Yazisma kapisi (gocler 20270103100000 ve 20270104100000). Saglayicinin
 * kendi actigi sohbet, musteri tarafi yazana ya da saglayicinin bir teklifini
 * gorene (kabul / reddedene) kadar kapalidir: duz mesaj, dosya, teklif dosyasi
 * bagi ve ekip atamasi reddedilir. Teklif her zaman gonderilebilir.
 */
export const TEKLIFSIZ_YAZISMA_KODU = 'TU003';

export const TEKLIFSIZ_YAZISMA_METNI =
  'Bu sohbette yazışma, müşteri teklifini gördüğünde ya da sana yazdığında açılır.';

export const TEKLIFSIZ_ATAMA_METNI =
  'Ekip üyesi, müşteri teklifini gördüğünde ya da sana yazdığında atanabilir.';

/** Saglayici tarafina kapali sohbette gosterilen aciklama. */
export const SOHBET_KAPALI_BILGISI =
  'Bu sohbette yazışma, müşteri teklifini gördüğünde ya da sana yazdığında açılır. O zamana kadar mesaj ve dosya gönderemezsin; teklif gönderebilirsin.';

/**
 * Saglayici sohbetin tanitici alanlarini yalniz yanitladigi talebin
 * degerleriyle yazabilir (fn_tu_sohbet_alanlari).
 */
export const SOHBET_ALANI_KODU = 'TU004';

export const SOHBET_ALANI_METNI =
  'Konuşma açılamadı: talep az önce değişmiş olabilir. Sayfayı yenileyip yeniden dene.';

export type TeklifUcretiOnizleme = {
  tur: 'teklif_topla' | 'dogrudan';
  /** Bu ise daha once teklif verilmis: yeni teklif ucret dogurmaz. */
  mevcut: boolean;
  sira: number | null;
  /** Hesaplanan ucret (TL). Golge ve ucretsiz durumda da doludur. */
  ucret: number | null;
  /** Ucretin hesaplandigi is tutari; kaynak 'taban' ise bos. */
  tutar: number | null;
  kaynak: 'butce' | 'referans' | 'taban' | null;
  /** Yeni teklifte golge / ucretsiz / ayrildi; `mevcut` iken kaydin son durumu. */
  durum: 'golge' | 'ucretsiz' | 'ayrildi' | 'kesildi' | 'serbest' | 'iade' | null;
  neden: 'lansman' | 'ilk_teklifler' | 'test_hesabi' | null;
  verilen: number | null;
  ustSinir: number | null;
  kalan: number | null;
  dolu: boolean;
  /** Yalniz `mevcut` iken: musteri onceki teklifi gordu mu. */
  goruldu: boolean | null;
  /** Ucretsiz donemin bitisi (ISO); bos = bitis tarihi belirlenmedi. */
  ucretsizBitis: string | null;
  musteri: { uyeTarihi: string | null; tamamlananIs: number } | null;
  /** Bu teklif gonderilirse ucret bakiyeden ayrilir (tahsilat acik). */
  tahsilat: boolean;
  /**
   * Yalniz `tahsilat` iken dolu. `kullanilabilir` hesap sahibine gosterilir;
   * ekip uyesi icin bos gelir (yalniz yeterli olup olmadigini ogrenir).
   */
  bakiye: { yeterli: boolean; kullanilabilir: number | null } | null;
};

export type TeklifKontenjani = {
  verilen: number;
  ustSinir: number;
  /** Cagiranin bu talebe ucret kaydi olan bir teklifi var. */
  kendi: boolean;
};

const UUID_KALIBI =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/** Tek cagrida isaretlenebilen teklif sayisi (veritabani siniri). */
const GORULDU_PARCA = 200;

function sayi(v: unknown): number | null {
  if (v == null) return null;
  const n = Number(v);
  return Number.isFinite(n) ? n : null;
}

function secenek<T extends string>(v: unknown, izinli: readonly T[]): T | null {
  return typeof v === 'string' && (izinli as readonly string[]).includes(v)
    ? (v as T)
    : null;
}

function tekilKimlikler(idler: ReadonlyArray<string | null | undefined>): string[] {
  return Array.from(
    new Set(idler.filter((id): id is string => !!id && UUID_KALIBI.test(id)))
  );
}

/**
 * Teklif yazmadan onceki ucret onizlemesi. `alici` = Teklif Topla alici satiri
 * (`quote_request_recipients.id`), `sohbet` = sohbet ici teklif. Yalniz biri
 * verilir. Yetki veritabaninda: baskasinin satiri ya da sohbeti 42501 doner.
 */
export async function teklifUcretiOnizle(
  supabase: SunucuIstemcisi,
  girdi: { alici?: string | null; sohbet?: string | null }
): Promise<TeklifUcretiOnizleme | null> {
  const alici = girdi.alici && UUID_KALIBI.test(girdi.alici) ? girdi.alici : null;
  const sohbet = girdi.sohbet && UUID_KALIBI.test(girdi.sohbet) ? girdi.sohbet : null;
  if ((alici === null) === (sohbet === null)) return null;

  const { data, error } = await supabase.rpc('teklif_ucreti_onizle', {
    p_alici: alici,
    p_sohbet: sohbet,
  });
  if (error || !data || typeof data !== 'object') {
    if (error) console.error('[teklif-ucreti] onizleme:', error.code);
    return null;
  }

  const v = data as Record<string, unknown>;
  const m =
    v.musteri && typeof v.musteri === 'object'
      ? (v.musteri as Record<string, unknown>)
      : null;
  const b =
    v.bakiye && typeof v.bakiye === 'object'
      ? (v.bakiye as Record<string, unknown>)
      : null;
  return {
    tur: v.tur === 'teklif_topla' ? 'teklif_topla' : 'dogrudan',
    mevcut: v.mevcut === true,
    sira: sayi(v.sira),
    ucret: sayi(v.ucret),
    tutar: sayi(v.tutar),
    kaynak: secenek(v.kaynak, ['butce', 'referans', 'taban'] as const),
    durum: secenek(v.durum, [
      'golge',
      'ucretsiz',
      'ayrildi',
      'kesildi',
      'serbest',
      'iade',
    ] as const),
    neden: secenek(v.neden, ['lansman', 'ilk_teklifler', 'test_hesabi'] as const),
    verilen: sayi(v.verilen),
    ustSinir: sayi(v.ust_sinir),
    kalan: sayi(v.kalan),
    dolu: v.dolu === true,
    goruldu: typeof v.goruldu === 'boolean' ? v.goruldu : null,
    ucretsizBitis: typeof v.ucretsiz_bitis === 'string' ? v.ucretsiz_bitis : null,
    musteri: m
      ? {
          uyeTarihi: typeof m.uye_tarihi === 'string' ? m.uye_tarihi : null,
          tamamlananIs: sayi(m.tamamlanan_is) ?? 0,
        }
      : null,
    tahsilat: v.tahsilat === true,
    bakiye: b
      ? { yeterli: b.yeterli === true, kullanilabilir: sayi(b.kullanilabilir) }
      : null,
  };
}

/**
 * Cagiranin alicisi oldugu taleplerde verilen teklif sayisi ve ust sinir.
 * Alicisi olmadigi talep haritada yer almaz.
 */
export async function teklifKontenjanlari(
  supabase: SunucuIstemcisi,
  talepIdleri: ReadonlyArray<string | null | undefined>
): Promise<Map<string, TeklifKontenjani>> {
  const tekil = tekilKimlikler(talepIdleri);
  if (tekil.length === 0) return new Map();

  const { data, error } = await supabase.rpc('teklif_kontenjanlari', {
    p_talepler: tekil,
  });
  if (error) {
    console.error('[teklif-ucreti] kontenjan:', error.code);
    return new Map();
  }
  const harita = new Map<string, TeklifKontenjani>();
  for (const r of (data ?? []) as {
    talep: string;
    verilen: number | string | null;
    ust_sinir: number | string | null;
    kendi: boolean | null;
  }[]) {
    const verilen = sayi(r.verilen);
    const ustSinir = sayi(r.ust_sinir);
    if (verilen === null || ustSinir === null) continue;
    harita.set(r.talep, { verilen, ustSinir, kendi: r.kendi === true });
  }
  return harita;
}

/**
 * Saglayici tarafi: saglayicinin tekliflerinden musterinin gordukleri
 * ("Musteri gordu" rozeti). Ana sorgudan AYRI ve kucuk bir okuma: sutunun
 * olmadigi (goc uygulanmamis) ortamda liste sayfasini bozmaz; hatada bos kume.
 */
export async function saticininGorulenTeklifleri(
  supabase: SunucuIstemcisi,
  saglayiciId: string
): Promise<Set<string>> {
  if (!UUID_KALIBI.test(saglayiciId)) return new Set();
  const { data, error } = await supabase
    .from('quotes')
    .select('id, conversations!inner (professional_id)')
    .eq('conversations.professional_id', saglayiciId)
    .not('first_viewed_at', 'is', null)
    .order('created_at', { ascending: false })
    .limit(500);
  if (error) {
    console.error('[teklif-ucreti] gorulenler:', error.code);
    return new Set();
  }
  return new Set(((data ?? []) as unknown as { id: string }[]).map((r) => r.id));
}

/**
 * Musteri teklif tutarini gordu. Tutarin gosterildigi sayfalar SUNUCU
 * tarafinda cagirir. Veritabani yalniz sohbetin musteri tarafi icin isaretler
 * (baskasinin cagrisi hicbir sey degistirmez) ve ikinci cagri etkisizdir.
 *
 * DIKKAT: bu sayfalara `prefetch={true}` ile baglanti verilmemeli; tam on
 * yukleme sayfayi calistirir ve teklif acilmadan goruldu sayilir. Varsayilan
 * on yukleme kok `app/loading.tsx` sinirinda durdugu icin sayfayi calistirmaz.
 */
export async function teklifGoruldu(
  supabase: SunucuIstemcisi,
  teklifIdleri: ReadonlyArray<string | null | undefined>
): Promise<void> {
  const tekil = tekilKimlikler(teklifIdleri);
  for (let i = 0; i < tekil.length; i += GORULDU_PARCA) {
    const { error } = await supabase.rpc('teklif_goruldu', {
      p_teklifler: tekil.slice(i, i + GORULDU_PARCA),
    });
    if (error) {
      console.error('[teklif-ucreti] goruldu:', error.code);
      return;
    }
  }
}

/**
 * Saglayici tarafi icin: bu sohbette yazisma kapali mi (`sohbet_kapali`).
 * Hatada ve goc uygulanmamis ortamda false doner; kurali veritabani uygular.
 */
export async function sohbetKapaliMi(
  supabase: SunucuIstemcisi,
  sohbetId: string
): Promise<boolean> {
  const { data, error } = await supabase.rpc('sohbet_kapali', {
    p_sohbet: sohbetId,
  });
  if (error) {
    console.error('[teklif-ucreti] sohbet kapali:', error.code);
    return false;
  }
  return data === true;
}
