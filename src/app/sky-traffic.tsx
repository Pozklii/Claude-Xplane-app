"use client";

import { useEffect, useRef } from "react";
import styles from "./home.module.css";
import { SKY_SCENES, type SkyName } from "./sky-scenes";

// The live part of the mountain skies: airliners with their lights and
// contrails, and by night the stars, planets and the Moon. Everything is
// placed in the picture's own space (the camera is the one it was rendered
// with, distances in kilometres) and cut off at its skyline, so traffic
// shrinks towards the horizon and passes behind the peaks.
// One still frame under prefers-reduced-motion.

type Rgb = [number, number, number];
type Look = {
  /** Contrails: colour and strength. */
  trail: Rgb;
  trailAlpha: number;
  /** The aircraft itself. */
  body: Rgb;
  /** How strongly its lights show. */
  lights: number;
  /** How many stars show (0 to 1). */
  stars: number;
  /** Planets: across, down, size, colour, strength. */
  planets: [number, number, number, Rgb, number][];
  /** The Moon: across, down, lit share, direction of its lit side (radians,
   * clockwise from right), strength. */
  moon?: [number, number, number, number, number];
};

const LOOKS: Record<SkyName, Look> = {
  night: {
    trail: [150, 172, 214],
    trailAlpha: 0.3,
    body: [40, 50, 74],
    lights: 1,
    stars: 1,
    planets: [
      [0.61, 0.17, 2.1, [255, 240, 214], 1],
      [0.405, 0.33, 1.35, [255, 176, 122], 0.95],
      [0.73, 0.12, 1.3, [250, 226, 178], 0.85],
    ],
  },
  dusk: {
    trail: [255, 176, 140],
    trailAlpha: 0.72,
    body: [52, 34, 52],
    lights: 0.9,
    stars: 0.3,
    planets: [
      [0.435, 0.36, 2.3, [255, 250, 236], 1],
      [0.6, 0.12, 1.5, [255, 238, 214], 0.85],
      [0.395, 0.52, 0.9, [255, 226, 200], 0.6],
    ],
    moon: [0.535, 0.24, 0.13, 1.15, 1],
  },
  sunset: {
    trail: [255, 214, 158],
    trailAlpha: 0.72,
    body: [250, 214, 164],
    lights: 0.65,
    stars: 0.05,
    planets: [[0.4, 0.14, 1.3, [255, 246, 230], 0.6]],
    moon: [0.57, 0.27, 1, 0, 0.9],
  },
  day: {
    trail: [255, 255, 255],
    trailAlpha: 0.82,
    body: [226, 232, 242],
    lights: 0.3,
    stars: 0,
    planets: [],
    moon: [0.59, 0.13, 0.68, 0.5, 0.55],
  },
  morning: {
    trail: [255, 242, 222],
    trailAlpha: 0.8,
    body: [255, 236, 210],
    lights: 0.45,
    stars: 0,
    planets: [[0.42, 0.16, 1.4, [255, 250, 240], 0.7]],
  },
};

// Flights: from, to (across, away), height above the camera, speed (a little
// quicker than life), where along it starts (0 to 1), contrail length and
// whether it's only seen by its lights.
type Flight = {
  from: [number, number];
  to: [number, number];
  up: number;
  speed: number;
  start: number;
  trail: number;
};
const FLIGHTS: Flight[] = [
  {
    from: [-34, 19],
    to: [78, 44],
    up: 6.4,
    speed: 0.36,
    start: 0.3,
    trail: 34,
  },
  {
    from: [52, 62],
    to: [-104, 40],
    up: 7,
    speed: 0.36,
    start: 0.36,
    trail: 42,
  },
  { from: [-9, 15], to: [16, 190], up: 6.7, speed: 0.4, start: 0.1, trail: 46 },
  {
    from: [30, 130],
    to: [-10, 11],
    up: 6.1,
    speed: 0.38,
    start: 0.52,
    trail: 30,
  },
  {
    from: [-80, 88],
    to: [130, 104],
    up: 7.3,
    speed: 0.4,
    start: 0.42,
    trail: 50,
  },
  // Lower down, climbing out or coming in: lights, but no contrail.
  {
    from: [34, 48],
    to: [-40, 56],
    up: 2.6,
    speed: 0.22,
    start: 0.42,
    trail: 0,
  },
  {
    from: [-46, 70],
    to: [54, 64],
    up: 3.6,
    speed: 0.24,
    start: 0.55,
    trail: 0,
  },
  { from: [6, 90], to: [-6, 30], up: 2.4, speed: 0.17, start: 0.2, trail: 0 },
];
// Old contrails left by traffic long gone, spreading: ends, height, width.
const OLD_TRAILS: [[number, number], [number, number], number, number][] = [
  [[-60, 50], [70, 30], 6.8, 0.85],
  [[-50, 120], [90, 74], 7, 1.2],
];

// Orion as it hangs in the south: right ascension (hours), declination,
// brightness (magnitude), colour. True positions, so it's recognisable.
const ORION: [number, number, number, Rgb][] = [
  [5.919, 7.41, 0.45, [255, 196, 150]], // Betelgeuse
  [5.242, -8.2, 0.13, [196, 214, 255]], // Rigel
  [5.418, 6.35, 1.64, [200, 216, 255]], // Bellatrix
  [5.533, -0.3, 2.2, [200, 216, 255]], // Mintaka
  [5.603, -1.2, 1.7, [200, 216, 255]], // Alnilam
  [5.679, -1.94, 1.75, [200, 216, 255]], // Alnitak
  [5.796, -9.67, 2.1, [200, 216, 255]], // Saiph
  [5.585, 9.93, 3.4, [206, 220, 255]], // Meissa
  [5.588, -5.39, 3.7, [230, 200, 235]], // the Sword
  [5.59, -5.91, 2.8, [206, 220, 255]],
  [4.831, 6.96, 3.2, [255, 244, 226]], // the Shield
  [4.853, 5.6, 3.7, [206, 220, 255]],
  [4.904, 2.44, 3.7, [206, 220, 255]],
  [4.843, 8.9, 4.3, [206, 220, 255]],
];
const ORION_AT = { ra: 5.5, dec: 0, x: 0.515, y: 0.36 };

const ASPECT = 1.6;
const TAU = Math.PI * 2;
const clamp01 = (t: number) => Math.max(0, Math.min(1, t));
const smooth = (a: number, b: number, x: number) => {
  const t = clamp01((x - a) / (b - a));
  return t * t * (3 - 2 * t);
};
const rgba = ([r, g, b]: Rgb, a: number) =>
  `rgba(${r},${g},${b},${clamp01(a).toFixed(3)})`;
const randoms = (seed: number) => () =>
  (seed = (seed * 16807) % 2147483647) / 2147483647;

type Ctx = CanvasRenderingContext2D;
type Point = { x: number; y: number; scale: number };

function glow(ctx: Ctx, x: number, y: number, r: number, c: Rgb, a: number) {
  if (a < 0.01) return;
  const g = ctx.createRadialGradient(x, y, 0, x, y, r);
  g.addColorStop(0, rgba(c, a));
  g.addColorStop(0.16, rgba(c, a * 0.4));
  g.addColorStop(0.45, rgba(c, a * 0.09));
  g.addColorStop(1, rgba(c, 0));
  ctx.fillStyle = g;
  ctx.beginPath();
  ctx.arc(x, y, r, 0, TAU);
  ctx.fill();
}

function dot(ctx: Ctx, x: number, y: number, r: number, c: Rgb, a: number) {
  ctx.fillStyle = rgba(c, a);
  ctx.beginPath();
  ctx.arc(x, y, r, 0, TAU);
  ctx.fill();
}

/** The Moon, with its seas, lit from one side and faintly by the Earth. */
function drawMoon(
  ctx: Ctx,
  u: number,
  moon: NonNullable<Look["moon"]>,
  day: boolean,
) {
  const [across, down, lit, angle, alpha] = moon;
  const r = Math.max(11, 15 * u);
  const [x, y] = [across * 1440 * u, (down * 1440 * u) / ASPECT];
  if (!day) glow(ctx, x, y, r * 7, [255, 236, 214], 0.16 + 0.16 * lit);
  const disc = document.createElement("canvas");
  const D = 256;
  disc.width = disc.height = D;
  const m = disc.getContext("2d");
  if (!m) return;
  const R = D / 2 - 4;
  m.translate(D / 2, D / 2);
  const surface = () => {
    m.fillStyle = "#f6efe2";
    m.beginPath();
    m.arc(0, 0, R, 0, TAU);
    m.fill();
    m.save();
    m.clip();
    // The larger seas, roughly where they are.
    for (const [sx, sy, sr, a] of [
      [-0.38, -0.36, 0.34, 0.3],
      [0.2, -0.36, 0.22, 0.32],
      [0.36, -0.1, 0.24, 0.32],
      [0.62, -0.26, 0.13, 0.34],
      [0.56, 0.12, 0.17, 0.26],
      [-0.6, 0.02, 0.36, 0.26],
      [-0.2, 0.36, 0.2, 0.22],
      [-0.5, 0.42, 0.13, 0.24],
    ]) {
      const g = m.createRadialGradient(
        sx * R,
        sy * R,
        0,
        sx * R,
        sy * R,
        sr * R,
      );
      g.addColorStop(0, `rgba(96,98,112,${a})`);
      g.addColorStop(0.5, `rgba(96,98,112,${a * 0.75})`);
      g.addColorStop(1, "rgba(96,98,112,0)");
      m.fillStyle = g;
      m.fillRect(-R, -R, 2 * R, 2 * R);
    }
    // Tycho and its rays.
    const g = m.createRadialGradient(
      -0.08 * R,
      0.68 * R,
      0,
      -0.08 * R,
      0.68 * R,
      R * 0.3,
    );
    g.addColorStop(0, "rgba(255,255,255,.7)");
    g.addColorStop(1, "rgba(255,255,255,0)");
    m.fillStyle = g;
    m.fillRect(-R, -R, 2 * R, 2 * R);
    m.restore();
  };
  surface();
  if (lit < 1) {
    // Keep only the lit part: half the disc, more or less the ellipse the
    // edge of the shadow makes.
    m.globalCompositeOperation = "destination-in";
    m.rotate(angle);
    m.beginPath();
    m.arc(0, 0, R, -Math.PI / 2, Math.PI / 2);
    m.ellipse(
      0,
      0,
      Math.abs(1 - 2 * lit) * R,
      R,
      0,
      Math.PI / 2,
      -Math.PI / 2,
      lit < 0.5,
    );
    m.filter = "blur(2px)";
    m.fill();
  }
  ctx.save();
  if (!day && lit < 1) dot(ctx, x, y, r * 0.97, [214, 204, 226], 0.13);
  ctx.globalAlpha = alpha;
  if (day) ctx.globalCompositeOperation = "screen";
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(disc, x - r, y - r, 2 * r, 2 * r);
  ctx.restore();
}

export function SkyTraffic({ scene }: { scene: SkyName }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);

  useEffect(() => {
    const canvas = canvasRef.current;
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx) return;
    const look = LOOKS[scene];
    const { pitch, fov, skyline } = SKY_SCENES[scene];
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const tan = Math.tan((fov * Math.PI) / 360);
    const [cp, sp] = [
      Math.cos((pitch * Math.PI) / 180),
      Math.sin((pitch * Math.PI) / 180),
    ];
    let W = 0;
    let H = 0;
    let u = 1; // sizes are given for a picture 1440 wide
    const backdrop = document.createElement("canvas");

    // Where a place (km across, away and up from the camera) falls.
    const at = (x: number, y: number, z: number): Point => {
      const depth = Math.max(0.5, y * cp + z * sp);
      const scale = W / 2 / tan / depth;
      return {
        x: W / 2 + x * scale,
        y: H / 2 - (z * cp - y * sp) * scale,
        scale,
      };
    };
    // Lights dim towards the horizon, where there's more air in the way.
    const clear = (y: number) => 1 - smooth(0.42, 0.68, y / H);

    // Stars that twinkle, drawn live; the rest wait on the backdrop.
    let bright: {
      x: number;
      y: number;
      r: number;
      c: Rgb;
      a: number;
      p: number;
    }[] = [];

    const paintBackdrop = () => {
      const b = backdrop.getContext("2d");
      if (!b) return;
      backdrop.width = canvas.width;
      backdrop.height = canvas.height;
      b.setTransform(canvas.width / W, 0, 0, canvas.width / W, 0, 0);
      bright = [];
      const rnd = randoms(20);
      const colours: Rgb[] = [
        [190, 208, 255],
        [214, 226, 255],
        [246, 246, 255],
        [255, 240, 218],
        [255, 214, 176],
      ];
      const gauss = () => rnd() + rnd() + rnd() - 1.5;
      if (look.stars === 1) {
        // The Milky Way: a slanting band of haze and countless faint stars,
        // split by dark dust.
        const along = (t: number, off: number): [number, number] => [
          W * (0.98 - 0.42 * t + off * 0.8),
          H * (-0.05 + 0.85 * t + off * 0.62),
        ];
        for (let i = 0; i < 110; i++) {
          const [x, y] = along(rnd(), gauss() * 0.06);
          glow(
            b,
            x,
            y,
            W * (0.03 + 0.05 * rnd()),
            rnd() < 0.3 ? [232, 200, 190] : [150, 172, 226],
            0.045 * clear(y),
          );
        }
        for (let i = 0; i < 4200; i++) {
          const off = gauss() * 0.1;
          const t = rnd();
          if (Math.abs(off - 0.012 * Math.sin(t * 9)) < 0.009 && rnd() < 0.8)
            continue;
          const [x, y] = along(t, off);
          dot(
            b,
            x,
            y,
            (0.28 + 0.3 * rnd()) * u,
            colours[Math.floor(rnd() * 5)],
            (0.12 + 0.4 * rnd() * rnd()) * clear(y),
          );
        }
      }
      const count = look.stars * 1500;
      // On a phone only the middle shows, its top behind the heading: the Moon
      // goes lower, into the open sky.
      const narrow =
        window.innerWidth < 1100 && window.innerWidth < window.innerHeight;
      const moon = look.moon && ([...look.moon] as typeof look.moon);
      if (moon && narrow) moon[1] = Math.max(0.44, moon[1]);
      const [mx, my] = moon ? [moon[0] * W, moon[1] * H] : [-999, -999];
      for (let i = 0; i < count; i++) {
        const [x, y, m] = [rnd() * W, rnd() * H * 0.68, Math.pow(rnd(), 5)];
        const c = colours[Math.floor(rnd() * 5)];
        if (Math.hypot(x - mx, y - my) < 24 * u) continue;
        const a =
          (0.22 + 0.78 * m) * clear(y) * (look.stars === 1 ? 1 : 0.75 - y / H);
        if (m > 0.42)
          bright.push({ x, y, r: (0.6 + 0.75 * m) * u, c, a, p: rnd() * TAU });
        else dot(b, x, y, (0.36 + 0.9 * m) * u, c, a);
      }
      if (look.stars === 1) {
        // The camera looks about 6° up; one degree is this many pixels.
        const degree = (W / 2 / tan) * (Math.PI / 180);
        for (const [ra, dec, mag, c] of ORION) {
          bright.push({
            x: ORION_AT.x * W - (ra - ORION_AT.ra) * 15 * degree,
            y: ORION_AT.y * H - (dec - ORION_AT.dec) * degree,
            r: (3.1 - 0.5 * mag) * u,
            c,
            a: clamp01(1.15 - 0.12 * mag),
            p: rnd() * TAU,
          });
        }
      }
      if (moon) drawMoon(b, W / 1440, moon, scene === "day");
    };

    const layout = () => {
      const dpr = Math.min(2, window.devicePixelRatio || 1);
      W = canvas.clientWidth;
      H = canvas.clientHeight;
      if (!W || !H) return;
      u = Math.max(0.8, W / 1440);
      canvas.width = Math.round(W * dpr);
      canvas.height = Math.round(H * dpr);
      ctx.setTransform(canvas.width / W, 0, 0, canvas.width / W, 0, 0);
      paintBackdrop();
    };

    // A contrail between two distances behind the aircraft, as soft nested
    // ribbons that widen and fade with age. `seed` fixes its ragged edge in
    // the air rather than to the aircraft.
    const ribbon = (
      where: (behind: number) => [number, number, number],
      from: number,
      to: number,
      width: (behind: number) => number,
      strength: (behind: number) => number,
      wobble: (behind: number) => number,
    ) => {
      const n = 56;
      const pts = Array.from({ length: n + 1 }, (_, i) => {
        const d = from + (to - from) * Math.pow(i / n, 2);
        const p = where(d);
        return { ...at(...p), d, away: p[1] };
      }).filter((p) => p.away > 3);
      if (pts.length < 3) return;
      const [a, z] = [pts[0], pts[pts.length - 1]];
      const [dx, dy] = [z.x - a.x, z.y - a.y];
      const l2 = dx * dx + dy * dy || 1;
      const l = Math.sqrt(l2);
      const [nx, ny] = [-dy / l, dx / l];
      const g = ctx.createLinearGradient(a.x, a.y, z.x, z.y);
      let last = 0;
      for (const p of pts) {
        last = Math.max(
          last,
          clamp01(((p.x - a.x) * dx + (p.y - a.y) * dy) / l2),
        );
        g.addColorStop(
          last,
          rgba(
            look.trail,
            strength(p.d) * look.trailAlpha * Math.exp(-p.away / 150) * 0.34,
          ),
        );
      }
      ctx.fillStyle = g;
      for (const part of [1, 0.74, 0.5, 0.28]) {
        ctx.beginPath();
        const edge = (p: (typeof pts)[number], side: number, i: number) => {
          const w =
            Math.max(0.35, (width(p.d) * p.scale) / 2) *
            part *
            (1 + side * 0.5 * wobble(p.d + side * 7) + 0.3 * wobble(p.d * 0.4));
          const [x, y] = [p.x + nx * w * side, p.y + ny * w * side];
          if (i) ctx.lineTo(x, y);
          else ctx.moveTo(x, y);
        };
        pts.forEach((p, i) => edge(p, 1, i));
        for (let i = pts.length - 1; i >= 0; i--) edge(pts[i], -1, 1);
        ctx.fill();
      }
    };

    const draw = (t: number) => {
      if (!W || !H) return;
      ctx.clearRect(0, 0, W, H);
      ctx.save();
      // Only open sky, above the peaks and cloud tops.
      ctx.beginPath();
      ctx.moveTo(0, 0);
      skyline.forEach((y, i) =>
        ctx.lineTo((i / (skyline.length - 1)) * W, y * H),
      );
      ctx.lineTo(W, 0);
      ctx.clip();

      ctx.drawImage(backdrop, 0, 0, W, H);
      for (const s of bright) {
        // Twinkling, more so lower down.
        const wave = Math.sin(t * 2.3 + s.p) * Math.sin(t * 3.7 + s.p * 3);
        const a = s.a * (1 - (0.14 + 0.4 * (s.y / H)) * (0.5 + 0.5 * wave));
        glow(ctx, s.x, s.y, s.r * 4.2, s.c, a * 0.5);
        dot(ctx, s.x, s.y, s.r * 0.72, s.c, a);
      }
      for (const [x, y, size, c, a] of look.planets) {
        // Planets shine steadily.
        glow(ctx, x * W, y * H, size * 8 * u, c, a * 0.55);
        dot(ctx, x * W, y * H, size * 0.95 * u, c, a);
      }

      if (scene === "night") {
        // A satellite crossing, and now and then a shooting star.
        const s = (t / 80 + 0.45) % 1;
        dot(
          ctx,
          W * (0.2 + 0.7 * s),
          H * (0.42 - 0.4 * s),
          0.8 * u,
          [255, 252, 240],
          0.8 * Math.sin(Math.PI * s),
        );
        const every = 13;
        const m = randoms(1000 + Math.floor(t / every) * 77);
        m();
        const [px, py, k] = [
          W * (0.3 + 0.4 * m()),
          H * (0.05 + 0.2 * m()),
          (t % every) / 0.7,
        ];
        if (k < 1 && !still) {
          const [vx, vy] = [(m() < 0.5 ? -1 : 1) * 0.16 * W, 0.07 * W];
          const [hx, hy] = [px + vx * k, py + vy * k];
          const [tx, ty] = [
            px + vx * Math.max(0, k - 0.35),
            py + vy * Math.max(0, k - 0.35),
          ];
          const g = ctx.createLinearGradient(tx, ty, hx, hy);
          g.addColorStop(0, "rgba(220,232,255,0)");
          g.addColorStop(1, rgba([235, 242, 255], Math.sin(Math.PI * k)));
          ctx.strokeStyle = g;
          ctx.lineWidth = 1.3 * u;
          ctx.beginPath();
          ctx.moveTo(tx, ty);
          ctx.lineTo(hx, hy);
          ctx.stroke();
        }
      }

      const rough = (k: number) => (s: number) =>
        (Math.sin(s * 2.1 + k) +
          Math.sin(s * 4.7 + k * 2) +
          Math.sin(s * 11.3 + k * 5)) /
        3;
      OLD_TRAILS.forEach(([a, b, up, width], k) => {
        const drift = t * 0.012;
        const length = Math.hypot(b[0] - a[0], b[1] - a[1]);
        ribbon(
          (d) => [
            a[0] + ((b[0] - a[0]) * d) / length + drift,
            a[1] + ((b[1] - a[1]) * d) / length,
            up,
          ],
          0,
          length,
          () => width,
          (d) =>
            0.2 *
            Math.sin((Math.PI * d) / length) *
            (0.75 + 0.25 * rough(k)(d * 0.5)),
          (d) => rough(k)(d * 0.4),
        );
      });

      FLIGHTS.forEach((f, k) => {
        const [dx, dy] = [f.to[0] - f.from[0], f.to[1] - f.from[1]];
        const route = Math.hypot(dx, dy);
        const [hx, hy] = [dx / route, dy / route];
        // Goes on past the end until its contrail has faded, then again.
        const loop = route + f.trail;
        const s = (f.start * route + f.speed * t) % loop;
        const place = (
          along: number,
          right = 0,
          up = 0,
        ): [number, number, number] => [
          f.from[0] + hx * along + hy * right,
          f.from[1] + hy * along - hx * right,
          f.up + up,
        ];
        if (f.trail) {
          const fade = clamp01((loop - s) / (f.trail * 0.6));
          const old = (d: number) => clamp01(1 - d / f.trail);
          const begin = Math.max(0.1, s - route);
          const end = Math.min(f.trail, s);
          const wobble = (d: number) => rough(k)(s - d) * clamp01(d / 9);
          if (end > begin + 0.2) {
            // Two lines from the engines, soon merging into one that spreads.
            for (const side of [-0.019, 0.019]) {
              ribbon(
                (d) => place(s - d, side),
                begin,
                Math.min(end, 6),
                (d) => 0.022 + 0.004 * d,
                (d) => fade * smooth(0.08, 0.35, d) * (1 - d / 6),
                () => 0,
              );
            }
            ribbon(
              (d) => place(s - d, 0, -0.012 * d ** 0.5),
              begin,
              end,
              (d) => 0.05 + 0.013 * d,
              (d) =>
                fade *
                smooth(0.3, 3, d) *
                old(d) ** 0.8 *
                (0.82 + 0.18 * rough(k)(s - d)),
              wobble,
            );
          }
        }
        if (s > route) return;

        // The aircraft: a little larger than life, or it would be a speck.
        const size = 1.7;
        const p = (along: number, right: number, up = 0) =>
          at(...place(s + along * size, right * size, up * size));
        const c = p(0, 0);
        if (c.x < -40 || c.x > W + 40) return;
        const show =
          smooth(0, 3, s) *
          smooth(0, 3, route - s) *
          Math.exp(-place(s)[1] / 170);
        ctx.fillStyle = ctx.strokeStyle = rgba(look.body, show);
        ctx.lineCap = "round";
        const shape = (...q: Point[]) => {
          ctx.beginPath();
          q.forEach((v, i) =>
            i ? ctx.lineTo(v.x, v.y) : ctx.moveTo(v.x, v.y),
          );
          ctx.closePath();
          ctx.fill();
        };
        const [nose, tail] = [p(0.036, 0), p(-0.034, 0)];
        ctx.lineWidth = Math.max(0.7, 0.0062 * size * c.scale);
        ctx.beginPath();
        ctx.moveTo(nose.x, nose.y);
        ctx.lineTo(tail.x, tail.y);
        ctx.stroke();
        for (const w of [-1, 1]) {
          shape(
            p(0.012, 0),
            p(-0.01, 0.032 * w, 0.002),
            p(-0.014, 0.032 * w, 0.002),
            p(-0.004, 0),
          );
          shape(
            p(-0.027, 0),
            p(-0.034, 0.011 * w),
            p(-0.036, 0.011 * w),
            p(-0.033, 0),
          );
        }
        shape(
          p(-0.024, 0),
          p(-0.034, 0, 0.012),
          p(-0.037, 0, 0.012),
          p(-0.034, 0),
        );

        // Its lights: red on the left wingtip and green on the right (seen
        // from ahead and the sides), white at the tail (from behind), a red
        // beacon, and white strobes in quick pairs. Coming towards you, the
        // landing lights outshine them all.
        const near = clamp01(26 / place(s)[1]) * 0.6 + 0.4;
        const L = look.lights * show;
        const glare = u * (0.5 + near);
        const away = (f.from[0] + hx * s) * hx + (f.from[1] + hy * s) * hy > 0;
        const [left, right, back] = [
          p(-0.012, -0.032),
          p(-0.012, 0.032),
          p(-0.036, 0),
        ];
        ctx.globalCompositeOperation = "lighter";
        const lamp = (q: Point, colour: Rgb, r: number, a: number) => {
          glow(ctx, q.x, q.y, r * glare * 3.4, colour, a * L);
          dot(ctx, q.x, q.y, r * glare * 0.34, colour, a * L);
        };
        lamp(left, [255, 60, 48], 1.7, away ? 0.4 : 0.9);
        lamp(right, [60, 255, 140], 1.7, away ? 0.4 : 0.9);
        lamp(back, [255, 250, 238], 1.5, away ? 0.9 : 0.35);
        const clock = (t + k * 0.37) % 1.25;
        if (clock < 0.06 || (clock > 0.16 && clock < 0.22)) {
          for (const q of [left, right]) lamp(q, [240, 246, 255], 3.6, 1);
        }
        const beat = (t + k * 0.61) % 1.1;
        if (beat < 0.13) lamp(p(0, 0, 0.004), [255, 52, 40], 3, 0.95);
        const facing =
          (-(c.x === W / 2 ? 0 : 1) *
            ((f.from[0] + hx * s) * hx + (f.from[1] + hy * s) * hy)) /
          Math.hypot(...place(s));
        if (facing > 0.86)
          lamp(
            p(0.03, 0),
            [255, 248, 226],
            4.4,
            ((facing - 0.86) / 0.14) * 0.95,
          );
        ctx.globalCompositeOperation = "source-over";
      });
      ctx.restore();
    };

    layout();
    let frame = 0;
    if (still) {
      draw(4);
    } else {
      const start = performance.now();
      let last = -1;
      const tick = (now: number) => {
        // Thirty frames a second is plenty for a sky.
        if (now - last > 30) {
          last = now;
          draw((now - start) / 1000 + 4);
        }
        frame = requestAnimationFrame(tick);
      };
      frame = requestAnimationFrame(tick);
    }
    const observer = new ResizeObserver(() => {
      layout();
      if (still) draw(4);
    });
    observer.observe(canvas);
    return () => {
      cancelAnimationFrame(frame);
      observer.disconnect();
    };
  }, [scene]);

  return (
    <canvas ref={canvasRef} className={styles.skyTraffic} aria-hidden="true" />
  );
}
