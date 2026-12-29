// Random fractal flames for the landing page's backgrounds, rendered offline
// at far higher quality than a browser could manage live: hundreds of
// millions of points on a still shape, supersampled, so every filament is
// crisp. See render.py, which builds and drives this.
//
//   flame search FIRST COUNT          one line per seed worth a look: "score seed"
//   flame colours SEED                its ground and palette
//   flame render SEED W H SS MSAMPLES raw RGB (W x H) on stdout
//
// Everything follows from the seed, so a flame can always be redrawn.
#include <math.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define PI 3.14159265358979f
#define ASPECT 1.6f

static uint64_t mix(uint64_t *s) {
  uint64_t z = (*s += 0x9e3779b97f4a7c15ull);
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ull;
  z = (z ^ (z >> 27)) * 0x94d049bb133111ebull;
  return z ^ (z >> 31);
}
static inline float rnd(uint64_t *s) { return (mix(s) >> 40) / 16777216.0f; }

enum { LINEAR, SINUS, SPHER, SWIRL, HORSE, POLAR, HANDK, DISC, SPIRAL, HYPER,
       JULIA, BUBBLE, EYEFISH, HEART, EX, CURL, NVAR };

typedef struct { int n, k[3]; float w[3], a[6], color, cum; } Xform;
typedef struct {
  int n, fin, sym; Xform x[4];
  float scale, cs, sn, cx, cy, pal[5][3], bg[3];
} Flame;

static inline void vary(int k, float x, float y, uint64_t *s, float *ox, float *oy) {
  float r2 = x * x + y * y + 1e-9f, r = sqrtf(r2);
  switch (k) {
    case LINEAR: *ox = x; *oy = y; return;
    case SINUS: *ox = sinf(x); *oy = sinf(y); return;
    case SPHER: *ox = x / r2; *oy = y / r2; return;
    case SWIRL: { float a = sinf(r2), b = cosf(r2); *ox = x * a - y * b; *oy = x * b + y * a; return; }
    case HORSE: *ox = (x - y) * (x + y) / r; *oy = 2 * x * y / r; return;
    case BUBBLE: { float f = 4 / (r2 + 4); *ox = f * x; *oy = f * y; return; }
    case EYEFISH: { float f = 2 / (r + 1); *ox = f * x; *oy = f * y; return; }
    case CURL: { float a = 1 + .6f * x + .3f * (x * x - y * y), b = .6f * y + .6f * x * y,
                 d = 1 / (a * a + b * b + 1e-9f); *ox = (x * a + y * b) * d; *oy = (y * a - x * b) * d; return; }
  }
  float t = atan2f(x, y);
  switch (k) {
    case POLAR: *ox = t / PI; *oy = r - 1; return;
    case HANDK: *ox = r * sinf(t + r); *oy = r * cosf(t - r); return;
    case HEART: *ox = r * sinf(t * r); *oy = -r * cosf(t * r); return;
    case DISC: *ox = t / PI * sinf(PI * r); *oy = t / PI * cosf(PI * r); return;
    case SPIRAL: *ox = (cosf(t) + sinf(r)) / r; *oy = (sinf(t) - cosf(r)) / r; return;
    case HYPER: *ox = sinf(t) / r; *oy = r * cosf(t); return;
    case EX: { float a = sinf(t + r), b = cosf(t - r); a *= a * a; b *= b * b; *ox = r * (a + b); *oy = r * (a - b); return; }
    default: { float q = sqrtf(r), o = t / 2 + ((mix(s) >> 63) ? PI : 0); *ox = q * cosf(o); *oy = q * sinf(o); }
  }
}

// Runs the chaos game for n points, calling PLOT(px, py, colour) for each.
#define CHAOS(F, N, S, PLOT) do { \
  float x = rnd(S), y = rnd(S), c = .5f; int warm = 20; \
  for (uint64_t i_ = 0; i_ < (N); i_++) { \
    float u = rnd(S); int j = 0; while (j < (F)->n - 1 && u > (F)->x[j].cum) j++; \
    const Xform *X_ = &(F)->x[j]; \
    float tx = X_->a[0] * x + X_->a[1] * y + X_->a[2], ty = X_->a[3] * x + X_->a[4] * y + X_->a[5]; \
    float nx = 0, ny = 0, vx, vy; \
    for (int v = 0; v < X_->n; v++) { vary(X_->k[v], tx, ty, S, &vx, &vy); nx += X_->w[v] * vx; ny += X_->w[v] * vy; } \
    x = nx; y = ny; c = (c + X_->color) * .5f; \
    if (!(x * x + y * y < 1e10f)) { x = rnd(S); y = rnd(S); warm = 20; escaped++; continue; } \
    if (warm) { warm--; continue; } \
    float px = x, py = y; if ((F)->fin >= 0) vary((F)->fin, x, y, S, &px, &py); \
    if ((F)->sym > 1) { float a_ = 2 * PI * (int)(rnd(S) * (F)->sym) / (F)->sym, b_ = cosf(a_), d_ = sinf(a_), q_ = px * b_ - py * d_; py = px * d_ + py * b_; px = q_; } \
    PLOT(px, py, c); } } while (0)

static void hsl(float h, float s, float l, float *o) {
  h = fmodf(fmodf(h, 360) + 360, 360);
  for (int i = 0; i < 3; i++) {
    float k = fmodf((i == 0 ? 0 : i == 1 ? 8 : 4) + h / 30, 12), a = s * fminf(l, 1 - l);
    o[i] = l - a * fmaxf(-1, fminf(fminf(k - 3, 9 - k), 1));
  }
}

static int cmpf(const void *a, const void *b) { float d = *(float *)a - *(float *)b; return (d > 0) - (d < 0); }

// Fully random colours: one to five hues anywhere on the wheel, each stop
// with its own strength and lightness (kept bright enough to show), on a
// dark ground of any tint (dark so the page's text stays readable).
static void palette(Flame *f, uint64_t *s) {
  float hue[5]; int hues = 1 + (int)(rnd(s) * 5); if (hues > 5) hues = 5;
  for (int i = 0; i < hues; i++) hue[i] = rnd(s) * 360;
  for (int i = 0; i < 5; i++)
    hsl(hue[i % hues] + rnd(s) * 30 - 15, .35f + rnd(s) * .65f, .4f + rnd(s) * .42f, f->pal[i]);
  hsl(rnd(s) * 360, rnd(s) * .6f, .02f + rnd(s) * .035f, f->bg);
}

static int build(Flame *f, uint64_t seed) {
  uint64_t st = seed * 7919 + 17, *s = &st;
  static const int counts[5] = {2, 2, 3, 3, 4}, vc[4] = {1, 1, 2, 2};
  f->n = counts[(int)(rnd(s) * 5)];
  float tot = 0;
  for (int i = 0; i < f->n; i++) {
    Xform *x = &f->x[i];
    float an = rnd(s) * 2 * PI, sc = .4f + rnd(s) * .75f, sk = rnd(s) * .8f - .4f, fl = rnd(s) < .5f ? -1 : 1;
    x->a[0] = sc * cosf(an); x->a[1] = fl * (-sc * sinf(an) + sk); x->a[2] = rnd(s) * 2 - 1;
    x->a[3] = sc * sinf(an); x->a[4] = fl * sc * cosf(an); x->a[5] = rnd(s) * 2 - 1;
    x->n = vc[(int)(rnd(s) * 4)];
    float w = 0;
    for (int v = 0; v < x->n; v++) { x->k[v] = rnd(s) * NVAR; w += x->w[v] = .2f + rnd(s) * .8f; }
    for (int v = 0; v < x->n; v++) x->w[v] /= w;
    x->color = (float)i / (f->n - 1);
    tot += x->cum = .3f + rnd(s) * .7f;
  }
  float acc = 0;
  for (int i = 0; i < f->n; i++) { acc += f->x[i].cum / tot; f->x[i].cum = acc; }
  static const int fins[5] = {SPHER, JULIA, BUBBLE, EYEFISH, SWIRL};
  f->fin = rnd(s) < .4f ? fins[(int)(rnd(s) * 5)] : -1;
  palette(f, s);
  // One in four is turned about its centre into two to six matching parts.
  f->sym = rnd(s) < .25f ? 2 + (int)(rnd(s) * 4.99f) : 1;
  float rot = rnd(s) * 2 * PI; f->cs = cosf(rot); f->sn = sinf(rot);
  float zoom = 1.0f + rnd(s) * .45f;

  // Frame the middle 90% of the points.
  enum { N = 60000 };
  static float qx[N], qy[N]; int n = 0; long escaped = 0;
#define P1(X, Y, C) { (void)(C); if (n < N && isfinite(X) && isfinite(Y)) { qx[n] = X * f->cs - Y * f->sn; qy[n++] = X * f->sn + Y * f->cs; } }
  CHAOS(f, N, s, P1);
  if (escaped > N / 50 || n < N * .7) return 0;
  qsort(qx, n, 4, cmpf); qsort(qy, n, 4, cmpf);
  float x0 = qx[n / 20], x1 = qx[n - n / 20], y0 = qy[n / 20], y1 = qy[n - n / 20];
  float hw = (x1 - x0) / 2, hh = (y1 - y0) / 2;
  if (!(hw > 1e-3f && hh > 1e-3f) || hw / hh > 6 || hh / hw > 4) return 0;
  f->cx = (x0 + x1) / 2; f->cy = (y0 + y1) / 2;
  f->scale = zoom / fmaxf(hw, hh * ASPECT) * .85f;  // half-widths per unit
  return 1;
}

// Accumulates density and colour into a w x h buffer of 4 floats.
static void draw(const Flame *f, float *buf, int w, int h, uint64_t n, uint64_t seed) {
  uint64_t st = seed, *s = &st; long escaped = 0;
  static float lut[1024][3];
  for (int i = 0; i < 1024; i++) {
    float t = i / 1023.f * 4; int a = t >= 4 ? 3 : (int)t; t -= a;
    for (int k = 0; k < 3; k++) lut[i][k] = f->pal[a][k] * (1 - t) + f->pal[a + 1][k] * t;
  }
  float kx = f->scale * w / 2;
#define P2(X, Y, C) { float u_ = (X * f->cs - Y * f->sn - f->cx) * kx + w * .5f, v_ = (X * f->sn + Y * f->cs - f->cy) * kx + h * .5f; \
    if (u_ >= 0 && u_ < w && v_ >= 0 && v_ < h) { float *p = buf + 4 * ((size_t)(int)v_ * w + (int)u_), *l = lut[(int)(C * 1023)]; \
      p[0] += l[0]; p[1] += l[1]; p[2] += l[2]; p[3] += 1; } }
  CHAOS(f, n, s, P2);
}

// Brightness 0-1 from density: logarithmic, so faint outer filaments and
// dense knots both keep their detail.
static float exposure(const float *buf, size_t n, float mean) {
  float *v = malloc(200000 * 4); int m = 0; size_t step = n / 190000 + 1;
  for (size_t i = 0; i < n; i += step) if (buf[4 * i + 3] > 0) v[m++] = logf(1 + buf[4 * i + 3] * 12 / mean);
  qsort(v, m, 4, cmpf);
  float r = m ? v[(int)(m * .997f)] : 1; free(v); return r > 0 ? r : 1;
}
static inline float tone(float d, float mean, float ref) {
  float a = logf(1 + d * 12 / mean) / ref; return powf(a > 1 ? 1 : a, 1.25f);
}

// How good a background it'd make: lots of fine line work (brightness
// changing from pixel to pixel), some dark space, spread over the frame,
// no big blown-out or foggy areas. 0 rejects.
static float judge(const Flame *f, uint64_t seed) {
  enum { W = 400, H = 250 };
  static float buf[W * H * 4], l[W * H];
  memset(buf, 0, sizeof buf);
  const uint64_t n = 3000000;
  draw(f, buf, W, H, n, seed + 1);
  float mean = (float)n / (W * H), ref = exposure(buf, W * H, mean), tot = 0;
  int dark = 0, hot = 0, cell[24] = {0};
  for (int i = 0; i < W * H; i++) {
    l[i] = tone(buf[4 * i + 3], mean, ref); tot += buf[4 * i + 3];
    if (l[i] < .10f) dark++; else cell[(i / W) * 4 / H * 6 + (i % W) * 6 / W]++;
    if (l[i] > .8f) hot++;
  }
  float dk = dark / (float)(W * H), ht = hot / (float)(W * H); int used = 0;
  for (int i = 0; i < 24; i++) used += cell[i] > W * H / 24 * .12f;
  if (tot < n * .5f || dk < .12f || dk > .72f || ht > .12f || used < 17) return 0;
  double ridge = 0; int lit = 0;
  for (int y = 2; y < H - 2; y++) for (int x = 2; x < W - 2; x++) {
    int i = y * W + x; if (l[i] < .10f) continue; lit++;
    // Ridges: brighter than both sides, in the strongest of four directions.
    float a = 2 * l[i] - l[i - 2] - l[i + 2], b = 2 * l[i] - l[i - 2 * W] - l[i + 2 * W],
          c = 2 * l[i] - l[i - 2 * W - 2] - l[i + 2 * W + 2], d = 2 * l[i] - l[i - 2 * W + 2] - l[i + 2 * W - 2];
    float hi = fmaxf(fmaxf(a, b), fmaxf(c, d)), lo = fminf(fminf(a, b), fminf(c, d));
    // A line is a ridge across and level along; a grain is a peak all round.
    float r = hi - 1.5f * fmaxf(lo, 0); if (r > .03f) ridge += fminf(r, .35f);
  }
  return 1000 * ridge / lit * (.6f + .4f * used / 24);
}

int main(int argc, char **argv) {
  static Flame f;
  if (argc == 4 && !strcmp(argv[1], "search")) {
    uint64_t a = strtoull(argv[2], 0, 10), n = strtoull(argv[3], 0, 10);
    for (uint64_t i = a; i < a + n; i++) if (build(&f, i)) { float q = judge(&f, i); if (q > 0) printf("%.2f %llu\n", q, (unsigned long long)i); }
    return 0;
  }
  if (argc == 3 && !strcmp(argv[1], "colours")) {  // ground, then the palette's five colours
    if (!build(&f, strtoull(argv[2], 0, 10))) return 1;
    for (int i = -1; i < 5; i++) { float *c = i < 0 ? f.bg : f.pal[i]; printf("%d,%d,%d\n", (int)(c[0] * 255), (int)(c[1] * 255), (int)(c[2] * 255)); }
    return 0;
  }
  if (argc != 7) return 2;
  uint64_t seed = strtoull(argv[2], 0, 10); int w = atoi(argv[3]), h = atoi(argv[4]), ss = atoi(argv[5]);
  uint64_t n = strtoull(argv[6], 0, 10) * 1000000ull;
  if (!build(&f, seed)) return 1;
  int W = w * ss, H = h * ss; size_t N = (size_t)W * H;
  float *buf = calloc(N * 4, 4); draw(&f, buf, W, H, n, seed + 1);
  float mean = (float)n / N, ref = exposure(buf, N, mean);
  unsigned char *out = malloc((size_t)w * h * 3);
  for (int y = 0; y < h; y++) for (int x = 0; x < w; x++) {
    float o[3] = {0};
    for (int j = 0; j < ss; j++) for (int i = 0; i < ss; i++) {
      float *p = buf + 4 * ((size_t)(y * ss + j) * W + x * ss + i), d = p[3], a = d > 0 ? tone(d, mean, ref) : 0;
      for (int k = 0; k < 3; k++) { float c = d > 0 ? p[k] / d : 0; o[k] += f.bg[k] * (1 - a) + (c + (1 - c) * .25f * a * a) * a; }
    }
    for (int k = 0; k < 3; k++) { float v = o[k] / (ss * ss); out[3 * ((size_t)y * w + x) + k] = v >= 1 ? 255 : (int)(v * 255 + .5f); }
  }
  fwrite(out, 3, (size_t)w * h, stdout);
  return 0;
}
