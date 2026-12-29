// The landing page hero's engine: a turbofan (engine-model.ts) lit like a
// studio photograph, drawn with WebGL2 on a canvas covering the hero. It
// appears behind a band of light sweeping from the intake back, then the fan
// spools up and the exhaust starts to glow. No dependencies.
//
// Metal looks like metal because of what it reflects, so the shader has a
// small imaginary studio (a big warm softbox, a cool strip light, a rim
// light) that every surface mirrors, sharply or softly by its roughness.
// Light reaching the fan is traced back out through the intake, so the lip
// shades it as a real one would.
//
// The engine is centred on (and sized by) an anchor element positioned with
// CSS, so its place in the layout stays in the stylesheet.

import {
  buildBody,
  buildFan,
  buildPlume,
  CHEVRONS,
  type Mesh,
} from "./engine-model";

const TAU = Math.PI * 2;
const ease = (t: number) => t * t * (3 - 2 * t);
const clamp01 = (t: number) => Math.max(0, Math.min(1, t));

// ---- Timeline (seconds) ----
const REVEAL_AT = 0.3;
const REVEAL = 1.9;
const SPOOL_AT = 1.5;
const SPOOL = 3.5;
// Slow enough to see the blades: the look of a long-exposure film, not blur.
const FULL_RPS = 0.42;

// The camera and the engine's stance: facing right and a little towards the
// viewer, nose very slightly up.
const CAMERA = 8.5;
const YAW = 0.74;
const PITCH = -0.1;

const VS = `#version 300 es
layout(location=0) in vec3 aPos;
layout(location=1) in vec3 aNormal;
layout(location=2) in vec2 aUv;
layout(location=3) in float aMaterial;
uniform mat3 uTurn;    // the engine's stance
uniform float uSpin;   // the fan's angle
uniform vec2 uCentre;  // the engine's centre and scale, in clip space
uniform vec2 uScale;
out vec3 vModel, vNormal, vModelNormal, vView;
out vec2 vUv;
flat out int vMaterial;
void main() {
  float c = cos(uSpin), s = sin(uSpin);
  mat3 spin = mat3(c, s, 0., -s, c, 0., 0., 0., 1.);
  vec3 p = spin * aPos, n = spin * aNormal;
  vModel = p; vModelNormal = n; vNormal = uTurn * n; vUv = aUv;
  vMaterial = int(aMaterial + .5);
  vec3 w = uTurn * (p + vec3(0., 0., .06));
  float d = ${CAMERA.toFixed(1)} - w.z;
  vView = vec3(0., 0., ${CAMERA.toFixed(1)}) - w;
  gl_Position = vec4(w.xy * uScale * ${CAMERA.toFixed(1)} + uCentre * d, (d - 8.5) * .1 * d, d);
}`;

const FS = `#version 300 es
precision highp float;
in vec3 vModel, vNormal, vModelNormal, vView;
in vec2 vUv;
flat in int vMaterial;
uniform mat3 uTurn;
uniform float uReveal, uSpin, uHeat;
out vec4 outColor;

float box(float x, float a, float b, float soft) {
  return smoothstep(a - soft, a + soft, x) * (1. - smoothstep(b - soft, b + soft, x));
}
// The studio, seen in a direction, softened by roughness.
vec3 studio(vec3 d, float rough) {
  float soft = .03 + rough * .75;
  vec3 c = mix(vec3(.018, .02, .028), vec3(.10, .115, .15), smoothstep(-.5, 1., d.y));
  float fade = 1. / (1. + rough * 1.6);
  vec2 key = vec2(d.x + .42 * d.y, d.y);
  c += vec3(3.4, 3.0, 2.5) * fade * box(key.x, -.42, .34, soft) * box(key.y, .5, .93, soft);
  c += vec3(1.1, 1.5, 2.1) * fade * box(d.x, .72, .9, soft) * box(d.y, -.55, .6, soft);
  c += vec3(1.7, 1.25, .8) * fade * box(d.x, -.97, -.84, soft) * box(d.y, -.3, .7, soft);
  c += vec3(.5, .36, .22) * fade * box(d.y, -.62, -.42, soft);
  return c;
}
// Whether a ray from inside the intake gets out past the lip (1) or meets
// the duct wall (0).
float outOfIntake(vec3 p, vec3 d) {
  if (p.z > .85 || dot(p.xy, p.xy) > .77) return 1.;
  if (p.z < -.3) return 1.;
  if (d.z <= .01) return 0.;
  vec2 q = p.xy + d.xy * (.87 - p.z) / d.z;
  return 1. - smoothstep(.72, .98, length(q));
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float groove(float x, float at, float w) { return 1. - smoothstep(w * .5, w, abs(x - at)); }

void main() {
  float angle = atan(vModel.y, vModel.x), r = length(vModel.xy), z = vModel.z;
  vec3 V = normalize(vView), N = normalize(vNormal), M = normalize(vModelNormal);
  if (dot(N, V) < 0.) { N = -N; M = -M; }

  vec3 albedo = vec3(.5); float metal = 1., rough = .3, ao = 1.;
  vec3 glow = vec3(0.);
  if (vMaterial == 0) {            // painted cowl: satin graphite, panelled
    albedo = vec3(.055, .062, .078); metal = 0.; rough = .2;
    float seg = angle * ${(CHEVRONS / TAU).toFixed(5)};
    float line = max(max(groove(z, .5, .006), groove(z, -.42, .006)),
                     (z < .5 && z > -.42) ? groove(fract(angle / 1.5708 + .12), .5, .003) : 0.);
    vec2 rivet = vec2(fract(angle * 30.) - .5, 0.);
    float rows = min(abs(abs(z - .5) - .025), abs(abs(z + .42) - .025));
    float dots = 1. - smoothstep(.004, .008, length(vec2(rivet.x / 30. * r, rows)));
    albedo *= 1. - .85 * line; ao *= 1. - .6 * line;
    albedo = mix(albedo, vec3(.16), dots * .7);
    // A fine champagne pinstripe, and bare metal chevrons.
    float stripe = groove(z, .64, .011);
    albedo = mix(albedo, vec3(.95, .72, .42), stripe); metal = stripe; 
    float bare = smoothstep(-.868, -.878, z);
    albedo = mix(albedo, vec3(.42, .39, .36), bare); metal = max(metal, bare); rough = mix(rough, .36, bare);
    ao *= .92 + .08 * cos(seg * 6.2832);
  } else if (vMaterial == 1) {     // polished lip
    albedo = vec3(.96, .90, .82); rough = .07;
    if (z < .3) { rough = .3; ao = .35; }
  } else if (vMaterial == 2) {     // acoustic liner: fine perforations
    albedo = vec3(.16, .165, .18); metal = .4; rough = .5;
    vec2 g = vec2(angle * 70., z * 80.); g.x += .5 * mod(floor(g.y), 2.);
    float hole = 1. - smoothstep(.16, .3, length(fract(g) - .5));
    float detail = 1. - smoothstep(.15, .5, max(fwidth(g.x), fwidth(g.y)));
    albedo *= 1. - .55 * hole * detail;
    float joint = groove(fract(angle / 2.0944 + .3), .5, .004); albedo *= 1. - .7 * joint;
    ao = mix(.18, .9, smoothstep(.1, .8, z));
  } else if (vMaterial == 3) {     // blades: dark composite, titanium edge
    float edge = 1. - smoothstep(.075, .1, vUv.x);
    float tip = smoothstep(.955, .975, vUv.y);
    float ti = max(edge, tip);
    albedo = mix(vec3(.24, .265, .31), vec3(.86, .83, .79), ti);
    metal = mix(.75, 1., ti); rough = mix(.27, .2, ti);
    rough += .04 * hash(floor(vec2(vUv.x * 6., vUv.y * 160.)));
    // Each blade shades the root and trailing edge of the next.
    ao = mix(.5, 1.25, smoothstep(0., .5, vUv.y)) * mix(1., .5, smoothstep(.25, 1., vUv.x));
  } else if (vMaterial == 4) {     // spinner, with its painted spiral
    albedo = vec3(.035, .038, .046); metal = 0.; rough = .16;
    float a = atan(vModel.y, vModel.x) - uSpin, t = clamp((.25 - r) / .25, 0., 1.);
    float turn = fract((a + t * 7.5) / 6.2832);
    float w = .13 * smoothstep(.02, .3, t) * (1. - smoothstep(.72, .9, t));
    float sp = smoothstep(.5 - w, .5 - w + .02, turn) * (1. - smoothstep(.5 + w - .02, .5 + w, turn)) * step(.01, w);
    albedo = mix(albedo, vec3(.86, .85, .82), sp);
    ao = mix(.4, 1., smoothstep(.36, .56, z));
  } else if (vMaterial == 5) {     // guide vanes
    albedo = vec3(.45, .46, .5); rough = .4; ao = .3;
  } else if (vMaterial == 6) {     // core cowl: heat-tinted titanium
    float t = smoothstep(-.95, -1.58, z);
    albedo = mix(vec3(.46, .44, .42), mix(vec3(.62, .42, .24), vec3(.36, .33, .52), smoothstep(.55, 1., t)), t);
    rough = .3; ao = smoothstep(-.85, -1.2, z) * .85 + .15;
    albedo *= 1. - .5 * groove(z, -1.33, .008);
    glow = vec3(1., .32, .08) * uHeat * .35 * smoothstep(-1.45, -1.58, z);
  } else if (vMaterial == 7) {     // plug
    albedo = vec3(.4, .34, .3); rough = .4;
    glow = vec3(1., .3, .07) * uHeat * .8 * smoothstep(-1.8, -1.5, z);
  } else {                         // dark insides
    albedo = vec3(.02); metal = 0.; rough = .8; ao = .25;
    if (z < -1.3) glow = vec3(1., .4, .12) * uHeat * 1.6;
  }

  // What it mirrors, unless the duct is in the way.
  vec3 R = reflect(-V, N), Rm = transpose(uTurn) * R;
  float open = outOfIntake(vModel, Rm), nv = max(dot(N, V), 0.);
  bool inside = z > -.3 && z < .85 && r < .8775 && vMaterial != 0;
  vec3 seen = studio(R, rough);
  if (inside) seen = mix(vec3(.05, .052, .06) + .09 * seen, seen, open);
  vec3 F0 = mix(vec3(.045), albedo, metal);
  vec3 F = F0 + (max(vec3(1. - rough), F0) - F0) * pow(1. - nv, 5.);
  // Soft light all round, and the key light with the lip's shadow.
  vec3 L = normalize(vec3(-.35, .8, .62));
  float shadow = inside ? outOfIntake(vModel, transpose(uTurn) * L) : 1.;
  float key = max(dot(N, L), 0.) * shadow;
  vec3 H = normalize(L + V); float gloss = 2. / (rough * rough * rough * rough + .002) ;
  float spec = pow(max(dot(N, H), 0.), min(gloss, 900.)) * min(gloss * .02, 2.4) * shadow;
  vec3 diffuse = albedo * (1. - metal) * (studio(N, 1.) * .9 + key * vec3(2.3, 2.1, 1.85));
  vec3 color = (diffuse + seen * F * 1.15) * ao + F * (spec * .7 + key * metal * .28) * ao + glow;

  // The reveal: solid up to a band of light, nothing beyond it.
  float front = 1.0 - z;
  if (front > uReveal) discard;
  float band = exp(-(uReveal - front) * 14.) * step(uReveal, 2.99);
  color += vec3(1.5, 1.0, .5) * band * 1.6;

  // Filmic tone curve, then to screen brightness.
  color *= 1.1;
  color = clamp((color * (2.51 * color + .03)) / (color * (2.43 * color + .59) + .14), 0., 1.);
  outColor = vec4(pow(color, vec3(1. / 2.2)), 1.);
}`;

const PLUME_FS = `#version 300 es
precision highp float;
in vec3 vModel, vNormal, vModelNormal, vView;
in vec2 vUv;
flat in int vMaterial;
uniform float uTime, uHeat;
out vec4 outColor;
float hash(float p) { return fract(sin(p * 127.1) * 43758.5453); }
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p); f = f * f * (3. - 2. * f);
  float a = hash(i.x + i.y * 57.), b = hash(i.x + 1. + i.y * 57.), c = hash(i.x + (i.y + 1.) * 57.), d = hash(i.x + 1. + (i.y + 1.) * 57.);
  return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}
void main() {
  // Brightest through the middle, melting away at its sides and aft.
  float facing = abs(dot(normalize(vNormal), normalize(vView)));
  float v = vUv.y, streak = noise(vec2(vUv.x * 46., v * 5. - uTime * 2.6));
  streak = mix(streak, noise(vec2(vUv.x * 110., v * 3. - uTime * 3.4)), .4);
  float a = pow(facing, 2.2) * pow(1. - v, 2.4) * smoothstep(0., .05, v) * (.45 + .9 * streak) * uHeat;
  vec3 hot = mix(vec3(1., .62, .3), vec3(.75, .28, .16), smoothstep(0., .5, v));
  vec3 c = vMaterial == 0 ? hot * .85 : vec3(.34, .42, .62) * .16;
  outColor = vec4(c * a, 0.);
}`;

function program(gl: WebGL2RenderingContext, vs: string, fs: string) {
  const p = gl.createProgram();
  for (const [type, source] of [
    [gl.VERTEX_SHADER, vs],
    [gl.FRAGMENT_SHADER, fs],
  ] as const) {
    const shader = gl.createShader(type);
    if (!shader) throw new Error("no shader");
    gl.shaderSource(shader, source);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS))
      throw new Error(gl.getShaderInfoLog(shader) ?? "compile");
    gl.attachShader(p, shader);
  }
  gl.linkProgram(p);
  if (!gl.getProgramParameter(p, gl.LINK_STATUS))
    throw new Error(gl.getProgramInfoLog(p) ?? "link");
  const uniforms = new Map<string, WebGLUniformLocation | null>();
  return {
    use: () => gl.useProgram(p),
    at: (name: string) => {
      if (!uniforms.has(name))
        uniforms.set(name, gl.getUniformLocation(p, name));
      return uniforms.get(name) ?? null;
    },
  };
}

function upload(gl: WebGL2RenderingContext, mesh: Mesh) {
  const vao = gl.createVertexArray();
  gl.bindVertexArray(vao);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, mesh.vertices, gl.STATIC_DRAW);
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, mesh.indices, gl.STATIC_DRAW);
  let offset = 0;
  [3, 3, 2, 1].forEach((size, i) => {
    gl.enableVertexAttribArray(i);
    gl.vertexAttribPointer(i, size, gl.FLOAT, false, 36, offset * 4);
    offset += size;
  });
  return () => {
    gl.bindVertexArray(vao);
    gl.drawElements(gl.TRIANGLES, mesh.indices.length, gl.UNSIGNED_INT, 0);
  };
}

/** Starts the engine on `canvas`, sized and placed by `anchor`. Calls
 * `onFail` if it can't be drawn here (no WebGL2). Returns a cleanup. */
export function startEngineFx(
  canvas: HTMLCanvasElement,
  anchor: HTMLElement,
  onFail: () => void,
): () => void {
  const host = canvas.parentElement;
  const gl = canvas.getContext("webgl2", {
    alpha: true,
    antialias: true,
    premultipliedAlpha: true,
  });
  if (!gl || !host) {
    onFail();
    return () => {};
  }
  let solid: ReturnType<typeof program>;
  let plume: ReturnType<typeof program>;
  try {
    solid = program(gl, VS, FS);
    plume = program(gl, VS, PLUME_FS);
  } catch (error) {
    console.warn("Engine shaders failed:", error);
    onFail();
    return () => {};
  }
  const drawBody = upload(gl, buildBody());
  const drawFan = upload(gl, buildFan());
  const drawPlume = upload(gl, buildPlume());

  const centre = [0, 0];
  const scale = [1, 1];
  const layout = () => {
    const rect = host.getBoundingClientRect();
    const box = anchor.getBoundingClientRect();
    const dpr = Math.min(2, window.devicePixelRatio || 1);
    const w = Math.max(1, Math.round(rect.width * dpr));
    const h = Math.max(1, Math.round(rect.height * dpr));
    if (canvas.width !== w || canvas.height !== h) {
      canvas.width = w;
      canvas.height = h;
    }
    centre[0] = ((box.x + box.width / 2 - rect.x) / rect.width) * 2 - 1;
    centre[1] = 1 - ((box.y + box.height / 2 - rect.y) / rect.height) * 2;
    const unit = box.width * 0.37;
    scale[0] = (unit * 2) / rect.width;
    scale[1] = (unit * 2) / rect.height;
  };

  let time = 0;
  let spin = 0.1;
  const spool = () => ease(clamp01((time - SPOOL_AT) / SPOOL));

  const draw = () => {
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.clearColor(0, 0, 0, 0);
    gl.depthMask(true); // (or the depth buffer wouldn't clear)
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.enable(gl.DEPTH_TEST);
    gl.disable(gl.BLEND);

    // Facing right, with a slow, gentle sway.
    const yaw = YAW + 0.05 * Math.sin(time * 0.42);
    const pitch = PITCH + 0.022 * Math.sin(time * 0.31 + 1);
    const [cy, sy] = [Math.cos(yaw), Math.sin(yaw)];
    const [cp, sp] = [Math.cos(pitch), Math.sin(pitch)];
    const turn = [cy, sp * sy, -cp * sy, 0, cp, sp, sy, -sp * cy, cp * cy];
    const heat = spool() * (0.94 + 0.06 * Math.sin(time * 9));
    // The band of light runs from the lip (0) to past the plug (3).
    const reveal = 3.05 * ease(clamp01((time - REVEAL_AT) / REVEAL));

    const shared = (p: ReturnType<typeof program>) => {
      p.use();
      gl.uniformMatrix3fv(p.at("uTurn"), false, turn);
      gl.uniform2f(p.at("uCentre"), centre[0], centre[1]);
      gl.uniform2f(p.at("uScale"), scale[0], scale[1]);
      gl.uniform1f(p.at("uHeat"), heat);
      gl.uniform1f(p.at("uSpin"), 0);
    };
    shared(solid);
    gl.uniform1f(solid.at("uReveal"), reveal);
    drawBody();
    gl.uniform1f(solid.at("uSpin"), spin);
    drawFan();

    if (heat > 0.01) {
      shared(plume);
      gl.uniform1f(plume.at("uTime"), time);
      gl.depthMask(false);
      gl.enable(gl.BLEND);
      gl.blendFunc(gl.ONE, gl.ONE);
      drawPlume();
    }
  };

  layout();
  let frame = 0;
  const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
  if (still) {
    // No animation: the finished engine, running, as a photograph.
    time = SPOOL_AT + SPOOL;
    draw();
  } else {
    let last = performance.now();
    const tick = (now: number) => {
      // (A background tab pauses rather than jumps ahead.)
      const dt = Math.min(0.05, (now - last) / 1000);
      last = now;
      time += dt;
      spin += FULL_RPS * TAU * (0.12 + 0.88 * spool()) * dt;
      draw();
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
  }
  const resize = new ResizeObserver(() => {
    layout();
    draw();
  });
  resize.observe(host);
  resize.observe(anchor);
  const lost = (event: Event) => {
    event.preventDefault();
    cancelAnimationFrame(frame);
    resize.disconnect();
    onFail();
  };
  canvas.addEventListener("webglcontextlost", lost);
  return () => {
    cancelAnimationFrame(frame);
    resize.disconnect();
    canvas.removeEventListener("webglcontextlost", lost);
  };
}
