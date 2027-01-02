'use server';

import { KASHE_SAAT_DILIMI } from '@/app/lib/tarih';
import { createClient } from '@/app/lib/supabase-server';
import { revalidatePath } from 'next/cache';
import { isUserSuspended } from '@/app/lib/check-suspension';
import { canWriteForBusiness, getTeamContext } from '@/app/lib/business-write';
import { kurulusumunId, OWNER_SEED } from '@/app/lib/uyelik';
import { gorunenEtkinlikId } from '@/app/lib/eventspec-server';
import {
  BUDGET_RANGE_KEYS,
  isBudgetRangeKey,
  type BudgetRangeKey,
} from './data';
import {
  etkinlikTurleri,
  etkinlikTuruAnahtarlari,
} from '@/app/lib/etkinlik-turleri';
import { etiketle } from '@/app/lib/etkinlik-turu';
import {
  BRIEF_TERCIH_UYE,
  briefTercihUygula,
  briefVeriTemizle,
} from '@/app/lib/brief-anahtarlari';
import { teklifYonlendirmeleri } from '@/app/lib/teklif-yonlendirme';
import { sohbetTalepAlanlari } from '@/app/lib/sohbet-talep-alanlari';
import {
  validateMessageContent,
  formatViolationMessage,
  type ViolationType,
} from '@/app/lib/message-validation';
import {
  sendNotificationEmail,
  getUserEmail,
} from '@/app/lib/email/send-email';
import {
  newMessageEmail,
  newConversationEmail,
} from '@/app/lib/email/templates';
import { sendPushToUser } from '@/app/lib/push-server';
import { bildirimAdi } from '@/app/lib/kamu-adi';
import {
  TEKLIFSIZ_ATAMA_METNI,
  TEKLIFSIZ_YAZISMA_KODU,
  TEKLIFSIZ_YAZISMA_METNI,
} from '@/app/lib/teklif-ucreti';

export type MessagingActionResult = {
  success: boolean;
  error?: string;
  conversationId?: string;
  violation?: boolean;
};

export type StartConversationData = {
  professional_id: string;
  message: string;
  event_date: string | null;
  event_type: string | null;
  location: string | null;
  guest_count: number | null;
  budget_range: string | null;
  /**
   * Duzeltme 10-E5: yeni anahtarlar (`<key>_esnek` MANTIKSAL) geldigi icin
   * deger tipi `unknown`; tip ve uzunluk sunucuda `briefVeriTemizle` ile
   * sabitlenir (aciklama en fazla 120 karakter).
   */
  brief_data?: Record<string, unknown> | null;
  // 'quote' (varsayılan, Teklif Al) | 'booking_request' (Rezervasyon Talebi)
  request_type?: 'quote' | 'booking_request';
  start_time?: string | null;
  end_time?: string | null;
  /** Kurum adına oluşturma — manager+ üye seçtiyse kurumun id'si (yoksa kendi adına) */
  on_behalf_business_id?: string | null;
  /** FAZ 4c/P3: sohbet bir etkinlikten baslatildiysa events.id (sunucuda dogrulanir). */
  event_id?: string | null;
};

const SLIDING_WINDOW_MINUTES = 5;
const SLIDING_WINDOW_MAX_MESSAGES = 5;

async function checkContentSecurity(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  userId: string,
  conversationId: string | null,
  body: string
): Promise<string | null> {
  const singleResult = validateMessageContent(body);
  if (!singleResult.ok) {
    await logViolations(supabase, userId, conversationId, singleResult.violations);
    return formatViolationMessage(singleResult.violations);
  }

  if (!conversationId) return null;

  const sinceIso = new Date(
    Date.now() - SLIDING_WINDOW_MINUTES * 60 * 1000
  ).toISOString();

  const { data: recentMessages } = await supabase
    .from('messages')
    .select('body')
    .eq('conversation_id', conversationId)
    .eq('sender_id', userId)
    .gte('created_at', sinceIso)
    .order('created_at', { ascending: false })
    .limit(SLIDING_WINDOW_MAX_MESSAGES);

  if (!recentMessages || recentMessages.length === 0) return null;

  const combinedText =
    recentMessages
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      .map((m: any) => m.body)
      .reverse()
      .join(' ') +
    ' ' +
    body;

  const combinedResult = validateMessageContent(combinedText);
  if (!combinedResult.ok) {
    await logViolations(
      supabase,
      userId,
      conversationId,
      combinedResult.violations
    );
    return formatSplitViolationMessage(combinedResult.violations);
  }

  return null;
}

async function logViolations(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  userId: string,
  conversationId: string | null,
  violations: ViolationType[]
): Promise<void> {
  if (!conversationId) return;
  for (const v of violations) {
    await supabase
      .from('message_violations')
      .insert({
        user_id: userId,
        conversation_id: conversationId,
        violation_type: v,
      })
      .then(() => {})
      // eslint-disable-next-line @typescript-eslint/no-explicit-any
      .catch((e: any) => {
        console.error('Violation log failed (non-blocking):', e);
      });
  }
}

const VIOLATION_LABELS: Record<ViolationType, string> = {
  phone: 'telefon numarası',
  iban: 'IBAN',
  email: 'e-posta adresi',
};

function formatSplitViolationMessage(violations: ViolationType[]): string {
  if (violations.length === 0) return '';
  const labels = violations.map((v) => VIOLATION_LABELS[v]);
  let joined: string;
  if (labels.length === 1) {
    joined = labels[0];
  } else if (labels.length === 2) {
    joined = `${labels[0]} ve ${labels[1]}`;
  } else {
    joined = `${labels.slice(0, -1).join(', ')} ve ${labels[labels.length - 1]}`;
  }
  return `Son mesajlarınla birlikte değerlendirildiğinde ${joined} paylaşıldığını gördük. İletişim Kashe içinde kalsın — bilgileri tek tek de yazmak güvenli değil.`;
}

/**
 * Karşı tarafa "yeni mesaj" e-postası tetikle — sessiz fail (kritik akışı bozma)
 */
async function notifyNewMessage(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  conversationId: string,
  senderId: string,
  messageBody: string
): Promise<void> {
  try {
    const { data: conv } = await supabase
      .from('conversations')
      .select('customer_id, professional_id')
      .eq('id', conversationId)
      .single();
    if (!conv) return;

    // Gönderenin tarafını belirle: pro OLMAYAN herkes (kurum sahibi VE ekip üyeleri)
    // müşteri tarafıdır. (Eski `customer_id===senderId` kalıbı üye gönderince bildirimi
    // yanlışlıkla kuruma yolluyordu.)
    const senderIsProfessional = senderId === conv.professional_id;
    const recipientId = senderIsProfessional
      ? conv.customer_id
      : conv.professional_id;
    if (!recipientId) return;

    // Attribution: müşteri tarafından yazılan mesajda karşı tarafa DAİMA kurum/müşteri
    // adı gösterilir (ad müşteri profilinden çözülür) — üye adı sızmaz.
    const senderAttributionId = senderIsProfessional
      ? senderId
      : conv.customer_id;

    const [{ data: senderProfile }, { data: recipientProfile }, toEmail] =
      await Promise.all([
        supabase
          .from('profiles')
          .select('full_name, company_name, role')
          .eq('id', senderAttributionId)
          .single(),
        supabase
          .from('profiles')
          .select('full_name, company_name, role')
          .eq('id', recipientId)
          .single(),
        getUserEmail(supabase, recipientId),
      ]);

    if (!toEmail) return;

    // Duzeltme 44: bildirim metninde kisi adi "Ad S.", kurulusta unvan.
    const senderName = bildirimAdi(senderProfile, 'Biri');

    const recipientName =
      recipientProfile?.role === 'business' && recipientProfile?.company_name
        ? recipientProfile.company_name
        : recipientProfile?.full_name || '';

    const template = newMessageEmail({
      recipientName,
      senderName,
      preview: messageBody,
      conversationId,
    });

    await sendNotificationEmail({
      supabase,
      toUserId: recipientId,
      toEmail,
      subject: template.subject,
      html: template.html,
      text: template.text,
      conversationId,
      eventType: 'new_message',
    });

    // Web push — karşı tarafa anlık tarayıcı bildirimi (sessiz fail)
    await sendPushToUser(recipientId, {
      title: `${senderName} sana mesaj gönderdi`,
      body: messageBody.length > 120 ? messageBody.slice(0, 120) + '…' : messageBody,
      url: `/mesajlar/${conversationId}`,
      tag: `message-${conversationId}`,
    });
  } catch (err) {
    console.error('[email] notifyNewMessage error:', err);
  }
}

async function notifyNewConversation(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  conversationId: string,
  customerId: string,
  professionalId: string,
  messageBody: string,
  eventType: string | null
): Promise<void> {
  try {
    const [{ data: senderProfile }, { data: recipientProfile }, toEmail] =
      await Promise.all([
        supabase
          .from('profiles')
          .select('full_name, company_name, role')
          .eq('id', customerId)
          .single(),
        supabase
          .from('profiles')
          .select('full_name, company_name, role')
          .eq('id', professionalId)
          .single(),
        getUserEmail(supabase, professionalId),
      ]);

    if (!toEmail) return;

    // Duzeltme 44: bildirim metninde kisi adi "Ad S.", kurulusta unvan.
    const senderName = bildirimAdi(senderProfile, 'Biri');

    const recipientName =
      recipientProfile?.role === 'business' && recipientProfile?.company_name
        ? recipientProfile.company_name
        : recipientProfile?.full_name || '';

    // FAZ 10b: etiket `event_types` tablosundan (pasif turler dahil).
    const eventLabel = eventType
      ? etiketle(await etkinlikTurleri({ hepsi: true }), eventType)
      : null;

    const template = newConversationEmail({
      recipientName,
      senderName,
      preview: messageBody,
      conversationId,
      eventType: eventLabel,
    });

    await sendNotificationEmail({
      supabase,
      toUserId: professionalId,
      toEmail,
      subject: template.subject,
      html: template.html,
      text: template.text,
      conversationId,
      eventType: 'new_conversation',
    });
  } catch (err) {
    console.error('[email] notifyNewConversation error:', err);
  }
}

export async function startConversation(
  data: StartConversationData
): Promise<MessagingActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Mesaj göndermek için giriş yapmalısın.' };
  }

  // Suspension kontrolü
  if (await isUserSuspended(user.id)) {
    return { success: false, error: 'Hesabın askıya alındı. İletişim: info@kashe.net' };
  }

  if (!data.message || data.message.trim().length === 0) {
    return { success: false, error: 'Mesaj boş olamaz.' };
  }
  if (data.message.length > 2000) {
    return { success: false, error: 'Mesaj 2000 karakterden uzun olamaz.' };
  }
  // Kurum adına ise sahiplik = kurum id; yetki üyelikten (owner/manager)
  const ownerId = data.on_behalf_business_id ?? user.id;
  if (data.on_behalf_business_id) {
    if (!(await canWriteForBusiness(data.on_behalf_business_id))) {
      return {
        success: false,
        error: 'Bu kurum adına konuşma başlatma yetkin yok.',
      };
    }
  }
  if (data.professional_id === user.id || data.professional_id === ownerId) {
    return { success: false, error: 'Kendine mesaj gönderemezsin.' };
  }

  if (data.location && data.location.length > 200) {
    return { success: false, error: 'Lokasyon 200 karakterden uzun olamaz.' };
  }
  if (
    data.guest_count !== null &&
    (data.guest_count < 0 || data.guest_count > 100000)
  ) {
    return {
      success: false,
      error: 'Kişi sayısı 0 ile 100.000 arasında olmalı.',
    };
  }

  if (data.event_date) {
    const eventDate = new Date(data.event_date);
    const today = new Date();
    today.setHours(0, 0, 0, 0);
    if (eventDate < today) {
      return { success: false, error: 'Etkinlik tarihi geçmişte olamaz.' };
    }
  }

  const securityCheck = await checkContentSecurity(
    supabase,
    user.id,
    null,
    data.message
  );
  if (securityCheck) {
    return { success: false, error: securityCheck, violation: true };
  }

  const { data: targetProfile } = await supabase
    .from('profiles')
    .select('id, role, is_published')
    .eq('id', data.professional_id)
    .single();

  if (!targetProfile) {
    return { success: false, error: 'Profil bulunamadı.' };
  }
  if (
    targetProfile.role !== 'professional' &&
    targetProfile.role !== 'agency'
  ) {
    return { success: false, error: 'Bu kullanıcıya mesaj gönderilemez.' };
  }
  if (!targetProfile.is_published) {
    return { success: false, error: 'Bu profil yayında değil.' };
  }

  /**
   * Duzeltme 15-E (bulgu 131, karar 1-A): profesyonel "bana gelen talepler
   * ajansim uzerinden" tercihini actiysa talep AJANSA gider: sohbet ajansla
   * acilir, profesyonel "tercih edilen ekip uyesi" olarak yazilir (ad sunucuda
   * uretilir, `briefTercihUygula`). Teklifi ajans verir; musteri ayni kisi
   * icin iki teklif almaz. Mevcut sohbetler etkilenmez.
   */
  let hedefId = data.professional_id;
  let briefGirdisi = data.brief_data;
  if (targetProfile.role === 'professional') {
    const yonlendirme = (
      await teklifYonlendirmeleri(supabase, [data.professional_id])
    ).get(data.professional_id);
    if (
      yonlendirme &&
      yonlendirme.ajansId !== user.id &&
      yonlendirme.ajansId !== ownerId
    ) {
      hedefId = yonlendirme.ajansId;
      briefGirdisi = {
        ...(data.brief_data ?? {}),
        [BRIEF_TERCIH_UYE]: data.professional_id,
      };
    }
  }

  const { data: existing } = await supabase
    .from('conversations')
    .select('id')
    .eq('customer_id', ownerId)
    .eq('professional_id', hedefId)
    .maybeSingle();

  let conversationId: string;
  const isNewConversation = !existing;

  // Tek-kaynak guvence: taksonomi disi `event_type` DB'ye ulasmadan null'a
  // indirilir. FAZ 10b: kaynak `event_types` TABLOSU (FK; liste disi deger
  // 23503 verir). Ayrinti `brief_data`da korunur.
  const turAnahtarlari = await etkinlikTuruAnahtarlari();
  const safeEventType =
    data.event_type && turAnahtarlari.has(data.event_type)
      ? data.event_type
      : null;

  // FAZ 4c/P3: etkinlik bagi — istemciden gelen id RLS ile dogrulanir, gorunmuyorsa NULL.
  const etkinlikId = await gorunenEtkinlikId(supabase, data.event_id);

  /**
   * Duzeltme 11-B3: brief TEK yerde temizlenir ve ekip tercihi burada
   * dogrulanir — `tercih_uye` sohbetin saglayicisinin (ajansin) ACIK ekip
   * listesinde degilse iki anahtar da duser, `tercih_uye_adi` istemci
   * metninden DEGIL sunucudaki profilden (kamu ad kurali) uretilir.
   */
  const temizBrief = await briefTercihUygula(
    supabase,
    hedefId,
    briefVeriTemizle(briefGirdisi)
  );

  // Savunma: `conversations.budget_range` ENUM sutunudur (conversations_budget_range_check).
  // Modal zaten enum anahtari gonderiyor; yine de taksonomi disi bir deger DB'ye
  // ulasmadan null'a indirilir — aksi halde TUM UPDATE 23514 ile sessizce duser.
  const safeBudgetRange = isBudgetRangeKey(data.budget_range)
    ? data.budget_range
    : null;

  if (existing) {
    conversationId = existing.id;
    // Mevcut konuşmaya yeni talep geldi — çubuğu en güncel talebe göre güncelle.
    // Duzeltme 15-F (bulgu 133): onceki talep teklif aldiysa bu gonderim YENI
    // bir istir (asagida sayac artar, "Yeni talep #n" karti yazilir) ve onceki
    // isin tarihini / saatini / yerini / etkinlik bagini devralmaz: bos gelen
    // alan temizlenir. Teklif almamis talepte ayni talebin guncellemesidir;
    // yalniz dolu gelen alan yazilir (bos alan eskisini ezmesin). Kural:
    // app/lib/sohbet-talep-alanlari.ts.
    // Sorgu hata verirse eski davranis (guncelleme) uygulanir.
    const { data: oncekiYanitlandi, error: yanitHatasi } = await supabase.rpc(
      'fn_duz12_talep_yanitlandi',
      { p_sohbet: conversationId }
    );
    if (yanitHatasi) console.error('[mesaj] talep yanit sorgusu', yanitHatasi);
    const updateFields = sohbetTalepAlanlari(
      {
        talepTuru: data.request_type,
        tarih: data.event_date,
        tur: safeEventType,
        yer: data.location,
        kisiSayisi: data.guest_count,
        butce: safeBudgetRange,
        brief: temizBrief,
        baslangic: data.start_time,
        bitis: data.end_time,
        etkinlikId,
      },
      oncekiYanitlandi === true
    );

    const { error: sohbetHatasi } = await supabase
      .from('conversations')
      .update(updateFields)
      .eq('id', conversationId);
    if (sohbetHatasi) {
      // Sessiz dusmesin: akis kesilmez ama hata log'a yazilir.
      console.error('[mesaj] sohbet guncelleme', sohbetHatasi);
    }
  } else {
    const { data: newConv, error: convError } = await supabase
      .from('conversations')
      .insert({
        customer_id: ownerId,
        professional_id: hedefId,
        event_date: data.event_date,
        event_type: safeEventType,
        location: data.location?.trim() || null,
        guest_count: data.guest_count,
        budget_range: safeBudgetRange,
        brief_data: temizBrief,
        request_type: data.request_type ?? 'quote',
        start_time: data.start_time ?? null,
        end_time: data.end_time ?? null,
        event_id: etkinlikId,
      })
      .select('id')
      .single();

    if (convError || !newConv) {
      return {
        success: false,
        error:
          'Konuşma başlatılamadı: ' +
          (convError?.message || 'bilinmeyen hata'),
      };
    }
    conversationId = newConv.id;
  }

  // Rezervasyon talebinde önce bir sistem notu, sonra kullanıcının mesajı
  if (data.request_type === 'booking_request') {
    const dateText = data.event_date
      ? new Date(data.event_date).toLocaleDateString('tr-TR', {
          timeZone: KASHE_SAAT_DILIMI,
          day: 'numeric',
          month: 'long',
          year: 'numeric',
        })
      : 'belirtilmedi';
    const timeText =
      data.start_time
        ? ` · Saat: ${data.start_time.slice(0, 5)}${data.end_time ? `–${data.end_time.slice(0, 5)}` : ''}`
        : '';
    // Guvenlik 05 (bulgu 91): sistem satiri istemciden eklenmez; RPC yalniz
    // musteri tarafinin rezervasyon talebi notunu kabul eder.
    // Duzeltme 12-B: onceki talep teklif aldiysa bu satir yeni talebi acar
    // (sayac RPC'de artar).
    await supabase.rpc('sistem_mesaji_ekle', {
      p_sohbet: conversationId,
      p_tur: 'rezervasyon_talebi',
      p_metin: `📅 Rezervasyon talebi — Tarih: ${dateText}${timeText}${data.location ? ` · Yer: ${data.location}` : ''}`,
    });
  } else if (!isNewConversation) {
    // Duzeltme 12-B (bulgu 114): ayni profesyonele yeni brief. Onceki talep
    // teklif aldiysa "Yeni talep #n" karti yazilir ve sayac artar; sonraki
    // teklif bu talebe baglanir, ilk isin kabulunde reddedilmez. Teklif
    // almamis talepte ayni talebin guncellemesidir (kart yazilmaz).
    const { error: talepHatasi } = await supabase.rpc('sistem_mesaji_ekle', {
      p_sohbet: conversationId,
      p_tur: 'yeni_talep',
    });
    if (talepHatasi) console.error('[mesaj] yeni talep karti', talepHatasi);
  }

  const { error: msgError } = await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: user.id,
    body: data.message.trim(),
  });

  if (msgError) {
    return { success: false, error: 'Mesaj gönderilemedi: ' + msgError.message };
  }

  // E-POSTA: yeni konuşma ise "new_conversation", değilse "new_message"
  if (isNewConversation) {
    try {
      await notifyNewConversation(
        supabase,
        conversationId,
        ownerId,
        hedefId,
        data.message.trim(),
        safeEventType
      );
    } catch (e) {
      console.error('[mail:new-conversation]', e);
    }
  } else {
    try {
      await notifyNewMessage(
        supabase,
        conversationId,
        user.id,
        data.message.trim()
      );
    } catch (e) {
      console.error('[mail:new-message]', e);
    }
  }

  revalidatePath('/mesajlar');
  revalidatePath(`/mesajlar/${conversationId}`);
  return { success: true, conversationId };
}

export async function sendMessage(
  conversationId: string,
  body: string
): Promise<MessagingActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Oturum bulunamadı.' };
  }

  // Suspension kontrolü
  if (await isUserSuspended(user.id)) {
    return { success: false, error: 'Hesabın askıya alındı. İletişim: info@kashe.net' };
  }

  if (!body || body.trim().length === 0) {
    return { success: false, error: 'Mesaj boş olamaz.' };
  }
  if (body.length > 2000) {
    return { success: false, error: 'Mesaj 2000 karakterden uzun olamaz.' };
  }

  const securityCheck = await checkContentSecurity(
    supabase,
    user.id,
    conversationId,
    body
  );
  if (securityCheck) {
    return { success: false, error: securityCheck, violation: true };
  }

  const { data: conv } = await supabase
    .from('conversations')
    .select('customer_id, professional_id')
    .eq('id', conversationId)
    .single();

  let hasAccess =
    !!conv &&
    (conv.customer_id === user.id || conv.professional_id === user.id);

  if (conv && !hasAccess) {
    const { data: assignee } = await supabase
      .from('conversation_assignees')
      .select('id')
      .eq('conversation_id', conversationId)
      .eq('professional_id', user.id)
      .maybeSingle();
    hasAccess = !!assignee;
  }

  // Kurumsal ekip: owner/manager kurum adına mesaj gönderebilir ('member' pasif kalır).
  // FAZ 10a: uyelik `organization_memberships`'ten okunur; kural tek yerde
  // (`business-write.ts` -> `eskiKurumRolu`), burada kopyalanmaz.
  if (conv && !hasAccess && conv.customer_id) {
    hasAccess = await canWriteForBusiness(conv.customer_id);
  }

  if (!conv || !hasAccess) {
    return { success: false, error: 'Bu konuşmaya erişimin yok.' };
  }

  const { error } = await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: user.id,
    body: body.trim(),
  });

  if (error) {
    // Teklifsiz yazisma kapisi: teklif verilmeden acilmis sohbet (TU003).
    if (error.code === TEKLIFSIZ_YAZISMA_KODU) {
      return { success: false, error: TEKLIFSIZ_YAZISMA_METNI };
    }
    return { success: false, error: 'Mesaj gönderilemedi: ' + error.message };
  }

  // E-POSTA: karşı tarafa yeni mesaj bildirimi
  try {
    await notifyNewMessage(supabase, conversationId, user.id, body.trim());
  } catch (e) {
    console.error('[mail:new-message]', e);
  }

  revalidatePath('/mesajlar');
  revalidatePath(`/mesajlar/${conversationId}`);
  return { success: true, conversationId };
}

export async function markConversationRead(
  conversationId: string
): Promise<MessagingActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Oturum bulunamadı.' };
  }

  const nowIso = new Date().toISOString();

  const { error: msgError } = await supabase
    .from('messages')
    .update({ read_at: nowIso })
    .eq('conversation_id', conversationId)
    .neq('sender_id', user.id)
    .is('read_at', null);

  if (msgError) {
    return { success: false, error: msgError.message };
  }

  const { error: notifError } = await supabase
    .from('notifications')
    .update({ read_at: nowIso })
    .eq('user_id', user.id)
    .eq('link', `/mesajlar/${conversationId}`)
    .is('read_at', null);

  if (notifError) {
    console.error('Notification mark-read failed:', notifError);
  }

  revalidatePath('/mesajlar');
  revalidatePath('/bildirimler');
  return { success: true };
}

/**
 * Kurumsal ekip üyesi (owner OLMAYAN) olduğu kurumların konuşma id'leri.
 * Üye bu konuşmalarda PASİF gözlemci — okunmamış sayımına GİRMEZ (markRead yapmaz,
 * yoksa hayalet unread oluşur). Hem badge hem liste bu id'leri hariç tutar.
 */
export async function getTeamConversationIds(): Promise<string[]> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return [];

  // Yalnız PASİF ('member') üyelikler unread sayımından hariç tutulur.
  // owner/manager (canWrite) kurum konuşmalarının unread'i normal sayılır.
  // FAZ 10a: setler `organization_memberships`'ten tureyen tek baglamdan gelir.
  const { teamBusinessIds: tumKurumlar, canWriteSet } = await getTeamContext();
  const teamBusinessIds = tumKurumlar.filter((id) => !canWriteSet.has(id));

  if (teamBusinessIds.length === 0) return [];

  const { data: convs } = await supabase
    .from('conversations')
    .select('id')
    .in('customer_id', teamBusinessIds);

  return (convs ?? []).map((c) => c.id);
}

export async function getUnreadMessageCount(): Promise<number> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return 0;

  // Kurumsal ekip (pasif gözlemci) konuşmalarını sayımdan çıkar
  const teamConvIds = await getTeamConversationIds();

  let query = supabase
    .from('messages')
    .select('id', { count: 'exact', head: true })
    .neq('sender_id', user.id)
    .is('read_at', null);

  if (teamConvIds.length > 0) {
    query = query.not('conversation_id', 'in', `(${teamConvIds.join(',')})`);
  }

  const { count, error } = await query;

  if (error) {
    console.error('getUnreadMessageCount error:', error);
    return 0;
  }

  return count ?? 0;
}

export async function assignConversation(
  conversationId: string,
  professionalId: string
): Promise<MessagingActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Oturum bulunamadı.' };
  }

  // Suspension kontrolü
  if (await isUserSuspended(user.id)) {
    return { success: false, error: 'Hesabın askıya alındı. İletişim: info@kashe.net' };
  }

  const { data: conv } = await supabase
    .from('conversations')
    .select('professional_id')
    .eq('id', conversationId)
    .single();

  if (!conv || conv.professional_id !== user.id) {
    return { success: false, error: 'Bu konuşmayı atama yetkin yok.' };
  }

  // FAZ 10a: "ekibinde mi" sorusu kurulus uyeligiyle yanitlanir. Kurulusun
  // kendi hesabi (`owner_seed`) ekip uyesi sayilmaz — atama ona yapilmaz.
  const orgId = await kurulusumunId(supabase, user.id);
  let ekipUyesi = false;
  if (orgId) {
    const { data: uyelik } = await supabase
      .from('organization_memberships')
      .select('id, legacy_source')
      .eq('organization_id', orgId)
      .eq('user_id', professionalId)
      .eq('status', 'active')
      .maybeSingle();
    const satir = uyelik as { id: string; legacy_source: string | null } | null;
    ekipUyesi = !!satir && satir.legacy_source !== OWNER_SEED;
  }

  if (!ekipUyesi) {
    return { success: false, error: 'Bu profesyonel ekibinde değil.' };
  }

  const { error } = await supabase.from('conversation_assignees').insert({
    conversation_id: conversationId,
    professional_id: professionalId,
    assigned_by: user.id,
  });

  if (error) {
    if (error.code === TEKLIFSIZ_YAZISMA_KODU) {
      return { success: false, error: TEKLIFSIZ_ATAMA_METNI };
    }
    if (error.code !== '23505') {
      return { success: false, error: 'Atama yapılamadı: ' + error.message };
    }
  }

  revalidatePath('/mesajlar');
  revalidatePath(`/mesajlar/${conversationId}`);
  return { success: true, conversationId };
}

export async function unassignConversation(
  conversationId: string,
  professionalId: string
): Promise<MessagingActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Oturum bulunamadı.' };
  }

  // Suspension kontrolü
  if (await isUserSuspended(user.id)) {
    return { success: false, error: 'Hesabın askıya alındı. İletişim: info@kashe.net' };
  }

  const { data: conv } = await supabase
    .from('conversations')
    .select('professional_id')
    .eq('id', conversationId)
    .single();

  if (!conv || conv.professional_id !== user.id) {
    return { success: false, error: 'Bu konuşmayı yönetme yetkin yok.' };
  }

  const { error } = await supabase
    .from('conversation_assignees')
    .delete()
    .eq('conversation_id', conversationId)
    .eq('professional_id', professionalId);

  if (error) {
    return { success: false, error: 'Atama kaldırılamadı: ' + error.message };
  }

  revalidatePath('/mesajlar');
  revalidatePath(`/mesajlar/${conversationId}`);
  return { success: true, conversationId };
}
// =============================================================================
// DOSYA EKİ — private mesaj ekleri
// =============================================================================

/**
 * Dosya ekli mesaj gönderir. Dosya client'ta 'message-attachments' (private)
 * bucket'ına yüklenmiş olmalı; buraya storage path'i gelir.
 * İsteğe bağlı body (açıklama) ile birlikte gönderilebilir.
 */
export async function sendMessageWithAttachment(
  conversationId: string,
  attachment: {
    path: string;
    type: 'image' | 'pdf' | 'doc';
    name: string;
  },
  body: string = ''
): Promise<MessagingActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Oturum bulunamadı.' };
  }

  if (await isUserSuspended(user.id)) {
    return { success: false, error: 'Hesabın askıya alındı. İletişim: info@kashe.net' };
  }

  // Path güvenliği: dosya gerçekten bu kullanıcının klasöründe mi?
  if (!attachment.path.startsWith(`${user.id}/`)) {
    return { success: false, error: 'Geçersiz dosya yolu.' };
  }

  // Açıklama metni varsa güvenlik kontrolü (telefon/IBAN/email)
  const trimmedBody = body.trim();
  if (trimmedBody.length > 0) {
    if (trimmedBody.length > 2000) {
      return { success: false, error: 'Açıklama 2000 karakterden uzun olamaz.' };
    }
    const securityCheck = await checkContentSecurity(
      supabase,
      user.id,
      conversationId,
      trimmedBody
    );
    if (securityCheck) {
      return { success: false, error: securityCheck, violation: true };
    }
  }

  // Konuşma erişim kontrolü (sendMessage ile aynı mantık)
  const { data: conv } = await supabase
    .from('conversations')
    .select('customer_id, professional_id')
    .eq('id', conversationId)
    .single();

  let hasAccess =
    !!conv &&
    (conv.customer_id === user.id || conv.professional_id === user.id);

  if (conv && !hasAccess) {
    const { data: assignee } = await supabase
      .from('conversation_assignees')
      .select('id')
      .eq('conversation_id', conversationId)
      .eq('professional_id', user.id)
      .maybeSingle();
    hasAccess = !!assignee;
  }

  // Guvenlik 05 (bulgu 106): kurum adina yazabilen uye (sendMessage ile ayni
  // kural) dosya da gonderebilir.
  if (conv && !hasAccess && conv.customer_id) {
    hasAccess = await canWriteForBusiness(conv.customer_id);
  }

  if (!conv || !hasAccess) {
    // Erişim yoksa yüklenen dosyayı temizle (best effort)
    await supabase.storage.from('message-attachments').remove([attachment.path]);
    return { success: false, error: 'Bu konuşmaya erişimin yok.' };
  }

  const { error } = await supabase.from('messages').insert({
    conversation_id: conversationId,
    sender_id: user.id,
    body: trimmedBody || 'Dosya gönderildi',
    message_type: 'file',
    attachment_path: attachment.path,
    attachment_type: attachment.type,
    attachment_name: attachment.name,
  });

  if (error) {
    await supabase.storage.from('message-attachments').remove([attachment.path]);
    if (error.code === TEKLIFSIZ_YAZISMA_KODU) {
      return { success: false, error: TEKLIFSIZ_YAZISMA_METNI };
    }
    return { success: false, error: 'Dosya gönderilemedi: ' + error.message };
  }

  try {
    await notifyNewMessage(
      supabase,
      conversationId,
      user.id,
      trimmedBody || '📎 Dosya'
    );
  } catch (e) {
    console.error('[mail:new-message]', e);
  }

  revalidatePath('/mesajlar');
  revalidatePath(`/mesajlar/${conversationId}`);
  return { success: true, conversationId };
}

/**
 * Bir mesaj ekinin signed URL'ini üretir (kısa ömürlü, imzalı).
 * Mesaji gorebilen (taraf, atanan uye, kurum uyesi) erisebilir; erisim RLS ile dogrulanir.
 */
export async function getAttachmentUrl(
  conversationId: string,
  attachmentPath: string
): Promise<{ url: string } | { error: string }> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return { error: 'Oturum bulunamadı.' };

  // Guvenlik 05 (bulgu 106): ek, mesaj satirini okuyabilen herkese acilir
  // (RLS: taraf, atanan uye, kurum uyesi; dosya kurali ayni). Ekin bu
  // konusmaya ait oldugu ayni sorguda dogrulanir.
  const { data: msg } = await supabase
    .from('messages')
    .select('id')
    .eq('conversation_id', conversationId)
    .eq('attachment_path', attachmentPath)
    .maybeSingle();

  if (!msg) {
    return { error: 'Bu eke erişimin yok.' };
  }

  // Signed URL — 1 saat geçerli
  const { data, error } = await supabase.storage
    .from('message-attachments')
    .createSignedUrl(attachmentPath, 3600);

  if (error || !data) {
    return { error: 'Bağlantı oluşturulamadı.' };
  }

  return { url: data.signedUrl };
}