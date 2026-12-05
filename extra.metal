
  // ---- Desktop only: the M1 has room for far more than the app's background. ----

  // Independent random numbers per particle.
  static float4 rnd(uint i, float key) {
    uint4 v = uint4(i, uint(key) + 17u, i ^ 0x9e3779b9u, uint(key) * 31u + i * 7u);
    v = v * 1664525u + 1013904223u; v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
    v ^= v >> 16u; v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
    return float4(v >> 8u) / 16777216.0;
  }

  static float speck(int2 i) {
    uint h = uint(i.x) * 0x9e3779b1u ^ uint(i.y) * 0x85ebca77u;
    h ^= h >> 15; h *= 0x2c1b3c6du; h ^= h >> 12; h *= 0x297a2d39u; h ^= h >> 15;
    return float(h >> 8) / 16777216.0;
  }
  static float grit(float2 p) {
    float2 f = fract(p); f = f * f * (3 - 2 * f); int2 i = int2(floor(p));
    return mix(mix(speck(i), speck(i + int2(1, 0)), f.x), mix(speck(i + int2(0, 1)), speck(i + int2(1, 1)), f.x), f.y);
  }

  // ---- Stars: each can be anywhere in its square, and a square can hold none, one or two, so no grid shows. ----
  static uint4 mixBits(uint4 v) {
    v = v * 1664525u + 1013904223u; v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z;
    v ^= v >> 16u; v.x += v.y * v.w; v.y += v.z * v.x; v.z += v.x * v.y; v.w += v.y * v.z; return v;
  }
  static float4 unit(uint4 v) { return float4(v >> 8u) / 16777216.0; }
  // Columns repeat every 8192 squares, in step with the app's scroll counter, so nothing jumps when it wraps.
  static uint4 starBits(int2 id, uint seed, uint n) { return mixBits(uint4(uint(id.x) & 8191u, uint(id.y), seed * 2u + n, 9176u)); }
  // How far a star's light reaches, in points: the few brightest have fine glints.
  static float starReach(float w) { return mix(2.6f, 9.0f, g_smoothstep(0.25f, 0.9f, w)) + 13 * g_smoothstep(0.93f, 0.97f, w); }
  float3 starLight(float2 dv, float4 a, float4 b, float bright, float streak) {
    float2 e = float2(dv.x / streak, dv.y); float r2 = dot(e, e), r = sqrt(r2), m2 = a.w * a.w;
    // About a third of them waver, slowly and slightly; the rest shine steadily.
    float wav = b.z < 0.36f ? 0.1f + 0.2f * b.w : 0.0f;
    float tw = 1 + wav * (0.65f * sin(time * (0.7f + b.x * 1.3f) + b.y * 40) + 0.35f * sin(time * (1.7f + b.y * 1.6f) + b.x * 50));
    float3 tint = b.y < 0.5f ? mix(float3(1, 0.62f, 0.36f), float3(1, 0.95f, 0.88f), b.y * 2) : mix(float3(1, 0.98f, 0.96f), float3(0.52f, 0.7f, 1), b.y * 2 - 1);
    float core = exp(-r2 * 1.25f) * (m2 * m2 * 1.7f + 0.2f), halo = exp(-r * 0.62f) * 0.13f * m2 * a.w + exp(-r * 1.5f) * 0.25f * m2 * m2;
    float big = g_smoothstep(0.93f, 1.0f, a.w) * (streak < 3 ? 1.0f : 0.0f);
    float glint = big * 0.5f * (exp(-abs(e.x) * 0.36f - e.y * e.y * 5) + exp(-abs(e.y) * 0.36f - e.x * e.x * 5));
    return (mix(tint, float3(1), 0.35f) * core * (1 + big) + tint * (halo * (1 + big) + glint)) * bright * tw;
  }
  float3 stars(float2 pt, float cell, float speed, float dens, float bright, float streak, float seed) {
    float2 sh = starShift(seed), q = pt / cell + float2(sh.x, 0);
    int2 near = int2(floor(q - 0.5f)); float3 sum = 0;
    for (int j = 0; j < 4; j++) {
      int2 c = near + int2(j & 1, j >> 1);
      for (uint n = 0; n < 2; n++) {
        uint4 k = starBits(c + int2(int(sh.y), 0), uint(seed), n); float4 a = unit(k);
        if (a.x > dens * 0.5f) { continue; }
        float2 dv = (q - float2(c) - a.yz) * cell;
        sum += starLight(dv, a, unit(mixBits(k)), bright, streak) * smoothstep(0.5f, 0.36f, max(abs(dv.x), abs(dv.y)) / cell);
      }
    }
    return sum;
  }

  // ---- Asteroids: a deep field of rocks, far ones first. ----
  bool single() { return h1(slotK + 5.5f) < 0.4f; }
  float4 rockGeo(float i, float asp) {
    const float N = ROCKS; float k = slotK;
    if (single() && i > N - 1.5f) { return astGeo(0, k, slotT, asp); }
    float z = (i + h1(k + i * 1.37f + 0.2f)) / N;
    if (single()) { z *= 0.62f; }                 // a lone giant keeps a distant scatter for company
    float R = 0.0016f + 0.082f * pow(z, 13.0f) + 0.011f * z * z * z;
    float dur = mix(104.0f, 36.0f, z * z);
    float st = -12 + h1(k + i * 2.1f + 0.4f) * (SLOT - dur + 8);
    st = max(st, 1.5f + 6 * h1(k + i * 4.7f));
    float u = (slotT - st) / dur, ext = R * 1.2f + 0.02f;
    float cx = mix(asp * 0.5f + ext, -asp * 0.5f - ext, u);
    // Far rocks gather into a slanting belt; near ones stray anywhere.
    float g = h1(k + i * 3.3f + 0.6f) + h1(k + i * 5.9f + 1.6f) + h1(k + i * 7.7f + 2.6f) - 1.5f;
    float cy = g * mix(0.32f, 0.6f, z) + (h1(k + 0.8f) - 0.5f) * 0.45f * cx;
    return float4(cx, cy, R, u > 0 && u < 1 ? 1 : 0);
  }
  static float3x3 about(float3 u, float a) {
    float c = cos(a), s = sin(a), k = 1 - c;
    return float3x3(float3(c + u.x * u.x * k, u.x * u.y * k + u.z * s, u.x * u.z * k - u.y * s), float3(u.x * u.y * k - u.z * s, c + u.y * u.y * k, u.y * u.z * k + u.x * s), float3(u.x * u.z * k + u.y * s, u.y * u.z * k - u.x * s, c + u.z * u.z * k));
  }
  Corner rockQuad(uint v, uint i, thread float3& geo, thread float3x3& turn, thread float3& L) {
    float asp = size.x / max(size.y, 1.0f), ty = slot().z;
    if (ty < 2.5f || ty > 3.5f) { return corner_(float4(0), 0, true); }
    float4 g = rockGeo(i, asp); float2 c = CORNER_at(v) * 2 - 1; geo = g.xyz; L = sunOf(slotK);
    float key = fmod(slotK, 977.0f) + i * 0.37f;
    // One steady axis each, at one steady speed: a solid body in free fall. Great rocks turn slowly.
    bool lone = single() && i > ROCKS - 1.5f;
    float z = h1(key + 1.1f) * 1.2f - 0.6f, a = h1(key + 6.1f) * TAU, w = (lone ? 0.045f + h1(key + 3.3f) * 0.05f : 0.035f + h1(key + 3.3f) * 0.1f) * (h1(key + 8.2f) < 0.5f ? -1 : 1);
    float3 ax = float3(sqrt(1 - z * z) * float2(cos(a), sin(a)), z).xzy;
    turn = about(float3(0.6f, 0, 0.8f), key * 5) * about(float3(0, 1, 0), key * 2) * about(ax, fmod(time * w, TAU));
    return corner_(float4((g.x + c.x * g.z * 1.14f) * 2 / asp, (g.y + c.y * g.z * 1.14f) * 2, 0, 1), i, g.w < 0.5f);
  }
  // Smooth noise without sines: the rocks ask for a great deal of it.
  static float2 pair(float2 x, float y, float z) {
    float2 a = fract(x * 0.1031f), b = float2(fract(y * 0.1031f)), c = float2(fract(z * 0.1031f));
    float2 d = a * (c + 31.32f) + b * (a + 31.32f) + c * (b + 31.32f);
    a += d; b += d; c += d; return fract((a + b) * c);
  }
  static float rn(float3 p) {
    float3 i = floor(p), f = p - i; f = f * f * (3 - 2 * f);
    float2 x = float2(i.x, i.x + 1);
    float2 lo = pair(x, i.y, i.z), hi = pair(x, i.y + 1, i.z);
    float2 lo2 = pair(x, i.y, i.z + 1), hi2 = pair(x, i.y + 1, i.z + 1);
    float a = mix(mix(lo.x, lo.y, f.x), mix(hi.x, hi.y, f.x), f.y), b = mix(mix(lo2.x, lo2.y, f.x), mix(hi2.x, hi2.y, f.x), f.y);
    return mix(a, b, f.z);
  }
  // Bowl craters with raised rims, scattered over the solid.
  static float bowls(float3 p, float k) {
    float3 c = floor(p - 0.5f); float h = 0;
    for (int j = 0; j < 8; j++) {
      float3 id = c + float3(j & 1, (j >> 1) & 1, j >> 2);
      float3 q = fract((id + k) * float3(0.1031f, 0.103f, 0.0973f)); q += dot(q, q.yxz + 33.33f); q = fract((q.xxy + q.yxx) * q.zyx);
      float rr = 0.14f + 0.32f * q.x * q.x, d = length(p - id - 0.5f - (q - 0.5f) * 0.5f) / rr;
      if (d < 1.6f) { h += rr * (d < 1 ? (d * d - 1) * 0.5f + 0.16f : 0.16f * (1 - smoothstep(1.0f, 1.6f, d))); }
    }
    return h;
  }
  // ---- Particles: comet dust and ions, and the grit between asteroids. ----
  // Packs a soft round dot: its colour, and its place on the screen.
  struct Dot { float2 at; float r; float3 col; };
  Dot dot_(uint i) {
    Dot o; o.r = 0; o.at = 0; o.col = 0;
    float hgt = max(size.y, 1.0f), asp = size.x / hgt; float4 sl = slot(); float ty = sl.z, pt = 1 / hgt;
    float4 a = rnd(i, sl.x), b = rnd(i + 100003u, sl.x);
    if (ty > 7.5f && ty < 8.5f) {
      float4 v = place(asp); if (v.w < 0) { return o; }
      float2 dir = cometDir(sl.w), nrm = float2(-dir.y, dir.x);
      float gauss = (a.x + a.y + a.z - 1.5f) * 1.15f, side = h1(sl.w + 4.4f) > 0.5f ? 1 : -1;
      bool ion = i % 5u == 0u, chunk = i % 97u == 3u;
      float life = ion ? mix(7.0f, 13.0f, b.x) : mix(16.0f, 40.0f, b.x);
      float f = fract(time / life + b.y), along, across;
      if (ion) { along = 0.5f * f; across = gauss * (0.002f + along * 0.032f) + sin(along * 30 - time * 0.6f) * 0.0015f * f; }
      else {
        along = (0.1f + 0.36f * b.z) * pow(f, 1.15f);
        float jet = (a.w - 0.5f) * 0.016f * smoothstep(0.0f, 0.12f, f);          // thrown off every way, then swept back
        across = along * along * 0.35f * side + gauss * (0.0035f + along * 0.15f) + jet;
        along -= 0.007f * sin(min(f * 14, 3.14f)) * b.w;
      }
      o.at = v.xy + dir * along + nrm * across;
      float tw = ion ? 1 : 0.55f + 0.45f * sin(time * (0.7f + 2.6f * a.w) + b.w * 40);
      float fade = smoothstep(0.0f, 0.16f, f) * pow(1 - f, 1.3f);
      float big = chunk ? 1.0f : pow(b.w, 7);
      o.r = pt * mix(0.55f, chunk ? 1.9f : 1.35f, big);
      o.col = (ion ? float3(0.45f, 0.68f, 1) * 0.2f : mix(float3(1, 0.84f, 0.62f), float3(0.95f, 0.97f, 1), b.z) * mix(0.15f, 0.7f, big)) * fade * tw;
    } else if (ty > 2.5f && ty < 3.5f) {
      float z = a.z * a.z, dur = mix(108.0f, 44.0f, z), u = fract(slotT / dur + a.x);
      float cx = mix(asp * 0.5f + 0.02f, -asp * 0.5f - 0.02f, u);
      float g = a.y + b.x + b.y - 1.5f;
      o.at = float2(cx, g * 0.42f + (h1(sl.x + 0.8f) - 0.5f) * 0.45f * cx);
      float glint = 0.35f + 0.65f * pow(0.5f + 0.5f * sin(time * (0.3f + 1.6f * b.z) + b.w * 40), 3);
      o.r = pt * mix(0.5f, 1.15f, pow(b.w, 4));
      o.col = mix(float3(0.8f, 0.78f, 0.76f), float3(1, 0.86f, 0.68f), b.z) * glint * mix(0.16f, 0.5f, z) * smoothstep(2.0f, 14.0f, slotT) * smoothstep(SLOT - 1, SLOT - 9, slotT);
    }
    return o;
  }
