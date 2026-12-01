'use client';

import { useState, useTransition } from 'react';
import Link from 'next/link';
import { useRouter } from 'next/navigation';
import { createProposal } from '@/app/ajans/teklifler/teklif-actions';
import {
  EKIP_DURUM_ETIKETLERI,
  KAYNAK_ETIKETLERI,
  MALIYET_BIRIM_ETIKETLERI,
  MALIYET_BIRIM_SECENEKLERI,
  MALIYET_KAYNAK_ETIKETLERI,
  UYE_DURUM_ETIKETLERI,
  UYE_DURUM_SECENEKLERI,
  marjYuzdesi,
  tutarMetni,
  type EkipRolBloku,
  type EkipSatiri,
  type HavuzSecenegi,
  type KapsamSatiri,
  type MaliyetBirimi,
  type MaliyetSatiri,
  type UyeDurum,
  type UyeKarti,
} from './ekip-data';
import {
  addCrewMemberFromCandidate,
  addCrewMemberFromPool,
  createCrew,
  removeCrewMember,
  setCrewStatus,
  updateCrewMember,
} from './ekip-actions';
import { rolIhtiyaciGuncelle } from './aday-actions';
import { ProfilHizliBakisPenceresi } from '@/app/components/profil-hizli-bakis';
import { useTazelemeBekcisi } from '@/app/lib/tazeleme-bekcisi';
import {
  listCrewCommercials,
  snapshotCrewCommercial,
  upsertCrewCommercial,
} from './ekip-maliyet-actions';

/**
 * FAZ 6 / P2 — "Ekip" bolumu.
 *
 * Yazim RLS ile dogrudan tabloya (action'lar); `pool_origin`/`created_by`
 * GONDERILMEZ (tetikleyici). Ekip `confirmed` kapisi DB'de — panel ayni kontrolu
 * ONCEDEN kapsam ozetiyle gosterir ama karar DB'nin.
 *
 * Ic maliyet karti yalniz kurulus ekibinde ve `canSeeRates` ise RENDER EDILIR;
 * aksi halde DOM'da da yoktur (sunucu `maliyetGorulur` false gonderir).
 */

const BTN_BIRINCIL =
  'kashe-tap px-4 py-2 bg-brand-ink text-paper rounded-lg font-display font-semibold text-sm hover:bg-brand-ink-deep transition-colors disabled:opacity-50';
const BTN_IKINCIL =
  'kashe-tap px-3 py-1.5 border border-line-strong text-ink rounded-lg font-display font-semibold text-xs hover:border-brand-ink hover:text-brand-ink transition-colors disabled:opacity-50';
const ALAN =
  'px-3 py-2 bg-paper border border-line rounded-lg text-sm text-ink focus:border-brand-ink focus:outline-none';

type Onay =
  | { tur: 'uyeCikar'; id: string; ad: string }
  | { tur: 'ekipIptal' }
  | null;

export function EkipPaneli({
  eventId,
  sahip,
  ekip,
  uyeler,
  kapsam,
  rolBloklari,
  rolAdlari,
  kurulusSecenekleri,
  yazabilir,
  havuzdanEklenebilir,
  maliyetGorulur,
  maliyetYazilir,
  teklifYazilir,
  mevcutTeklif,
  etkinlikBasligi,
  rfpAcilabilir = false,
  ajansAdi = null,
  kapali = false,
  sunucuDamgasi,
}: {
  eventId: string;
  /** `events.owner_user_id === user.id` — ekip kurma yalniz sahipte. */
  sahip: boolean;
  ekip: EkipSatiri | null;
  uyeler: UyeKarti[];
  kapsam: KapsamSatiri[];
  rolBloklari: EkipRolBloku[];
  /** slug -> Turkce rol adi (DB hata mesajini cevirmek icin). */
  rolAdlari: Record<string, string>;
  /** `crew.manage` yetkili kuruluslar (ekip kurarken secim). */
  kurulusSecenekleri: { id: string; name: string }[];
  /** Uye ekleme/cikarma ve durum degistirme yetkisi. */
  yazabilir: boolean;
  havuzdanEklenebilir: boolean;
  maliyetGorulur: boolean;
  maliyetYazilir: boolean;
  /** FAZ 7a/P1: kurulus ekibinde teklif acma yetkisi (proposals.manage). */
  teklifYazilir: boolean;
  /** Ekipten acilmis ilk teklif (varsa dugme yerine baglanti). */
  mevcutTeklif: { id: string; title: string; durum: string } | null;
  /** Teklif basligi icin etkinlik basligi. */
  etkinlikBasligi: string;
  /** Alici/kurulus etkinligi + events.manage — "Teklif talebi ac" baglantisi. */
  rfpAcilabilir?: boolean;
  /** Duzeltme 29-A: ajans ekibinde kurulusun adi (kaynak basliklari icin). */
  ajansAdi?: string | null;
  /** Duzeltme 29-C: etkinlik iptal edildi / tamamlandi; ekip salt okunur. */
  kapali?: boolean;
  /** Duzeltme 29-E: sayfanin her sunucu ciziminde degisen damga. */
  sunucuDamgasi: string;
}) {
  const router = useRouter();
  // Duzeltme 29-E: eylem sonrasi tazeleme gelmezse sayfayi yeniden okutur.
  const tazelemeyiBekle = useTazelemeBekcisi(sunucuDamgasi);
  const [isPending, startTransition] = useTransition();
  const [hata, setHata] = useState<string | null>(null);
  const [bilgi, setBilgi] = useState<string | null>(null);
  const [onay, setOnay] = useState<Onay>(null);
  const [kurulusSecimi, setKurulusSecimi] = useState<string>(
    kurulusSecenekleri[0]?.id ?? ''
  );
  /**
   * "Baska rollerdeki kisiler" acik mi; anahtar `<rolId>:<kaynak>`
   * (Duzeltme 01 / #20, Duzeltme 29-A).
   *
   * Kendi kisiler listesi bu rolu TASIYAN kayitlarla baslar; digerleri kapali
   * bir grupta durur. Rolde hic kayit yoksa grup acik baslar (secilecek baska
   * bir sey yok).
   */
  const [rolsuzAcik, setRolsuzAcik] = useState<Record<string, boolean>>({});
  const [notDuzenlenen, setNotDuzenlenen] = useState<string | null>(null);
  // Duzeltme 28-D: uye kartindaki "Profili gor" sayfadan cikarmaz.
  const [hizliBakis, setHizliBakis] = useState<{
    providerId: string;
    ad: string;
  } | null>(null);
  const [notMetni, setNotMetni] = useState('');

  // Ic maliyet karti — tembel yukleme (acilinca tek RPC, tum ekip).
  const [maliyetAcik, setMaliyetAcik] = useState(false);
  const [maliyetler, setMaliyetler] = useState<MaliyetSatiri[] | null>(null);
  const [maliyetHatasi, setMaliyetHatasi] = useState<string | null>(null);
  const [maliyetForm, setMaliyetForm] = useState<{
    memberId: string;
    cost: string;
    basis: MaliyetBirimi;
    clientPrice: string;
    note: string;
  } | null>(null);

  function mesajlariTemizle() {
    setHata(null);
    setBilgi(null);
  }

  // Ekip durumu `confirmed`/`cancelled` ise uye ekleme/cikarma UI'da kilitlenir
  // (DB engellemez; kilit yalniz arayuzde).
  const duzenlenebilir =
    yazabilir && !!ekip && ekip.status !== 'confirmed' && ekip.status !== 'cancelled';

  // ONAYLI kapsam acigi: "tam hizmet" kararinin olcutu (DB tetikleyicisi de
  // onaylilara bakar) — oneri sayilmaz.
  const eksikZorunlu = kapsam.filter(
    (k) => k.zorunlu && k.onaylanan < k.gereken
  );
  const tamHizmet =
    kapsam.some((k) => k.zorunlu) && eksikZorunlu.length === 0;

  /**
   * "Eksik" uyarisi (Duzeltme 01 / #20).
   *
   * Eski metin yalniz onaylilara bakip, aday onerilmis rolu de "eksik" diye
   * yaziyordu — kullanici calismaya baslamis rolu kayip saniyordu. Uyari artik
   * yalniz NE ONAYLI NE ONERILI zorunlu roller icin cikar; ilerleme kaydedilen
   * roller rol basina "0/1 onayli · 1 onerildi" satirinda gorunur.
   */
  const hicIlerlemeyenZorunlu = kapsam.filter(
    (k) => k.zorunlu && k.onaylanan < k.gereken && k.onerilen === 0
  );

  /** Rol basina kisa ilerleme ozeti (ust satir). */
  function kapsamOzeti(k: KapsamSatiri): string {
    const temel = `${k.rolAdi} ${k.onaylanan}/${k.gereken} onaylı`;
    return k.onerilen > 0 ? `${temel} · ${k.onerilen} önerildi` : temel;
  }

  function ekipKur() {
    mesajlariTemizle();
    const orgId =
      kurulusSecenekleri.length > 0
        ? kurulusSecimi || kurulusSecenekleri[0].id
        : null;
    startTransition(async () => {
      const res = await createCrew({ eventId, organizationId: orgId });
      if (!res.success) setHata(res.error);
      else {
        setBilgi('Ekip kuruldu.');
        tazelemeyiBekle();
      }
    });
  }

  function durumDegistir(yeni: 'proposed' | 'confirmed' | 'cancelled') {
    if (!ekip) return;
    mesajlariTemizle();
    startTransition(async () => {
      const res = await setCrewStatus({
        crewId: ekip.id,
        eventId,
        status: yeni,
        rolAdlari,
      });
      if (!res.success) setHata(res.error);
      else {
        setBilgi('Ekip durumu güncellendi.');
        // Duzeltme 08 (#51): basliktaki durum ("Ekip · Taslak") sunucu
        // prop'undan geliyor; eylem `revalidatePath` yaziyor ama istemci
        // agacini kendisi tazelemiyordu — kullanici sayfayi yenileyene kadar
        // eski durumu goruyordu. Bilgi mesaji aynen kalir.
        router.refresh();
        tazelemeyiBekle();
      }
    });
  }

  function adaydanEkle(blok: EkipRolBloku, candidateId: string, providerId: string) {
    if (!ekip) return;
    mesajlariTemizle();
    startTransition(async () => {
      const res = await addCrewMemberFromCandidate({
        crewId: ekip.id,
        eventId,
        roleId: blok.roleId,
        providerId,
        matchCandidateId: candidateId,
        sortOrder: uyeler.length,
      });
      if (!res.success) setHata(res.error);
      else {
        setBilgi('Üye ekibe eklendi.');
        tazelemeyiBekle();
      }
    });
  }

  /**
   * Duzeltme 28-B (Fahri satir 41): rolun kisi sayisi Ekip sekmesinden de
   * degisir (onceden yalniz Adaylar'da). Ayni eylem: `rolIhtiyaciGuncelle`.
   */
  function ihtiyacDegistir(roleId: number, yeni: number) {
    if (yeni < 1 || yeni > 100) return;
    mesajlariTemizle();
    // `router.refresh()` YOK (onizleme turu, 28 Kas): eylem `revalidatePath`
    // yaziyor, sayfa ayni yanitla tazeleniyor. Ayrica yenileme istenince
    // arka arkaya basista sonraki eylemin gecisi takili kaliyor, dugmeler
    // sayfa yenilenene kadar kapali duruyordu (uye eklemedeki gibi birakildi).
    startTransition(async () => {
      const res = await rolIhtiyaciGuncelle({ eventId, roleId, adet: yeni });
      if (!res.success) setHata(res.error);
      else tazelemeyiBekle();
    });
  }

  /** Ajansin kendi kisisini (kurulus kaydi) role ekler (Duzeltme 29-A). */
  function havuzdanEkle(blok: EkipRolBloku, secilen: HavuzSecenegi) {
    if (!ekip) return;
    // Duzeltme 28-A (Fahri satir 43): ayni adla biri bu rolde ekipteyse
    // eklenmez (kayit Kashe uyesine bagli degilse kimlik karsilastirmasi
    // yapilamaz; ad yeterli isaret).
    const adAnahtari = (s: string) => s.trim().toLocaleLowerCase('tr');
    if (
      secilen.ekipte ||
      uyeler.some(
        (u) =>
          u.roleId === blok.roleId && adAnahtari(u.ad) === adAnahtari(secilen.ad)
      )
    ) {
      setHata(`${secilen.ad} bu rolde ekipte zaten var.`);
      return;
    }
    mesajlariTemizle();
    startTransition(async () => {
      const res = await addCrewMemberFromPool({
        crewId: ekip.id,
        eventId,
        roleId: blok.roleId,
        talentRecordId: secilen.recordId,
        sortOrder: uyeler.length,
      });
      if (!res.success) setHata(res.error);
      else {
        setBilgi('Üye ekibe eklendi.');
        tazelemeyiBekle();
      }
    });
  }

  function uyeDurumu(memberId: string, durum: UyeDurum) {
    mesajlariTemizle();
    startTransition(async () => {
      const res = await updateCrewMember({ memberId, eventId, status: durum });
      if (!res.success) setHata(res.error);
      else tazelemeyiBekle();
    });
  }

  function kilitDegistir(memberId: string, kilitli: boolean) {
    mesajlariTemizle();
    startTransition(async () => {
      const res = await updateCrewMember({
        memberId,
        eventId,
        isLocked: !kilitli,
      });
      if (!res.success) setHata(res.error);
      else tazelemeyiBekle();
    });
  }

  function notKaydet(memberId: string) {
    mesajlariTemizle();
    startTransition(async () => {
      const res = await updateCrewMember({ memberId, eventId, note: notMetni });
      if (!res.success) setHata(res.error);
      else {
        setNotDuzenlenen(null);
        setBilgi('Not kaydedildi.');
        tazelemeyiBekle();
      }
    });
  }

  function uyeCikar(memberId: string) {
    mesajlariTemizle();
    startTransition(async () => {
      const res = await removeCrewMember({ memberId, eventId });
      if (!res.success) setHata(res.error);
      else {
        setBilgi('Üye ekipten çıkarıldı.');
        tazelemeyiBekle();
      }
    });
  }

  // FAZ 7a/P1 — ekipten teklif: kalemler DB'de uye basina olusur (rol adi +
  // ic goruntudeki client_price). Teklif yalniz `proposal_create` ile acilir.
  function teklifOlustur() {
    if (!ekip?.organization_id) return;
    mesajlariTemizle();
    startTransition(async () => {
      const res = await createProposal({
        organizationId: ekip.organization_id!,
        title: etkinlikBasligi,
        eventId,
        crewId: ekip.id,
      });
      if (!res.success) {
        setHata(res.error);
        return;
      }
      router.push(`/ajans/teklifler/${res.data!.id}`);
    });
  }

  function maliyetKartiAc() {
    if (!ekip?.organization_id) return;
    setMaliyetHatasi(null);
    if (maliyetAcik) {
      setMaliyetAcik(false);
      return;
    }
    setMaliyetAcik(true);
    startTransition(async () => {
      const res = await listCrewCommercials({
        crewId: ekip.id,
        organizationId: ekip.organization_id!,
      });
      if (res.success) setMaliyetler(res.data ?? []);
      else setMaliyetHatasi(res.error);
    });
  }

  async function maliyetTazele() {
    if (!ekip?.organization_id) return;
    const res = await listCrewCommercials({
      crewId: ekip.id,
      organizationId: ekip.organization_id,
    });
    if (res.success) setMaliyetler(res.data ?? []);
  }

  function varsayilandanAl(memberId: string) {
    if (!ekip?.organization_id) return;
    setMaliyetHatasi(null);
    startTransition(async () => {
      const res = await snapshotCrewCommercial({
        memberId,
        crewId: ekip.id,
        eventId,
        organizationId: ekip.organization_id!,
      });
      if (!res.success) {
        setMaliyetHatasi(res.error);
        return;
      }
      await maliyetTazele();
    });
  }

  function maliyetKaydet() {
    if (!ekip?.organization_id || !maliyetForm) return;
    const tutar = Number(maliyetForm.cost.replace(',', '.'));
    if (!Number.isFinite(tutar) || tutar < 0) {
      setMaliyetHatasi('Maliyet 0 veya daha büyük olmalı.');
      return;
    }
    let musteri: number | null = null;
    if (maliyetForm.clientPrice.trim() !== '') {
      const m = Number(maliyetForm.clientPrice.replace(',', '.'));
      if (!Number.isFinite(m) || m < 0) {
        setMaliyetHatasi('Müşteri fiyatı 0 veya daha büyük olmalı.');
        return;
      }
      musteri = m;
    }
    setMaliyetHatasi(null);
    const girdi = maliyetForm;
    startTransition(async () => {
      const res = await upsertCrewCommercial({
        memberId: girdi.memberId,
        crewId: ekip.id,
        eventId,
        organizationId: ekip.organization_id!,
        agreedCost: tutar,
        basis: girdi.basis,
        clientPrice: musteri,
        note: girdi.note,
      });
      if (!res.success) {
        setMaliyetHatasi(res.error);
        return;
      }
      setMaliyetForm(null);
      await maliyetTazele();
    });
  }

  // ---- Ekip yok ----
  if (!ekip) {
    return (
      <div className="bg-card border border-line rounded-lg p-5">
        <p className="text-sm text-ink-72">
          Bu etkinlik için henüz ekip kurulmadı.
        </p>
        {kapali && (
          <p className="text-sm text-ink-72 mt-1">
            Etkinlik kapalı olduğu için ekip kurulamaz.
          </p>
        )}
        {hata && <p className="text-sm text-danger mt-2">{hata}</p>}
        {sahip && !kapali && (
          <div className="mt-3 flex items-center gap-2 flex-wrap">
            {kurulusSecenekleri.length > 1 && (
              <select
                value={kurulusSecimi}
                onChange={(e) => setKurulusSecimi(e.target.value)}
                className={ALAN}
              >
                {kurulusSecenekleri.map((k) => (
                  <option key={k.id} value={k.id}>
                    {k.name}
                  </option>
                ))}
              </select>
            )}
            <button
              type="button"
              onClick={ekipKur}
              disabled={isPending}
              className={BTN_BIRINCIL}
            >
              {isPending ? 'Kuruluyor…' : 'Ekip kur'}
            </button>
            {kurulusSecenekleri.length === 1 && (
              <span className="text-xs text-ink-50">
                {kurulusSecenekleri[0].name} adına kurulacak
              </span>
            )}
          </div>
        )}
      </div>
    );
  }

  const maliyetMap = new Map(
    (maliyetler ?? []).map((m) => [m.crew_member_id, m])
  );

  // ---- Duzeltme 29-A: rol seritleri ----
  const blokMap = new Map(rolBloklari.map((b) => [b.roleId, b]));
  const kapsamSirali = [...kapsam].sort(
    (a, b) => Number(b.zorunlu) - Number(a.zorunlu)
  );
  const kapsamRolleri = new Set(kapsam.map((k) => k.roleId));
  const kapsamDisiUyeler = uyeler.filter((u) => !kapsamRolleri.has(u.roleId));
  const kendiKisilerAdi = ajansAdi?.trim() || 'Kendi ekibin';

  const ETIKET =
    'font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72';
  const BTN_KUCUK =
    'kashe-tap px-2.5 py-1 border border-line-strong text-ink rounded-md font-display font-semibold text-xs hover:border-brand-ink hover:text-brand-ink transition-colors disabled:opacity-50';
  const BTN_EKLE =
    'kashe-tap px-2.5 py-1 bg-brand-ink text-paper rounded-md font-display font-semibold text-xs hover:bg-brand-ink-deep transition-colors disabled:opacity-50';
  const ROZET_EKIPTE =
    'font-mono text-[9px] uppercase tracking-[0.12em] text-moss bg-moss/10 border border-moss/30 px-1.5 py-0.5 rounded';

  /** Ekipteki uyenin karti; rol seridinde yan yana dizilir. */
  function uyeKarti(u: UyeKarti, rolGoster = false) {
    return (
      <div
        key={u.id}
        className="flex-1 basis-64 min-w-0 max-w-md bg-paper border border-line rounded-lg p-4"
      >
        <div className="flex items-start justify-between gap-2">
          <div className="min-w-0">
            <p className="font-display font-semibold text-ink break-words">
              {u.ad}
            </p>
            <p className="text-xs text-ink-72 mt-0.5">
              {rolGoster ? `${u.rolAdi} · ` : ''}
              {u.ekibinden
                ? 'Ekibinden'
                : (KAYNAK_ETIKETLERI[u.kaynak] ?? u.kaynak)}
              {u.sehir ? ` · ${u.sehir}` : ''}
            </p>
          </div>
          {u.kilitli && (
            <span className="shrink-0 font-mono text-[9px] uppercase tracking-[0.12em] text-ink-72 bg-paper-2 border border-line px-1.5 py-0.5 rounded">
              Kilitli
            </span>
          )}
        </div>
        {u.not && <p className="text-sm text-ink-72 mt-2">Not: {u.not}</p>}

        <div className="mt-3">
          {yazabilir ? (
            <select
              value={u.durum}
              onChange={(e) => uyeDurumu(u.id, e.target.value as UyeDurum)}
              disabled={isPending}
              aria-label={`${u.ad}: durum`}
              className={`${ALAN} w-full`}
            >
              {UYE_DURUM_SECENEKLERI.map((d) => (
                <option key={d} value={d}>
                  {UYE_DURUM_ETIKETLERI[d]}
                </option>
              ))}
            </select>
          ) : (
            <span className={ETIKET}>
              {UYE_DURUM_ETIKETLERI[u.durum] ?? u.durum}
            </span>
          )}
        </div>

        <div className="mt-2 flex items-center gap-1.5 flex-wrap">
          {u.providerId && (
            <button
              type="button"
              onClick={() =>
                setHizliBakis({ providerId: u.providerId!, ad: u.ad })
              }
              className={BTN_KUCUK}
            >
              Profili gör
            </button>
          )}
          {yazabilir && (
            <>
              <button
                type="button"
                onClick={() => kilitDegistir(u.id, u.kilitli)}
                disabled={isPending}
                className={BTN_KUCUK}
              >
                {u.kilitli ? 'Kilidi aç' : 'Kilitle'}
              </button>
              <button
                type="button"
                onClick={() => {
                  setNotDuzenlenen(u.id);
                  setNotMetni(u.not ?? '');
                }}
                className={BTN_KUCUK}
              >
                Not
              </button>
            </>
          )}
          {duzenlenebilir && (
            <button
              type="button"
              onClick={() => setOnay({ tur: 'uyeCikar', id: u.id, ad: u.ad })}
              disabled={isPending}
              className={BTN_KUCUK}
            >
              Çıkar
            </button>
          )}
        </div>

        {notDuzenlenen === u.id && (
          <div className="mt-3 space-y-2">
            <textarea
              value={notMetni}
              onChange={(e) => setNotMetni(e.target.value.slice(0, 2000))}
              rows={2}
              placeholder="Üye notu (isteğe bağlı)"
              className={`${ALAN} w-full`}
            />
            <div className="flex items-center gap-2 flex-wrap">
              <button
                type="button"
                onClick={() => notKaydet(u.id)}
                disabled={isPending}
                className={BTN_BIRINCIL}
              >
                Notu kaydet
              </button>
              <button
                type="button"
                onClick={() => setNotDuzenlenen(null)}
                className={BTN_IKINCIL}
              >
                Vazgeç
              </button>
            </div>
          </div>
        )}

        {onay?.tur === 'uyeCikar' && onay.id === u.id && (
          <div className="mt-3 px-3 py-3 bg-paper-2 border border-line-strong rounded-lg">
            <p className="text-sm text-ink">
              {onay.ad} ekipten çıkarılacak. Emin misin?
            </p>
            <div className="mt-2 flex items-center gap-2 flex-wrap">
              <button
                type="button"
                disabled={isPending}
                onClick={() => {
                  setOnay(null);
                  uyeCikar(u.id);
                }}
                className={BTN_BIRINCIL}
              >
                Çıkar
              </button>
              <button
                type="button"
                onClick={() => setOnay(null)}
                className={BTN_IKINCIL}
              >
                Vazgeç
              </button>
            </div>
          </div>
        )}
      </div>
    );
  }

  /** Ajansin kendi kisisi: ad, isi (rolleri), profil ve ekle. */
  function kendiKisiSatiri(blok: EkipRolBloku, h: HavuzSecenegi) {
    return (
      <li
        key={h.recordId}
        className="flex items-center justify-between gap-2"
      >
        <div className="min-w-0">
          <p className="text-sm text-ink break-words">{h.ad}</p>
          <p className="text-xs text-ink-72 break-words">
            {h.roller.length > 0 ? h.roller.join(', ') : 'Rol girilmemiş'}
          </p>
        </div>
        <div className="flex items-center gap-1.5 shrink-0">
          {h.providerId && (
            <button
              type="button"
              onClick={() =>
                setHizliBakis({ providerId: h.providerId!, ad: h.ad })
              }
              className={BTN_KUCUK}
            >
              Profil
            </button>
          )}
          {h.ekipte ? (
            <span className={ROZET_EKIPTE}>Ekipte</span>
          ) : (
            <button
              type="button"
              onClick={() => havuzdanEkle(blok, h)}
              disabled={isPending}
              aria-label={`${h.ad}: ${blok.rolAdi} rolüne ekle`}
              className={BTN_EKLE}
            >
              Ekle
            </button>
          )}
        </div>
      </li>
    );
  }

  /** Kendi kisiler listesi: bu roldekiler once, digerleri kapali grupta. */
  function kendiKisiListesi(
    blok: EkipRolBloku,
    kisiler: HavuzSecenegi[],
    kaynak: 'acik' | 'kayitli',
    bosMetin: string
  ) {
    if (kisiler.length === 0) {
      return <p className="text-sm text-ink-72 mt-3">{bosMetin}</p>;
    }
    const rolde = kisiler.filter((h) => h.roldeVar);
    const diger = kisiler.filter((h) => !h.roldeVar);
    const anahtar = `${blok.roleId}:${kaynak}`;
    const digerAcik = rolde.length === 0 || rolsuzAcik[anahtar] === true;
    const gorunen = digerAcik ? [...rolde, ...diger] : rolde;
    return (
      <>
        {rolde.length === 0 && (
          <p className="text-xs text-ink-72 mt-3">
            Bu rolde kayıtlı kimse yok; başka rollerdeki kişiler:
          </p>
        )}
        <ul className="mt-3 space-y-2.5 max-h-72 overflow-y-auto pr-1">
          {gorunen.map((h) => kendiKisiSatiri(blok, h))}
        </ul>
        {rolde.length > 0 && diger.length > 0 && (
          <button
            type="button"
            onClick={() =>
              setRolsuzAcik((o) => ({ ...o, [anahtar]: !digerAcik }))
            }
            aria-expanded={digerAcik}
            className="kashe-tap text-xs text-brand-ink hover:underline mt-3"
          >
            {digerAcik
              ? 'Yalnız bu roldekileri göster'
              : `Başka rollerdeki ${diger.length} kişiyi göster`}
          </button>
        )}
      </>
    );
  }

  /** Bir rolun seridi: baslik + ekipteki kisiler + uc kaynaktan ekleme. */
  function rolSeridi(k: KapsamSatiri) {
    const blok = blokMap.get(k.roleId);
    const rolUyeleri = uyeler.filter((u) => u.roleId === k.roleId);
    const kendiAcik = (blok?.havuz ?? []).filter((h) => h.providerId !== null);
    const kendiKayitli = (blok?.havuz ?? []).filter(
      (h) => h.providerId === null
    );
    return (
      <section
        key={k.roleId}
        aria-label={k.rolAdi}
        className="bg-card border border-line rounded-lg overflow-hidden"
      >
        <header className="px-5 py-4 border-b border-line flex items-center justify-between gap-3 flex-wrap">
          <div className="min-w-0">
            <h3 className="font-display font-semibold text-lg text-ink">
              {k.rolAdi}
              {k.onaylanan >= k.gereken && (
                <span className="ml-2 text-moss" aria-hidden="true">
                  ✓
                </span>
              )}
            </h3>
            <p className="text-sm text-ink-72 mt-0.5">
              {k.onaylanan}/{k.gereken} onaylı
              {k.onerilen > 0 ? ` · ${k.onerilen} önerildi` : ''}
              {k.zorunlu ? '' : ' · isteğe bağlı'}
            </p>
          </div>
          {duzenlenebilir && (
            <span
              className="inline-flex items-center gap-1.5 shrink-0 ml-auto"
              aria-label={`${k.rolAdi}: bu rolden kaç kişi`}
            >
              <span className="text-xs text-ink-72">Kaç kişi?</span>
              <button
                type="button"
                onClick={() => ihtiyacDegistir(k.roleId, k.gereken - 1)}
                disabled={isPending || k.gereken <= 1}
                aria-label="Bir azalt"
                className="kashe-tap w-7 h-7 rounded-md border border-line-strong text-ink hover:border-brand-ink hover:text-brand-ink disabled:opacity-40 transition-colors"
              >
                −
              </button>
              <span className="font-mono text-sm text-ink tabular-nums w-6 text-center">
                {k.gereken}
              </span>
              <button
                type="button"
                onClick={() => ihtiyacDegistir(k.roleId, k.gereken + 1)}
                disabled={isPending || k.gereken >= 100}
                aria-label="Bir artır"
                className="kashe-tap w-7 h-7 rounded-md border border-line-strong text-ink hover:border-brand-ink hover:text-brand-ink disabled:opacity-40 transition-colors"
              >
                +
              </button>
            </span>
          )}
        </header>

        <div className="px-5 py-4">
          <p className={`${ETIKET} mb-3`}>Ekipte · {rolUyeleri.length}</p>
          {rolUyeleri.length === 0 ? (
            <p className="text-sm text-ink-72">
              Bu rolde henüz kimse yok.
              {duzenlenebilir ? ' Aşağıdaki listelerden ekle.' : ''}
            </p>
          ) : (
            <div className="flex gap-3 flex-wrap">
              {rolUyeleri.map((u) => uyeKarti(u))}
            </div>
          )}
        </div>

        {duzenlenebilir && blok && (
          <div className="px-5 py-4 border-t border-line bg-paper-2">
            <p className={`${ETIKET} mb-3`}>Bu role ekle</p>
            <div
              className={
                // Bulgu 186: 1024 px'te (yan menu acikken) uc sutun sikisiyordu;
                // uc sutun 1280'den itibaren, arada iki sutun.
                havuzdanEklenebilir
                  ? 'grid grid-cols-1 md:grid-cols-2 xl:grid-cols-3 gap-3'
                  : 'grid grid-cols-1 gap-3'
              }
            >
              <div className="bg-card border border-line rounded-lg p-4 min-w-0">
                <p className="font-display font-semibold text-sm text-ink">
                  Kashe önerileri
                </p>
                <p className="text-xs text-ink-72 mt-0.5">
                  Eşleştirmenin bu rol için önerdiği profesyoneller.
                </p>
                {blok.adaylar.length === 0 ? (
                  <p className="text-sm text-ink-72 mt-3">
                    Bu rol için öneri yok; Adaylar sekmesinde eşleştirme
                    çalıştır.
                  </p>
                ) : (
                  <ul className="mt-3 space-y-2.5 max-h-72 overflow-y-auto pr-1">
                    {blok.adaylar.map((a) => (
                      <li
                        key={a.candidateId}
                        className="flex items-center justify-between gap-2"
                      >
                        <div className="min-w-0">
                          <p className="text-sm text-ink break-words">{a.ad}</p>
                          <p className="text-xs text-ink-72 flex items-center gap-1.5 flex-wrap">
                            <span>%{a.uyum} uyum</span>
                            {a.ekibinden && (
                              <span className="font-mono text-[9px] uppercase tracking-[0.12em] text-brand-ink bg-brand-ink/8 px-1.5 py-0.5 rounded">
                                Ekibinden
                              </span>
                            )}
                          </p>
                        </div>
                        <div className="flex items-center gap-1.5 shrink-0">
                          <button
                            type="button"
                            onClick={() =>
                              setHizliBakis({
                                providerId: a.providerId,
                                ad: a.ad,
                              })
                            }
                            className={BTN_KUCUK}
                          >
                            Profil
                          </button>
                          {a.ekipte ? (
                            <span className={ROZET_EKIPTE}>Ekipte</span>
                          ) : (
                            <button
                              type="button"
                              onClick={() =>
                                adaydanEkle(blok, a.candidateId, a.providerId)
                              }
                              disabled={isPending}
                              aria-label={`${a.ad}: ${blok.rolAdi} rolüne ekle`}
                              className={BTN_EKLE}
                            >
                              Ekle
                            </button>
                          )}
                        </div>
                      </li>
                    ))}
                  </ul>
                )}
              </div>

              {havuzdanEklenebilir && (
                <div className="bg-card border border-line rounded-lg p-4 min-w-0">
                  <p className="font-display font-semibold text-sm text-ink break-words">
                    {kendiKisilerAdi} profesyonelleri
                  </p>
                  <p className="text-xs text-ink-72 mt-0.5">
                    Ekibinden, Kashe&apos;de açık profili olanlar.
                  </p>
                  {kendiKisiListesi(
                    blok,
                    kendiAcik,
                    'acik',
                    'Ekibinde Kashe profili yayında olan kimse yok.'
                  )}
                </div>
              )}

              {havuzdanEklenebilir && (
                <div className="bg-card border border-line rounded-lg p-4 min-w-0 md:col-span-2 xl:col-span-1">
                  <p className="font-display font-semibold text-sm text-ink break-words">
                    {kendiKisilerAdi} kayıtlı kişileri
                  </p>
                  <p className="text-xs text-ink-72 mt-0.5">
                    Yalnız senin kuruluşunun gördüğü kayıtlar; Kashe&apos;de
                    açık profilleri yok.
                  </p>
                  {kendiKisiListesi(
                    blok,
                    kendiKayitli,
                    'kayitli',
                    'Kuruluşunda kayıtlı başka kimse yok.'
                  )}
                  <Link
                    href="/ajans/havuz"
                    className="kashe-tap inline-block text-xs text-brand-ink hover:underline mt-3"
                  >
                    Kişileri düzenle →
                  </Link>
                </div>
              )}
            </div>
          </div>
        )}
      </section>
    );
  }

  return (
    <div className="space-y-4">
      {/* Ust satir: ekip durumu + gecisler */}
      <div className="bg-card border border-line rounded-lg p-5">
        <div className="flex items-start justify-between gap-4 flex-wrap">
          <div className="min-w-0">
            <p className="text-sm text-ink">
              {ekip.name} ·{' '}
              {EKIP_DURUM_ETIKETLERI[ekip.status] ?? ekip.status} ·{' '}
              {ekip.organization_id ? 'Kuruluş ekibi' : 'Bireysel ekip'}
            </p>
            <p className="text-sm text-ink-72 mt-1">{uyeler.length} üye</p>
            {/* Duzeltme 01 (#20): "zorunlu roller eksik" yerine rol basina
                ilerleme (onayli / onerilen ayri). */}
            {!tamHizmet && eksikZorunlu.length > 0 && (
              <p className="text-sm text-ink-72 mt-0.5">
                {eksikZorunlu.map(kapsamOzeti).join(' · ')}
              </p>
            )}
          </div>

          {yazabilir && (
            <div className="flex items-center gap-2 flex-wrap">
              {ekip.status === 'draft' && (
                <button
                  type="button"
                  onClick={() => durumDegistir('proposed')}
                  disabled={isPending}
                  className={BTN_IKINCIL}
                >
                  Öneriye çevir
                </button>
              )}
              {ekip.status !== 'confirmed' && ekip.status !== 'cancelled' && (
                <button
                  type="button"
                  onClick={() => durumDegistir('confirmed')}
                  disabled={isPending}
                  className={BTN_BIRINCIL}
                >
                  Onayla
                </button>
              )}
              {/* Duzeltme 28-B (Fahri satir 41): onayli ekipte uye ve sayi
                  kilitli; kilidi acmanin yolu yoktu. */}
              {ekip.status === 'confirmed' && (
                <button
                  type="button"
                  onClick={() => durumDegistir('proposed')}
                  disabled={isPending}
                  className={BTN_IKINCIL}
                >
                  Düzenlemeye aç
                </button>
              )}
              {ekip.status !== 'cancelled' && (
                <button
                  type="button"
                  onClick={() => setOnay({ tur: 'ekipIptal' })}
                  disabled={isPending}
                  className={BTN_IKINCIL}
                >
                  İptal et
                </button>
              )}
            </div>
          )}
        </div>

        {/* FAZ 7a/P1 — ekipten teklif (yalniz kurulus ekibi + proposals.manage) */}
        {ekip.organization_id && (teklifYazilir || mevcutTeklif) && (
          <div className="mt-3 pt-3 border-t border-line flex items-center gap-2 flex-wrap">
            {mevcutTeklif ? (
              <Link
                href={`/ajans/teklifler/${mevcutTeklif.id}`}
                className="kashe-tap text-sm text-brand-ink hover:underline"
              >
                Teklif: {mevcutTeklif.title} · {mevcutTeklif.durum}
              </Link>
            ) : (
              <button
                type="button"
                onClick={teklifOlustur}
                disabled={isPending}
                className={BTN_IKINCIL}
              >
                Teklif oluştur
              </button>
            )}
          </div>
        )}
        {hata && <p className="text-sm text-danger mt-3">{hata}</p>}
        {bilgi && <p className="text-sm text-moss mt-3">{bilgi}</p>}

        {onay?.tur === 'ekipIptal' && (
          <div className="mt-3 px-4 py-3 bg-paper border border-line-strong rounded-lg flex items-center justify-between gap-4 flex-wrap">
            <p className="text-sm text-ink">
              Ekip iptal edilecek. Emin misin?
            </p>
            <div className="flex items-center gap-2 flex-wrap">
              <button
                type="button"
                disabled={isPending}
                onClick={() => {
                  setOnay(null);
                  durumDegistir('cancelled');
                }}
                className={BTN_BIRINCIL}
              >
                İptal et
              </button>
              <button
                type="button"
                onClick={() => setOnay(null)}
                className={BTN_IKINCIL}
              >
                Vazgeç
              </button>
            </div>
          </div>
        )}
      </div>

      {/* Duzeltme 29-A (Fahri satir 43, 44): rol basina SERIT. Baslikta rol,
          ilerleme ve kisi sayisi; altinda ekipteki kisiler (yan yana); en altta
          UC ayri kaynak: Kashe onerileri, ajansin Kashe'de acik profili olan
          kisileri, ajansin yalniz kendi kaydinda duran kisileri. Secim kutusu
          kalkti: her kisi satirinda isi (rolleri) ve "Ekle" dugmesi gorunur. */}
      {(kapsam.length > 0 || uyeler.length > 0) && (
        <div className="flex items-center justify-between gap-3 flex-wrap pt-2">
          <p className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72">
            Roller ve ekip
          </p>
          {tamHizmet ? (
            <span className="font-mono text-[10px] uppercase tracking-[0.12em] text-paper bg-brand-ink px-2 py-0.5 rounded">
              Tam hizmet
            </span>
          ) : (
            hicIlerlemeyenZorunlu.length > 0 && (
              <span className="text-xs text-ink-72">
                Eksik: {hicIlerlemeyenZorunlu.map((k) => k.rolAdi).join(', ')}
              </span>
            )
          )}
        </div>
      )}
      {kapali && (
        <p className="text-sm text-ink-72 bg-paper-2 border border-line rounded-lg px-4 py-3">
          Etkinlik kapalı (iptal edildi ya da tamamlandı): ekip yalnız
          görüntülenir.
        </p>
      )}
      {!kapali && ekip.status === 'confirmed' && yazabilir && (
        <p className="text-sm text-ink-72 bg-paper-2 border border-line rounded-lg px-4 py-3">
          Ekip onaylı: üye eklemek, çıkarmak ya da kişi sayısını değiştirmek
          için önce yukarıdaki &quot;Düzenlemeye aç&quot; düğmesine bas.
        </p>
      )}

      {kapsam.length === 0 && uyeler.length === 0 && (
        <div className="bg-card border border-line rounded-lg p-5 text-sm text-ink-72">
          Ekipte henüz üye yok.
        </div>
      )}

      {kapsamSirali.map((k) => rolSeridi(k))}

      {kapsamDisiUyeler.length > 0 && (
        <section
          aria-label="Kapsam dışındaki üyeler"
          className="bg-card border border-line rounded-lg overflow-hidden"
        >
          <header className="px-5 py-4 border-b border-line">
            <h3 className="font-display font-semibold text-lg text-ink">
              Kapsam dışındaki üyeler
            </h3>
            <p className="text-sm text-ink-72 mt-0.5">
              Rolü etkinliğin ihtiyaç listesinden çıkarılmış üyeler.
            </p>
          </header>
          <div className="px-5 py-4 flex gap-3 flex-wrap">
            {kapsamDisiUyeler.map((u) => uyeKarti(u, true))}
          </div>
        </section>
      )}

      {/* Ajans adaylari ekibe eklenmez (ekip = tekil profesyoneller).
          Ajansla calismanin yolu teklif talebi; faz adi arayuzde gecmez. */}
      {duzenlenebilir && rolBloklari.length > 0 && rfpAcilabilir && (
        <p className="text-xs text-ink-50">
          Ajansla çalışmak için:{' '}
          <Link
            href={`/kurumsal/rfp?etkinlik=${eventId}`}
            className="text-brand-ink hover:underline"
          >
            Teklif talebi aç →
          </Link>
        </p>
      )}

      {/* Gizli ic maliyet — yalniz kurulus ekibi + commercial.view */}
      {maliyetGorulur && ekip.organization_id && (
        <div className="bg-card border border-line rounded-lg p-5">
          <div className="flex items-center justify-between gap-3 flex-wrap">
            <p className="font-display font-semibold text-ink">İç maliyet</p>
            <div className="flex items-center gap-2 flex-wrap">
              <span className="font-mono text-[10px] uppercase tracking-[0.14em] text-ink-72 bg-paper-2 border border-line px-2 py-0.5 rounded">
                Gizli — yalnız ticari yetkililer görür
              </span>
              <button
                type="button"
                onClick={maliyetKartiAc}
                className={BTN_IKINCIL}
              >
                {maliyetAcik ? 'Kapat' : 'Aç'}
              </button>
            </div>
          </div>

          {maliyetAcik && (
            <div className="mt-4 space-y-3">
              {maliyetHatasi && (
                <p className="text-sm text-danger">{maliyetHatasi}</p>
              )}
              {maliyetler === null ? (
                <p className="text-sm text-ink-72">Yükleniyor…</p>
              ) : uyeler.length === 0 ? (
                <p className="text-sm text-ink-72">Ekipte üye yok.</p>
              ) : (
                uyeler.map((u) => {
                  const m = maliyetMap.get(u.id);
                  const marj = marjYuzdesi(m?.margin_rate);
                  return (
                    <div
                      key={u.id}
                      className="border border-line rounded-lg p-4"
                    >
                      <div className="flex items-start justify-between gap-3 flex-wrap">
                        <div className="min-w-0">
                          <p className="text-sm text-ink">
                            {u.ad} · {u.rolAdi}
                          </p>
                          {m ? (
                            <p className="text-sm text-ink-72 mt-0.5">
                              {tutarMetni(m.agreed_cost, m.currency)} ·{' '}
                              {MALIYET_BIRIM_ETIKETLERI[m.cost_basis] ??
                                m.cost_basis}
                              {m.client_price != null
                                ? ` · müşteri ${tutarMetni(m.client_price, m.currency)}`
                                : ''}
                              {marj !== null ? ` · marj %${marj}` : ''}
                              {m.markup_amount != null
                                ? ` (${tutarMetni(m.markup_amount, m.currency)})`
                                : ''}
                              {' · '}
                              {MALIYET_KAYNAK_ETIKETLERI[m.rate_source] ??
                                m.rate_source}
                            </p>
                          ) : (
                            <p className="text-sm text-ink-72 mt-0.5">
                              Maliyet girilmedi.
                            </p>
                          )}
                          {m?.private_note && (
                            <p className="text-sm text-ink-72 mt-1">
                              Not: {m.private_note}
                            </p>
                          )}
                        </div>

                        {maliyetYazilir && (
                          <div className="flex items-center gap-2 flex-wrap">
                            {u.havuzKaydiVar && (
                              <button
                                type="button"
                                onClick={() => varsayilandanAl(u.id)}
                                disabled={isPending}
                                className={BTN_IKINCIL}
                              >
                                Varsayılan orandan al
                              </button>
                            )}
                            <button
                              type="button"
                              onClick={() =>
                                setMaliyetForm({
                                  memberId: u.id,
                                  cost: m ? String(m.agreed_cost) : '',
                                  basis: (MALIYET_BIRIM_SECENEKLERI.includes(
                                    (m?.cost_basis ?? '') as MaliyetBirimi
                                  )
                                    ? m!.cost_basis
                                    : 'per_job') as MaliyetBirimi,
                                  clientPrice:
                                    m?.client_price != null
                                      ? String(m.client_price)
                                      : '',
                                  note: m?.private_note ?? '',
                                })
                              }
                              className={BTN_IKINCIL}
                            >
                              Elle gir / güncelle
                            </button>
                          </div>
                        )}
                      </div>

                      {maliyetYazilir && maliyetForm?.memberId === u.id && (
                        <div className="mt-3 grid grid-cols-1 sm:grid-cols-2 lg:grid-cols-4 gap-3">
                          <input
                            type="text"
                            inputMode="decimal"
                            value={maliyetForm.cost}
                            onChange={(e) =>
                              setMaliyetForm({
                                ...maliyetForm,
                                cost: e.target.value,
                              })
                            }
                            placeholder="Maliyet (TL)"
                            className={ALAN}
                          />
                          <select
                            value={maliyetForm.basis}
                            onChange={(e) =>
                              setMaliyetForm({
                                ...maliyetForm,
                                basis: e.target.value as MaliyetBirimi,
                              })
                            }
                            className={ALAN}
                          >
                            {MALIYET_BIRIM_SECENEKLERI.map((b) => (
                              <option key={b} value={b}>
                                {MALIYET_BIRIM_ETIKETLERI[b]}
                              </option>
                            ))}
                          </select>
                          <input
                            type="text"
                            inputMode="decimal"
                            value={maliyetForm.clientPrice}
                            onChange={(e) =>
                              setMaliyetForm({
                                ...maliyetForm,
                                clientPrice: e.target.value,
                              })
                            }
                            placeholder="Müşteri fiyatı (isteğe bağlı)"
                            className={ALAN}
                          />
                          <input
                            type="text"
                            value={maliyetForm.note}
                            onChange={(e) =>
                              setMaliyetForm({
                                ...maliyetForm,
                                note: e.target.value,
                              })
                            }
                            placeholder="Not (isteğe bağlı)"
                            className={ALAN}
                          />
                          <div className="sm:col-span-2 lg:col-span-4 flex items-center gap-2 flex-wrap">
                            <button
                              type="button"
                              onClick={maliyetKaydet}
                              disabled={isPending}
                              className={BTN_BIRINCIL}
                            >
                              Kaydet
                            </button>
                            <button
                              type="button"
                              onClick={() => setMaliyetForm(null)}
                              className={BTN_IKINCIL}
                            >
                              Vazgeç
                            </button>
                          </div>
                        </div>
                      )}
                    </div>
                  );
                })
              )}
            </div>
          )}
        </div>
      )}
      {hizliBakis && (
        <ProfilHizliBakisPenceresi
          providerId={hizliBakis.providerId}
          ad={hizliBakis.ad}
          onKapat={() => setHizliBakis(null)}
        />
      )}
    </div>
  );
}
