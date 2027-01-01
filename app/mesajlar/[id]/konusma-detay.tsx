'use client';
import { useEtkinlikTuruEtiketi } from '@/app/components/etkinlik-turleri-provider';

import { KASHE_SAAT_DILIMI, istanbulGunu } from '@/app/lib/tarih';
import { useState, useRef, useEffect, useMemo, useTransition } from 'react';
import { useRouter } from 'next/navigation';
import Link from 'next/link';
import {
  sendMessage,
  sendMessageWithAttachment,
  getAttachmentUrl,
  markConversationRead,
  assignConversation,
  unassignConversation,
} from '../actions';
import { getBudgetRangeLabel } from '../data';
import type { Quote } from '../quotes-data';
import { QuoteModal, type TeklifVarsayilanlari } from './quote-modal';
import type { Il } from '@/app/components/ui/il-secici';
import {
  QuoteCard,
  SystemMessage,
  TeklifDosyasiKarti,
} from './quote-message';
import { TEKLIF_DURUM_ETIKETLERI } from '@/app/ajans/teklifler/teklif-data';
import { createClient } from '@/app/lib/supabase-browser';
import { MediaLightbox } from '@/app/components/media-lightbox';
import { SikayetButton } from '@/app/sikayet/sikayet-button';
import type { Message } from '@/app/lib/types';
import type { BriefSatiri } from '@/app/lib/brief-ozet';
import {
  validateMessageContent,
  formatViolationMessage,
} from '@/app/lib/message-validation';
import {
  getChatTemplates,
  type TemplateRole,
} from '@/app/lib/message-templates';

type OtherUser = {
  id: string;
  full_name: string | null;
  avatar_url: string | null;
  company_name: string | null;
  role: string;
};

type Props = {
  conversationId: string;
  currentUserId: string;
  isProfessional: boolean;
  isAssignedPro: boolean;
  isOwnerAgency: boolean;
  /** Kurumsal ekip üyesi görünümü (kurum adına) */
  isTeam: boolean;
  /** owner/manager üye → kurum adına yazma yetkisi; pasiflik kalkar (member için false) */
  canWrite: boolean;
  teamBusinessName: string | null;
  assignedIds: string[];
  teamMembers: { id: string; full_name: string | null }[];
  senderNames: Record<string, { name: string; agencyTag: string | null }>;
  other: OtherUser;
  categorySlug: string | null;
  viewerRole: TemplateRole;
  eventDate: string | null;
  eventType: string | null;
  location: string | null;
  guestCount: number | null;
  budgetRange: string | null;
  /**
   * A2: kategoriye ozel brief alanlari — sunucuda hazirlanir
   * (`app/lib/brief-ozet.ts`); burada yalniz cizilir.
   */
  briefAlanlari: BriefSatiri[];
  initialMessages: Message[];
  initialQuotes: Record<string, Quote>;
  /** quote.id → booking.id (kabul edilmiş teklif kartından rezervasyona köprü) */
  bookingIdByQuoteId: Record<string, string>;
  /**
   * Duzeltme 01 (#28): tamamlanan isten sonra "Yorum birak" cagrisi.
   * Sunucu karar verir (musteri tarafi + yorum var mi); `null` ise cizilmez.
   */
  yorumCagrisi: { href: string; etiket: string } | null;
  /** Tamamlanma zamani — cagri bu zamandan SONRAKI ilk sistem mesajina asilir. */
  tamamlanmaZamani: string | null;
  /** Duzeltme 12-A: teklif formu sohbetteki musteri secimiyle dolu acilir. */
  teklifVarsayilanlari: TeklifVarsayilanlari;
  /** Duzeltme 12-B: sohbetteki talep sayisi (1'den buyukse kartta "Talep #n"). */
  talepSayisi: number;
  /** Duzeltme 18-B: teklif formundaki konum secicisi icin 81 il (yalniz teklif veren tarafta dolu). */
  iller?: Il[];
  /**
   * Duzeltme 23-A: isin durumu (sunucuda hesaplanir, `app/lib/sohbet-durumu.ts`).
   * Genis ekranda sag sutundaki kart gosterir; burada yalniz DAR ekranda
   * sohbetin ustunde tek satirlik serit cizilir.
   */
  durumOzeti?: {
    baslik: string;
    tamam: boolean;
    vurgu: boolean;
    rezervasyonId: string | null;
  } | null;
  /**
   * Duzeltme 30-A: "Bu talebi Kashe AI'da planla" adresi. Sunucu karar verir
   * (talebi alan ajans + `events.manage`); `null` ise satir cizilmez.
   */
  planlaYolu?: string | null;
  /**
   * Duzeltme 32-D: bu talepten kurulan etkinlik ve teklif dosyasi (yalniz
   * talebi alan ajans hesabinda; yoksa `null` ve satir cizilmez).
   */
  talepIsi?: {
    etkinlik: { id: string; baslik: string | null } | null;
    teklif: { id: string; durum: string } | null;
  } | null;
};

type BekleyenDosya = {
  file: File;
  kind: 'image' | 'pdf' | 'doc';
  /** Gorselde tarayici ici onizleme adresi (blob:), digerlerinde null. */
  onizleme: string | null;
};

function dosyaBoyutu(bayt: number): string {
  if (bayt < 1024 * 1024) return `${Math.max(1, Math.round(bayt / 1024))} KB`;
  return `${(bayt / 1024 / 1024).toFixed(1).replace('.', ',')} MB`;
}

const MAX_ATTACHMENT_SIZE = 20 * 1024 * 1024; // 20 MB
const ATTACHMENT_IMAGE_TYPES = ['image/jpeg', 'image/png', 'image/webp'];
const ATTACHMENT_DOC_TYPES = [
  'application/pdf',
  'application/msword',
  'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
];

function attachmentKind(mime: string): 'image' | 'pdf' | 'doc' | null {
  if (ATTACHMENT_IMAGE_TYPES.includes(mime)) return 'image';
  if (mime === 'application/pdf') return 'pdf';
  if (ATTACHMENT_DOC_TYPES.includes(mime)) return 'doc';
  return null;
}

const TONES = [
  { bg: 'rgba(109,79,176,0.12)', fg: '#6D4FB0' }, // mor
  { bg: 'rgba(45,111,184,0.12)', fg: '#2D6FB8' }, // mavi
  { bg: 'rgba(181,133,31,0.12)', fg: '#B5851F' }, // altın
  { bg: 'rgba(250,11,150,0.12)', fg: '#FA0B96' }, // brand-accent
  { bg: 'rgba(31,138,95,0.12)', fg: '#1F8A5F' },  // yeşil
];

function pickTone(id: string) {
  let h = 0;
  for (let i = 0; i < id.length; i++) h = (h * 31 + id.charCodeAt(i)) & 0xffff;
  return TONES[h % TONES.length];
}

function formatMessageTime(isoDate: string): string {
  return new Date(isoDate).toLocaleTimeString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    hour: '2-digit',
    minute: '2-digit',
  });
}

// Bulgu 111: gun anahtari Istanbul gununden uretilir. Sunucu (UTC) ve tarayici
// (Istanbul) ayni gunu bulmali; yoksa 00:00-03:00 arasi mesajlarda "Bugun / Dun"
// ve gun ayiraclari farkli cizilir (hidrasyon uyusmazligi).
function formatDayLabel(isoDate: string): string {
  const date = new Date(isoDate);
  const gun = istanbulGunu(date);
  const bugun = istanbulGunu();
  const dun = istanbulGunu(new Date(Date.now() - 24 * 60 * 60 * 1000));

  if (gun === bugun) return 'Bugün';
  if (gun === dun) return 'Dün';

  if (gun.slice(0, 4) === bugun.slice(0, 4)) {
    return date.toLocaleDateString('tr-TR', {
      timeZone: KASHE_SAAT_DILIMI,
      day: 'numeric',
      month: 'long',
    });
  }
  return date.toLocaleDateString('tr-TR', {
    timeZone: KASHE_SAAT_DILIMI,
    day: 'numeric',
    month: 'long',
    year: 'numeric',
  });
}

function getDateKey(isoDate: string): string {
  return istanbulGunu(new Date(isoDate));
}

export function KonusmaDetay({
  conversationId,
  currentUserId,
  isProfessional,
  isAssignedPro,
  isOwnerAgency,
  isTeam,
  canWrite,
  teamBusinessName,
  assignedIds,
  teamMembers,
  senderNames,
  other,
  categorySlug,
  viewerRole,
  eventDate,
  eventType,
  location,
  guestCount,
  budgetRange,
  briefAlanlari,
  initialMessages,
  initialQuotes,
  bookingIdByQuoteId,
  yorumCagrisi,
  tamamlanmaZamani,
  teklifVarsayilanlari,
  talepSayisi,
  iller = [],
  durumOzeti = null,
  planlaYolu = null,
  talepIsi = null,
}: Props) {
  // FAZ 10b: etkinlik turu etiketi `event_types` tablosundan (saglayici).
  const turEtiketi = useEtkinlikTuruEtiketi();
  const router = useRouter();
  const [isPending, startTransition] = useTransition();
  const [body, setBody] = useState('');
  const [error, setError] = useState<string | null>(null);
  const [uploadingFile, setUploadingFile] = useState(false);
  // Duzeltme 12-C (bulgu 114): secilen dosya once kutuda onizlenir, "Gonder"e
  // basinca yuklenir ve gider; "x" ile vazgecilir.
  const [bekleyenDosya, setBekleyenDosya] = useState<BekleyenDosya | null>(null);
  const [lightboxUrl, setLightboxUrl] = useState<string | null>(null);
  const [messages, setMessages] = useState<Message[]>(initialMessages);
  const [quotesById, setQuotesById] =
    useState<Record<string, Quote>>(initialQuotes);
  const [isOtherTyping, setIsOtherTyping] = useState(false);
  const [isOtherOnline, setIsOtherOnline] = useState(false);
  const [quoteModalOpen, setQuoteModalOpen] = useState(false);
  const [assigned, setAssigned] = useState<string[]>(assignedIds);
  const [assignOpen, setAssignOpen] = useState(false);
  const [isAssigning, startAssignTransition] = useTransition();

  // Gorevlendirme listesi sunucu eyleminden sonra prop olarak tazelenir;
  // yerel durum iyimser guncelleme tutuyor (tiklamada hemen degisiyor).
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- sunucu prop'u ile iyimser durumun esitlenmesi
    setAssigned(assignedIds);
  }, [assignedIds]);

  const assignedMembers = teamMembers.filter((m) => assigned.includes(m.id));

  function handleToggleAssign(professionalId: string) {
    setError(null);
    const isCurrentlyAssigned = assigned.includes(professionalId);
    startAssignTransition(async () => {
      const result = isCurrentlyAssigned
        ? await unassignConversation(conversationId, professionalId)
        : await assignConversation(conversationId, professionalId);
      if (result.success) {
        setAssigned((prev) =>
          isCurrentlyAssigned
            ? prev.filter((id) => id !== professionalId)
            : [...prev, professionalId]
        );
        router.refresh();
      } else {
        setError(result.error || 'İşlem başarısız.');
      }
    });
  }

  useEffect(() => {
    if (!assignOpen) return;
    function handleClickOutside(e: MouseEvent) {
      if (assignRef.current && !assignRef.current.contains(e.target as Node)) {
        setAssignOpen(false);
      }
    }
    document.addEventListener('mousedown', handleClickOutside);
    return () => document.removeEventListener('mousedown', handleClickOutside);
  }, [assignOpen]);

  // Onizleme adresi dosya degisince ya da bilesen kapaninca birakilir.
  useEffect(() => {
    const adres = bekleyenDosya?.onizleme;
    return () => {
      if (adres) URL.revokeObjectURL(adres);
    };
  }, [bekleyenDosya]);

  const messagesEndRef = useRef<HTMLDivElement>(null);
  const messagesContainerRef = useRef<HTMLDivElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const typingTimeoutRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  // eslint-disable-next-line @typescript-eslint/no-explicit-any
  const channelRef = useRef<any>(null);
  const assignRef = useRef<HTMLDivElement>(null);

  // Kurum ve AJANS karsi tarafta kurulus adi (sag panel A3 ile ayni kural;
  // baslik "Enes Aksoy", panel "Lumen Produksiyon" yazmasin).
  const otherName =
    (other.role === 'business' || other.role === 'agency') &&
    other.company_name
      ? other.company_name
      : other.full_name || 'İsimsiz';

  const initials = (otherName || 'K')
    .split(' ')
    .map((s) => s[0])
    .filter(Boolean)
    .slice(0, 2)
    .join('')
    .toUpperCase();

  const otherTone = pickTone(other.id);

  // Sunucudan gelen mesajlari YEREL (realtime) listeyle birlestirir: yerel
  // liste kanaldan da besleniyor, bu yuzden prop dogrudan state'in yerine
  // konulmaz — eksik olanlar eklenir.
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- sunucu prop'u + realtime akis birlesimi
    setMessages((prev) => {
      const existingIds = new Set(prev.map((m) => m.id));
      const incoming = initialMessages.filter((m) => !existingIds.has(m.id));
      if (incoming.length === 0) return prev;
      return [...prev, ...incoming].sort(
        (a, b) =>
          new Date(a.created_at).getTime() - new Date(b.created_at).getTime()
      );
    });
  }, [initialMessages]);

  // Teklif kartlari da realtime guncelleniyor; sunucu prop'u tazeleyince
  // yerel kopya esitlenir.
  useEffect(() => {
    // eslint-disable-next-line react-hooks/set-state-in-effect -- sunucu prop'u + realtime akis esitlemesi
    setQuotesById(initialQuotes);
  }, [initialQuotes]);

  useEffect(() => {
    // Pasif üye (canWrite yok) okundu işaretlemez — sahibin unread'ini bozmaz.
    // canWrite (owner/manager) üye normal işaretler.
    if (isTeam && !canWrite) return;
    markConversationRead(conversationId).catch(() => {});
  }, [conversationId, isTeam, canWrite]);

  useEffect(() => {
    const supabase = createClient();
    let channel: ReturnType<typeof supabase.channel> | null = null;
    let isCancelled = false;

    async function setupChannel() {
      const {
        data: { session },
      } = await supabase.auth.getSession();
      if (session?.access_token) {
        supabase.realtime.setAuth(session.access_token);
      }
      if (isCancelled) return;

      // Guvenlik 07 (bulgu 109): ozel kanal. Katilma ve "yaziyor / cevrimici"
      // yayini yalniz sohbeti gorebilene (realtime.messages kurali); yeni mesaj
      // akisi (postgres_changes) zaten mesaj satir kuralina bagli.
      channel = supabase.channel(`messages:${conversationId}`, {
        config: { private: true, presence: { key: currentUserId } },
      });
      channelRef.current = channel;

      channel
        .on(
          'postgres_changes',
          {
            event: 'INSERT',
            schema: 'public',
            table: 'messages',
            filter: `conversation_id=eq.${conversationId}`,
          },
          (payload) => {
            const newMessage = payload.new as Message;
            setMessages((prev) => {
              if (prev.some((m) => m.id === newMessage.id)) return prev;
              return [...prev, newMessage];
            });
            if (newMessage.sender_id !== currentUserId) {
              if (!isTeam || canWrite) {
                // Pasif üye okundu işaretlemez; canWrite (owner/manager) işaretler.
                // Bu eylem `revalidatePath` cagirdigi icin sayfanin sunucu
                // verisi de yenilenir: yeni teklif karti, rezervasyon koprusu,
                // iletisim kutusu ve durum ozeti kendiliginden gelir
                // (Duzeltme 23 onizleme turunda goruldu).
                markConversationRead(conversationId).catch(() => {});
              } else if (
                newMessage.message_type === 'quote' ||
                newMessage.message_type === 'system'
              ) {
                // Duzeltme 23-A (bulgu 152): salt goruntuleyen kurum uyesi
                // okundu isaretlemez, sayfa verisi de yenilenmezdi; teklif
                // karti "Teklif yukleniyor..." yazisinda, durum ozeti eski
                // kalirdi. Isin durumunu degistiren mesajda veri yeniden okunur.
                router.refresh();
              }
            }
          }
        )
        .on('presence', { event: 'sync' }, () => {
          const state = channel!.presenceState();
          const otherStates = state[other.id];
          setIsOtherOnline(!!(otherStates && otherStates.length > 0));
        })
        .on('broadcast', { event: 'typing' }, (payload) => {
          const data = payload.payload as { userId: string; isTyping: boolean };
          if (data.userId !== currentUserId) {
            setIsOtherTyping(data.isTyping);
          }
        })
        .subscribe(async (status) => {
          // Pasif üye presence bırakmaz; canWrite (owner/manager) çevrimiçi görünür
          if (status === 'SUBSCRIBED' && channel && (!isTeam || canWrite)) {
            await channel.track({});
          }
        });
    }

    setupChannel();

    return () => {
      isCancelled = true;
      if (channel) {
        supabase.removeChannel(channel);
      }
      channelRef.current = null;
    };
  }, [conversationId, currentUserId, other.id, isTeam, canWrite, router]);

  useEffect(() => {
    const container = messagesContainerRef.current;
    if (!container) return;
    container.scrollTop = container.scrollHeight;
  }, [messages.length]);

  function broadcastTyping(isTyping: boolean) {
    if (!channelRef.current) return;
    channelRef.current
      .send({
        type: 'broadcast',
        event: 'typing',
        payload: { userId: currentUserId, isTyping },
      })
      .catch(() => {});
  }

  /**
   * Yorum cagrisinin asilacagi sistem mesaji (Duzeltme 01 / #28).
   *
   * Tamamlama mesajini yazan eylem rezervasyonu ayni islemde `completed`
   * yapiyor; bu yuzden `completed_at`ten SONRAKI ILK sistem mesaji o mesajdir.
   * Metin eslestirme YOK (metin degisirse kirilirdi).
   */
  const tamamlamaMesajiId = useMemo(() => {
    if (!tamamlanmaZamani) return null;
    const esik = new Date(tamamlanmaZamani).getTime();
    if (!Number.isFinite(esik)) return null;
    let bulunan: string | null = null;
    let enYakin = Infinity;
    for (const m of messages) {
      if (m.message_type !== 'system') continue;
      const t = new Date(m.created_at).getTime();
      if (!Number.isFinite(t) || t < esik) continue;
      if (t < enYakin) {
        enYakin = t;
        bulunan = m.id;
      }
    }
    return bulunan;
  }, [messages, tamamlanmaZamani]);

  // GÜVENLİK — telefon/IBAN/e-posta için anlık client-side kontrol
  // Sunucu da aynı kontrolü yapar; bu sadece UX (kullanıcı bilinçli olur)
  const securityWarning = useMemo(() => {
    const trimmed = body.trim();
    if (trimmed.length < 6) return null; // çok kısa metin için kontrol gereksiz
    const v = validateMessageContent(trimmed);
    if (v.ok) return null;
    return formatViolationMessage(v.violations);
  }, [body]);

  function handleFileSelected(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (fileInputRef.current) fileInputRef.current.value = '';
    if (!file) return;

    setError(null);
    const kind = attachmentKind(file.type);
    if (!kind) {
      setError('Desteklenmeyen dosya tipi. Görsel, PDF veya Word gönderebilirsin.');
      return;
    }
    if (file.size > MAX_ATTACHMENT_SIZE) {
      setError("Dosya 20 MB'dan büyük olamaz.");
      return;
    }

    // Hemen gondermez: onizleme kutusuna alir (Duzeltme 12-C).
    setBekleyenDosya({
      file,
      kind,
      onizleme: kind === 'image' ? URL.createObjectURL(file) : null,
    });
  }

  async function dosyayiGonder(dosya: BekleyenDosya, aciklama: string) {
    setUploadingFile(true);
    try {
      const supabase = createClient();
      const ext = dosya.file.name.split('.').pop()?.toLowerCase() || 'bin';
      const path = `${currentUserId}/${conversationId}/${Date.now()}-${Math.random()
        .toString(36)
        .substring(2, 8)}.${ext}`;

      const { error: upErr } = await supabase.storage
        .from('message-attachments')
        .upload(path, dosya.file, { cacheControl: '3600', upsert: false });

      if (upErr) {
        setError('Yükleme başarısız: ' + upErr.message);
        return;
      }

      const result = await sendMessageWithAttachment(
        conversationId,
        { path, type: dosya.kind, name: dosya.file.name },
        aciklama
      );

      if (result.success) {
        setBody('');
        setBekleyenDosya(null);
        broadcastTyping(false);
        router.refresh();
      } else {
        setError(result.error || 'Dosya gönderilemedi.');
        // Başarısızsa yüklenen dosyayı temizle (Guvenlik 07: yukleyen kendi
        // klasorunu gorebildigi icin silme artik calisiyor)
        await supabase.storage.from('message-attachments').remove([path]);
      }
    } catch (err) {
      setError('Bir hata oluştu: ' + (err instanceof Error ? err.message : 'bilinmeyen'));
    } finally {
      setUploadingFile(false);
    }
  }

  // Bir mesaj ekini signed URL ile aç (resim → lightbox, doc → yeni sekme)
  async function openAttachment(msg: Message) {
    if (!msg.attachment_path) return;
    const result = await getAttachmentUrl(conversationId, msg.attachment_path);
    if ('error' in result) {
      setError(result.error);
      return;
    }
    if (msg.attachment_type === 'image') {
      setLightboxUrl(result.url);
    } else {
      window.open(result.url, '_blank', 'noopener,noreferrer');
    }
  }

  function handleSubmit(e: React.FormEvent) {
    e.preventDefault();
    setError(null);

    const text = body.trim();

    // Client-side son kontrol — eğer güvenlik uyarısı varsa gönderme
    if (securityWarning) {
      setError(securityWarning);
      return;
    }

    // Bekleyen dosya varsa metin dosyanin aciklamasi olarak gider.
    if (bekleyenDosya) {
      if (uploadingFile) return;
      void dosyayiGonder(bekleyenDosya, text);
      return;
    }

    if (!text) return;

    startTransition(async () => {
      const result = await sendMessage(conversationId, text);
      if (result.success) {
        setBody('');
        broadcastTyping(false);
        if (typingTimeoutRef.current) {
          clearTimeout(typingTimeoutRef.current);
        }
        router.refresh();
      } else {
        setError(result.error || 'Gönderilemedi.');
      }
    });
  }

  const distinctSenders = new Set(
    messages
      .filter((m) => m.message_type !== 'system')
      .map((m) => m.sender_id)
  );
  const showSenderNames = distinctSenders.size > 2;

  const briefBits: { label: string; value: string }[] = [];
  if (eventType) {
    briefBits.push({
      label: 'Tür',
      value: turEtiketi(eventType) ?? 'Belirtilmedi',
    });
  }
  if (eventDate) {
    briefBits.push({
      label: 'Tarih',
      value: new Date(eventDate).toLocaleDateString('tr-TR', {
        timeZone: KASHE_SAAT_DILIMI,
        day: 'numeric',
        month: 'long',
        year: 'numeric',
      }),
    });
  }
  if (location) {
    briefBits.push({ label: 'Lokasyon', value: location });
  }
  if (guestCount !== null) {
    briefBits.push({ label: 'Kişi', value: String(guestCount) });
  }
  if (budgetRange) {
    briefBits.push({
      label: 'Bütçe',
      value: getBudgetRangeLabel(budgetRange) ?? budgetRange,
    });
  }
  const hasBrief = briefBits.length > 0;

  const chatTemplates = useMemo(
    () => getChatTemplates(viewerRole, categorySlug),
    [viewerRole, categorySlug]
  );
  const [templatesOpen, setTemplatesOpen] = useState(false);
  /** A2: sekizden fazla brief alani varsa kalani dugmeyle acilir. */
  const [briefAcik, setBriefAcik] = useState(false);

  function applyTemplate(text: string) {
    // Mevcut metin varsa araya boşlukla ekle, yoksa direkt yaz
    setBody((prev) => (prev.trim() ? `${prev.trim()} ${text}` : text));
    setTemplatesOpen(false);
  }

  const canSend =
    (body.trim().length > 0 || !!bekleyenDosya) &&
    !isPending &&
    !uploadingFile &&
    !securityWarning;

  return (
    <div className="bg-card border border-line rounded-2xl overflow-hidden flex flex-col h-[calc(100vh-150px)] md:h-[calc(100vh-180px)] min-h-[500px]">
      {/* Kurum ekip üyesi banner'ı — canWrite'ta "yazıyorsun", pasifte "salt görüntüleme" */}
      {isTeam && (
        <div className="border-b border-brand-accent/20 bg-brand-accent/[0.06] px-4 md:px-5 py-2">
          <p className="font-mono text-[10px] uppercase tracking-[0.16em] text-brand-accent">
            {canWrite
              ? `Kurum: ${teamBusinessName ?? 'Kurum'} adına yazıyorsun`
              : `Kurum: ${teamBusinessName ?? 'Kurum'} adına — salt görüntüleme`}
          </p>
        </div>
      )}

      {/* HEADER */}
      <div className="border-b border-line px-4 md:px-5 py-3 md:py-4 flex items-center gap-3 md:gap-4 bg-card">
        <Link
          href={`/p/${other.id}`}
          className="flex items-center gap-3 group min-w-0 flex-1"
        >
          <div className="relative shrink-0">
            {other.avatar_url ? (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={other.avatar_url}
                alt={otherName}
                className="w-11 h-11 rounded-full object-cover border border-line"
              />
            ) : (
              <div
                className="w-11 h-11 rounded-full flex items-center justify-center font-display font-semibold text-sm"
                style={{ background: otherTone.bg, color: otherTone.fg }}
              >
                {initials}
              </div>
            )}
            {isOtherOnline && (
              <span
                className="absolute bottom-0 right-0 w-3 h-3 bg-green-500 rounded-full border-2 border-card kashe-pulse"
                aria-label="Çevrimiçi"
              />
            )}
          </div>
          <div className="min-w-0">
            <p className="font-display font-semibold text-base text-ink truncate group-hover:text-brand-ink transition-colors">
              {otherName}
            </p>
            {isOtherTyping ? (
              <p className="text-[11px] text-brand-ink font-mono uppercase tracking-[0.14em] italic">
                yazıyor...
              </p>
            ) : isOtherOnline ? (
              <p className="text-[11px] text-ink-72 font-mono uppercase tracking-[0.14em] flex items-center gap-1.5">
                <span className="w-1.5 h-1.5 rounded-full bg-green-500 inline-block" />
                Çevrimiçi
              </p>
            ) : (
              <p className="text-[11px] text-ink-50 font-mono uppercase tracking-[0.14em]">
                Çevrimdışı
              </p>
            )}
          </div>
        </Link>

        {isOwnerAgency && (
          <div className="relative shrink-0" ref={assignRef}>
            <div className="flex items-center gap-2.5">
              {assignedMembers.length > 0 && (
                <span className="hidden sm:inline text-[10px] font-mono uppercase tracking-[0.14em] text-moss">
                  {assignedMembers.length === 1
                    ? `${assignedMembers[0].full_name || 'Bir üye'} atandı`
                    : `${assignedMembers.length} kişi`}
                </span>
              )}
              <button
                type="button"
                onClick={() => setAssignOpen((v) => !v)}
                disabled={isAssigning || teamMembers.length === 0}
                className="kashe-tap inline-flex items-center gap-1.5 px-3 py-1.5 bg-brand-accent/10 hover:bg-brand-accent/15 text-brand-accent rounded-full text-[10px] font-mono uppercase tracking-[0.14em] transition disabled:opacity-50 disabled:cursor-not-allowed"
              >
                {assignedMembers.length > 0 ? 'Düzenle' : 'Ekibe ata'}
              </button>
            </div>

            {assignOpen && (
              <div className="absolute right-0 top-full mt-2 z-20 w-60 max-h-[60dvh] overflow-y-auto overscroll-contain bg-card border border-line rounded-xl shadow-lg py-1.5">
                {teamMembers.length === 0 ? (
                  <p className="px-3 py-2 text-xs text-ink-72">
                    Ekibinde henüz üye yok.
                  </p>
                ) : (
                  teamMembers.map((m) => {
                    const isOn = assigned.includes(m.id);
                    return (
                      <button
                        key={m.id}
                        type="button"
                        onClick={() => handleToggleAssign(m.id)}
                        disabled={isAssigning}
                        className="w-full text-left px-3 py-2 text-sm text-ink hover:bg-paper-2 transition-colors disabled:opacity-50 flex items-center justify-between gap-2"
                      >
                        <span className="truncate">
                          {m.full_name || 'İsimsiz'}
                        </span>
                        <span
                          className={`shrink-0 w-4 h-4 rounded border flex items-center justify-center text-[10px] ${
                            isOn
                              ? 'bg-brand-accent border-brand-accent text-paper'
                              : 'border-line'
                          }`}
                        >
                          {isOn ? '✓' : ''}
                        </span>
                      </button>
                    );
                  })
                )}
              </div>
            )}
          </div>
        )}
      </div>

      {/* ISIN DURUMU — yalniz dar ekranda (Duzeltme 23-A). Genis ekranda ayni
          bilgi sag sutundaki durum kartinda; dar ekranda o kart sohbetin
          ALTINDA kaldigi icin baslik burada da yazilir. */}
      {durumOzeti && (
        <div className="md:hidden border-b border-line px-4 py-2 flex items-center justify-between gap-3">
          <p className="text-[12px] font-medium text-ink flex items-center gap-2 min-w-0">
            <span
              className={
                durumOzeti.tamam
                  ? 'text-moss'
                  : durumOzeti.vurgu
                    ? 'text-brand-accent'
                    : 'text-ink-50'
              }
              aria-hidden="true"
            >
              ●
            </span>
            <span className="truncate">{durumOzeti.baslik}</span>
          </p>
          {durumOzeti.rezervasyonId && (
            <Link
              href={`/rezervasyon/${durumOzeti.rezervasyonId}`}
              className="kashe-tap shrink-0 font-mono text-[10px] uppercase tracking-[0.12em] text-brand-ink hover:underline"
            >
              Rezervasyon →
            </Link>
          )}
        </div>
      )}

      {/* ETKİNLİK ÖZETİ ÇITASI */}
      {hasBrief && (
        <div className="border-b border-line bg-brand-ink/[0.04] px-4 md:px-5 py-2">
          <div className="flex items-center gap-4 overflow-x-auto whitespace-nowrap kashe-no-scrollbar">
            <span className="font-mono text-[10px] uppercase tracking-[0.16em] text-brand-ink shrink-0">
              Etkinlik
            </span>
            {briefBits.map((b, i) => (
              <span key={b.label} className="flex items-center gap-2 shrink-0">
                {i > 0 && (
                  <span className="w-1 h-1 rounded-full bg-ink-50 inline-block" />
                )}
                <span className="text-[11px] text-ink-72 font-mono uppercase tracking-[0.12em]">
                  {b.label}:
                </span>
                <span className="text-[12px] text-ink font-medium">
                  {b.value}
                </span>
              </span>
            ))}
          </div>
        </div>
      )}

      {/* BRIEF ALANLARI (A2) — kategoriye ozel cevaplar. Seritteki bes alan
          ve serbest mesaj burada TEKRAR ETMEZ; ilk sekiz alan acik, kalani
          dugmeyle acilir. */}
      {briefAlanlari.length > 0 && (
        <div className="border-b border-line bg-brand-ink/[0.02] px-4 md:px-5 py-2.5">
          <dl className="flex flex-wrap gap-x-5 gap-y-1.5">
            {(briefAcik ? briefAlanlari : briefAlanlari.slice(0, 8)).map((a) => (
              <div key={a.etiket} className="flex items-baseline gap-1.5 min-w-0">
                <dt className="font-mono text-[10px] uppercase tracking-[0.12em] text-ink-50 shrink-0">
                  {a.etiket}:
                </dt>
                <dd className="text-[12px] text-ink min-w-0 break-words">
                  {a.deger}
                </dd>
              </div>
            ))}
          </dl>
          {briefAlanlari.length > 8 && (
            <button
              type="button"
              onClick={() => setBriefAcik((v) => !v)}
              aria-expanded={briefAcik}
              className="kashe-tap mt-1.5 font-mono text-[10px] uppercase tracking-[0.12em] text-brand-ink hover:underline"
            >
              {briefAcik
                ? 'Daha az göster'
                : `+${briefAlanlari.length - 8} alan`}
            </button>
          )}
        </div>
      )}

      {/* BU TALEPTEN KURULAN IS (Duzeltme 32-D). Ajans ayni talep icin
          ikinci etkinlik kurmasin ve teklif dosyasina buradan donebilsin. */}
      {talepIsi && (talepIsi.etkinlik || talepIsi.teklif) && (
        <div className="border-b border-line px-4 md:px-5 py-2 flex items-center justify-between gap-x-4 gap-y-1 flex-wrap">
          <p className="text-[12px] text-ink-72 min-w-0 break-words">
            {talepIsi.etkinlik ? (
              <>
                Bu talep için etkinlik kuruldu
                {talepIsi.etkinlik.baslik ? (
                  <>
                    : <span className="text-ink">{talepIsi.etkinlik.baslik}</span>
                  </>
                ) : null}
              </>
            ) : (
              'Bu talep için teklif dosyası açıldı'
            )}
          </p>
          <div className="flex items-center gap-4 shrink-0">
            {talepIsi.etkinlik && (
              <Link
                href={`/etkinliklerim/${talepIsi.etkinlik.id}`}
                className="kashe-tap font-display font-semibold text-[12px] text-brand-ink hover:underline"
              >
                Etkinliğe git →
              </Link>
            )}
            {talepIsi.teklif && (
              <Link
                href={`/ajans/teklifler/${talepIsi.teklif.id}`}
                className="kashe-tap font-display font-semibold text-[12px] text-brand-ink hover:underline"
              >
                Teklif dosyası (
                {TEKLIF_DURUM_ETIKETLERI[talepIsi.teklif.durum] ??
                  talepIsi.teklif.durum}
                ) →
              </Link>
            )}
          </div>
        </div>
      )}

      {/* KASHE AI'DA PLANLA (Duzeltme 30-A; Fahri satir 37). Talebin
          ayrintilari sihirbaza tasinir, ajans yeniden yazmaz. Talep
          ozetinin hemen altinda; dar ekranda yalniz dugme. */}
      {planlaYolu && (
        <div className="border-b border-line px-4 md:px-5 py-2 flex items-center justify-between gap-3">
          <p className="hidden sm:block text-[12px] text-ink-72 min-w-0">
            Bu talebi etkinlik olarak kur: Kashe AI rolleri ve kişi sayılarını
            çıkarır, sen yeniden yazmazsın.
          </p>
          <Link
            href={planlaYolu}
            className="kashe-tap shrink-0 w-full sm:w-auto text-center px-3 py-1.5 border border-brand-ink text-brand-ink rounded-lg font-display font-semibold text-[12px] hover:bg-brand-ink hover:text-paper transition-colors"
          >
            Bu talebi Kashe AI&apos;da planla →
          </Link>
        </div>
      )}

      {/* MESSAGES */}
      <div
        ref={messagesContainerRef}
        className="flex-1 overflow-y-auto px-4 md:px-5 py-5 space-y-3 bg-paper/40"
      >
        {messages.length === 0 ? (
          <div className="h-full flex items-center justify-center">
            <p className="text-center text-ink-72 text-sm py-8 max-w-xs">
              Konuşma başlamak üzere. İlk mesajı sen yaz.
            </p>
          </div>
        ) : (
          messages.map((msg, idx) => {
            const prevMsg = idx > 0 ? messages[idx - 1] : null;
            const showDayLabel =
              !prevMsg ||
              getDateKey(prevMsg.created_at) !== getDateKey(msg.created_at);
            const dayLabelEl = showDayLabel ? (
              <div className="flex justify-center my-4">
                <span className="inline-flex items-center bg-line/40 border border-line/50 px-3 py-1 rounded-full text-[10px] font-mono uppercase tracking-[0.16em] text-ink-72">
                  {formatDayLabel(msg.created_at)}
                </span>
              </div>
            ) : null;

            if (msg.message_type === 'quote' && msg.quote_id) {
              const quote = quotesById[msg.quote_id];
              if (!quote) {
                return (
                  <div key={msg.id}>
                    {dayLabelEl}
                    <div className="flex justify-center my-2">
                      <p className="text-xs text-ink-50 font-mono">
                        Teklif yükleniyor...
                      </p>
                    </div>
                  </div>
                );
              }
              return (
                <div key={msg.id}>
                  {dayLabelEl}
                  <QuoteCard
                    quote={quote}
                    currentUserId={currentUserId}
                    canAct={!isTeam || canWrite}
                    bookingId={bookingIdByQuoteId[quote.id] ?? null}
                    talepNoGoster={talepSayisi > 1}
                    conversationId={conversationId}
                    saticiGorunumu={isProfessional}
                    // Duzeltme 32-C: sozlesme eki teklifin mesaj satirinda tasinir.
                    sozlesme={
                      msg.attachment_path
                        ? {
                            path: msg.attachment_path,
                            name: msg.attachment_name || 'Sözleşme.pdf',
                          }
                        : null
                    }
                  />
                </div>
              );
            }

            // Duzeltme 32-D: ajansin gonderdigi teklif dosyasi (sistem satiri,
            // `proposal_id` dolu) kart olarak cizilir. Musteri tarafinda
            // baglanti `/teklif-ac`; salt goruntuleyen kurum uyesinde ve atanan
            // profesyonelde dugme yok (baglanti uretemez / editoru goremez).
            if (msg.message_type === 'system' && msg.proposal_id) {
              const musteriTarafi = viewerRole === 'customer';
              const teklifAdresi = musteriTarafi
                ? !isTeam || canWrite
                  ? `/teklif-ac/${msg.proposal_id}`
                  : null
                : isOwnerAgency
                  ? `/ajans/teklifler/${msg.proposal_id}`
                  : null;
              return (
                <div key={msg.id}>
                  {dayLabelEl}
                  <TeklifDosyasiKarti
                    body={msg.body}
                    createdAt={msg.created_at}
                    href={teklifAdresi}
                    musteri={musteriTarafi}
                  />
                </div>
              );
            }

            if (msg.message_type === 'system') {
              return (
                <div key={msg.id}>
                  {dayLabelEl}
                  <SystemMessage body={msg.body} createdAt={msg.created_at} />
                  {/* Duzeltme 01 (#28): tamamlama mesajinin ALTINA yorum
                      cagrisi (metin eslestirme yok; zaman karsilastirmasi). */}
                  {yorumCagrisi && msg.id === tamamlamaMesajiId && (
                    <div className="flex justify-center mt-1 mb-2">
                      <Link
                        href={yorumCagrisi.href}
                        className="kashe-tap font-display font-semibold text-sm text-brand-ink hover:underline"
                      >
                        {yorumCagrisi.etiket}
                      </Link>
                    </div>
                  )}
                </div>
              );
            }

            // Normal görünüm: "benim mesajım" = currentUserId.
            // Kurum ekip görünümü: kurum tarafının TÜM mesajları (sahip + üyeler) SAĞDA.
            // Kurum tarafı = profesyonel OLMAYAN (other.id = konuşmadaki profesyonel).
            const isMine = isTeam
              ? msg.sender_id !== other.id
              : msg.sender_id === currentUserId;
            return (
              <div key={msg.id}>
                {dayLabelEl}
                <div
                  className={`flex ${isMine ? 'justify-end' : 'justify-start'}`}
                >
                  <div
                    className={`max-w-[85%] md:max-w-[75%] rounded-2xl px-4 py-2.5 ${
                      isMine
                        ? 'bg-brand-ink text-paper rounded-br-md shadow-[0_4px_12px_-4px_rgba(4,13,38,0.35)]'
                        : 'bg-card border border-line text-ink rounded-bl-md shadow-sm'
                    }`}
                  >
                    {isTeam ? (
                      // Kurum-içi görünüm: HER balonda gerçek gönderen (kim attı görünsün —
                      // kurum hesabı → kurum adı, üye → üyenin adı, karşı taraf → pro adı)
                      <p
                        className={`text-[10px] font-mono uppercase tracking-[0.14em] mb-1 ${
                          isMine ? 'text-paper/80' : 'text-brand-accent'
                        }`}
                      >
                        {senderNames[msg.sender_id]?.name ||
                          teamBusinessName ||
                          'Bilinmeyen'}
                      </p>
                    ) : (
                      !isMine &&
                      showSenderNames && (
                        <p className="text-[10px] font-mono uppercase tracking-[0.14em] text-brand-accent mb-1">
                          {senderNames[msg.sender_id]?.name || 'Bilinmeyen'}
                          {senderNames[msg.sender_id]?.agencyTag && (
                            <span className="text-ink-72">
                              {' '}
                              • {senderNames[msg.sender_id]!.agencyTag}
                            </span>
                          )}
                        </p>
                      )
                    )}
                    {msg.message_type === 'file' && msg.attachment_path && (
                      <button
                        type="button"
                        onClick={() => openAttachment(msg)}
                        className={`mb-2 flex items-center gap-2.5 rounded-lg border px-3 py-2 w-full text-left transition ${
                          isMine
                            ? 'border-paper/30 bg-paper/10 hover:bg-paper/20'
                            : 'border-line bg-paper hover:border-brand-ink'
                        }`}
                      >
                        <span
                          className={`shrink-0 w-9 h-9 rounded-lg flex items-center justify-center ${
                            isMine ? 'bg-paper/20' : 'bg-brand-ink/10'
                          }`}
                        >
                          {msg.attachment_type === 'image' ? (
                            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke={isMine ? 'var(--color-paper)' : 'var(--color-brand-ink)'} strokeWidth="1.6" xmlns="http://www.w3.org/2000/svg">
                              <rect x="3" y="3" width="18" height="18" rx="2" />
                              <circle cx="8.5" cy="8.5" r="1.5" />
                              <path d="M21 15l-5-5L5 21" />
                            </svg>
                          ) : (
                            <svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke={isMine ? 'var(--color-paper)' : 'var(--color-brand-ink)'} strokeWidth="1.6" xmlns="http://www.w3.org/2000/svg">
                              <path d="M14 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V8z" />
                              <path d="M14 2v6h6" />
                            </svg>
                          )}
                        </span>
                        <span className="min-w-0 flex-1">
                          <span className={`block text-xs font-medium truncate ${isMine ? 'text-paper' : 'text-ink'}`}>
                            {msg.attachment_name || 'Dosya'}
                          </span>
                          <span className={`block text-[10px] ${isMine ? 'text-paper/70' : 'text-ink-50'}`}>
                            {msg.attachment_type === 'image' ? 'Görseli aç' : 'Dosyayı aç'}
                          </span>
                        </span>
                      </button>
                    )}
                    {msg.body && msg.body !== 'Dosya gönderildi' && (
                      <p className="text-sm leading-relaxed whitespace-pre-wrap break-words">
                        {msg.body}
                      </p>
                    )}
                    {/* Duzeltme 40 (Fahri Word yaniti 7): karsi tarafin mesaji
                        sikayet edilebilir. Kendi mesajinda (ve kurum gorunumunde
                        kurum tarafinin mesajlarinda) dugme yok. */}
                    <div
                      className={`mt-1 flex items-center gap-3 ${
                        isMine ? '' : 'justify-between'
                      }`}
                    >
                      <p
                        className={`text-[10px] ${
                          isMine ? 'text-paper/70' : 'text-ink-50'
                        }`}
                      >
                        {formatMessageTime(msg.created_at)}
                      </p>
                      {!isMine && msg.sender_id !== currentUserId && (
                        // Bulgu 216: dokunma alani 23 px idi; dugme 8 px
                        // ic boslukla 31 px olur, balon yuksekligi degismez.
                        <span className="-my-2 -mr-2 [&>button]:p-2">
                          <SikayetButton
                            targetType="message"
                            targetId={msg.id}
                            isLoggedIn
                            variant="icon"
                            label="Bu mesajı şikayet et"
                          />
                        </span>
                      )}
                    </div>
                  </div>
                </div>
              </div>
            );
          })
        )}
        <div ref={messagesEndRef} />
      </div>

      {/* INPUT — pasif üyede bilgi bandı; canWrite (owner/manager) üyede normal composer */}
      {isTeam && !canWrite ? (
        <div className="border-t border-line p-3 md:p-4 bg-card">
          <p className="text-xs text-ink-72 text-center">
            Salt görüntüleme — mesaj gönderme yalnızca kurum yöneticilerine açıktır.
          </p>
        </div>
      ) : (
      <form
        onSubmit={handleSubmit}
        className="border-t border-line p-3 md:p-4 bg-card"
      >
        {/* Hazır mesaj şablonları */}
        {chatTemplates.length > 0 && (
          <div className="mb-2">
            <button
              type="button"
              onClick={() => setTemplatesOpen((v) => !v)}
              className="kashe-tap inline-flex items-center gap-1.5 px-3 py-1.5 rounded-full text-[10px] font-mono uppercase tracking-[0.14em] border border-line text-ink-72 hover:border-brand-ink hover:text-brand-ink transition"
            >
              Hazır mesajlar
              <span aria-hidden="true">{templatesOpen ? '×' : '+'}</span>
            </button>
            {templatesOpen && (
              <div className="mt-2 flex flex-wrap gap-1.5">
                {chatTemplates.map((tpl, i) => (
                  <button
                    key={i}
                    type="button"
                    onClick={() => applyTemplate(tpl)}
                    className="kashe-tap text-left text-[12px] leading-snug text-ink bg-paper border border-line rounded-lg px-2.5 py-1.5 hover:border-brand-ink hover:bg-brand-ink/[0.04] transition max-w-full"
                  >
                    {tpl}
                  </button>
                ))}
              </div>
            )}
          </div>
        )}

        {/* Güvenlik uyarısı — anlık */}
        {securityWarning && (
          <div className="mb-3 flex items-start gap-2 bg-brand-ink-08 border border-brand-ink/25 rounded-xl px-3 py-2.5">
            <svg
              width="16"
              height="16"
              viewBox="0 0 24 24"
              fill="none"
              xmlns="http://www.w3.org/2000/svg"
              className="shrink-0 mt-0.5"
              aria-hidden="true"
            >
              <circle
                cx="12"
                cy="12"
                r="10"
                stroke="var(--color-brand-ink)"
                strokeWidth="1.5"
              />
              <path
                d="M12 8v4"
                stroke="var(--color-brand-ink)"
                strokeWidth="1.5"
                strokeLinecap="round"
              />
              <circle cx="12" cy="16" r="1" fill="var(--color-brand-ink)" />
            </svg>
            <p className="text-[12px] leading-relaxed text-ink">
              {securityWarning}
            </p>
          </div>
        )}

        {error && !securityWarning && (
          <p className="text-xs text-danger mb-2">{error}</p>
        )}

        {/* Secilen dosya: onizleme + vazgec (Duzeltme 12-C) */}
        {bekleyenDosya && (
          <div className="mb-2 flex items-center gap-3 rounded-xl border border-line bg-paper px-3 py-2">
            {bekleyenDosya.onizleme ? (
              /* eslint-disable-next-line @next/next/no-img-element */
              <img
                src={bekleyenDosya.onizleme}
                alt=""
                className="w-14 h-14 rounded-lg object-cover border border-line shrink-0"
              />
            ) : (
              <span className="shrink-0 w-14 h-14 rounded-lg bg-brand-ink/10 flex items-center justify-center font-mono text-[10px] uppercase tracking-[0.12em] text-brand-ink">
                {bekleyenDosya.kind === 'pdf' ? 'PDF' : 'Word'}
              </span>
            )}
            <div className="min-w-0 flex-1">
              <p className="text-xs font-medium text-ink truncate">
                {bekleyenDosya.file.name}
              </p>
              <p className="text-[11px] text-ink-50 mt-0.5">
                {dosyaBoyutu(bekleyenDosya.file.size)} · &quot;Gönder&quot;e basınca
                gider; istersen yanına açıklama yaz.
              </p>
            </div>
            <button
              type="button"
              onClick={() => setBekleyenDosya(null)}
              disabled={uploadingFile}
              aria-label="Dosyayı kaldır"
              title="Dosyayı kaldır"
              className="kashe-tap shrink-0 w-8 h-8 rounded-full border border-line text-ink-72 hover:text-brand-ink hover:border-brand-ink transition flex items-center justify-center text-lg leading-none disabled:opacity-50"
            >
              ×
            </button>
          </div>
        )}

        <div className="flex items-end gap-2 md:gap-3">
          {(isProfessional || isAssignedPro) && (
            <button
              type="button"
              onClick={() => setQuoteModalOpen(true)}
              aria-label="Teklif oluştur"
              title="Teklif oluştur"
              className="kashe-tap shrink-0 h-11 md:h-12 px-3 md:px-4 rounded-xl border border-brand-accent/30 bg-brand-accent/8 text-brand-accent hover:bg-brand-accent/15 hover:border-brand-accent/50 transition flex items-center gap-1.5 font-display font-semibold text-xs md:text-sm whitespace-nowrap"
            >
              <span className="font-mono text-[11px] leading-none" aria-hidden="true">TL</span>
              <span>
                Teklif<span className="hidden sm:inline"> oluştur</span>
              </span>
            </button>
          )}
          <input
            ref={fileInputRef}
            type="file"
            accept="image/jpeg,image/png,image/webp,application/pdf,application/msword,application/vnd.openxmlformats-officedocument.wordprocessingml.document"
            onChange={handleFileSelected}
            className="hidden"
          />
          <button
            type="button"
            onClick={() => fileInputRef.current?.click()}
            disabled={uploadingFile}
            aria-label="Dosya ekle"
            title="Dosya ekle"
            className="kashe-tap shrink-0 w-11 h-11 md:w-12 md:h-12 rounded-xl border border-line bg-paper text-ink-72 hover:text-brand-ink hover:border-brand-ink transition flex items-center justify-center disabled:opacity-50"
          >
            {uploadingFile ? (
              <span className="font-mono text-[10px]">...</span>
            ) : (
              <svg width="18" height="18" viewBox="0 0 24 24" fill="none" xmlns="http://www.w3.org/2000/svg">
                <path d="M21.44 11.05l-9.19 9.19a6 6 0 0 1-8.49-8.49l9.19-9.19a4 4 0 0 1 5.66 5.66l-9.2 9.19a2 2 0 0 1-2.83-2.83l8.49-8.48" stroke="currentColor" strokeWidth="1.6" strokeLinecap="round" strokeLinejoin="round" />
              </svg>
            )}
          </button>
          <textarea
            value={body}
            onChange={(e) => {
              const newValue = e.target.value;
              setBody(newValue);
              const hasContent = newValue.trim().length > 0;
              broadcastTyping(hasContent);
              if (typingTimeoutRef.current) {
                clearTimeout(typingTimeoutRef.current);
              }
              if (hasContent) {
                typingTimeoutRef.current = setTimeout(() => {
                  broadcastTyping(false);
                }, 1500);
              }
            }}
            placeholder={
              bekleyenDosya ? 'Açıklama ekle (isteğe bağlı)...' : 'Mesajını yaz...'
            }
            rows={1}
            maxLength={2000}
            onKeyDown={(e) => {
              if (e.key === 'Enter' && !e.shiftKey) {
                e.preventDefault();
                handleSubmit(e);
              }
            }}
            className={`flex-1 px-4 py-3 bg-paper border rounded-xl text-ink placeholder:text-ink-50 focus:outline-none focus:ring-2 transition resize-none text-sm ${
              securityWarning
                ? 'border-brand-ink/50 focus:border-brand-ink focus:ring-brand-ink-08'
                : 'border-line focus:border-brand-ink focus:ring-brand-ink-08'
            }`}
          />
          <button
            type="submit"
            disabled={!canSend}
            className={`kashe-tap shrink-0 px-5 py-3 rounded-xl font-display font-semibold text-sm transition-all whitespace-nowrap ${
              canSend
                ? 'bg-brand-ink text-paper hover:bg-brand-ink-deep shadow-[3px_3px_0_var(--color-brand-ink-12)]'
                : 'bg-brand-ink/40 text-paper cursor-not-allowed'
            }`}
          >
            {uploadingFile ? 'Yükleniyor...' : isPending ? '...' : 'Gönder'}
          </button>
        </div>
      </form>
      )}

      {(isProfessional || isAssignedPro) && (
        <QuoteModal
          // Her aciliste sohbetin guncel secimiyle yeniden kurulur (12-A)
          key={quoteModalOpen ? 'acik' : 'kapali'}
          conversationId={conversationId}
          categorySlug={categorySlug}
          open={quoteModalOpen}
          onClose={() => setQuoteModalOpen(false)}
          varsayilan={teklifVarsayilanlari}
          iller={iller}
          currentUserId={currentUserId}
          onUyari={(mesaj) => setError(mesaj)}
        />
      )}

      <MediaLightbox
        items={lightboxUrl ? [{ url: lightboxUrl, type: 'image' }] : []}
        index={lightboxUrl ? 0 : null}
        onClose={() => setLightboxUrl(null)}
        onNavigate={() => {}}
      />
    </div>
  );
}
