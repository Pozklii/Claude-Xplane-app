// The landing page engine's geometry (drawn by engine-fx.ts): a high-bypass
// turbofan built from curves, no model file. The axis is z, the intake
// facing +z; the fan case's radius is about 1.

export const MATERIAL = {
  cowl: 0,
  lip: 1,
  duct: 2,
  blade: 3,
  spinner: 4,
  vane: 5,
  core: 6,
  plug: 7,
  dark: 8,
} as const;

const TAU = Math.PI * 2;
const SEGMENTS = 180;
export const FAN_Z = 0.36;
const HUB_R = 0.25;
const TIP_R = 0.858;
const BLADES = 20;
const VANES = 40;
export const CHEVRONS = 18;

type Point = [number, number]; // z, r
type Vec3 = [number, number, number];

/** Vertices as position, normal, (u, v), material: 9 floats each. */
export type Mesh = { vertices: Float32Array; indices: Uint32Array };

class Builder {
  vertices: number[] = [];
  indices: number[] = [];

  /** A grid of points joined into a surface, its normals taken from the
   * surface itself. */
  grid(
    nu: number,
    nv: number,
    at: (u: number, v: number) => Vec3,
    material: number,
    flip = false,
  ) {
    const start = this.vertices.length / 9;
    const e = 1e-3;
    for (let j = 0; j <= nv; j++) {
      for (let i = 0; i <= nu; i++) {
        const u = i / nu;
        const v = j / nv;
        const p = at(u, v);
        const [u0, u1] = [at(u - e, v), at(u + e, v)];
        const [v0, v1] = [at(u, Math.max(0, v - e)), at(u, Math.min(1, v + e))];
        const a = u1.map((c, k) => c - u0[k]);
        const b = v1.map((c, k) => c - v0[k]);
        const n = [
          a[1] * b[2] - a[2] * b[1],
          a[2] * b[0] - a[0] * b[2],
          a[0] * b[1] - a[1] * b[0],
        ];
        const l = (Math.hypot(n[0], n[1], n[2]) || 1) * (flip ? -1 : 1);
        this.vertices.push(...p, n[0] / l, n[1] / l, n[2] / l, u, v, material);
      }
    }
    for (let j = 0; j < nv; j++) {
      for (let i = 0; i < nu; i++) {
        const a = start + j * (nu + 1) + i;
        const b = a + nu + 1;
        this.indices.push(a, a + 1, b, a + 1, b + 1, b);
      }
    }
  }

  /** A profile turned about the axis. `edge` moves the last points along the
   * axis by angle (for the chevrons). */
  lathe(
    profile: Point[],
    steps: number,
    material: number,
    flip = false,
    edge?: (angle: number) => number,
  ) {
    const curve = smooth(profile);
    this.grid(
      SEGMENTS,
      steps,
      (u, v) => {
        const [z, r] = curve(v);
        const angle = u * TAU;
        const shift = edge ? edge(angle) * Math.max(0, (v - 0.8) / 0.2) : 0;
        return [Math.cos(angle) * r, Math.sin(angle) * r, z + shift];
      },
      material,
      flip,
    );
  }

  mesh(): Mesh {
    return {
      vertices: new Float32Array(this.vertices),
      indices: new Uint32Array(this.indices),
    };
  }
}

/** A smooth curve through the points (Catmull-Rom), for t from 0 to 1. */
function smooth(points: Point[]) {
  const last = points.length - 1;
  return (t: number): Point => {
    const f = Math.max(0, Math.min(1, t)) * last;
    const i = Math.min(last - 1, Math.floor(f));
    const k = f - i;
    const [a, b, c, d] = [-1, 0, 1, 2].map(
      (o) => points[Math.max(0, Math.min(last, i + o))],
    );
    const at = (n: 0 | 1) =>
      0.5 *
      (2 * b[n] +
        (c[n] - a[n]) * k +
        (2 * a[n] - 5 * b[n] + 4 * c[n] - d[n]) * k * k +
        (3 * b[n] - a[n] - 3 * c[n] + d[n]) * k * k * k);
    return [at(0), at(1)];
  };
}

/** Everything that stands still. */
export function buildBody(): Mesh {
  const b = new Builder();
  // The polished lip, from the outside round the nose to the inside.
  const lip: Point[] = [
    [0.74, 1.037], [0.83, 1.017], [0.9, 0.988], [0.945, 0.95],
    [0.958, 0.915], [0.94, 0.88], [0.89, 0.856], [0.8, 0.846],
  ];
  b.lathe(lip, 40, MATERIAL.lip, true);
  // The cowl, back to a chevroned nozzle.
  const chevron = (angle: number) => {
    const t = ((angle / TAU) * CHEVRONS) % 1;
    return 0.085 * (Math.abs(2 * (t < 0 ? t + 1 : t) - 1) - 0.5);
  };
  b.lathe(
    [
      [0.735, 1.038], [0.5, 1.07], [0.2, 1.082], [-0.15, 1.066],
      [-0.5, 1.018], [-0.82, 0.945], [-1.08, 0.868],
    ],
    60, MATERIAL.cowl, false, chevron,
  );
  b.lathe([[-0.7, 0.86], [-0.9, 0.86], [-1.08, 0.852]], 20, MATERIAL.dark, true, chevron);
  // Inside: the acoustic liner to the fan, then the duct behind it.
  b.lathe([[0.795, 0.846], [0.65, 0.85], [0.5, 0.862], [0.36, 0.868]], 20, MATERIAL.duct, true);
  b.lathe([[0.36, 0.868], [0.1, 0.868], [-0.2, 0.86]], 10, MATERIAL.duct, true);
  // Guide vanes behind the fan, the splitter in front of the core, and the
  // darkness beyond them.
  for (let i = 0; i < VANES; i++) {
    const a = (i / VANES) * TAU;
    b.grid(
      3, 6,
      (u, v) => {
        const r = 0.47 + v * 0.395;
        const t = a + ((u - 0.5) * 0.05) / r + 0.1 * (1 - v) * (1 - v);
        return [Math.cos(t) * r, Math.sin(t) * r, 0.02 - u * 0.2];
      },
      MATERIAL.vane,
    );
  }
  b.lathe([[-0.1, 0.5], [0.04, 0.485], [0.06, 0.47], [0.03, 0.455], [-0.1, 0.44]], 16, MATERIAL.lip);
  b.lathe([[-0.2, 0.01], [-0.2, 0.45], [-0.2, 0.865]], 4, MATERIAL.dark, true);
  // The core's cowl, its nozzle and the exhaust plug.
  b.lathe([[-0.75, 0.66], [-1.05, 0.62], [-1.35, 0.52], [-1.58, 0.42]], 30, MATERIAL.core);
  b.lathe([[-1.4, 0.4], [-1.58, 0.41]], 3, MATERIAL.dark, true);
  b.lathe([[-1.3, 0.3], [-1.55, 0.27], [-1.75, 0.17], [-1.95, 0.02]], 24, MATERIAL.plug);
  return b.mesh();
}

/** The fan and spinner, which turn together. */
export function buildFan(): Mesh {
  const b = new Builder();
  const rad = Math.PI / 180;
  for (let i = 0; i < BLADES; i++) {
    const base = (i / BLADES) * TAU;
    // A wide-chord blade: twisted from near-axial at the root to nearly flat
    // at the tip, bellied out in the middle and swept at the tip.
    b.grid(
      10, 26,
      (u, v) => {
        const r = HUB_R - 0.02 + v * (TIP_R - HUB_R + 0.02);
        const stagger = (24 + 40 * Math.pow(v, 0.85)) * rad;
        const chord = 0.2 + 0.2 * Math.sin(Math.PI * Math.min(1, 0.12 + v * 0.62));
        const c = u - 0.5;
        const camber = 0.055 * (1 - 4 * c * c) * (1 - 0.55 * v);
        const across = c * chord * Math.sin(stagger) + camber * Math.cos(stagger);
        const along = -c * chord * Math.cos(stagger) + camber * Math.sin(stagger);
        const sweep = 0.13 * Math.sin(Math.PI * v * 0.9) - 0.16 * v * v * v;
        const a = base + across / r + sweep;
        return [
          Math.cos(a) * r,
          Math.sin(a) * r,
          FAN_Z + along - 0.07 * v * v + 0.02,
        ];
      },
      MATERIAL.blade,
    );
  }
  b.lathe(
    [
      [0.2, 0.25], [0.42, 0.252], [0.54, 0.222], [0.65, 0.165],
      [0.735, 0.09], [0.77, 0.002],
    ],
    36, MATERIAL.spinner, true,
  );
  return b.mesh();
}

/** The exhaust: open shells behind the nozzles, glowing and fading aft. */
export function buildPlume(): Mesh {
  const b = new Builder();
  b.lathe([[-1.5, 0.36], [-2.4, 0.34], [-3.6, 0.36], [-5.2, 0.42]], 40, 0);
  b.lathe([[-1.5, 0.24], [-2.4, 0.2], [-3.4, 0.2], [-4.6, 0.24]], 40, 0);
  b.lathe([[-1.0, 0.8], [-2.2, 0.74], [-3.8, 0.74], [-6, 0.82]], 40, 1);
  return b.mesh();
}
