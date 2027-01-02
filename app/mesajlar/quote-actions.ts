'use server';

import { revalidatePath } from 'next/cache';
import { createClient } from '@/app/lib/supabase-server';
import { canWriteForBusiness } from '@/app/lib/business-write';
import { istanbulGunu } from '@/app/lib/tarih';
import {
  QUOTE_EXPIRY_OPTIONS,
  TEKLIF_SOZLESME_TURU,
  TEKLIF_SOZLESME_UST_SINIR,
  formatQuoteAmount,
  type QuoteExpiryKey,
  type TeklifSozlesmesi,
} from './quotes-data';
import {
  sendNotificationEmail,
  getUserEmail,
} from '@/app/lib/email/send-email';
import {
  newQuoteEmail,
  quoteAcceptedEmail,
  quoteAcceptedCustomerEmail,
} from '@/app/lib/email/templates';
import { sendPushToUser } from '@/app/lib/push-server';
import { bildirimAdi } from '@/app/lib/kamu-adi';
import { formatQuoteAmount as fmtPush } from './quotes-data';
import {
  BAKIYE_YETERSIZ_KODU,
  BAKIYE_YETERSIZ_METNI,
  KONTENJAN_DOLU_KODU,
} from '@/app/lib/teklif-ucreti';

type CreateQuoteInput = {
  conversationId: string;
  totalAmount: number;
  servicesDescription: string;
  cancellationPolicy: string | null;
  expiryKey: QuoteExpiryKey;
  /**
   * Duzeltme 12-A (bulgu 115): teklifin tarihi / saati / yeri. Form sohbetteki
   * musteri secimiyle dolu gelir; bos birakilirsa rezervasyon sohbetinkini alir.
   */
  eventDate?: string | null;
  startTime?: string | null;
  endTime?: string | null;
  location?: string | null;
  /**
   * Duzeltme 32-C: istege bagli sozlesme dosyasi. Istemci dosyayi kendi
   * klasorune yukler ve yolu verir; yol, tur ve boyut burada dogrulanir.
   */
  sozlesme?: TeklifSozlesmesi | null;
};

/** `uyari`: islem basarili ama kullaniciya soylenecek bir eksik var. */
type ActionResult =
  | { success: true; uyari?: string }
  | { success: false; error: string };

type SunucuIstemcisi = Awaited<ReturnType<typeof createClient>>;

const SOZLESME_KOVASI = 'message-attachments';
/** `<kullanici>/<sohbet>/<dosya>.pdf` — istemcinin urettigi bicim. */
const SOZLESME_YOLU =
  /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[A-Za-z0-9._-]{1,80}\.pdf$/;

/**
 * Dosyanin ilk baytlari PDF imzasi mi ("%PDF-")? Tur beyanina guvenilmez.
 *
 * Govde `arrayBuffer` ile okunur (aralik istegi: 8 bayt). Akis okuyucusuyla
 * okuyup `cancel()` BEKLEMEK sunucu eyleminde hic donmuyordu: Next.js yaniti
 * kopyaliyor ve kopyanin iptali, digeri de iptal edilene kadar cozulmuyor;
 * teklif gonderimi "Gonderiliyor..."da asili kaliyordu (onizlemede goruldu,
 * ayri ortamda yeniden uretildi). `signal` sure siniri koyar.
 */
async function pdfImzasiVar(adres: string): Promise<boolean> {
  try {
    const yanit = await fetch(adres, {
      headers: { Range: 'bytes=0-7' },
      cache: 'no-store',
      signal: AbortSignal.timeout(8000),
    });
    if (!yanit.ok) return false;
    const baytlar = new Uint8Array(await yanit.arrayBuffer());
    if (baytlar.length < 5) return false;
    return String.fromCharCode(...baytlar.slice(0, 5)) === '%PDF-';
  } catch {
    return false;
  }
}

/**
 * Sozlesme dosyasini DEPODAKI kayittan dogrular: yol kullanicinin bu sohbet
 * klasorunde, tur PDF, boyut sinirin altinda ve icerik gercekten PDF. Uygun
 * degilse dosya silinir (yol guvenilir degilse silinmez).
 */
async function sozlesmeyiDogrula(
  supabase: SunucuIstemcisi,
  kullaniciId: string,
  sohbetId: string,
  girdi: TeklifSozlesmesi
): Promise<{ sozlesme: TeklifSozlesmesi } | { hata: string }> {
  const yol = (girdi.path ?? '').trim();
  const klasor = `${kullaniciId}/${sohbetId}`;
  if (!SOZLESME_YOLU.test(yol) || !yol.startsWith(`${klasor}/`)) {
    return { hata: 'Sözleşme dosyası geçersiz.' };
  }
  const depo = supabase.storage.from(SOZLESME_KOVASI);
  const sil = async () => {
    await depo.remove([yol]);
  };

  const dosyaAdi = yol.slice(klasor.length + 1);
  const { data: liste, error } = await depo.list(klasor, {
    limit: 5,
    search: dosyaAdi,
  });
  const kayit = (liste ?? []).find((d) => d.name === dosyaAdi);
  if (error || !kayit) {
    return { hata: 'Sözleşme dosyası bulunamadı, tekrar yükle.' };
  }
  const ustVeri = (kayit.metadata ?? {}) as { size?: number; mimetype?: string };
  if (ustVeri.mimetype !== TEKLIF_SOZLESME_TURU) {
    await sil();
    return { hata: 'Sözleşme dosyası PDF olmalı.' };
  }
  if (
    typeof ustVeri.size !== 'number' ||
    ustVeri.size <= 0 ||
    ustVeri.size > TEKLIF_SOZLESME_UST_SINIR
  ) {
    await sil();
    return { hata: "Sözleşme dosyası 10 MB'dan büyük olamaz." };
  }
  const { data: imzali } = await depo.createSignedUrl(yol, 60);
  if (!imzali?.signedUrl || !(await pdfImzasiVar(imzali.signedUrl))) {
    await sil();
    return { hata: 'Sözleşme dosyası geçerli bir PDF değil.' };
  }

  const ad =
    (girdi.name ?? '')
      .replace(/[\\/]/g, ' ')
      .replace(/\s+/g, ' ')
      .trim()
      .slice(0, 120) || 'Sozlesme.pdf';
  return { sozlesme: { path: yol, name: ad } };
}

/**
 * Profesyonel yeni teklif gönderir + messages tablosuna 'quote' tipinde
 * referans mesaj ekler. Müşteriye e-posta gönderilir.
 */
export async function createQuote(
  input: CreateQuoteInput
): Promise<ActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { success: false, error: 'Giriş yapmalısın' };
  }

  if (input.totalAmount < 0) {
    return { success: false, error: 'Fiyat negatif olamaz' };
  }
  if (input.totalAmount > 10_000_000) {
    return { success: false, error: 'Fiyat çok yüksek' };
  }
  if (input.servicesDescription.trim().length < 10) {
    return {
      success: false,
      error: 'Hizmet açıklaması en az 10 karakter olmalı',
    };
  }
  if (input.servicesDescription.length > 2000) {
    return {
      success: false,
      error: 'Hizmet açıklaması en fazla 2000 karakter',
    };
  }
  if (input.cancellationPolicy && input.cancellationPolicy.length > 1000) {
    return {
      success: false,
      error: 'İptal politikası en fazla 1000 karakter',
    };
  }

  const expiryOption = QUOTE_EXPIRY_OPTIONS.find(
    (o) => o.key === input.expiryKey
  );
  if (!expiryOption) {
    return { success: false, error: 'Geçersiz süre seçimi' };
  }

  // Duzeltme 12-A: tarih / saat / yer (veritabani da gecmis tarihi reddeder)
  const eventDate = input.eventDate?.trim() || null;
  if (eventDate) {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(eventDate)) {
      return { success: false, error: 'Geçersiz tarih' };
    }
    if (eventDate < istanbulGunu()) {
      return { success: false, error: 'Teklif tarihi geçmişte olamaz' };
    }
  }
  const saatGecerli = (v: string | null) => !v || /^\d{2}:\d{2}(:\d{2})?$/.test(v);
  const startTime = input.startTime?.trim() || null;
  const endTime = input.endTime?.trim() || null;
  if (!saatGecerli(startTime) || !saatGecerli(endTime)) {
    return { success: false, error: 'Geçersiz saat' };
  }
  if (endTime && !startTime) {
    return { success: false, error: 'Bitiş saati için başlangıç saati de gir' };
  }
  const location = input.location?.trim() || null;
  if (location && location.length > 200) {
    return { success: false, error: 'Yer en fazla 200 karakter' };
  }

  const { data: conv } = await supabase
    .from('conversations')
    .select('professional_id, customer_id')
    .eq('id', input.conversationId)
    .single();

  if (!conv) {
    return { success: false, error: 'Konuşma bulunamadı' };
  }

  const isOwner = conv.professional_id === user.id;

  let isAssignedPro = false;
  if (!isOwner) {
    const { data: assignee } = await supabase
      .from('conversation_assignees')
      .select('id')
      .eq('conversation_id', input.conversationId)
      .eq('professional_id', user.id)
      .maybeSingle();
    isAssignedPro = !!assignee;
  }

  if (!isOwner && !isAssignedPro) {
    return {
      success: false,
      error: 'Sadece profesyonel teklif gönderebilir',
    };
  }

  // Duzeltme 32-C: sozlesme eki (istege bagli); teklif yazilmadan ONCE dogrulanir.
  let sozlesme: TeklifSozlesmesi | null = null;
  if (input.sozlesme) {
    const dogrulama = await sozlesmeyiDogrula(
      supabase,
      user.id,
      input.conversationId,
      input.sozlesme
    );
    if ('hata' in dogrulama) return { success: false, error: dogrulama.hata };
    sozlesme = dogrulama.sozlesme;
  }

  const quoteSenderId = conv.professional_id;

  const expiresAt = new Date(
    Date.now() + expiryOption.hours * 60 * 60 * 1000
  ).toISOString();

  const { data: quote, error: quoteError } = await supabase
    .from('quotes')
    .insert({
      conversation_id: input.conversationId,
      sender_id: quoteSenderId,
      total_amount: input.totalAmount,
      services_description: input.servicesDescription.trim(),
      cancellation_policy: input.cancellationPolicy?.trim() || null,
      expires_at: expiresAt,
      status: 'pending',
      event_date: eventDate,
      start_time: startTime,
      end_time: endTime,
      location,
    })
    .select('id, total_amount, currency')
    .single();

  if (quoteError || !quote) {
    console.log('QUOTE INSERT ERROR FULL:', JSON.stringify(quoteError, null, 2));
    if (sozlesme) {
      await supabase.storage.from(SOZLESME_KOVASI).remove([sozlesme.path]);
    }
    // Teklif ucreti Asama A: sohbetteki teklif musterinin acik talebine
    // baglandiysa ve o talebin kontenjani dolduysa veritabani reddeder.
    if (quoteError?.code === KONTENJAN_DOLU_KODU) {
      return {
        success: false,
        error:
          'Bu müşterinin teklif talebinin kontenjanı doldu; yeni teklif kabul edilmiyor.',
      };
    }
    // Asama B (tahsilat acikken): ucret bakiyeden ayrilamadi.
    if (quoteError?.code === BAKIYE_YETERSIZ_KODU) {
      return { success: false, error: BAKIYE_YETERSIZ_METNI };
    }
    return {
      success: false,
      error: 'Teklif oluşturulamadı: ' + (quoteError?.message ?? 'bilinmeyen'),
    };
  }

  // Teklifin sohbetteki satiri. Sozlesme eki BU satirda tasinir (32-C): depo
  // kurali "ekin yolunu tasiyan mesaji gorebilen okur" oldugu icin teklifi
  // goren herkes dosyayi acabilir; ayri tablo ya da kural gerekmez.
  const teklifMesaji: Record<string, unknown> = {
    conversation_id: input.conversationId,
    sender_id: user.id,
    body: 'Teklif gönderildi',
    message_type: 'quote',
    quote_id: quote.id,
  };
  const ekliMesaj: Record<string, unknown> = sozlesme
    ? {
        ...teklifMesaji,
        attachment_path: sozlesme.path,
        attachment_type: 'pdf',
        attachment_name: sozlesme.name,
      }
    : teklifMesaji;
  let uyari: string | undefined;
  let { error: msgError } = await supabase.from('messages').insert(ekliMesaj);

  if (msgError && sozlesme) {
    // Ekli satir yazilamadiysa teklif sohbette gorunmez kalmasin: eksiz denenir.
    console.error('Quote message insert failed (sozlesme ile):', msgError);
    ({ error: msgError } = await supabase.from('messages').insert(teklifMesaji));
    await supabase.storage.from(SOZLESME_KOVASI).remove([sozlesme.path]);
    if (!msgError) {
      uyari =
        'Teklif gönderildi ama sözleşme dosyası eklenemedi. Dosyayı sohbetten ayrıca gönderebilirsin.';
    }
  }

  if (msgError) {
    console.error('Quote message insert failed:', msgError);
  }

  // E-POSTA: müşteriye yeni teklif bildirimi
  try {
    await notifyNewQuote(
      supabase,
      input.conversationId,
      conv.customer_id,
      conv.professional_id
    );
  } catch (e) {
    console.error('[mail:new-quote]', e);
  }

  revalidatePath(`/mesajlar/${input.conversationId}`);
  return uyari ? { success: true, uyari } : { success: true };
}

/**
 * Müşteri teklifi onaylar — trigger booking oluşturur + sistem mesajı atılır.
 * Profesyonele e-posta gönderilir.
 */
export async function acceptQuote(quoteId: string): Promise<ActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  const { data: quote } = await supabase
    .from('quotes')
    .select('id, conversation_id, sender_id, status, expires_at, total_amount, currency, request_no')
    .eq('id', quoteId)
    .single();

  if (!quote) return { success: false, error: 'Teklif bulunamadı' };
  if (quote.status !== 'pending') {
    return { success: false, error: 'Bu teklif artık onaylanamaz' };
  }
  if (new Date(quote.expires_at) < new Date()) {
    return { success: false, error: 'Teklif süresi dolmuş' };
  }

  const { data: conv } = await supabase
    .from('conversations')
    .select('customer_id, professional_id')
    .eq('id', quote.conversation_id)
    .single();

  if (!conv) {
    return { success: false, error: 'Bu teklifi onaylama yetkisi yok' };
  }
  // Müşteri (kurum) kendisi VEYA kurum adına manager+ üye kabul edebilir.
  // NOT: iyzico gercek odeme baglaninca bu esik owner'a cekilecek mi? Fahri ile karar.
  if (
    conv.customer_id !== user.id &&
    !(await canWriteForBusiness(conv.customer_id))
  ) {
    return { success: false, error: 'Bu teklifi onaylama yetkisi yok' };
  }

  const { error } = await supabase
    .from('quotes')
    .update({ status: 'accepted' })
    .eq('id', quoteId);

  if (error) {
    return { success: false, error: 'Onaylama başarısız: ' + error.message };
  }

  // Ayni TALEBIN diger bekleyen tekliflerini reddet (cift rezervasyonu onle).
  // Duzeltme 12-B (bulgu 114): ayni profesyonelle ikinci isin teklifi
  // (baska talep numarasi) bu kabulden etkilenmez.
  await supabase
    .from('quotes')
    .update({ status: 'declined' })
    .eq('conversation_id', quote.conversation_id)
    .eq('request_no', quote.request_no ?? 1)
    .neq('id', quoteId)
    .eq('status', 'pending');

  // E-POSTA: profesyonele "teklifin onaylandı" bildirimi
  try {
    await notifyQuoteAccepted(
      supabase,
      quote.conversation_id,
      conv.customer_id,
      conv.professional_id,
      quote.total_amount,
      quote.currency ?? 'TRY'
    );
  } catch (e) {
    console.error('[mail:quote-accepted]', e);
  }

  // Duzeltme 12-E (bulgu 119): musteriye de rezervasyon ozeti. Uygulama ici
  // bildirimi veritabani yazar (fn_duz12_kabul_bildirimi); e-posta onaylayan
  // kisinin kendi adresine gider.
  try {
    await notifyQuoteAcceptedCustomer(
      supabase,
      quote.id,
      quote.conversation_id,
      user.id,
      user.email ?? null,
      conv.professional_id,
      quote.total_amount,
      quote.currency ?? 'TRY'
    );
  } catch (e) {
    console.error('[mail:quote-accepted-customer]', e);
  }

  revalidatePath(`/mesajlar/${quote.conversation_id}`);
  revalidatePath('/rezervasyonlarim');
  revalidatePath('/tekliflerim');
  revalidatePath('/teklif-taleplerim');
  revalidatePath('/etkinliklerim');
  revalidatePath('/islerim');
  return { success: true };
}

export async function declineQuote(quoteId: string): Promise<ActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  const { data: quote } = await supabase
    .from('quotes')
    .select('id, conversation_id, status')
    .eq('id', quoteId)
    .single();

  if (!quote) return { success: false, error: 'Teklif bulunamadı' };
  if (quote.status !== 'pending') {
    return { success: false, error: 'Bu teklif artık reddedilemez' };
  }

  const { data: conv } = await supabase
    .from('conversations')
    .select('customer_id')
    .eq('id', quote.conversation_id)
    .single();

  if (!conv) {
    return { success: false, error: 'Bu teklifi reddetme yetkisi yok' };
  }
  // Müşteri (kurum) kendisi VEYA kurum adına manager+ üye reddedebilir.
  if (
    conv.customer_id !== user.id &&
    !(await canWriteForBusiness(conv.customer_id))
  ) {
    return { success: false, error: 'Bu teklifi reddetme yetkisi yok' };
  }

  const { error } = await supabase
    .from('quotes')
    .update({ status: 'declined' })
    .eq('id', quoteId);

  if (error) {
    return { success: false, error: 'Reddetme başarısız: ' + error.message };
  }

  revalidatePath(`/mesajlar/${quote.conversation_id}`);
  return { success: true };
}

export async function withdrawQuote(quoteId: string): Promise<ActionResult> {
  const supabase = await createClient();

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) return { success: false, error: 'Giriş yapmalısın' };

  const { data: quote } = await supabase
    .from('quotes')
    .select('id, conversation_id, sender_id, status')
    .eq('id', quoteId)
    .single();

  if (!quote) return { success: false, error: 'Teklif bulunamadı' };
  if (quote.sender_id !== user.id) {
    return { success: false, error: 'Bu teklif senin değil' };
  }
  if (quote.status !== 'pending') {
    return {
      success: false,
      error: 'Sadece bekleyen teklif geri çekilebilir',
    };
  }

  const { error } = await supabase
    .from('quotes')
    .update({ status: 'withdrawn' })
    .eq('id', quoteId);

  if (error) {
    return {
      success: false,
      error: 'Geri çekme başarısız: ' + error.message,
    };
  }

  revalidatePath(`/mesajlar/${quote.conversation_id}`);
  return { success: true };
}

// ----- E-POSTA HELPER'LARI -----

async function notifyNewQuote(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  conversationId: string,
  customerId: string,
  professionalId: string
): Promise<void> {
  try {
    const [{ data: customerProfile }, { data: proProfile }, toEmail] =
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
        getUserEmail(supabase, customerId),
      ]);

    if (!toEmail) return;

    // Duzeltme 44: bildirim metninde kisi adi "Ad S.", kurulusta unvan.
    const senderName = bildirimAdi(proProfile, 'Bir profesyonel');

    const recipientName =
      customerProfile?.role === 'business' && customerProfile?.company_name
        ? customerProfile.company_name
        : customerProfile?.full_name || '';

    // Teklif ucreti: tutar e-postada ve anlik bildirimde YAZMAZ. Musteri
    // tutari uygulamada gorur; gorulme kaydi ucretin dayanagidir (belge 59).
    const template = newQuoteEmail({
      recipientName,
      senderName,
      conversationId,
    });

    await sendNotificationEmail({
      supabase,
      toUserId: customerId,
      toEmail,
      subject: template.subject,
      html: template.html,
      text: template.text,
      conversationId,
      eventType: 'new_quote',
    });

    // Web push — müşteriye anlık teklif bildirimi
    await sendPushToUser(customerId, {
      title: `${senderName} sana teklif gönderdi`,
      body: 'Yeni bir teklif aldın. Tutarı görmek için aç.',
      url: `/mesajlar/${conversationId}`,
      tag: `quote-${conversationId}`,
    });
  } catch (err) {
    console.error('[email] notifyNewQuote error:', err);
  }
}

async function notifyQuoteAccepted(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  conversationId: string,
  customerId: string,
  professionalId: string,
  totalAmount: number,
  currency: string
): Promise<void> {
  try {
    const [{ data: customerProfile }, { data: proProfile }, toEmail] =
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
    const customerName = bildirimAdi(customerProfile, 'Müşteri');

    const recipientName =
      proProfile?.role === 'business' && proProfile?.company_name
        ? proProfile.company_name
        : proProfile?.full_name || '';

    const formattedAmount = formatQuoteAmount(totalAmount, currency);

    const template = quoteAcceptedEmail({
      recipientName,
      customerName,
      amount: formattedAmount,
      conversationId,
    });

    await sendNotificationEmail({
      supabase,
      toUserId: professionalId,
      toEmail,
      subject: template.subject,
      html: template.html,
      text: template.text,
      conversationId,
      eventType: 'quote_accepted',
    });

    // Web push — profesyonele anlık "teklifin kabul edildi" bildirimi
    await sendPushToUser(professionalId, {
      title: `${customerName} teklifini kabul etti! 🎉`,
      body: `${formattedAmount} tutarındaki teklifin onaylandı.`,
      url: `/mesajlar/${conversationId}`,
      tag: `quote-accepted-${conversationId}`,
    });
  } catch (err) {
    console.error('[email] notifyQuoteAccepted error:', err);
  }
}

async function notifyQuoteAcceptedCustomer(
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  supabase: any,
  quoteId: string,
  conversationId: string,
  accepterId: string,
  accepterEmail: string | null,
  professionalId: string,
  totalAmount: number,
  currency: string
): Promise<void> {
  if (!accepterEmail) return;
  try {
    const [{ data: accepterProfile }, { data: proProfile }, { data: booking }] =
      await Promise.all([
        supabase
          .from('profiles')
          .select('full_name')
          .eq('id', accepterId)
          .single(),
        supabase
          .from('profiles')
          .select('full_name, company_name, role')
          .eq('id', professionalId)
          .single(),
        supabase
          .from('bookings')
          .select('id, event_date')
          .eq('quote_id', quoteId)
          .order('created_at', { ascending: false })
          .limit(1)
          .maybeSingle(),
      ]);

    // Kabulden sonra rezervasyon onayli: tam ad (kamu ad kurali, Duzeltme 05-E)
    const proName =
      (proProfile?.role === 'agency' || proProfile?.role === 'business') &&
      proProfile?.company_name
        ? proProfile.company_name
        : proProfile?.full_name || 'Profesyonel';

    const template = quoteAcceptedCustomerEmail({
      recipientName: accepterProfile?.full_name || '',
      proName,
      amount: formatQuoteAmount(totalAmount, currency),
      bookingId: booking?.id ?? null,
      conversationId,
      eventDate: booking?.event_date ?? null,
    });

    await sendNotificationEmail({
      supabase,
      toUserId: accepterId,
      toEmail: accepterEmail,
      subject: template.subject,
      html: template.html,
      text: template.text,
      conversationId,
      eventType: 'booking_confirmed',
      islemOnayi: true,
    });
  } catch (err) {
    console.error('[email] notifyQuoteAcceptedCustomer error:', err);
  }
}
