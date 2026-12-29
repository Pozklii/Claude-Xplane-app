// Photorealistic mountains and clouds, simulated rather than photographed:
// a landscape worn down by a million-odd raindrops, clouds and air that
// scatter sunlight as real ones do. Units are kilometres; z is up.
//
//   sky OUT.ppm W H key=value ...   (see the Scene struct for the keys)
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

typedef struct { float x, y, z; } V;
static inline V v(float x, float y, float z) { return (V){x, y, z}; }
static inline V add(V a, V b) { return v(a.x + b.x, a.y + b.y, a.z + b.z); }
static inline V mul(V a, float s) { return v(a.x * s, a.y * s, a.z * s); }
static inline V had(V a, V b) { return v(a.x * b.x, a.y * b.y, a.z * b.z); }
static inline float dot(V a, V b) { return a.x * b.x + a.y * b.y + a.z * b.z; }
static inline V norm(V a) { return mul(a, 1 / sqrtf(dot(a, a))); }
static inline V vexp(V a) { return v(expf(a.x), expf(a.y), expf(a.z)); }
static inline V lerpv(V a, V b, float t) { return add(mul(a, 1 - t), mul(b, t)); }
static inline float clampf(float x, float a, float b) { return x < a ? a : x > b ? b : x; }
static inline float sstep(float a, float b, float x) { x = clampf((x - a) / (b - a), 0, 1); return x * x * (3 - 2 * x); }

typedef struct {
  float seed, el, az;             // terrain seed, sun elevation and bearing (degrees, from straight ahead)
  float cx, cy, cz, yaw, pitch, fov;
  float peak, snow;               // highest summit, snow line
  float base, top, cover, scale;  // the cloud layer
  float cirrus, haze, exposure, warm;
  float night;
} Scene;
static Scene S = {1, 12, 60, 24, 4, 3.0f, 0, -4, 55, 4.6f, 2.1f, 1.5f, 2.6f, .62f, 7, .5f, 1, 1, 0, 0};

// ---- Noise ----
static uint32_t hash3(int x, int y, int z) {
  uint32_t h = x * 374761393u + y * 668265263u + z * 2147483647u; h = (h ^ (h >> 13)) * 1274126177u; return h ^ (h >> 16);
}
static float vnoise(float x, float y, int s) {  // gradient noise, -1..1
  int ix = floorf(x), iy = floorf(y); float fx = x - ix, fy = y - iy, g[4];
  for (int i = 0; i < 4; i++) {
    float a = hash3(ix + (i & 1), iy + (i >> 1), s) * (6.2831853f / 4294967296.f);
    g[i] = cosf(a) * (fx - (i & 1)) + sinf(a) * (fy - (i >> 1));
  }
  float u = fx * fx * fx * (fx * (fx * 6 - 15) + 10), w = fy * fy * fy * (fy * (fy * 6 - 15) + 10);
  return 1.5f * ((g[0] * (1 - u) + g[1] * u) * (1 - w) + (g[2] * (1 - u) + g[3] * u) * w);
}
static float fbm(float x, float y, int oct, int s) {
  float a = .5f, t = 0; for (int i = 0; i < oct; i++) { t += a * vnoise(x, y, s + i); a *= .5f; float q = x; x = 1.6f * x + 1.2f * y; y = 1.6f * y - 1.2f * q; } return t;
}

// ---- Terrain ----
#define M 2048
#define SIZE 48.f
static float *H, *SH;
static inline float tex(const float *t, float x, float y) {  // mirrored at the edges
  x = fabsf(fmodf(x / SIZE * (M - 1), 2 * (M - 1))); y = fabsf(fmodf(y / SIZE * (M - 1), 2 * (M - 1)));
  if (x >= M - 1) x = 2 * (M - 1) - x; if (y >= M - 1) y = 2 * (M - 1) - y;
  int i = (int)fminf(x, M - 2), j = (int)fminf(y, M - 2); float u = x - i, w = y - j; const float *p = t + j * M + i;
  return (p[0] * (1 - u) + p[1] * u) * (1 - w) + (p[M] * (1 - u) + p[M + 1] * u) * w;
}
static void terrain(void) {
  H = malloc(M * M * 4); SH = malloc(M * M * 4); int s = S.seed * 101;
  char name[256]; snprintf(name, 256, "%s/terrain-%d.bin", getenv("SKY_CACHE") ? getenv("SKY_CACHE") : "/tmp", (int)S.seed);
  FILE *f = fopen(name, "rb"); size_t got = f ? fread(H, 4, M * M, f) : 0; if (f) fclose(f);
  if (got != M * M) {
#pragma omp parallel for schedule(dynamic, 16)
    for (int j = 0; j < M; j++) for (int i = 0; i < M; i++) {
      float x = i * SIZE / M / 12, y = j * SIZE / M / 12;
      float wx = x + .35f * fbm(x * 1.3f, y * 1.3f, 4, s + 50), wy = y + .35f * fbm(x * 1.3f + 7, y * 1.3f, 4, s + 60);
      float a = .5f, t = 0, prev = 1, px = wx, py = wy;
      for (int o = 0; o < 9; o++) {  // sharp ridges, rougher the higher they stand
        float n = 1 - fabsf(vnoise(px, py, s + o)); n *= n; t += a * n * prev; prev = clampf(n * 1.35f, 0, 1); a *= .5f;
        float q = px; px = 1.62f * px + 1.18f * py; py = 1.62f * py - 1.18f * q;
      }
      H[j * M + i] = powf(clampf(t * (.62f + .75f * (fbm(x * .55f + 3, y * .55f, 3, s + 80) + .35f)), 0, 2), 1.12f) * 1000;
    }
    // Rain: each drop runs downhill, picking rock up where it's quick and
    // dropping it where it slows, which cuts gullies and builds fans.
    uint32_t r = 12345 + s;
#define RN (r = r * 1664525u + 1013904223u, r / 4294967296.f)
    const float cell = SIZE / M * 1000;
    for (int d = 0; d < 1600000; d++) {
      float x = 3 + RN * (M - 7), y = 3 + RN * (M - 7), dx = 0, dy = 0, sp = 1, wa = 1, sed = 0;
      for (int k = 0; k < 60; k++) {
        int i = x, j = y; float u = x - i, w = y - j, *p = H + j * M + i;
        float gx = (p[1] - p[0]) * (1 - w) + (p[M + 1] - p[M]) * w, gy = (p[M] - p[0]) * (1 - u) + (p[M + 1] - p[1]) * u;
        float h = (p[0] * (1 - u) + p[1] * u) * (1 - w) + (p[M] * (1 - u) + p[M + 1] * u) * w;
        dx = dx * .08f - gx * .92f; dy = dy * .08f - gy * .92f; float l = sqrtf(dx * dx + dy * dy); if (l < 1e-6f) break;
        dx /= l; dy /= l; x += dx; y += dy; if (x < 3 || y < 3 || x > M - 5 || y > M - 5) break;
        int a = x, b = y; float u2 = x - a, w2 = y - b, *q = H + b * M + a;
        float dh = (q[0] * (1 - u2) + q[1] * u2) * (1 - w2) + (q[M] * (1 - u2) + q[M + 1] * u2) * w2 - h;
        float cap = fmaxf(-dh / cell, .02f) * sp * wa * 9;
        if (sed > cap || dh > 0) {
          float dep = dh > 0 ? fminf(dh, sed) : (sed - cap) * .3f; sed -= dep;
          p[0] += dep * (1 - u) * (1 - w); p[1] += dep * u * (1 - w); p[M] += dep * (1 - u) * w; p[M + 1] += dep * u * w;
        } else {
          float e = fminf((cap - sed) * .3f, -dh); sed += e;
          for (int jj = -2; jj <= 2; jj++) for (int ii = -2; ii <= 2; ii++) { static const float g[3] = {.4f, .24f, .06f}; p[jj * M + ii] -= e * g[abs(ii)] * g[abs(jj)]; }
        }
        sp = sqrtf(clampf(sp * sp - dh * .05f, 0, 60)); wa *= .985f;
      }
    }
    // Rock steeper than it can hold slides down until it isn't.
    for (int pass = 0; pass < 36; pass++) for (int odd = 0; odd < 2; odd++) {
#pragma omp parallel for
      for (int j = 1 + odd; j < M - 1; j += 2) for (int i = 1; i < M - 1; i++) {
        float *p = H + j * M + i; static const int o[4] = {1, -1, M, -M}; int k = 0; float lo = p[0];
        for (int q = 0; q < 4; q++) if (p[o[q]] < lo) { lo = p[o[q]]; k = o[q]; }
        float over = p[0] - lo - 27; if (over > 0) { p[0] -= over * .3f; p[k] += over * .3f; }
      }
    }
    f = fopen(name, "wb"); if (f) { fwrite(H, 4, M * M, f); fclose(f); }
  }
  float hi = 0; for (int i = 0; i < M * M; i++) hi = fmaxf(hi, H[i]);
  for (int i = 0; i < M * M; i++) H[i] *= S.peak / hi;
}
static float ground(float x, float y, float dist) {
  float h = tex(H, x, y);
  if (dist < 14) { float k = 1 - dist / 14; h += k * .028f * fbm(x * 14, y * 14, 5, 900) * sstep(.5f, 2.5f, h); }
  return h;
}

// ---- Cloud noise: a tiling 3D block, billowy (cells) or wispy (gradient) ----
#define N 128
static float *BIL, *DET;
static float worley(float x, float y, float z, int per, int s) {
  int ix = floorf(x), iy = floorf(y), iz = floorf(z); float best = 9;
  for (int k = -1; k <= 1; k++) for (int j = -1; j <= 1; j++) for (int i = -1; i <= 1; i++) {
    int a = ix + i, b = iy + j, c = iz + k; uint32_t h = hash3((a + per) % per + s * 57, (b + per) % per, (c + per) % per);
    float dx = a + (h & 1023) / 1023.f - x, dy = b + (h >> 10 & 1023) / 1023.f - y, dz = c + (h >> 20 & 1023) / 1023.f - z;
    best = fminf(best, dx * dx + dy * dy + dz * dz);
  }
  return 1 - fminf(sqrtf(best), 1);
}
static float p3(float x, float y, float z, int per, int s) {
  int ix = floorf(x), iy = floorf(y), iz = floorf(z); float fx = x - ix, fy = y - iy, fz = z - iz, t = 0;
  float w[3] = {fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy), fz * fz * (3 - 2 * fz)};
  for (int c = 0; c < 8; c++) {
    int a = c & 1, b = c >> 1 & 1, d = c >> 2; uint32_t h = hash3((ix + a) % per + s * 91, (iy + b) % per, (iz + d) % per);
    float gx = (h & 1023) / 511.5f - 1, gy = (h >> 10 & 1023) / 511.5f - 1, gz = (h >> 20 & 1023) / 511.5f - 1;
    t += (gx * (fx - a) + gy * (fy - b) + gz * (fz - d)) * (a ? w[0] : 1 - w[0]) * (b ? w[1] : 1 - w[1]) * (d ? w[2] : 1 - w[2]);
  }
  return t;
}
static void noises(void) {
  BIL = malloc(N * N * N * 4); DET = malloc(N * N * N * 4);
#pragma omp parallel for
  for (int k = 0; k < N; k++) for (int j = 0; j < N; j++) for (int i = 0; i < N; i++) {
    float x = i / (float)N, y = j / (float)N, z = k / (float)N, p = 0, a = .5f;
    for (int o = 0, f = 4; o < 5; o++, f *= 2, a *= .5f) p += a * p3(x * f, y * f, z * f, f, o);
    float w = worley(x * 4, y * 4, z * 4, 4, 1) * .6f + worley(x * 9, y * 9, z * 9, 9, 2) * .27f + worley(x * 19, y * 19, z * 19, 19, 3) * .13f;
    BIL[(k * N + j) * N + i] = clampf(w + p * .45f, 0, 1);
    DET[(k * N + j) * N + i] = worley(x * 6, y * 6, z * 6, 6, 4) * .52f + worley(x * 13, y * 13, z * 13, 13, 5) * .3f + worley(x * 27, y * 27, z * 27, 27, 6) * .18f;
  }
}
static inline float tex3(const float *t, float x, float y, float z) {
  x = (x - floorf(x)) * N; y = (y - floorf(y)) * N; z = (z - floorf(z)) * N;
  int i = (int)x & (N - 1), j = (int)y & (N - 1), k = (int)z & (N - 1), i1 = (i + 1) & (N - 1), j1 = (j + 1) & (N - 1), k1 = (k + 1) & (N - 1);
  float u = x - (int)x, w = y - (int)y, q = z - (int)z;
#define T(a, b, c) t[((c) * N + (b)) * N + (a)]
  return ((T(i, j, k) * (1 - u) + T(i1, j, k) * u) * (1 - w) + (T(i, j1, k) * (1 - u) + T(i1, j1, k) * u) * w) * (1 - q) +
         ((T(i, j, k1) * (1 - u) + T(i1, j, k1) * u) * (1 - w) + (T(i, j1, k1) * (1 - u) + T(i1, j1, k1) * u) * w) * q;
}
static float cloud(V p, int fine) {
  float h = (p.z - S.base) / (S.top - S.base); if (h <= 0 || h >= 1) return 0;
  float big = tex3(BIL, p.x / (S.scale * 4.1f) + .37f, p.y / (S.scale * 4.1f), .31f);
  float n = tex3(BIL, p.x / S.scale, p.y / S.scale, p.z / S.scale * 1.15f);
  // How high the tops reach varies across the layer; bases are flatter.
  float reach = clampf(.18f + 1.25f * (big - .32f) + (S.cover - .5f) * 1.1f, 0, 1);
  float shape = n * .72f + big * .28f - (1 - S.cover) * .62f - .30f * powf(h / fmaxf(reach, .02f), 2.2f) - .25f * sstep(.12f, 0, h);
  if (shape <= 0) return 0;
  if (fine) { float d = tex3(DET, p.x / (S.scale * .19f), p.y / (S.scale * .19f), p.z / (S.scale * .19f)); shape -= (1 - d) * .21f * (1 - sstep(0, .42f, shape)); if (shape <= 0) return 0;
    if (fine > 1) { d = tex3(DET, p.x / (S.scale * .045f), p.y / (S.scale * .045f), p.z / (S.scale * .045f)); shape -= (1 - d) * .085f * (1 - sstep(0, .26f, shape)); } }
  return shape <= 0 ? 0 : fminf(shape * 7, 1);
}

// ---- Air ----
static const V RAY = {.0062f, .0118f, .0325f}, OZ = {.00065f, .0024f, .00008f};
#define RE 6371.f
static V SUN, SUNC, AMB, LOW;
static float altitude(V p) { return p.z + (p.x * p.x + p.y * p.y) / (2 * RE); }
static V trans(float h, float mu) {  // sunlight left after crossing the air above
  float r = RE + h; if (mu < 0 && r * sqrtf(1 - mu * mu) < RE) return v(0, 0, 0);
  float L = -r * mu + sqrtf(r * r * mu * mu - r * r + (RE + 80) * (RE + 80)), dr = 0, dm = 0, dz = 0;
  for (int i = 0; i < 12; i++) { float a = i / 12.f, b = (i + 1) / 12.f, t0 = L * a * a, t1 = L * b * b, t = (t0 + t1) / 2, hh = sqrtf(r * r + t * t + 2 * r * t * mu) - RE;
    dr += expf(-hh / 8) * (t1 - t0); dm += expf(-hh / 1.3f) * (t1 - t0); dz += fmaxf(0, 1 - fabsf(hh - 25) / 15) * (t1 - t0); }
  V a = add(mul(RAY, dr), mul(OZ, dz)); float m = .012f * S.haze * dm; return vexp(v(-a.x - m, -a.y - m, -a.z - m));
}
// Light scattered towards the camera along a ray, and how much gets through.
static V air(V o, V d, float len, int steps, V *T) {
  float c = dot(d, SUN), pr = .0597f * (1 + c * c), g = .78f, pm = .0796f * (1 - g * g) / powf(1 + g * g - 2 * g * c, 1.5f), dr = 0, dm = 0, dz = 0; V s = {0, 0, 0};
  o.x = o.y = 0;
  float r = RE + o.z, b = r * d.z, disc = b * b - r * r + (RE + 80) * (RE + 80), lim = -b + sqrtf(disc);
  if (len > lim) len = lim;
  float gd = b * b - r * r + RE * RE; if (b < 0 && gd > 0) len = fminf(len, -b - sqrtf(gd));
  for (int i = 0; i < steps; i++) {
    float a = i / (float)steps, e = (i + 1) / (float)steps, t0 = len * a * a, t1 = len * e * e, dt = t1 - t0; V p = add(o, mul(d, (t0 + t1) / 2)); float h = fmaxf(altitude(p), 0);
    float er = expf(-h / 8) * dt, em = expf(-h / 1.3f) * dt * S.haze; dr += er * .5f; dm += em * .5f; dz += fmaxf(0, 1 - fabsf(h - 25) / 15) * dt;
    float rr = RE + h; V up = norm(v(p.x, p.y, RE + p.z)); (void)rr; V Ts = trans(h, dot(up, SUN));
    V ex = add(mul(RAY, dr), mul(OZ, dz)); float m = .012f * dm; V Tv = vexp(v(-ex.x - m, -ex.y - m, -ex.z - m));
    // Single scattering, plus a share for light that has bounced more.
    V sc = add(mul(RAY, er * (pr)), mul(v(1, 1, 1), .011f * em * pm)); V ms = mul(add(mul(RAY, er), mul(v(1, 1, 1), .009f * em)), .035f);
    s = add(s, had(Tv, add(had(Ts, sc), had(ms, add(Ts, mul(trans(h, .35f), .12f * sstep(-.12f, .15f, SUN.z))))))); dr += er * .5f; dm += em * .5f;
  }
  if (T) { V ex = add(mul(RAY, dr), mul(OZ, dz)); float m = .012f * dm; *T = vexp(v(-ex.x - m, -ex.y - m, -ex.z - m)); }
  return mul(s, 22);
}

static float sunlit(V p) { return sstep(-.04f, .05f, p.z - tex(SH, p.x, p.y)); }
static void shadows(void) {  // the height above which each place is in the sun
  float tn = tanf(asinf(SUN.z)), l = sqrtf(SUN.x * SUN.x + SUN.y * SUN.y), dx = SUN.x / l, dy = SUN.y / l;
#pragma omp parallel for schedule(dynamic, 16)
  for (int j = 0; j < M; j++) for (int i = 0; i < M; i++) {
    float x = i * SIZE / (M - 1), y = j * SIZE / (M - 1), m = -1;
    for (float t = .04f; t < 20 && t * tn < S.peak; t *= 1.045f) m = fmaxf(m, tex(H, x + dx * t, y + dy * t) - t * tn);
    SH[j * M + i] = m;
  }
}
static float hg(float g, float c) { return .0796f * (1 - g * g) / powf(1 + g * g - 2 * g * c, 1.5f); }
#define SIG 26.f
static float tauSun(V p) {  // how much cloud lies towards the sun
  float t = 0, x = 0, dt = .035f; for (int i = 0; i < 9; i++) { V q = add(p, mul(SUN, x + dt / 2)); if (q.z > S.top) break; t += cloud(q, i < 3) * dt; x += dt; dt *= 1.55f; } return t * SIG;
}

static __thread int BLOCKED;
static uint32_t rs(uint32_t *s) { *s ^= *s << 13; *s ^= *s >> 17; return *s ^= *s << 5; }
static V trace(V o, V d, uint32_t *seed) {
  // Ground.
  float t = .02f, hit = -1, jit = rs(seed) / 4294967296.f;
  if (!(o.z > S.peak && d.z > 0)) for (int i = 0; i < 700 && t < 90; i++) {
    V p = add(o, mul(d, t)); if (p.z > S.peak + .05f && d.z > 0) break;
    float g = p.z - ground(p.x, p.y, t); if (g < .0004f * t) { hit = t; break; } t += fmaxf(g * .42f, .0009f * t);
  }
  BLOCKED = hit > 0;
  V Ta, col; V Lsky = air(o, d, hit > 0 ? hit : 1e5f, hit > 0 ? 14 : 30, &Ta);
  if (hit > 0) {
    V p = add(o, mul(d, hit)); float e = fmaxf(.012f, hit * .0011f);
    V n = norm(v(ground(p.x - e, p.y, hit) - ground(p.x + e, p.y, hit), ground(p.x, p.y - e, hit) - ground(p.x, p.y + e, hit), 2 * e));
    float E = .11f; V big = norm(v(tex(H, p.x - E, p.y) - tex(H, p.x + E, p.y), tex(H, p.x, p.y - E) - tex(H, p.x, p.y + E), 2 * E));
    float hollow = clampf((tex(H, p.x - E, p.y) + tex(H, p.x + E, p.y) + tex(H, p.x, p.y - E) + tex(H, p.x, p.y + E)) / 4 - p.z, -.05f, .05f);
    float n1 = fbm(p.x * 6, p.y * 6, 4, 700), n2 = fbm(p.x * 40, p.y * 40, 3, 710), band = sinf((p.z + .06f * n1) * 95) * .5f + .5f;
    V rock = lerpv(v(.085f, .078f, .072f), v(.19f, .165f, .14f), clampf(.45f + n1 * .8f + n2 * .5f + .22f * (band - .5f), 0, 1));
    V low = lerpv(v(.018f, .028f, .012f), v(.07f, .072f, .035f), clampf(.4f + n1 + n2, 0, 1));
    rock = lerpv(rock, low, sstep(S.snow - .3f, S.snow - .9f, p.z + .25f * n1) * sstep(.62f, .8f, big.z));
    // Snow lies where it's high and not too steep, and drifts into hollows.
    float sn = sstep(.50f, .66f, n.z * .55f + big.z * .45f + hollow * 2.6f + n2 * .10f + .22f * sstep(S.snow, S.peak, p.z)) * sstep(-.25f, .3f, p.z - S.snow + n1 * .5f + hollow * 4);
    V alb = lerpv(rock, v(.86f, .88f, .91f), sn);
    float lit = sunlit(add(p, v(0, 0, .012f))), nl = fmaxf(dot(n, SUN), 0);
    if (p.z < S.top) lit *= .06f + .94f * expf(-tauSun(p) * .4f);
    float sky = .5f + .5f * n.z, ao = clampf(1 - hollow * 9, .45f, 1.1f);
    V E1 = add(mul(SUNC, nl * lit), add(mul(AMB, sky * ao), mul(LOW, (1 - sky) * ao * 1.0f)));
    // Snow glows a little where light slips through its surface.
    E1 = add(E1, mul(SUNC, sn * lit * .06f)); col = mul(had(alb, E1), .3183f); Lsky = add(had(Ta, col), Lsky);
  } else {
    float c = dot(d, SUN);
    if (S.cirrus > 0 && d.z > .01f) {  // ice cloud, high and thin
      float k = (9 - o.z) / (d.z + .03f); V p = add(o, mul(d, k)); float ca = cosf(S.seed * 1.7f), sa = sinf(S.seed * 1.7f), q = p.x * ca + p.y * sa + S.seed * 31, r = p.y * ca - p.x * sa;
      float w = fbm(q * .012f, r * .045f, 3, 40), f = fbm(q * .03f + w * 2.2f, r * .16f + w * 3, 7, 44) + .55f * fbm(q * .010f, r * .013f, 3, 48);
      float a = sstep(.02f, .75f, f + S.cirrus * .3f - .1f) * S.cirrus * .75f * sstep(.0f, .12f, d.z); V Tc = trans(9, SUN.z + .02f);
      V L = add(mul(Tc, 22 * (.028f + .30f * hg(.72f, c) + .02f)), mul(AMB, .10f)); Lsky = add(mul(Lsky, 1 - a), mul(L, a));
    }
    if (S.night > 0 && d.z > 0) { int a = d.x * 900, b = d.y * 900, e = d.z * 900; uint32_t h = hash3(a, b, e + 5000); if (h % 520 == 0) Lsky = add(Lsky, mul(v(1, .96f, .9f), S.night * powf((h >> 12 & 255) / 255.f, 5) * .5f)); }
    float disc = sstep(.99996f, .999975f, c); Lsky = add(Lsky, mul(had(Ta, v(1, .95f, .88f)), disc * 900 + 1.2f * powf(fmaxf(c, 0), 1800)));
  }
  // Clouds, in front.
  float t0 = (S.base - o.z) / d.z, t1 = (S.top - o.z) / d.z; if (t0 > t1) { float q = t0; t0 = t1; t1 = q; } t0 = fmaxf(t0, 0); t1 = fminf(t1, hit > 0 ? hit : 140);
  if (t1 > t0) {
    float c = dot(d, SUN), T = 1, dep = 0, wsum = 0, x = t0; V L = {0, 0, 0}; float ph[4], g1 = 1; for (int k = 0; k < 4; k++, g1 *= .6f) ph[k] = .75f * hg(.8f * g1, c) + .25f * hg(-.25f * g1, c);
    int empty = 0; x += jit * fmaxf(.02f, .004f * x);
    for (int i = 0; i < 420 && x < t1 && T > .012f; i++) {
      float st = fmaxf(.017f, .0036f * x); V p = add(o, mul(d, x));
      if (empty > 5) { if (cloud(p, 0) <= 0) { x += st * 3.2f; continue; } x -= st * 2; empty = 0; continue; }
      float D = cloud(p, x < 12 ? 2 : x < 45); if (D <= 0) { empty++; x += st; continue; } empty = 0;
      float ts = tauSun(p), h = (p.z - S.base) / (S.top - S.base), lit = sunlit(p), sc = 0, a = 1, b = 1;
      for (int k = 0; k < 4; k++, a *= .62f, b *= .32f) sc += a * ph[k] * expf(-ts * b);
      V s = add(mul(SUNC, sc * lit * 1.9f), mul(AMB, .30f * (.4f + .6f * h) * (.55f + .45f * expf(-D * 2))));
      float at = expf(-D * SIG * st), w = T * (1 - at); L = add(L, mul(s, w)); dep += w * x; wsum += w; T *= at; x += st;
    }
    if (T < .6f) BLOCKED = 1;
    if (wsum > 0) { V Tc; V in = air(o, d, dep / wsum, 10, &Tc); Lsky = add(mul(Lsky, T), add(had(Tc, L), mul(in, 1 - T))); }
  }
  return Lsky;
}

int main(int argc, char **argv) {
  if (argc < 4) return 2;
  int W = atoi(argv[2]), Hh = atoi(argv[3]), SS = 1;
  struct { const char *k; float *p; } keys[] = {{"seed", &S.seed}, {"el", &S.el}, {"az", &S.az}, {"cx", &S.cx}, {"cy", &S.cy}, {"cz", &S.cz}, {"yaw", &S.yaw}, {"pitch", &S.pitch}, {"fov", &S.fov}, {"peak", &S.peak}, {"snow", &S.snow}, {"base", &S.base}, {"top", &S.top}, {"cover", &S.cover}, {"scale", &S.scale}, {"cirrus", &S.cirrus}, {"haze", &S.haze}, {"exposure", &S.exposure}, {"warm", &S.warm}, {"night", &S.night}};
  for (int i = 4; i < argc; i++) { char *e = strchr(argv[i], '='); if (!e) return 2; *e = 0; if (!strcmp(argv[i], "ss")) SS = atoi(e + 1); for (unsigned k = 0; k < sizeof keys / sizeof *keys; k++) if (!strcmp(argv[i], keys[k].k)) *keys[k].p = atof(e + 1); }
  const float R = .01745329f; float yaw = S.yaw * R, pi = S.pitch * R, a = yaw + S.az * R;
  SUN = v(sinf(a) * cosf(S.el * R), cosf(a) * cosf(S.el * R), sinf(S.el * R));
  terrain(); noises(); shadows();
  SUNC = mul(trans(2.5f, SUN.z), 22);
  AMB = v(0, 0, 0); for (int i = 0; i < 96; i++) { float z = (i + .5f) / 96, q = i * 2.399963f, r = sqrtf(1 - z * z); AMB = add(AMB, mul(air(v(0, 0, 2.5f), v(r * cosf(q), r * sinf(q), z), 1e5f, 14, 0), z * 6.2832f / 96)); }
  LOW = add(mul(SUNC, .32f * fmaxf(SUN.z, .06f)), mul(AMB, .5f));  // light thrown back up by snow and cloud
  V o = v(S.cx, S.cy, S.cz), f = v(sinf(yaw) * cosf(pi), cosf(yaw) * cosf(pi), sinf(pi)), r = v(cosf(yaw), -sinf(yaw), 0), u = v(-sinf(yaw) * sinf(pi), -cosf(yaw) * sinf(pi), cosf(pi)); float k = tanf(S.fov * R / 2);
  o.z = fmaxf(o.z, tex(H, o.x, o.y) + .25f);
  V *img = malloc(sizeof(V) * W * Hh); unsigned char *solid = calloc(W, Hh);
#pragma omp parallel for schedule(dynamic, 2)
  for (int j = 0; j < Hh; j++) for (int i = 0; i < W; i++) {
    uint32_t sd = hash3(i, j, 3) | 1; V c = {0, 0, 0};
    for (int s = 0; s < SS * SS; s++) { float x = ((i + (s % SS + .5f) / SS) / W * 2 - 1) * k, y = (1 - (j + (s / SS + .5f) / SS) / Hh * 2) * k * Hh / W;
      V q = trace(o, norm(add(f, add(mul(r, x), mul(u, y)))), &sd); float m = fmaxf(q.x, fmaxf(q.y, q.z)); if (m > 60) q = mul(q, 60 / m); c = add(c, q); }
    solid[j * W + i] = BLOCKED;
    img[j * W + i] = mul(c, 1.f / (SS * SS));
  }
  double lg = 0; for (int i = 0; i < W * Hh; i++) lg += logf(1e-4f + dot(img[i], v(.2126f, .7152f, .0722f))); float ex = S.exposure * .25f / expf(lg / (W * Hh));
  FILE *out = fopen(argv[1], "wb"); fprintf(out, "PF\n%d %d\n-1.0\n", W, Hh);
  for (int j = Hh - 1; j >= 0; j--) for (int i = 0; i < W; i++) { V c = mul(img[j * W + i], ex); if (S.night > 0) c = had(c, v(.42f, .62f, 1.05f));  /* moonlight, as eyes see it */ fwrite(&c, 4, 3, out); }
  fclose(out);
  // The skyline: how far down open sky reaches, at 161 places across.
  for (int k = 0; k <= 160; k++) { int i = k * (W - 1) / 160, j = 0; while (j < Hh && !solid[j * W + i]) j++; printf("%.4f ", j / (float)Hh); }
  puts(""); return 0;
}
