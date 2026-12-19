'use client';

import {
  Component,
  useState,
  useEffect,
  useRef,
  useCallback,
  useMemo,
} from 'react';
import { useMedyaSorgusu } from '@/app/lib/istemci-kancalari';
import type { ReactNode, ErrorInfo } from 'react';
import { useRouter } from 'next/navigation';
import { Canvas, useFrame, useThree } from '@react-three/fiber';
import { useTexture } from '@react-three/drei';
import * as THREE from 'three';
import { HeroCollage } from './hero-collage';

/* Hover etiketi için kart meta: kategori adı + keşfet arama terimi.
   NOT: /kesfet 'kategori' param'ı NUMERIC ID ister (slug değil). Bu yüzden
   click-through 'q' (metin arama) kullanır — q, kategori adını (name_tr) de
   arar, böylece doğru filtreli sayfaya gider. */
type CardMeta = { src: string; kategori: string; q: string };

/* ─── LAYOUT: satırlı huni-davul (ref: studiodialect) ─── */
const LAYOUT = 'sik' as 'sik' | 'ferah'; // tek sabitle anında geçiş

const PRESETS = {
  // kenar-kenara KAPALI duvar, referans yoğunluğu
  sik: {
    ROWS: 4, COLS: 16, ROW_GAP: 1.25, ANGLE_OFFSET: 0.28,
    RADIUS_TOP: 3.1, RADIUS_BOTTOM: 2.6, FILL: 1.03,
    CAM_Z: 8.5, FOG_NEAR: 7.5, FOG_FAR: 13,
  },
  // biraz daha ferah ama yine kapalı duvar
  ferah: {
    ROWS: 3, COLS: 9, ROW_GAP: 1.45, ANGLE_OFFSET: 0.4,
    RADIUS_TOP: 3.3, RADIUS_BOTTOM: 2.6, FILL: 1.0,
    CAM_Z: 8, FOG_NEAR: 7, FOG_FAR: 12.5,
  },
} as const;

const P = PRESETS[LAYOUT];
const {
  ROWS, COLS, ROW_GAP, ANGLE_OFFSET,
  RADIUS_TOP, RADIUS_BOTTOM, FILL,
  CAM_Z, FOG_NEAR, FOG_FAR,
} = P;

const ASPECT = 1.25;         // kart oran (h = w × 1.25) → 4:5
const BASE_TILT_X = 0.12;    // taban tilt — neredeyse göz hizası (top değil duvar)
const FOV = 42;              // kamera görüş açısı
const BORDER = 0.025;        // beyaz bordür kalınlığı (her kenar — ince polaroid)

/* Ortası delik beyaz çerçeve — fotoğrafla ÇAKIŞMAZ, iki yüzden de doğru görünür.
   Boyut artık per-row türetildiği için satır başına bir geo üretilir. */
function makeFrameGeo(cardW: number, cardH: number) {
  const FW = cardW + BORDER * 2;
  const FH = cardH + BORDER * 2;
  const shape = new THREE.Shape();
  shape.moveTo(-FW / 2, -FH / 2);
  shape.lineTo(FW / 2, -FH / 2);
  shape.lineTo(FW / 2, FH / 2);
  shape.lineTo(-FW / 2, FH / 2);
  shape.lineTo(-FW / 2, -FH / 2);
  const hole = new THREE.Path();
  hole.moveTo(-cardW / 2, -cardH / 2);
  hole.lineTo(cardW / 2, -cardH / 2);
  hole.lineTo(cardW / 2, cardH / 2);
  hole.lineTo(-cardW / 2, cardH / 2);
  hole.lineTo(-cardW / 2, -cardH / 2);
  shape.holes.push(hole);
  return new THREE.ShapeGeometry(shape);
}

/* DUVAR GORSELLERI (Duzeltme 35; Fahri satir 9, Sorular 10 ve 15).
   32 gorsel, 23 kategorinin HEPSINDEN (en gorsel dokuz kategoriden ikiser).
   Kaynak ve fotografcilar: docs/sahne/duvar-adaylari.json (Unsplash Lisansi).
   SIRA ONEMLI: liste SATIR SATIR yazilir (4 satir x 8 gorsel). Her gorsel kendi
   satirinda iki kez, davulun KARSILIKLI iki yuzunde durur (sutun c ve c + 8);
   kamera davulun yaklasik 139 derecelik on yayini gordugu icin ayni gorsel ayni
   anda iki kez gorunmez. Komsu kartlar acik / koyu ve farkli konu olacak
   sekilde dizildi; ayni kategorinin iki gorseli ayri satirlarda. */
const BASE_IMAGES: CardMeta[] = [
  // satir 1
  { src: '/images/hero/duvar/dj-1.webp', kategori: 'DJ', q: 'DJ' },
  { src: '/images/hero/duvar/hostes-1.webp', kategori: 'Hostes', q: 'Hostes' },
  { src: '/images/hero/duvar/ses-isik-1.webp', kategori: 'Ses & Işık', q: 'Ses & Işık' },
  { src: '/images/hero/duvar/fotografci-2.webp', kategori: 'Fotoğrafçı', q: 'Fotoğrafçı' },
  { src: '/images/hero/duvar/akrobat-1.webp', kategori: 'Akrobat', q: 'Akrobat' },
  { src: '/images/hero/duvar/organizasyon-1.webp', kategori: 'Organizasyon', q: 'Organizasyon' },
  { src: '/images/hero/duvar/stand-up-komedyen-1.webp', kategori: 'Stand-up Komedyen', q: 'Stand-up' },
  { src: '/images/hero/duvar/sac-makyaj-styling-2.webp', kategori: 'Saç & Makyaj & Styling', q: 'Makyaj' },
  // satir 2
  { src: '/images/hero/duvar/muzisyen-1.webp', kategori: 'Müzisyen', q: 'Müzisyen' },
  { src: '/images/hero/duvar/videograf-1.webp', kategori: 'Videograf', q: 'Videograf' },
  { src: '/images/hero/duvar/illuzyonist-1.webp', kategori: 'İllüzyonist', q: 'İllüzyonist' },
  { src: '/images/hero/duvar/dansci-2.webp', kategori: 'Dansçı', q: 'Dansçı' },
  { src: '/images/hero/duvar/canli-yayin-1.webp', kategori: 'Canlı Yayın', q: 'Canlı Yayın' },
  { src: '/images/hero/duvar/tercuman-1.webp', kategori: 'Tercüman', q: 'Tercüman' },
  { src: '/images/hero/duvar/oyuncu-1.webp', kategori: 'Oyuncu', q: 'Oyuncu' },
  { src: '/images/hero/duvar/drone-pilotu-1.webp', kategori: 'Drone Pilotu', q: 'Drone' },
  // satir 3
  { src: '/images/hero/duvar/fotografci-1.webp', kategori: 'Fotoğrafçı', q: 'Fotoğrafçı' },
  { src: '/images/hero/duvar/organizasyon-2.webp', kategori: 'Organizasyon', q: 'Organizasyon' },
  { src: '/images/hero/duvar/akrobat-2.webp', kategori: 'Akrobat', q: 'Akrobat' },
  { src: '/images/hero/duvar/karikaturist-1.webp', kategori: 'Karikatürist', q: 'Karikatürist' },
  { src: '/images/hero/duvar/dj-2.webp', kategori: 'DJ', q: 'DJ' },
  { src: '/images/hero/duvar/model-1.webp', kategori: 'Model', q: 'Model' },
  { src: '/images/hero/duvar/sunucu-1.webp', kategori: 'Sunucu', q: 'Sunucu' },
  { src: '/images/hero/duvar/etkinlik-koordinatoru-1.webp', kategori: 'Etkinlik Koordinatörü', q: 'Koordinatör' },
  // satir 4
  { src: '/images/hero/duvar/ses-isik-2.webp', kategori: 'Ses & Işık', q: 'Ses & Işık' },
  { src: '/images/hero/duvar/konusmaci-1.webp', kategori: 'Konuşmacı', q: 'Konuşmacı' },
  { src: '/images/hero/duvar/sac-makyaj-styling-1.webp', kategori: 'Saç & Makyaj & Styling', q: 'Makyaj' },
  { src: '/images/hero/duvar/videograf-2.webp', kategori: 'Videograf', q: 'Videograf' },
  { src: '/images/hero/duvar/palyaco-1.webp', kategori: 'Palyaço', q: 'Palyaço' },
  { src: '/images/hero/duvar/muzisyen-2.webp', kategori: 'Müzisyen', q: 'Müzisyen' },
  { src: '/images/hero/duvar/influencer-1.webp', kategori: 'Influencer', q: 'Influencer' },
  { src: '/images/hero/duvar/dansci-1.webp', kategori: 'Dansçı', q: 'Dansçı' },
];
const IMAGE_SRCS = BASE_IMAGES.map((b) => b.src);

/* ─── WebGL yetenek probu: geçici canvas'ta context al — yoksa Canvas HİÇ kurulmaz ─── */
function probeWebGL(): boolean {
  if (typeof document === 'undefined') return true; // SSR: iyimser; client'ta yeniden bakılır
  try {
    const c = document.createElement('canvas');
    return !!(
      c.getContext('webgl2') ||
      c.getContext('webgl') ||
      c.getContext('experimental-webgl')
    );
  } catch {
    return false;
  }
}

/* ─── Error Boundary: R3F/WebGL hata fırlatırsa placeholder'a düş + üst state'i bilgilendir ─── */
class Hero3DErrorBoundary extends Component<
  { children: ReactNode; fallback: ReactNode; onError?: () => void },
  { hasError: boolean }
> {
  constructor(props: { children: ReactNode; fallback: ReactNode; onError?: () => void }) {
    super(props);
    this.state = { hasError: false };
  }
  static getDerivedStateFromError() {
    return { hasError: true };
  }
  componentDidCatch(_: Error, __: ErrorInfo) {
    // Üst bileşen tam-opaklık placeholder'a geçsin (fade-in sarmalayıcısı içinde kalmasın)
    this.props.onError?.();
  }
  render() {
    if (this.state.hasError) return this.props.fallback;
    return this.props.children;
  }
}

/* ─── Tek kart mesh ─── */
function SpiralCard({
  texture,
  angle,
  yPos,
  radius,
  cardW,
  cardH,
  frameGeo,
  meta,
  index,
  hovered,
  onOver,
  onOut,
  onClick,
}: {
  texture: THREE.Texture;
  angle: number;
  yPos: number;
  radius: number;
  cardW: number;
  cardH: number;
  frameGeo: THREE.ShapeGeometry;
  meta: CardMeta;
  index: number;
  hovered: boolean;
  onOver: (meta: CardMeta, clientX: number, clientY: number) => void;
  onOut: () => void;
  onClick: (meta: CardMeta) => void;
}) {
  const x = Math.sin(angle) * radius;
  const z = Math.cos(angle) * radius;
  const rotY = angle + Math.PI; // tanjant: radyal dışa bakış (duvar)

  /* Derinlik hissi: scale ile (geniş aralık → arka kartlar küçük kalır, temiz derinlik) */
  const depthFactor = (Math.cos(angle) + 1) / 2; // 0..1
  const baseScale = 0.72 + depthFactor * 0.33; // 0.72 (arka) → 1.05 (ön)
  const scale = hovered ? baseScale * 1.05 : baseScale; // hover'da ince vurgu

  const imgMat = useMemo(() => {
    const m = new THREE.MeshBasicMaterial({
      map: texture,
      transparent: false, // OPAK → depthWrite güvenilir, polygonOffset düzgün
      opacity: 1,
      depthWrite: true,
      toneMapped: false, // ACES tone mapping'i kapat → renkler canlı
      side: THREE.DoubleSide, // tüpün içi + dışı texture gösterir
    });
    return m;
  }, [texture]);

  const borderMat = useMemo(
    () =>
      new THREE.MeshBasicMaterial({
        color: '#ffffff',
        transparent: false,
        opacity: 1,
        depthWrite: true,
        toneMapped: false,
        side: THREE.DoubleSide,
      }),
    []
  );

  return (
    <group
      position={[x, yPos, z]}
      rotation={[0, rotY, 0]}
      scale={scale}
      onPointerOver={(e) => {
        e.stopPropagation();
        onOver(meta, e.nativeEvent.clientX, e.nativeEvent.clientY);
      }}
      onPointerMove={(e) => {
        e.stopPropagation();
        onOver(meta, e.nativeEvent.clientX, e.nativeEvent.clientY); // pill imleci takip eder
      }}
      onPointerOut={(e) => {
        e.stopPropagation();
        onOut();
      }}
      onClick={(e) => {
        e.stopPropagation();
        onClick(meta);
      }}
    >
      {/* Ortası delik beyaz çerçeve — doğal depth sıralaması (manuel renderOrder yok) */}
      <mesh geometry={frameGeo}>
        <primitive object={borderMat} attach="material" />
      </mesh>
      {/* Fotoğraf — delik iç ölçüsünün %99'u (ince hairline bordür payı, taşma yok),
          deliğin hafif gerisinde (-0.006). Doğal depth → öne fırlamaz. */}
      <mesh position={[0, 0, -0.006]}>
        <planeGeometry args={[cardW * 0.99, cardH * 0.99]} />
        <primitive object={imgMat} attach="material" />
      </mesh>
    </group>
  );
}

/* ─── Spiral grup + animasyon ─── */
function SpiralScene({
  reducedMotion,
  isMobile,
  onFirstFrame,
  onHover,
  onHoverOut,
  onPick,
}: {
  reducedMotion: boolean;
  isMobile: boolean;
  onFirstFrame: () => void;
  onHover: (meta: CardMeta, clientX: number, clientY: number) => void;
  onHoverOut: () => void;
  onPick: (meta: CardMeta) => void;
}) {
  const interactive = !isMobile; // mobilde hover/tıklama/parallax KAPALI
  const noop = () => {};
  const firstFrameRef = useRef(false); // ilk çizilen frame'de fade-in tetikler
  const groupRef = useRef<THREE.Group>(null!);
  const mouseRef = useRef({ x: 0, y: 0 });
  const insideRef = useRef(false); // imleç canvas üzerinde mi
  const tiltRef = useRef({ x: 0, z: 0 }); // parallax eğimi (öne-arkaya + sağa-sola)
  const spinVelRef = useRef(0); // scroll-itme ivmesi (sönümlü)
  const [hoveredIdx, setHoveredIdx] = useState<number | null>(null);
  const { gl } = useThree();

  /* Benzersiz texture'lari yukle (BASE_IMAGES kadar) */
  const baseTextures = useTexture(IMAGE_SRCS);

  /* Textures optimize — mipmap kapat + sRGB renk uzayı (canlı renk) */
  useMemo(() => {
    const arr = Array.isArray(baseTextures) ? baseTextures : [baseTextures];
    arr.forEach((t) => {
      t.minFilter = THREE.LinearFilter;
      t.generateMipmaps = false;
      t.colorSpace = THREE.SRGBColorSpace;
    });
  }, [baseTextures]);

  /* SATIRLI KAPALI DAVUL DUVARI: ROWS satır × COLS sütun.
     Kart genişliği her satırın ÇEVRESİNDEN türetilir → kenar-kenara kapalı duvar:
       cardW = (2π·rowRadius / COLS) × FILL  (FILL>1 → komşular azıcık örter, delik yok)
       cardH = cardW × ASPECT (4:5)
     Üst satır geniş yarıçap → geniş kartlar; alt dar → küçük (huni doğal).
     Gorsel dagitimi (Duzeltme 35): gorsel sayisi ROWS × COLS / 2 ise her satir
     kendi COLS / 2 gorselini iki kez, KARSILIKLI yuzlerde tasir (ayni gorsel
     ayni anda iki kez gorunmez). Sayi tutmuyorsa eski adimli dagitima doner. */
  const cards = useMemo(() => {
    const texArr = Array.isArray(baseTextures) ? baseTextures : [baseTextures];
    const len = texArr.length;
    const out: {
      angle: number;
      yPos: number;
      radius: number;
      cardW: number;
      cardH: number;
      frameGeo: THREE.ShapeGeometry;
      texture: THREE.Texture;
      meta: CardMeta;
    }[] = [];
    const yarim = COLS / 2;
    const karsilikli = Number.isInteger(yarim) && len === ROWS * yarim;
    let k = 0;
    for (let r = 0; r < ROWS; r++) {
      const rowT = ROWS > 1 ? r / (ROWS - 1) : 0;
      const rowRadius = THREE.MathUtils.lerp(RADIUS_TOP, RADIUS_BOTTOM, rowT);
      const circumference = 2 * Math.PI * rowRadius;
      const cardW = (circumference / COLS) * FILL;
      const cardH = cardW * ASPECT;
      const frameGeo = makeFrameGeo(cardW, cardH); // satır başına bir geo
      const rowY = ((ROWS - 1) / 2) * ROW_GAP - r * ROW_GAP; // üstten alta, 0 merkezli
      for (let c = 0; c < COLS; c++) {
        const angle = (c / COLS) * Math.PI * 2 + r * ANGLE_OFFSET;
        // texture + meta aynı indeksten
        const imgIndex = karsilikli ? r * yarim + (c % yarim) : (k * 7) % len;
        out.push({
          angle,
          yPos: rowY,
          radius: rowRadius,
          cardW,
          cardH,
          frameGeo,
          texture: texArr[imgIndex],
          meta: BASE_IMAGES[imgIndex],
        });
        k++;
      }
    }
    return out;
  }, [baseTextures]);

  /* Fare parallax (SADECE masaüstü) — canvas'a göreceli; imleç çıkınca nötr */
  useEffect(() => {
    if (reducedMotion || isMobile) return;
    const el = gl.domElement;
    const onMove = (e: PointerEvent) => {
      const rect = el.getBoundingClientRect();
      mouseRef.current = {
        x: ((e.clientX - rect.left) / rect.width - 0.5) * 2, // -1..1
        y: -(((e.clientY - rect.top) / rect.height - 0.5) * 2), // -1..1 (yukarı +)
      };
      insideRef.current = true;
    };
    const onLeave = () => {
      insideRef.current = false; // çıkınca eğim sıfıra döner (useFrame lerp)
    };
    el.addEventListener('pointermove', onMove);
    el.addEventListener('pointerleave', onLeave);
    return () => {
      el.removeEventListener('pointermove', onMove);
      el.removeEventListener('pointerleave', onLeave);
    };
  }, [gl, reducedMotion, isMobile]);

  /* Scroll-itme MASAÜSTÜ: tekerlek → dönüş ivmesi (sayfa scroll'unu ELE GEÇİRMEZ) */
  useEffect(() => {
    if (reducedMotion || isMobile) return;
    const el = gl.domElement;
    const onWheel = (e: WheelEvent) => {
      spinVelRef.current = THREE.MathUtils.clamp(
        spinVelRef.current + e.deltaY * 0.0008,
        -0.5,
        0.5
      );
    };
    el.addEventListener('wheel', onWheel, { passive: true });
    return () => el.removeEventListener('wheel', onWheel);
  }, [gl, reducedMotion, isMobile]);

  /* Scroll-itme MOBİL: sayfa scrollY değişimi → dönüş ivmesi (jesti çalmaz, passive) */
  useEffect(() => {
    if (reducedMotion || !isMobile) return;
    let lastY = window.scrollY;
    const onScroll = () => {
      const y = window.scrollY;
      spinVelRef.current = THREE.MathUtils.clamp(
        spinVelRef.current + (y - lastY) * 0.002,
        -0.5,
        0.5
      );
      lastY = y;
    };
    window.addEventListener('scroll', onScroll, { passive: true });
    return () => window.removeEventListener('scroll', onScroll);
  }, [reducedMotion, isMobile]);

  useFrame((_, delta) => {
    if (!groupRef.current || reducedMotion) return;

    /* İlk gerçek frame çizildi (texture hazır + grup render oldu) → fade-in tetikle */
    if (!firstFrameRef.current) {
      firstFrameRef.current = true;
      onFirstFrame();
    }

    /* Idle auto-rotate — hover sırasında DURAKLAT (kullanıcı kartı okur/tıklar) */
    if (hoveredIdx === null) {
      groupRef.current.rotation.y += delta * 0.15;
    }

    /* Scroll-itme ivmesi (sönümlü) → idle hıza geri döner */
    if (Math.abs(spinVelRef.current) > 0.0001) {
      groupRef.current.rotation.y += spinVelRef.current;
      spinVelRef.current *= 0.94;
    }

    /* İki eksen parallax (SADECE masaüstü) — imleç üzerindeyse eğil, çıkınca nötre dön.
       Mobilde KAPALI (dokunmatikte mouse yok); davul nötr kalır (BASE_TILT_X). */
    if (!isMobile) {
      const targetX = insideRef.current ? mouseRef.current.y * 0.25 : 0;
      const targetZ = insideRef.current ? mouseRef.current.x * 0.18 : 0;
      tiltRef.current.x += (targetX - tiltRef.current.x) * 0.07;
      tiltRef.current.z += (targetZ - tiltRef.current.z) * 0.07;
      groupRef.current.rotation.x = BASE_TILT_X + tiltRef.current.x;
      groupRef.current.rotation.z = tiltRef.current.z;
    }
  });

  return (
    /* Taban tilt JSX'te → reduced-motion'da da huni eğimi korunur.
       Masaüstü y=-0.4 (üst kenar yumuşar); mobilde y=0 (dikeyde ortalı, üst boşluk dengeli) */
    <group ref={groupRef} position={[0, isMobile ? 0 : -0.4, 0]} rotation={[BASE_TILT_X, 0, 0]}>
      {cards.map((card, i) => (
        <SpiralCard
          key={i}
          index={i}
          texture={card.texture}
          angle={card.angle}
          yPos={card.yPos}
          radius={card.radius}
          cardW={card.cardW}
          cardH={card.cardH}
          frameGeo={card.frameGeo}
          meta={card.meta}
          hovered={hoveredIdx === i}
          onOver={
            interactive
              ? (meta, x, y) => {
                  setHoveredIdx(i);
                  onHover(meta, x, y);
                }
              : noop
          }
          onOut={
            interactive
              ? () => {
                  setHoveredIdx(null);
                  onHoverOut();
                }
              : noop
          }
          onClick={interactive ? (meta) => onPick(meta) : noop}
        />
      ))}
    </group>
  );
}

/* ─── Canvas ─── */
function Hero3DCanvas({
  reducedMotion,
  isMobile,
  camZ,
  onFirstFrame,
  onHover,
  onHoverOut,
  onPick,
  onContextLost,
}: {
  reducedMotion: boolean;
  isMobile: boolean;
  camZ: number;
  onFirstFrame: () => void;
  onHover: (meta: CardMeta, clientX: number, clientY: number) => void;
  onHoverOut: () => void;
  onPick: (meta: CardMeta) => void;
  onContextLost: () => void;
}) {
  return (
    <Canvas
      dpr={[1, 1.5]}
      frameloop={reducedMotion ? 'demand' : 'always'}
      camera={{ fov: FOV, position: [0, 0, camZ] }}
      style={{ width: '100%', height: '100%', background: 'transparent' }}
      gl={{ alpha: true, antialias: false }}
      onCreated={({ gl }) => {
        // Çalışma anı güvencesi: bağlam kaybında placeholder'a düş (siyah panel yerine)
        gl.domElement.addEventListener(
          'webglcontextlost',
          (e) => {
            e.preventDefault();
            onContextLost();
          },
          false
        );
      }}
    >
      <fog attach="fog" args={['#f7f9fc', FOG_NEAR, FOG_FAR]} />
      <ambientLight intensity={1} />
      <SpiralScene
        reducedMotion={reducedMotion}
        isMobile={isMobile}
        onFirstFrame={onFirstFrame}
        onHover={onHover}
        onHoverOut={onHoverOut}
        onPick={onPick}
      />
    </Canvas>
  );
}

/* ─── Hover kategori etiketi (canvas ÜSTÜNDE 2D overlay) ─── */
function CategoryLabel({ label, x, y }: { label: string; x: number; y: number }) {
  return (
    <div
      style={{
        position: 'absolute',
        left: x,
        top: y,
        transform: 'translate(-50%, calc(-100% - 14px))', // imlecin hemen üstünde
        background: 'var(--color-brand-ink)', // brand-ink #040D26
        color: '#fff',
        fontFamily: 'var(--font-body)', // Inter
        fontSize: '13px',
        fontWeight: 600,
        lineHeight: 1,
        padding: '5px 10px',
        borderRadius: '8px',
        boxShadow: '0 4px 14px rgba(0,0,0,0.18)',
        whiteSpace: 'nowrap',
        pointerEvents: 'none', // imleç olayını engellemesin
        zIndex: 20,
      }}
    >
      {label}
    </div>
  );
}

/* ─── Dışa aktarılan bileşen ─── */
export default function Hero3D() {
  /**
   * FAZ 10d: iki medya sorgusu state + efekt yerine `useSyncExternalStore`
   * ile okunur (`app/lib/istemci-kancalari`). Bilesen `ssr: false` ile
   * yuklendigi icin ilk render'da dogru deger gelir — flash yok, davranis
   * ayni; kademeli render (set-state-in-effect) ortadan kalkar.
   */
  const reducedMotion = useMedyaSorgusu('(prefers-reduced-motion: reduce)');
  const isMobile = useMedyaSorgusu('(max-width: 1023px)');
  const [hover, setHover] = useState<{ label: string; x: number; y: number } | null>(null);
  const [ready, setReady] = useState(false); // davul ilk frame çizilince fade-in
  // WebGL yeteneği: mount öncesi prob (ssr:false → client). Yoksa Canvas HİÇ kurulmaz.
  const [webglOk, setWebglOk] = useState<boolean>(() => probeWebGL());
  const containerRef = useRef<HTMLDivElement>(null);
  const router = useRouter();

  const camZ = isMobile ? 10.0 : CAM_Z; // mobilde davul kareyi daha dolu doldursun (gök boşluğu azalır; masaüstü 8.5)

  const handleFirstFrame = useCallback(() => setReady(true), []);

  /* reduced-motion: frameloop='demand' → useFrame onFirstFrame tetiklemez.
     Bu durumda davul statik render olur; raf ile ready yap (fade yine yumuşak). */
  useEffect(() => {
    if (!reducedMotion) return;
    const id = requestAnimationFrame(() => setReady(true));
    return () => cancelAnimationFrame(id);
  }, [reducedMotion]);

  /* WebGL yetenek guvencesi: prob `useState` baslangicinda yapiliyor ve bu
     bilesen `ssr: false` ile yukleniyor (hero-3d-wrapper) — yani baslangic
     ISTEMCIDE kosuyor. Mount sonrasi ikinci prob AYNI sonucu veriyordu;
     FAZ 10d ile dustu (efekt icinde setState yok). */

  /* Hover: client koordinatını container'a göreceli pill konumuna çevir */
  const handleHover = useCallback(
    (meta: CardMeta, clientX: number, clientY: number) => {
      const rect = containerRef.current?.getBoundingClientRect();
      if (!rect) return;
      setHover({ label: meta.kategori, x: clientX - rect.left, y: clientY - rect.top });
      document.body.style.cursor = 'pointer';
    },
    []
  );

  const handleHoverOut = useCallback(() => {
    setHover(null);
    document.body.style.cursor = 'default';
  }, []);

  const handlePick = useCallback(
    (meta: CardMeta) => {
      document.body.style.cursor = 'default';
      router.push(`/kesfet?q=${encodeURIComponent(meta.q)}`);
    },
    [router]
  );

  return (
    /* Mobilde parent'ı doldur (hero-mobile davulu arka plan yapar); masaüstü 540px */
    <div
      ref={containerRef}
      className={isMobile ? 'absolute inset-0' : 'relative'}
      style={isMobile ? { width: '100%', height: '100%' } : { height: '540px' }}
    >
      {webglOk ? (
        <>
          {/* Zemin gradyanı — HeroPlaceholder ile BİREBİR aynı (swap'ta flash yok):
              nötr lacivert merkez + çok düşük opaklık cyan/pembe dokunuş. */}
          <div
            aria-hidden="true"
            style={{
              position: 'absolute',
              inset: 0,
              background: [
                'radial-gradient(ellipse 70% 55% at 28% 22%, rgba(0,172,226,0.06) 0%, transparent 60%)',
                'radial-gradient(ellipse 65% 55% at 78% 82%, rgba(250,11,150,0.05) 0%, transparent 60%)',
                'radial-gradient(ellipse 80% 70% at 50% 50%, rgba(4,13,38,0.07) 0%, transparent 70%)',
              ].join(', '),
              pointerEvents: 'none',
            }}
          />

          {/* Fade-in: davul ilk frame'de opacity 0→1 (KÖK DOM opacity, materyal değil).
              Arkasında zemin gradyan + placeholder → swap'ta boşluk/flash yok. */}
          <div
            className="absolute inset-0 transition-opacity duration-500 ease-out"
            style={{ opacity: ready ? 1 : 0 }}
          >
            <Hero3DErrorBoundary
              fallback={<HeroCollage />}
              onError={() => setWebglOk(false)}
            >
              <Hero3DCanvas
                reducedMotion={reducedMotion}
                isMobile={isMobile}
                camZ={camZ}
                onFirstFrame={handleFirstFrame}
                onHover={handleHover}
                onHoverOut={handleHoverOut}
                onPick={handlePick}
                onContextLost={() => setWebglOk(false)}
              />
            </Hero3DErrorBoundary>
          </div>
        </>
      ) : (
        /* WebGL yok/kayıp → fotoğraflı kolaj yedeği (siyah panel YERİNE) */
        <HeroCollage />
      )}

      {!isMobile && hover && (
        <CategoryLabel label={hover.label} x={hover.x} y={hover.y} />
      )}
    </div>
  );
}
