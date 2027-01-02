'use server';

import { createClient } from '@/app/lib/supabase-server';
import { briefKonumu, briefVeriTemizle } from '@/app/lib/brief-anahtarlari';
import { revalidatePath } from 'next/cache';
import {
  QUOTE_EXPIRY_OPTIONS,
  type QuoteExpiryKey,
} from '@/app/mesajlar/quotes-data';
import { budgetToRangeKey } from '@/app/mesajlar/data';
import { etkinlikTuruAnahtarlari } from '@/app/lib/etkinlik-turleri';
import {
  ALICI_SAYILARI,
  HERKESE_UST_SINIR,
  selectQuoteRecipients,
  type PoolItem,
} from './select-recipients';
import { canWriteForBusiness } from '@/app/lib/business-write';
import { gorunenEtkinlikId } from '@/app/lib/eventspec-server';
import { talepButceleri } from '@/app/lib/talep-butcesi';
import { istanbulGunu } from '@/app/lib/tarih';
import { teklifYonlendirmeleri } from '@/app/lib/teklif-yonlendirme';
import {
  BAKIYE_YETERSIZ_KODU,
  BAKIYE_YETERSIZ_METNI,
  KONTENJAN_DOLU_KODU,
  KONTENJAN_DOLU_METNI,
  SOHBET_ALANI_KODU,
  SOHBET_ALANI_METNI,
  teklifUcretiOnizle,
} from '@/app/lib/teklif-ucreti';

type ActionResult<T = void> =
  | { success: true; data?: T }
  | { success: false; error: string };

// =============================================================================
// MÜŞTERİ TARAFI — Teklif talebi oluşturma + eşleştirme
// =============================================================================

type CreateQuoteRequestInput = {
  category_id: number;
  city_id: number | null;
  /** Duzeltme 10-E5: `_esnek` mantiksal; sunucuda temizlenir. */
  brief_data: Record<string, unknown> | null;
  event_date: string | null;
  event_type: string | null;
  budget_min: number | null;
  budget_max: number | null;
  share_budget: boolean;
  response_deadline_days: number | null;
  recipient_count: number;
  /**
   * Duzeltme 41: "Herkese gonder". Rolu ve sehri tutan herkese gider (en cok
   * `HERKESE_UST_SINIR`); `recipient_count` bu durumda dikkate alinmaz.
   */
  herkese?: boolean;
  target_roles: ('professional' | 'agency')[];
  attachment?: {
    path: string;
    type: 'image' | 'pdf' | 'doc';
    name: string;
  } | null;
  /** Kurum adına oluşturma — manager+ üye seçtiyse kurumun id'si (yoksa kendi adına) */
  on_behalf_business_id?: string | null;
  /** FAZ 4c/P3: talep bu etkinlikten baslatildiysa events.id (sunucuda dogrulanir). */
  event_id?: string | null;
};

export async function createQuoteRequest(
  input: CreateQuoteRequestInput
): Promise<ActionResult<{ id: string; matched: number }>> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  // Sahiplik = kurum adına ise kurumun id'si, değilse kullanıcının kendisi
  const ownerId = input.on_behalf_business_id ?? user.id;

  if (input.on_behalf_business_id) {
    // Kurum adına: profil rolü kontrolü ATLANIR; yetki üyelikten gelir (owner/manager)
    if (!(await canWriteForBusiness(input.on_behalf_business_id))) {
      return {
        success: false,
        error: 'Bu kurum adına talep oluşturma yetkin yok.',
      };
    }
  } else {
    // Kendi adına: mevcut rol kuralı aynen (client/business)
    const { data: profile } = await supabase
      .from('profiles')
      .select('role')
      .eq('id', user.id)
      .single();
    if (!profile) return { success: false, error: 'Profil bulunamadı' };
    if (profile.role !== 'client' && profile.role !== 'business') {
      return {
        success: false,
        error: 'Sadece hizmet alan hesaplar teklif toplayabilir',
      };
    }
  }

  if (!input.category_id) {
    return { success: false, error: 'Kategori seçmelisin' };
  }

  // Duzeltme 41: "herkese gonder" rolu VE sehri tutan herkese gider (Soru 13-A);
  // sehir secilmeden kullanilamaz. Alici sayisi istemciden geldigi gibi
  // kullanilmaz: ya form seceneklerinden biri (5 / 10 / 20) ya da ust sinir.
  const herkese = input.herkese === true;
  if (herkese && !input.city_id) {
    return {
      success: false,
      error: 'Herkese göndermek için şehir seçmelisin.',
    };
  }
  const aliciSayisi = herkese
    ? HERKESE_UST_SINIR
    : ALICI_SAYILARI.includes(input.recipient_count)
      ? input.recipient_count
      : 10;

  // 1) Eşleştirme: kategori + (varsa şehir) + approved + published + hedef rol(ler)
  // Premium tier + premium_until de çekilir → premium profesyoneller öne sıralanır
  const roles =
    input.target_roles && input.target_roles.length > 0
      ? input.target_roles
      : ['professional', 'agency'];

  // FAZ 2c: dagitim havuzu saglayici gorunumunden. Kota algoritmasina giden alanlar
  // (premium_tier, premium_until, created_at) ayni adlarla gelir; algoritma degismedi.
  let matchQuery = supabase
    .from('v_providers_public')
    .select('id, role, premium_tier, premium_until, created_at')
    .in('role', roles)
    .eq('approval_status', 'approved')
    .eq('is_published', true)
    .eq('primary_category_id', input.category_id);

  if (input.city_id) {
    matchQuery = matchQuery.eq('city_id', input.city_id);
  }

  const { data: matched, error: matchError } = await matchQuery;
  if (matchError) {
    return { success: false, error: 'Eşleştirme hatası: ' + matchError.message };
  }

  // Havuzdan çıkar: kurumun kendisi (customer_id = ownerId) VE talebi oluşturan üye
  // (created_by = user.id). Kurum (business rolü) zaten rol filtresiyle eşleşmez, ama
  // kurum adına oluşturan üyenin pro/ajans profili eşleşebilir → kendi talebinin
  // alıcısı olmasın. Kendi adına oluşturmada ownerId === user.id (tek eleme).
  const excludedFromPool = new Set<string>([ownerId, user.id]);
  const eslesenler = (matched || []).filter((m) => !excludedFromPool.has(m.id));

  /**
   * Duzeltme 15-E (bulgu 131, karar 1-A): "bana gelen talepler ajansim
   * uzerinden" tercihi acik profesyonelin yerine AJANSI alici olur; teklifi
   * ajans verir, musteri ayni kisi icin iki teklif almaz. Ajans zaten
   * havuzdaysa (ya da bir baska uyesi onu eklediyse) ikinci kez eklenmez.
   * Siralama olcutleri (premium, kayit tarihi) uyeden kalir: yer onundur.
   */
  const yonlendirmeler = await teklifYonlendirmeleri(
    supabase,
    eslesenler.filter((m) => m.role === 'professional').map((m) => m.id)
  );
  const havuzdakiler = new Set(eslesenler.map((m) => m.id));
  const matchedList: typeof eslesenler = [];
  for (const m of eslesenler) {
    const y = yonlendirmeler.get(m.id);
    if (!y) {
      matchedList.push(m);
      continue;
    }
    if (havuzdakiler.has(y.ajansId) || excludedFromPool.has(y.ajansId)) continue;
    havuzdakiler.add(y.ajansId);
    matchedList.push({ ...m, id: y.ajansId });
  }
  if (matchedList.length === 0) {
    return {
      success: false,
      error:
        'Bu kriterlere uygun profesyonel bulunamadı. Şehir filtresini kaldırmayı, rol hedefini genişletmeyi veya kategoriyi değiştirmeyi dene.',
    };
  }

  // Kalite kotası için puan verisi (batch — kategori/benzer-profil kalıbı)
  const matchedIds = matchedList.map((m) => m.id);
  const { data: ratingsData } = await supabase
    .from('professional_rating_summary')
    .select('professional_id, review_count, average_rating')
    .in('professional_id', matchedIds);

  const ratingsById = new Map<string, { count: number; average: number }>();
  (ratingsData || []).forEach((r) => {
    ratingsById.set(r.professional_id, {
      count: r.review_count,
      average: r.average_rating,
    });
  });

  // Kotalı seçim havuzu → saf helper (premium %30 + kalite %40 + keşif %20 + rotasyon %10)
  const pool: PoolItem[] = matchedList.map((m) => ({
    id: m.id,
    premiumTier: m.premium_tier,
    premiumUntil: m.premium_until,
    createdAt: m.created_at,
    rating: ratingsById.get(m.id) ?? null,
  }));

  // Talebe özgü deterministik seed (her talep farklı rotasyon)
  const seed = Date.now() >>> 0;
  const selectedIds = selectQuoteRecipients(pool, aliciSayisi, seed);

  // 2) response_deadline hesapla
  let deadline: string | null = null;
  if (input.response_deadline_days) {
    const d = new Date();
    d.setDate(d.getDate() + input.response_deadline_days);
    deadline = d.toISOString();
  }

  // Ek dosya varsa path güvenliği — bu kullanıcının klasöründe mi?
  const attachment = input.attachment ?? null;
  if (attachment && !attachment.path.startsWith(`${user.id}/`)) {
    return { success: false, error: 'Geçersiz dosya yolu.' };
  }

  // 3) Talebi olustur. Gecerli tur anahtarlari TABLODAN (FAZ 10b).
  const turAnahtarlari = await etkinlikTuruAnahtarlari();
  const { data: newRequest, error: reqError } = await supabase
    .from('quote_requests')
    .insert({
      customer_id: ownerId,
      created_by: user.id,
      category_id: input.category_id,
      city_id: input.city_id,
      brief_data: briefVeriTemizle(input.brief_data),
      event_date: input.event_date,
      // FAZ 10b: `event_type` FK ile `event_types`'a bagli; liste disi deger
      // (eski `?tur=` on-doldurma) yazilmaz -> NULL (sohbetteki safeEventType
      // kalibi). Anahtar kumesi TABLODAN okunur.
      event_type: turAnahtarlari.has(input.event_type ?? '')
        ? input.event_type
        : null,
      budget_min: input.budget_min,
      budget_max: input.budget_max,
      share_budget: input.share_budget,
      response_deadline: deadline,
      recipient_count: selectedIds.length,
      status: 'active',
      attachment_path: attachment?.path ?? null,
      attachment_type: attachment?.type ?? null,
      attachment_name: attachment?.name ?? null,
      // FAZ 4c/P3: istemciden gelen id dogrulanir; gorunmuyorsa NULL (bag kurulmaz).
      event_id: await gorunenEtkinlikId(supabase, input.event_id),
    })
    .select('id')
    .single();

  if (reqError || !newRequest) {
    // Talep oluşmadıysa yüklenen dosyayı temizle (best effort)
    if (attachment) {
      await supabase.storage
        .from('quote-attachments')
        .remove([attachment.path]);
    }
    return {
      success: false,
      error: 'Talep oluşturulamadı: ' + (reqError?.message ?? 'bilinmeyen'),
    };
  }

  // 4) Recipient'ları ekle
  const recipientRows = selectedIds.map((pid) => ({
    request_id: newRequest.id,
    professional_id: pid,
    status: 'sent' as const,
  }));

  const { error: recError } = await supabase
    .from('quote_request_recipients')
    .insert(recipientRows);

  if (recError) {
    return {
      success: false,
      error: 'Profesyonellere gönderilemedi: ' + recError.message,
    };
  }

  // Her recipient profesyonele bildirim — SECURITY DEFINER fonksiyon (RLS bypass)
  const { error: notifError } = await supabase.rpc(
    'notify_quote_request_recipients',
    {
      recipient_ids: selectedIds,
      notif_link: '/teklif-talepleri',
    }
  );

  if (notifError) {
    // Bildirim atılamazsa talep yine de oluştu — kritik değil, log
    console.error('Quote request notification failed:', notifError);
  }

  revalidatePath('/teklif-taleplerim');
  revalidatePath('/etkinliklerim');
  return {
    success: true,
    data: { id: newRequest.id, matched: selectedIds.length },
  };
}

// =============================================================================
// PROFESYONEL TARAFI — Teklif verme / reddetme
// =============================================================================

type SubmitOfferInput = {
  recipient_id: string;
  message: string;
  total_amount: number;
  services_description: string;
  cancellation_policy: string | null;
  expiry_key: QuoteExpiryKey;
};

export async function submitOffer(
  input: SubmitOfferInput
): Promise<ActionResult<{ conversationId: string }>> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  // Validation
  if (input.total_amount < 0) {
    return { success: false, error: 'Fiyat negatif olamaz' };
  }
  if (input.total_amount > 10_000_000) {
    return { success: false, error: 'Fiyat çok yüksek' };
  }
  if (input.services_description.trim().length < 10) {
    return { success: false, error: 'Hizmet açıklaması en az 10 karakter olmalı' };
  }
  if (input.services_description.length > 2000) {
    return { success: false, error: 'Hizmet açıklaması en fazla 2000 karakter' };
  }
  if (!input.message.trim()) {
    return { success: false, error: 'Teklif notu boş olamaz' };
  }
  if (input.message.length > 2000) {
    return { success: false, error: 'Teklif notu 2000 karakterden uzun olamaz' };
  }

  const expiryOption = QUOTE_EXPIRY_OPTIONS.find((o) => o.key === input.expiry_key);
  if (!expiryOption) {
    return { success: false, error: 'Geçersiz süre seçimi' };
  }

  // 1) Recipient doğrula
  const { data: recipient } = await supabase
    .from('quote_request_recipients')
    .select('id, request_id, professional_id, status, conversation_id')
    .eq('id', input.recipient_id)
    .single();

  if (!recipient) return { success: false, error: 'Talep bulunamadı' };
  if (recipient.professional_id !== user.id) {
    return { success: false, error: 'Bu talep sana ait değil' };
  }
  if (recipient.status === 'quoted') {
    return { success: false, error: 'Bu talebe zaten teklif verdin' };
  }
  if (recipient.status === 'declined') {
    return { success: false, error: 'Bu talebi reddetmiştin' };
  }

  // 2) Talebin bilgilerini al
  const { data: request } = await supabase
    .from('quote_requests')
    .select(
      'id, customer_id, status, brief_data, event_date, event_type, city_id, share_budget, event_id'
    )
    .eq('id', recipient.request_id)
    .single();

  if (!request) return { success: false, error: 'Talep bulunamadı' };
  if (request.status !== 'active') {
    return { success: false, error: 'Bu talep artık aktif değil' };
  }
  if (request.customer_id === user.id) {
    return { success: false, error: 'Kendi talebine teklif veremezsin' };
  }

  // Guvenlik 04 (bulgu 104): butce tablodan okunmaz; paylasildiysa RPC ile.
  const butce = request.share_budget
    ? (await talepButceleri(supabase, [request.id])).get(request.id)
    : undefined;
  const butceMin = butce?.budget_min ?? null;
  const butceMax = butce?.budget_max ?? null;

 // 3) Conversation: bu customer ↔ professional çifti için zaten var mı?
  // (conversations_unique_pair constraint — çift başına tek conversation)
  // `conversations.budget_range` bir ENUM sutunudur (conversations_budget_range_check).
  // Once serbest metin ("20000 - 30000 TL") yaziliyordu: UPDATE 23514 ile sessizce
  // dusuyor ve ayni cagridaki tarih/tur/brief/event_id de yazilmiyordu.
  // Paylasim acik ama tutar yoksa `open`.
  const budgetRange = request.share_budget
    ? budgetToRangeKey(butceMin, butceMax) ?? 'open'
    : null;

  // Duzeltme 18-A: talepte ilce / mekan yazildiysa (brief'in konum alani,
  // "<mekan>, <ilce>, <Il>") sohbetin yeri olur; "Yeni talep" karti ve bu
  // teklif onaylaninca dogacak rezervasyon yeri buradan alir.
  const talepKonumu = briefKonumu(request.brief_data);

  // Teklif ucreti Asama A: kontenjan doluysa sohbet acilmadan ve sistem
  // karti yazilmadan durulur (veritabani teklifi zaten reddeder: TU001).
  // Onizleme alinamazsa akis surer; kurali veritabani uygular.
  const ucretOnizleme = await teklifUcretiOnizle(supabase, { alici: recipient.id });
  if (ucretOnizleme && ucretOnizleme.dolu && !ucretOnizleme.mevcut) {
    return { success: false, error: KONTENJAN_DOLU_METNI };
  }
  // Asama B (tahsilat acikken): bakiye ucrete yetmiyorsa da burada durulur
  // (veritabani teklifi reddeder: TU002).
  if (ucretOnizleme?.tahsilat && ucretOnizleme.bakiye && !ucretOnizleme.bakiye.yeterli) {
    return { success: false, error: BAKIYE_YETERSIZ_METNI };
  }

  let conversationId: string;

  const { data: existingConv } = await supabase
    .from('conversations')
    .select('id')
    .eq('customer_id', request.customer_id)
    .eq('professional_id', user.id)
    .maybeSingle();

  if (existingConv) {
    // Zaten konuşma var — onu kullan, brief/etkinlik bilgilerini güncelle
    conversationId = existingConv.id;

    // Duzeltme 17-D: onceki talep teklif aldiysa bu yanit YENI IS acar (asagida
    // sayac artar, "Yeni talep #n" karti yazilir). Yeni is onceki isin yerini,
    // kisi sayisini, saatini ve etkinlik bagini DEVRALMAZ (15-F ile ayni kural;
    // teklif topla talebinde bu alanlar yok). Eskiden kaliyorlardi: kart onceki
    // isin yeriyle yaziliyor, bu teklif onaylaninca rezervasyon onceki isin
    // kisi sayisini (teklifte yer / saat yoksa onlari da) aliyor, talepte
    // etkinlik bagi yoksa yeni is musteri merkezinde eski etkinligin kartina
    // giriyordu. Onceki isin teklifi ve rezervasyonu kendi satirinda durur.
    const { data: oncekiYanitlandi, error: yanitHatasi } = await supabase.rpc(
      'fn_duz12_talep_yanitlandi',
      { p_sohbet: conversationId }
    );
    if (yanitHatasi) console.error('[teklif] talep durumu', yanitHatasi);
    const yeniIs = oncekiYanitlandi === true;

    const { error: sohbetHatasi } = await supabase
      .from('conversations')
      .update({
        event_date: request.event_date,
        event_type: request.event_type,
        budget_range: budgetRange,
        brief_data: request.brief_data ?? null,
        ...(yeniIs
          ? {
              request_type: 'quote',
              location: talepKonumu,
              guest_count: null,
              start_time: null,
              end_time: null,
              event_id: request.event_id ?? null,
            }
          : {
              // Ayni talebin yaniti: bos gelen alan eskisini EZMEZ.
              ...(talepKonumu ? { location: talepKonumu } : {}),
              // FAZ 4c/P3: talep bir etkinlige bagliysa sohbet de baglanir.
              ...(request.event_id ? { event_id: request.event_id } : {}),
            }),
      })
      .eq('id', conversationId);
    if (sohbetHatasi) {
      // Akis KESILMEZ — teklif yine gider. Ama sessiz dusmesin: logla ve en azindan
      // etkinlik bagini dar bir denemeyle kurtarmaya calis.
      console.error('[teklif] sohbet guncelleme', sohbetHatasi);
      if (request.event_id) {
        await supabase
          .from('conversations')
          .update({ event_id: request.event_id })
          .eq('id', conversationId);
      }
    }
  } else {
    const { data: newConv, error: convError } = await supabase
      .from('conversations')
      .insert({
        customer_id: request.customer_id,
        professional_id: user.id,
        event_date: request.event_date,
        event_type: request.event_type,
        location: talepKonumu,
        guest_count: null,
        budget_range: budgetRange,
        brief_data: request.brief_data ?? null,
        // FAZ 4c/P3: talebin etkinlik bagi sohbete tasinir (yoksa NULL).
        event_id: request.event_id ?? null,
      })
      .select('id')
      .single();

    if (convError || !newConv) {
      // Sohbet alanlari talepten farkliysa veritabani reddeder (TU004).
      if (convError?.code === SOHBET_ALANI_KODU) {
        return { success: false, error: SOHBET_ALANI_METNI };
      }
      return {
        success: false,
        error: 'Konuşma açılamadı: ' + (convError?.message ?? 'bilinmeyen'),
      };
    }
    conversationId = newConv.id;
  }

  // Duzeltme 12-B (bulgu 114): mevcut sohbette onceki talep teklif aldiysa bu
  // teklif topla yaniti YENI talep acar ("Yeni talep #n" karti, sayac artar);
  // teklif yeni talep numarasini alir. Yeni sohbette RPC bir sey yazmaz.
  if (existingConv) {
    const { error: talepHatasi } = await supabase.rpc('sistem_mesaji_ekle', {
      p_sohbet: conversationId,
      p_tur: 'teklif_topla',
      p_kayit: request.id,
    });
    if (talepHatasi) console.error('[teklif] yeni talep karti', talepHatasi);
  }

  // 4) Quote oluştur
  const expiresAt = new Date(
    Date.now() + expiryOption.hours * 60 * 60 * 1000
  ).toISOString();

  // Bütçe yumuşak sınır: paylaşıldıysa VE üst sınır varsa VE teklif aşıyorsa "bütçe üstü"
  const overBudget =
    !!request.share_budget &&
    butceMax != null &&
    input.total_amount > butceMax;

  const teklifSatiri = {
    conversation_id: conversationId,
    sender_id: user.id,
    total_amount: input.total_amount,
    services_description: input.services_description.trim(),
    cancellation_policy: input.cancellation_policy?.trim() || null,
    expires_at: expiresAt,
    status: 'pending',
    over_budget: overBudget,
    // Duzeltme 12-A: teklif talebin tarihini tasir (gecmis tarih yazilmaz)
    event_date:
      request.event_date && request.event_date >= istanbulGunu()
        ? request.event_date
        : null,
  };
  // Teklif ucreti Asama A: teklif, yanitladigi talebi tasir; veritabani
  // dogrular, sirayi ve kontenjani buna gore uygular.
  // Not teklifin icinde tasinir (quotes.note). Ayri mesaj olsaydi musteriye
  // teklif gorulmeden ulasirdi; veritabani kapali sohbette duz mesaji zaten
  // reddeder (TU003).
  const teklifNotu = input.message.trim();
  let notTeklifte = true;
  let { data: quote, error: quoteError } = await supabase
    .from('quotes')
    .insert({ ...teklifSatiri, quote_request_id: request.id, note: teklifNotu })
    .select('id')
    .single();
  // Goc uygulanmamis veritabaninda sutun yoktur (PGRST204): talep bagi ve
  // not olmadan yeniden denenir; veritabani talebi kendisi bulur, not eski
  // yoldan (duz mesaj) gider.
  if (quoteError?.code === 'PGRST204') {
    notTeklifte = false;
    ({ data: quote, error: quoteError } = await supabase
      .from('quotes')
      .insert(teklifSatiri)
      .select('id')
      .single());
  }

  if (quoteError || !quote) {
    if (quoteError?.code === KONTENJAN_DOLU_KODU) {
      return { success: false, error: KONTENJAN_DOLU_METNI };
    }
    if (quoteError?.code === BAKIYE_YETERSIZ_KODU) {
      return { success: false, error: BAKIYE_YETERSIZ_METNI };
    }
    return {
      success: false,
      error: 'Teklif oluşturulamadı: ' + (quoteError?.message ?? 'bilinmeyen'),
    };
  }

  // 5) Mesajlar: teklifin sohbetteki satiri. Not teklifin icindeyse ayri
  // mesaj yazilmaz.
  if (!notTeklifte) {
    await supabase.from('messages').insert({
      conversation_id: conversationId,
      sender_id: user.id,
      body: teklifNotu,
    });
  }

  await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: user.id,
    body: 'Teklif gönderildi',
    message_type: 'quote',
    quote_id: quote.id,
  });

  // 6) Recipient güncelle
  const { error: recError } = await supabase
    .from('quote_request_recipients')
    .update({
      status: 'quoted',
      conversation_id: conversationId,
      responded_at: new Date().toISOString(),
    })
    .eq('id', recipient.id);

  if (recError) {
    console.error('Recipient update failed:', recError);
  }

  revalidatePath('/teklif-talepleri');

  revalidatePath('/islerim');
  revalidatePath('/mesajlar');
  return { success: true, data: { conversationId } };
}

export async function declineQuoteRequest(
  recipientId: string
): Promise<ActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  const { data: recipient } = await supabase
    .from('quote_request_recipients')
    .select('id, professional_id, status')
    .eq('id', recipientId)
    .single();

  if (!recipient) return { success: false, error: 'Talep bulunamadı' };
  if (recipient.professional_id !== user.id) {
    return { success: false, error: 'Bu talep sana ait değil' };
  }
  if (recipient.status === 'quoted') {
    return { success: false, error: 'Zaten teklif verdin, reddedemezsin' };
  }

  const { error } = await supabase
    .from('quote_request_recipients')
    .update({ status: 'declined', responded_at: new Date().toISOString() })
    .eq('id', recipientId);

  if (error) return { success: false, error: 'İşlem başarısız: ' + error.message };

  revalidatePath('/teklif-talepleri');

  revalidatePath('/islerim');
  return { success: true };
}

export async function markRequestViewed(
  recipientId: string
): Promise<ActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  const { error } = await supabase
    .from('quote_request_recipients')
    .update({ status: 'viewed' })
    .eq('id', recipientId)
    .eq('professional_id', user.id)
    .eq('status', 'sent');

  if (error) return { success: false, error: error.message };
  return { success: true };
}

// =============================================================================
// Brief eki — signed URL (private bucket)
// =============================================================================

/**
 * Teklif talebi ekinin signed URL'ini üretir.
 * Talebi gorebilen (musteri, alici profesyonel, kurum uyesi) erisebilir.
 */
export async function getQuoteAttachmentUrl(
  requestId: string
): Promise<{ url: string; name: string | null } | { error: string }> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return { error: 'Oturum bulunamadı.' };

  // Talep + ek + müşteri
  const { data: request } = await supabase
    .from('quote_requests')
    .select('id, customer_id, attachment_path, attachment_name')
    .eq('id', requestId)
    .single();

  if (!request || !request.attachment_path) {
    return { error: 'Ek bulunamadı.' };
  }

  // Guvenlik 05 (bulgu 106): talebi okuyabilen (RLS: musteri, alici
  // profesyonel, kurum uyesi) eki de acar; dosya kurali ayni kisileri tanir.

  const { data, error } = await supabase.storage
    .from('quote-attachments')
    .createSignedUrl(request.attachment_path, 3600);

  if (error || !data) {
    return { error: 'Bağlantı oluşturulamadı.' };
  }

  return { url: data.signedUrl, name: request.attachment_name };
}