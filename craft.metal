
  // ---- Man-made visitors: solids from crafts.py, traced in tiles that know which solids can show in them. ----
  uint2 mask = uint2(0xffffffffu), shade = uint2(0xffffffffu);
  static int after(uint2 mask, int i) {
    int j = i + 1;
    if (j < 32) { uint m = mask.x >> uint(j); if (m != 0) { return j + ctz(m); } j = 32; }
    if (j > 63) { return 64; }
    uint m = mask.y >> uint(j - 32); return m != 0 ? j + ctz(m) : 64;
  }
  struct Craft { float3 ex, ey, ez, L, Lo; float2 c, ring; float R, key, pw, thr; int first, n; bool wreck, frag, on; int kind; };  // kind: 0 station 1 probe 2 stage 3 hauler 4 cruiser 5 shuttle 6 scrap
  struct Solid { float3 c, h; float k, m; float4 e; };
  const device Solid* kit = nullptr;   // the main craft's solids, worked out once a frame
  Solid solid(Craft C, int i) {
    if (kit) { return kit[i]; }
    Solid s;
    if (C.frag) {  // torn plate, with a broken beam or two
      float4 r = rnd(uint(i) + 7u, C.key), q = rnd(uint(i) + 77u, C.key);
      s.c = i == 0 ? float3(0) : (r.xyz - 0.5f) * float3(0.7f, 0.1f, 0.5f); s.e = float4(0.6f + 0.6f * q.y, 0.6f + 0.6f * q.z, 1, 0);
      if (i == 0) { s.k = q.w < 0.5f ? 0 : 8; s.h = float3(0.5f + 0.4f * r.x, 0.015f + 0.1f * r.y * r.y, 0.3f + 0.3f * r.z); s.m = q.x < 0.3f ? 2 : q.x < 0.6f ? 0 : 6; if (s.m > 1 && s.m < 3) { s.k = 0; s.h.y = 0.012f; } }
      else if (i == 1) { s.k = 12; s.h = float3(0.75f, 0.06f, 0.06f); s.m = 9; }
      else { s.k = 15; s.h = (q.xyz - 0.5f) * float3(1.4f, 0.5f, 1); s.e.x = 0.02f; s.m = 4; }
      return s;
    }
    int j = (C.first + i) * 3; float4 a = SOLIDS_[j], b = SOLIDS_[j + 1]; s.e = SOLIDS_[j + 2];
    s.c = a.xyz; s.k = a.w; s.h = b.xyz; s.m = b.w;
    if (s.e.w > 2) { s.e.zw = C.ring; }
    if (C.wreck && i > 0) {
      float4 r = rnd(uint(i), C.key), q = rnd(uint(i) + 99u, C.key); bool big = dot(s.h, s.h) > 0.02f;
      if (r.w < (big ? 0.12f : 0.36f)) { s.m = -1; }
      if (q.w < 0.4f) { s.c += (r.xyz - 0.5f) * (big ? 0.12f : 0.3f); }
      if (s.k > 12.5f && s.k < 13.5f) { s.h.z *= mix(0.4f, 1.0f, q.x); }
      if (s.k < 0.5f && s.h.y < 0.01f) { float a = (q.y - 0.5f) * 1.3f; s.e.zw = float2(cos(a), sin(a)); }
    }
    return s;
  }
  // Where a wreck is burnt through: above 0.6 the plating is gone.
  static float burn(float3 q, float k) { return rn(q * 4.5f + k) * 0.66f + rn(q * 14 + k) * 0.23f + rn(q * 47) * 0.11f; }
  static bool gap(float3 q, float3 n, Solid s) {
    if (s.k > 12.5f) { return abs(q.x) < s.h.x * 0.09f; }
    if (abs(n.x) > 0.5f) { return max(abs(q.y) / s.h.y, abs(q.z) / s.h.z) < 0.74f; }
    float w = abs(n.y) > 0.5f ? q.z / s.h.z : q.y / s.h.y, b = q.x / (s.h.y * 2.1f), f = fract(b), side = fmod(abs(floor(b)), 2.0f) < 0.5f ? 1.0f : -1.0f;
    return !(abs(w) > 0.78f || min(f, 1 - f) < 0.07f || abs(f * 2 - 1 - w * side) < 0.17f);
  }
  static float3 turnX(float3 p, float2 cs) { return float3(p.x, cs.x * p.y + cs.y * p.z, cs.x * p.z - cs.y * p.y); }
  static float3 backX(float3 p, float2 cs) { return float3(p.x, cs.x * p.y - cs.y * p.z, cs.x * p.z + cs.y * p.y); }
  static void near(thread float& t0, thread float3& n0, thread float& t9, thread float3& n9, float t, float3 n) { if (t < t0) { t0 = t; n0 = n; } if (t > t9) { t9 = t; n9 = n; } }
  // Distance to a solid (1e6 for a miss); n in the solid's own frame, q where, in_ when it's the inside of torn plating.
  float strike(Solid s, float3 o, float3 d, bool wreck, float key, thread float3& n, thread float3& q, thread bool& in_) {
    const float MISS = 1e6f; in_ = false;
    o -= s.c; float3 pp = o - d * dot(o, d);
    bool boxy = s.k < 0.5f || s.k == 8 || s.k == 12 || s.k == 13, rodlike = s.k == 15;
    float rm = max(s.h.x, s.h.z), r2 = boxy ? dot(s.h, s.h) : rodlike ? dot(s.h, s.h) + 0.001f : rm * rm + s.h.y * s.h.y;
    if (s.m < -0.5f || dot(pp, pp) > r2) { return MISS; }
    if (rodlike) {
      float l = length(s.h); float3 u = s.h / l; float oa = dot(o, u), da = dot(d, u); float3 a = o - u * oa, b = d - u * da;
      float A = dot(b, b), B = dot(a, b), D = B * B - A * (dot(a, a) - s.e.x * s.e.x); if (D < 0 || A < 1e-7f) { return MISS; }
      float t = (-B - sqrt(D)) / A, x = oa + da * t; if (t < 0 || abs(x) > l) { return MISS; }
      n = (a + b * t) / s.e.x; q = o + d * t; return t;
    }
    if (s.e.w != 0) { o = turnX(o, s.e.zw); d = turnX(d, s.e.zw); }
    float t0 = -MISS, t9 = MISS; float3 n0 = 0, n9 = 0;
    if (boxy) {
      float3 inv = 1 / (d + 1e-7f), a = (-s.h - o) * inv, b = (s.h - o) * inv, lo = min(a, b), hi = max(a, b), sg = -sign(d);
      if (s.k == 8) {  // six more planes: the sides lean in toward +x, and the long edges are bevelled
        t0 = lo.x; t9 = hi.x; n0 = float3(sg.x, 0, 0); n9 = -n0;
        float2 m = (1 + s.e.xy) * 0.5f, g = (s.e.xy - 1) / (2 * s.h.x); const float CH = 1.62f;
        float mm = dot(m, float2(0.5f)) * CH, gg = dot(g, float2(0.5f)) * CH;
        for (int i = 0; i < 4; i++) {
          float3 N = i == 0 ? float3(0, 1, 0) : i == 1 ? float3(0, 0, 1) : i == 2 ? float3(0, 1 / s.h.y, 1 / s.h.z) : float3(0, 1 / s.h.y, -1 / s.h.z);
          float w0 = i == 0 ? s.h.y * m.x : i == 1 ? s.h.z * m.y : mm, w1 = i == 0 ? s.h.y * g.x : i == 1 ? s.h.z * g.y : gg;
          for (int j = 0; j < 2; j++) {
            float3 P = float3(-w1, j ? -N.yz : N.yz); float dn = dot(P, d), t = (w0 - dot(P, o)) / (abs(dn) < 1e-7f ? 1e-7f : dn);
            if (dn < 0) { if (t > t0) { t0 = t; n0 = P; } } else if (t < t9) { t9 = t; n9 = P; }
          }
        }
        n0 = normalize(n0); n9 = normalize(n9);
      } else {
        t0 = max(max(lo.x, lo.y), lo.z); t9 = min(min(hi.x, hi.y), hi.z);
        n0 = (lo.x >= t0 ? float3(1, 0, 0) : lo.y >= t0 ? float3(0, 1, 0) : float3(0, 0, 1)) * sg;
        n9 = (hi.x <= t9 ? float3(1, 0, 0) : hi.y <= t9 ? float3(0, 1, 0) : float3(0, 0, 1)) * -sg;
      }
      if (t9 < max(t0, 0.0f)) { return MISS; }
    } else if (s.k == 4) {
      float b = dot(o, d), D = b * b - dot(o, o) + s.h.x * s.h.x; if (D < 0) { return MISS; } D = sqrt(D);
      t0 = -b - D; t9 = -b + D; n0 = (o + d * t0) / s.h.x; n9 = (o + d * t9) / s.h.x;
    } else if (s.k == 9) {
      float g = s.h.y / (s.h.x * s.h.x), A = g * dot(d.xz, d.xz), B = g * dot(o.xz, d.xz) - 0.5f * d.y, K = g * dot(o.xz, o.xz) - o.y, D = B * B - A * K;
      if (D < 0) { return MISS; } D = sqrt(D); A = max(A, 1e-6f);
      for (int i = 0; i < 2; i++) {
        float t = (-B + (i ? D : -D)) / A; q = o + d * t;
        if (t > 0 && dot(q.xz, q.xz) < s.h.x * s.h.x && !(wreck && burn(q + s.c, key) > 0.6f)) { n = normalize(float3(2 * g * q.x, -1, 2 * g * q.z)); in_ = false; if (dot(n, d) > 0) { n = -n; } return t; }
      }
      return MISS;
    } else {  // cylinders, cones, bells and rings, all about x here
      int ax = s.k < 3.5f ? int(s.k) : s.k < 7.5f ? int(s.k) - 4 : 1;
      if (ax == 2) { o = o.yzx; d = d.yzx; } else if (ax == 3) { o = o.zxy; d = d.zxy; }
      bool bellish = s.k == 10, ring = s.k == 14, cone = s.k > 4.5f && s.k < 10.5f; float H = s.h.y, a = cone ? (s.h.x + s.h.z) * 0.5f : s.h.x, b = cone ? (s.h.z - s.h.x) / (2 * H) : 0;
      t0 = MISS; t9 = -MISS;
      for (int w = 0; w < (ring ? 2 : 1); w++) {
        float ra = w ? s.h.z : a, e = ra + b * o.x, A = dot(d.yz, d.yz) - b * b * d.x * d.x, B = dot(o.yz, d.yz) - b * d.x * e, K = dot(o.yz, o.yz) - e * e, D = B * B - A * K;
        if (D < 0 || abs(A) < 1e-7f) { continue; } D = sqrt(D);
        for (int i = 0; i < 2; i++) {
          float t = (-B + (i ? D : -D)) / A, x = o.x + d.x * t; if (abs(x) > H || t < 0) { continue; }
          float r = ra + b * x; float3 N = float3(-b, (o.yz + d.yz * t) / r) / sqrt(1 + b * b); near(t0, n0, t9, n9, t, w ? -N : N);
        }
      }
      if (!bellish && abs(d.x) > 1e-6f) {
        for (int i = -1; i < 2; i += 2) {
          float t = (i * H - o.x) / d.x; float2 z = o.yz + d.yz * t; float r = a + b * i * H, l = dot(z, z);
          if (t > 0 && l < r * r && !(ring && l < s.h.z * s.h.z)) { near(t0, n0, t9, n9, t, float3(i, 0, 0)); }
        }
      }
      if (t0 > 1e5f) { return MISS; }
      if (bellish && dot(n0, d) > 0) { n0 = -n0; in_ = true; }
      n = n0; q = o + d * t0;
      bool go = wreck && !bellish && burn(q + s.c, key) > 0.6f;
      if (go && t9 > t0) { q = o + d * t9; n = -n9; in_ = true; t0 = t9; if (burn(q + s.c, key) > 0.6f) { return MISS; } }
      if (ax == 2) { q = q.zxy; n = n.zxy; } else if (ax == 3) { q = q.yzx; n = n.yzx; }
      return t0;
    }
    bool thin = s.k == 12 || s.k == 13;
    for (int i = 0; i < 2; i++) {
      float t = i ? t9 : t0; n = i ? n9 : n0; q = o + d * t;
      if (t > 0 && !(thin && gap(q, n, s)) && !(wreck && s.k != 12 && burn(q + s.c, key) > 0.6f)) { if (i) { n = -n; in_ = !thin; } return t; }
      if (!thin && !wreck) { return MISS; }
    }
    return MISS;
  }

  // ---- Surfaces ----
  static float4 sane(float4 c) { return select(c, float4(0), isnan(c) || isinf(c)); }
  struct Skin { float3 alb, em, f0; float gloss; };
  static float4 hash4(float2 i, float k) { return unit(mixBits(uint4(uint(int(i.x)), uint(int(i.y)), uint(int(k * 64)), 771u))); }
  // Uneven plating: tone, joint, and how the surface dips at the joint.
  static float4 plates(float2 q, float f, float k, float pw) {
    float fade = smoothstep(0.45f, 0.14f, pw * f); if (fade <= 0) { return float4(0.5f, 0, 0, 0); }
    q *= f; float2 i = floor(q), c = q - i; float4 r = hash4(i, k); float lo = 0, hi = 1, id = r.z; bool x = r.x < 0.5f; float a = x ? c.x : c.y;
    if (r.w > 0.2f) { float s = 0.3f + 0.4f * r.y; if (a < s) { hi = s; } else { lo = s; id = fract(id * 7.31f + 0.37f); } }
    float2 l = x ? float2(a - lo, c.y) : float2(c.x, a - lo), h = x ? float2(hi - a, 1 - c.y) : float2(1 - c.x, hi - a);
    float d = min(min(l.x, l.y), min(h.x, h.y)), w = max(0.018f, pw * f * 0.8f); float2 g = d == l.x ? float2(-1, 0) : d == h.x ? float2(1, 0) : d == l.y ? float2(0, -1) : float2(0, 1);
    return float4(mix(0.5f, id, fade), fade * (1 - smoothstep(w * 0.5f, w * 1.4f, d)), g * fade * 0.4f * (1 - smoothstep(w, w * 2.6f, d)));
  }
  static float line_(float x, float w) { return 1 - smoothstep(0.0f, w, min(fract(x), 1 - fract(x))); }
  // Rows of lit windows, in runs, with whole decks dark.
  static float3 windows(float2 q, float k, float pw) {
    float2 g = q * float2(88, 62), i = floor(g), f = abs(g - i - 0.5f); float a = pw * 88, b = pw * 62;
    float4 r = hash4(i, k), run = hash4(float2(floor(i.x / 9), i.y), k + 3);
    float on = step(hash4(float2(0, i.y), k + 1).x, 0.4f) * step(run.x, 0.6f) * step(r.x, 0.82f);
    float box_ = smoothstep(0.26f + a, 0.26f - a * 0.3f, f.x) * smoothstep(0.2f + b, 0.2f - b * 0.3f, f.y);
    return mix(float3(1, 0.7f, 0.4f), float3(0.75f, 0.88f, 1), step(0.8f, run.y)) * on * box_ * (0.8f + 1.8f * r.y);
  }
  Skin skinOf(Solid s, float3 q, float3 p, bool in_, thread float3& n, Craft C) {
    Skin k; k.alb = 0.7f; k.em = 0; k.f0 = 0.04f; k.gloss = 24; float pw = C.pw, m = s.m; float3 an = abs(n);
    bool live = !C.wreck && !C.frag;
    int f = an.x > max(an.y, an.z) ? 0 : an.y > an.z ? 1 : 2;       // flat faces are mapped from their own side
    float2 uv = f == 0 ? q.zy : f == 1 ? q.xz : q.xy; uv += s.c.xy * 3.7f + float2(f) * 0.31f;
    float3 tu = f == 0 ? float3(0, 0, 1) : float3(1, 0, 0), tv = f == 1 ? float3(0, 0, 1) : float3(0, 1, 0);
    int ax = (s.k > 0.5f && s.k < 3.5f) ? int(s.k) : (s.k > 4.5f && s.k < 7.5f) ? int(s.k) - 4 : 0;
    if (ax > 0) {  // round things: along, and around
      float3 A = ax == 1 ? float3(1, 0, 0) : ax == 2 ? float3(0, 1, 0) : float3(0, 0, 1); float2 c = ax == 1 ? q.yz : ax == 2 ? q.zx : q.xy; float l = length(c), a = atan2(c.y, c.x) / TAU;
      if (abs(dot(n, A)) < 0.8f) { uv = float2(dot(q, A) + s.c.x * 3.7f, a * max(round(TAU * s.h.x * 14), 4.0f) / 14); tu = A; tv = cross(A, n); } else { uv = float2(a * 8 / 14, l); tu = cross(A, n); tv = 0; }
    }
    float wear = rn(p * 9 + 3) * 0.6f + rn(p * 31) * 0.4f;
    if (in_ && m != 7 && m != 5) {     // inside torn plating: ribs and decks in the dark
      float ribs = max(line_(uv.x * 13, 0.16f), line_(uv.y * 17, 0.14f));
      k.alb = mix(float3(0.07f), float3(0.24f, 0.23f, 0.22f), ribs) * (0.6f + 0.6f * wear); k.f0 = 0.1f;
    } else if (m < 0.5f || m == 6 || m == 18) {
      bool hullish = m > 1; float4 a = plates(uv, hullish ? 11 : 13, s.c.x, pw), b = plates(uv, hullish ? 34 : 40, s.c.y + 9, pw);
      float3 tint = !hullish ? float3(0.74f, 0.735f, 0.72f) : C.kind == 3 ? float3(0.62f, 0.61f, 0.58f) : mix(float3(0.43f, 0.46f, 0.51f), float3(0.56f, 0.53f, 0.48f), h1(C.key + 1.4f));
      k.alb = tint * (0.8f + 0.3f * a.x + 0.16f * (b.x - 0.5f)) * (1 - 0.4f * a.y) * (1 - 0.16f * b.y) * (0.86f + 0.2f * wear);
      k.f0 = 0.05f + 0.1f * b.x; k.gloss = mix(16.0f, 60.0f, a.x);
      if (b.x > 0.94f) { k.alb *= 0.6f; k.f0 = 0.2f; }            // machinery covers
      n = normalize(n + tu * (0.8f * a.z + 0.25f * b.z) + tv * (0.8f * a.w + 0.25f * b.w));
      if (hullish) {
        float3 mark = h1(C.key + 8.8f) < 0.34f ? float3(0.62f, 0.2f, 0.1f) : h1(C.key + 8.8f) < 0.67f ? float3(0.66f, 0.45f, 0.12f) : float3(0.12f, 0.36f, 0.42f);
        float band = step(abs(fract(p.x * 1.6f + 0.2f) - 0.5f), 0.02f) + step(abs(fract(p.x * 1.6f + 0.27f) - 0.5f), 0.006f);
        k.alb = mix(k.alb, mark * (0.6f + 0.5f * wear), min(band, 1.0f) * step(wear, 0.66f) * 0.85f);
        if (live && an.y < 0.9f) {
          k.em = windows(f == 0 ? float2(p.z, p.y) : p.xy, C.key, pw) * 1.5f;
          float2 l = float2(abs(fract(p.x * 4 + 0.3f) - 0.5f) / 4, p.y - s.c.y - s.h.y * 0.5f);   // floodlights washing down the plating
          k.em += k.alb * float3(1, 0.86f, 0.66f) * 0.55f * exp(-l.x * l.x * 900 * (1 + 8 * max(l.y + 0.02f, 0.0f)) - abs(l.y) * 30);
        }
      }
      if (m == 18) {                                             // hangar mouth
        float2 g = abs(q.xy) / s.h.xy; float edge = max(smoothstep(0.9f, 0.95f, g.x), smoothstep(0.78f, 0.86f, g.y));
        float bay = 0.55f + 0.45f * line_(q.x * 28, 0.2f); k.alb = mix(float3(0.1f), k.alb, edge);
        if (live) { k.em = mix(float3(1, 0.8f, 0.52f) * bay * (0.75f - 0.5f * q.y / s.h.y) * 1.3f, float3(0), edge); }
      }
    } else if (m < 1.5f) {                                         // gold foil, crumpled
      float3 w = float3(rn(q * 34 + 2), rn(q * 34 + 17), rn(q * 34 + 41)) - 0.5f, v = float3(rn(q * 90), rn(q * 90 + 9), rn(q * 90 + 27)) - 0.5f;
      n = normalize(n + w * 0.95f + v * 0.5f * smoothstep(0.5f, 0.1f, pw * 90));
      k.alb = float3(0.3f, 0.17f, 0.04f) * (1 - 0.4f * line_(uv.x * 7, max(0.02f, pw * 7))); k.f0 = float3(0.95f, 0.66f, 0.26f); k.gloss = 34;
    } else if (m < 2.5f || m == 12) {                               // solar cells
      float2 g = m == 12 ? float2(q.x * 64, q.z * 64) : q.xz * 44, pan = m == 12 ? float2(q.x * 16, q.z * 22) : q.xz * 11; float4 r = hash4(floor(pan), s.c.x + s.c.z * 3);
      float fine = max(line_(g.x, 0.1f), line_(g.y, 0.1f)) * smoothstep(0.5f, 0.2f, pw * 50), fold = max(line_(pan.y, max(pw * 22, 0.05f)), 0.5f * line_(pan.x, max(pw * 16, 0.05f)));
      if (n.y > 0) {
        k.alb = mix(mix(float3(0.01f, 0.017f, 0.055f), float3(0.02f, 0.034f, 0.1f), r.x), float3(0.4f, 0.41f, 0.45f), max(fine * 0.16f, fold * 0.42f));
        k.f0 = float3(0.06f, 0.08f, 0.14f); k.gloss = 90; n = normalize(n + float3(r.y - 0.5f, 0, r.z - 0.5f) * 0.07f);   // no two cells sit quite level
      } else { k.alb = float3(0.46f, 0.33f, 0.17f) * (0.8f + 0.3f * r.x) * (1 - 0.45f * max(fine * 0.5f, fold)); }
    } else if (m < 3.5f) {                                         // radiators
      float x = line_(uv.x * 34, max(pw * 34, 0.08f)) * smoothstep(0.5f, 0.15f, pw * 34), z = line_(uv.y * 8, max(pw * 8, 0.04f));
      k.alb = float3(0.78f, 0.78f, 0.76f) * (1 - 0.2f * x) * (1 - 0.35f * z) * (0.88f + 0.14f * wear); k.gloss = 20;
      if (live && C.kind > 2 && C.kind < 5) { k.em = float3(0.5f, 0.1f, 0.03f) * 0.16f * smoothstep(0.1f, -0.2f, length(p.yz) - 0.22f); }   // warm near the engines
    } else if (m < 4.5f) {                                         // dark machinery
      float4 a = plates(uv, ax > 0 ? 14 : 26, s.c.z, pw); k.alb = float3(0.17f, 0.17f, 0.18f) * (0.8f + 0.5f * a.x) * (1 - 0.25f * a.y) * (0.8f + 0.4f * wear); k.f0 = 0.22f; k.gloss = 38; n = normalize(n + (tu * a.z + tv * a.w) * 0.3f);
    } else if (m < 5.5f) {                                         // white dishes and tubes
      float r = s.k == 9 ? length(q.xz) / s.h.x : 0; float a = s.k == 9 ? atan2(q.z, q.x) / TAU * 16 : 0;
      k.alb = float3(0.8f, 0.79f, 0.77f) * (0.9f + 0.12f * wear);
      if (s.k == 9) { float l = max(line_(a, max(0.03f, pw * 3 / max(r, 0.2f))) * step(0.15f, r), 1 - smoothstep(0.0f, 0.02f, abs(r - 0.55f))); k.alb *= 1 - 0.22f * l; k.alb *= r > 0.96f ? 0.6f : 1; if (n.y < 0) { k.alb *= 0.72f; } }
    } else if (m == 7) {                                           // engine bells
      float x = (q.x + s.h.y) / (2 * s.h.y); float ribs = line_(atan2(q.z, q.y) / TAU * 60, 0.4f) * smoothstep(0.2f, 0.05f, pw * 12);
      k.alb = mix(float3(0.2f, 0.17f, 0.16f), float3(0.34f, 0.28f, 0.24f), x) * (1 - 0.25f * ribs) * (1 - 0.3f * line_(x * 5, 0.08f)); k.f0 = float3(0.45f, 0.4f, 0.38f); k.gloss = 30;
      if (in_) { k.alb *= 0.35f; k.f0 *= 0.3f; if (live && C.kind > 2) { k.em = mix(float3(0.35f, 0.6f, 1), float3(1.3f, 1.4f, 1.5f), x) * (0.5f + 3 * x * x); } }
    } else if (m < 8.5f) {                                         // rocket tank: white paint, roll marks, soot toward the engine
      float a = atan2(q.z, q.y), sect = step(0.5f, fract(a / TAU * 2 + 0.1f)); float4 b = plates(float2(q.x, a * 0.17f), 9, 2, pw);
      float soot = smoothstep(0.1f, -0.62f, p.x + 0.35f * (rn(float3(p.x * 2, a * 5, 1)) - 0.5f) + 0.2f * (wear - 0.5f));
      k.alb = float3(0.78f, 0.77f, 0.74f) * (0.9f + 0.12f * b.x) * (1 - 0.22f * b.y) * (0.9f + 0.14f * wear); n = normalize(n + float3(b.z * 0.5f, 0, 0));
      if (p.x > 0.5f && p.x < 0.7f && sect > 0.5f) { k.alb = 0.06f; }
      if (p.x > 0.06f && p.x < 0.1f) { k.alb = float3(0.5f, 0.12f, 0.07f); }
      k.alb *= mix(1.0f, 0.13f, soot); k.f0 = mix(0.05f, 0.02f, soot); k.gloss = 40;
    } else if (m < 9.5f) { k.alb = float3(0.5f, 0.5f, 0.52f) * (0.8f + 0.3f * wear); k.f0 = 0.25f; k.gloss = 35; }
    else if (m < 11.5f) {                                          // quilted station modules
      bool z = m < 10.5f; float l = z ? q.z : q.x, cap = z ? an.z : an.x, a = z ? atan2(q.y, q.x) : atan2(q.y, q.z), u = l * 22, v = a / TAU * 14; float2 id = floor(float2(u, v)); float4 r = hash4(id, s.c.x + s.c.z);
      float wu = max(pw * 22, 0.035f), wv = max(pw * 30, 0.035f), quilt = max(line_(u, wu), line_(v, wv)) * (1 - cap) * smoothstep(0.7f, 0.25f, pw * 24);
      k.alb = float3(0.77f, 0.76f, 0.735f) * (0.9f + 0.1f * r.x) * (1 - 0.4f * quilt) * (0.9f + 0.14f * wear); k.gloss = 26;
      float3 ax = z ? float3(0, 0, 1) : float3(1, 0, 0), ar = cross(ax, n); float2 pf = fract(float2(u, v)) - 0.5f;
      n = normalize(n + (ax * pf.x + ar * pf.y) * 0.22f * (1 - cap) + (float3(rn(q * 60), rn(q * 60 + 5), rn(q * 60 + 11)) - 0.5f) * 0.16f);   // padded blankets
      if (r.y < 0.07f) { k.alb *= 0.5f; k.f0 = 0.15f; }
      float rail = smoothstep(0.05f, 0.025f, abs(fract(a / TAU * 4 + 0.125f) - 0.5f)) * (1 - cap) * step(0.2f, fract(l * 9)); k.alb = mix(k.alb, float3(0.66f, 0.5f, 0.16f), rail * 0.55f);
      float4 pr = hash4(floor(float2(u, v) * 0.5f), 5 + s.c.x); float2 c = float2(fract(u * 0.5f) - 0.5f, (fract(v * 0.5f) - 0.5f) * 1.1f); float R = length(c), on = step(pr.x, 0.16f) * (1 - cap);
      k.alb = mix(k.alb, float3(0.3f), on * smoothstep(0.17f, 0.14f, R)); k.alb = mix(k.alb, float3(0.02f), on * smoothstep(0.12f, 0.1f, R));
      if (live && C.kind == 0) { k.em = float3(1, 0.8f, 0.52f) * on * smoothstep(0.12f, 0.07f, R) * 1.2f; }
    } else if (m < 13.5f) {
      float a = atan2(q.z, q.x) / TAU * 7, fr = max(line_(a, 0.12f), smoothstep(0.75f, 0.8f, -q.y / s.h.x) * smoothstep(0.86f, 0.82f, -q.y / s.h.x));
      k.alb = mix(float3(0.02f), float3(0.5f), fr); k.f0 = 0.12f; k.gloss = 120; if (live) { k.em = float3(1, 0.76f, 0.45f) * (1 - fr) * 1.1f; }
    } else if (m < 14.5f) {                                        // tanks in silvered blankets
      float a = atan2(q.z, q.y) / TAU * 10; k.alb = float3(0.5f, 0.49f, 0.47f) * (1 - 0.3f * max(line_(a, max(0.03f, pw * 18)), line_(q.x * 16, max(0.04f, pw * 16)))); k.f0 = float3(0.5f, 0.48f, 0.44f); k.gloss = 22;
      n = normalize(n + (float3(rn(q * 45), rn(q * 45 + 5), rn(q * 45 + 11)) - 0.5f) * 0.4f);
    } else if (m < 15.5f) {                                        // the turning ring's decks
      float a = atan2(q.z, q.y), l = 0.3f * a; bool rim = an.x < 0.5f; float2 w = rim ? float2(l, q.x) : float2(l, length(q.yz)); float4 b = plates(w, 14, 3, pw), c = plates(w, 40, 5, pw);
      k.alb = float3(0.66f, 0.65f, 0.62f) * (0.82f + 0.26f * b.x) * (1 - 0.5f * b.y) * (1 - 0.3f * c.y) * (0.88f + 0.18f * wear); k.f0 = 0.08f; n = normalize(n + (rim ? float3(1, 0, 0) : n) * b.w * 0.5f);
      k.alb *= abs(fract(a / TAU * 8) - 0.5f) > 0.46f ? 0.45f : 1; if (live) { k.em = windows(w, C.key + 7, pw) * 1.6f; }
    } else if (m < 16.5f) { k.alb = 0.025f; k.f0 = 0.1f; k.gloss = 90; }
    else {                                                          // cargo boxes, and handrails
      float4 r = hash4(s.c.xy * 90, s.c.z * 50); float ribs = line_(q.x * 60, 0.4f) * smoothstep(0.5f, 0.2f, pw * 60);
      float3 c = s.k == 15 ? float3(0.6f, 0.46f, 0.16f) : r.x < 0.3f ? float3(0.4f, 0.25f, 0.17f) : r.x < 0.5f ? float3(0.24f, 0.3f, 0.33f) : r.x < 0.7f ? float3(0.45f, 0.4f, 0.28f) : float3(0.56f, 0.56f, 0.54f);
      k.alb = c * (0.72f + 0.4f * wear) * (1 - 0.35f * ribs) * (abs(q.x) > s.h.x * 0.9f ? 0.5f : 1); k.f0 = 0.06f;
    }
    if ((C.wreck || C.frag) && !(m == 7 && in_)) {
      float b = burn(q + s.c, C.key), edge = smoothstep(0.64f, 0.61f, b), char_ = smoothstep(0.4f, 0.56f, b); k.alb *= 1 - 0.87f * char_; k.f0 *= 1 - 0.7f * char_;
      float rim = smoothstep(0.575f, 0.6f, b); if (!in_) { k.f0 += rim * 0.35f; k.alb += rim * 0.08f; }
      // Metal still cooling along some of the torn edges, and deep inside.
      float hot = smoothstep(0.55f, 0.85f, rn(q * 7 + C.key * 3)) * (0.8f + 0.2f * sin(time * 0.5f + C.key + q.x * 9));
      k.em = float3(1, 0.3f, 0.06f) * hot * (in_ ? 0.5f * smoothstep(0.45f, 0.75f, rn(q * 23)) : 1.1f * rim * rim * edge);
    }
    return k;
  }
  // Open space reflected in metal: dark below, a faint violet glow above.
  static float3 around(float3 r) { return float3(0.035f, 0.024f, 0.06f) + float3(0.13f, 0.11f, 0.19f) * smoothstep(-0.3f, 0.9f, r.y + 0.3f * r.x); }

  Craft craftOf(float inst) {
    float hgt = max(size.y, 1.0f), asp = size.x / hgt; float4 v = place(asp), sl = slot(); float ty = v.w, key = sl.w; Craft C;
    float4 geo = craftGeo(inst, v, key, sl.x, sl.y, asp); C.on = ty > 12.5f && geo.w > 0.5f; C.c = geo.xy; C.R = geo.z; C.key = key; C.wreck = C.frag = false; C.kind = 6; C.thr = 1; C.first = 0; C.n = 3;
    float3 g; int2 P = 0; float a = fmod(time * 0.12f, TAU); C.ring = float2(cos(a), sin(a));
    if (inst > 1.5f && inst < 2.5f) {
      if (ty < 13.5f) { P = P_STATION; g = stationTurn(key); C.wreck = h1(key + 6.2f) < 0.4f; C.kind = 0; }
      else if (ty < 14.5f) { float p = h1(key + 3.1f); P = p < 0.4f ? P_PROBE : p < 0.75f ? P_SATELLITE : P_TELESCOPE; C.kind = 1; g = float3(time * 0.01f + key, mix(-0.4f, 0.6f, h1(key + 2.2f)), (h1(key + 3.3f) - 0.5f) * 0.8f); }
      else if (ty < 15.5f) { P = P_STAGE; C.kind = 2; g = float3(time * 0.06f + key, time * 0.023f + key * 2, 0.4f); }
      else {
        bool haul = h1(key + 7.7f) < 0.5f; P = haul ? P_HAULER : P_CRUISER; C.kind = haul ? 3 : 4; C.wreck = ty > 16.5f;
        g = C.wreck ? float3(time * 0.012f + key, 0.5f + time * 0.007f, 0.3f) : shipAng(key); if (C.wreck) { C.ring = float2(1, 0); }
      }
    } else if (ty > 15.5f && ty < 16.5f) { P = P_SHUTTLE; C.kind = 5; float4 f = shuttleFly(inst, key, sl.y); g = shuttleAng(f.z); C.thr = max(f.w, 0.0f); }
    else { C.frag = C.wreck = true; C.key = fmod(key, 97.0f) + inst * 7.1f; float w = h1(C.key); g = float3(time * (0.05f + w * 0.12f) + inst, time * 0.03f * h1(C.key + 1) + inst * 2, inst); }
    if (!C.frag) { C.first = P.x; C.n = P.y; }
    C.ex = orient(float3(1, 0, 0), g); C.ey = orient(float3(0, 1, 0), g); C.ez = orient(float3(0, 0, 1), g);
    C.L = sunOf(key); C.Lo = float3(dot(C.L, C.ex), dot(C.L, C.ey), dot(C.L, C.ez)); return C;
  }
  struct Hit { float3 p, n, q; float sh; int id; bool in_; };
  Hit trace(float2 d, Craft C, thread float& zh) {
    float3 V = float3(C.ex.z, C.ey.z, C.ez.z), rd = -V, ro = float3(d.x * C.ex.x + d.y * C.ex.y, d.x * C.ey.x + d.y * C.ey.y, d.x * C.ez.x + d.y * C.ez.y) + 4 * V;
    Hit h; h.id = -1; h.sh = 0; float bt = 1e6f;
    for (int i = after(mask, -1); i < C.n; i = after(mask, i)) {
      float3 n, q; bool in_; float t = strike(solid(C, i), ro, rd, C.wreck, C.key, n, q, in_);
      if (t < bt) { bt = t; h.n = n; h.q = q; h.in_ = in_; h.id = i; }
    }
    if (h.id < 0) { return h; }
    zh = max(zh, 4 - bt); h.p = ro + rd * bt;
    Solid s = solid(C, h.id); float3 bn = s.k != 15 && s.e.w != 0 ? backX(h.n, s.e.zw) : h.n;
    h.sh = smoothstep(-0.02f, 0.06f, dot(bn, C.Lo));
    if (h.sh > 0) {
      float3 o = h.p + bn * 0.0025f;
      for (int i = after(shade, -1); i < C.n; i = after(shade, i)) { float3 a, b; bool c; if (strike(solid(C, i), o, C.Lo, C.wreck, C.key, a, b, c) < 100) { h.sh = 0; break; } }
    }
    return h;
  }
  float4 shadeHit(Hit h, Craft C) {
    if (h.id < 0) { return 0; }
    float3 V = float3(C.ex.z, C.ey.z, C.ez.z), bn = h.n, bq = h.q; bool bi = h.in_; int id = h.id; Solid bs = solid(C, id); float sh = h.sh;
    float3 p = h.p, n = bn; bool turned = bs.k != 15 && bs.e.w != 0;
    Skin k = skinOf(bs, bq, p, bi, n, C);
    if (turned) { n = backX(n, bs.e.zw); bn = backX(bn, bs.e.zw); }
    float ndl = dot(n, C.Lo);
    // Corners and crevices get less of the sky's light.
    float occ = 0; float3 o = p + bn * 0.03f;
    for (int i = after(mask, -1); i < C.n; i = after(mask, i)) {
      Solid s = solid(C, i); if (i == id || s.m < 0 || s.k == 15 || s.k > 11 || s.k == 9) { continue; }
      float3 h = s.k < 0.5f || s.k == 8 ? s.h : s.k == 4 ? float3(s.h.x * 0.7f) : s.k == 2 || s.k == 6 ? s.h.xyx : s.k == 3 || s.k == 7 ? s.h.xxy : s.h.yxx;
      float3 e = abs(o - s.c) - h; occ = max(occ, 1 - length(max(e, 0.0f)) / 0.03f);
    }
    float ao = 1 - 0.7f * clamp(occ, 0.0f, 1.0f);
    float3 nv = C.ex * n.x + C.ey * n.y + C.ez * n.z, H = normalize(C.Lo + V); float ndv = max(dot(n, V), 0.0f);
    float3 F = k.f0 + (1 - k.f0) * 0.5f * pow(1 - ndv, 5.0f) * (1 - bi), r = reflect(float3(0, 0, -1), nv);
    float spec = pow(max(dot(n, H), 0.0f), k.gloss * 2) * (k.gloss + 4) * 0.06f;
    float3 fill = (float3(0.03f, 0.026f, 0.045f) + float3(0.028f, 0.022f, 0.042f) * nv.y) * ao;
    float3 col = k.alb * (max(ndl, 0.0f) * sh * 1.6f + fill) + F * (spec * sh * max(ndl, 0.0f) * 2.2f + around(r) * ao * 1.3f) + k.em;
    if (!C.wreck && (C.kind == 3 || C.kind == 4)) { float3 e = float3(-1.05f, 0, 0) - p; float l = dot(e, e); col += k.alb * float3(0.35f, 0.55f, 1) * max(dot(n, e), 0.0f) / (0.02f + l * sqrt(l) * 9) * 0.05f * ao; }
    return float4(col, 1);
  }
  static float beam(float2 q, float2 ab, float w, thread float& t) { t = clamp(dot(q, ab) / max(dot(ab, ab), 1e-4f), 0.0f, 1.0f); q -= ab * t; w *= 1 + 2.5f * t; return exp(-dot(q, q) / (w * w)); }
  float3 lampAt(float2 d, float3 p, Craft C, float zh, float w) { return float3(1) * glowAt(d, ov(p, C.ex, C.ey, C.ez), zh, w); }
  float3 craftGlow(float2 d, Craft C, float zh) {
    if (C.wreck) { return 0; }
    float3 g = 0, red = float3(1, 0.13f, 0.08f), grn = float3(0.2f, 1, 0.35f); float w = max(C.pw * 2.6f, 0.007f), key = C.key;
    if (C.kind == 0) {
      g += red * lampAt(d, float3(1, 0, 0), C, zh, w) * blinkOf(0, key) + grn * lampAt(d, float3(-1, 0, 0), C, zh, w) * blinkOf(0.5f, key) + lampAt(d, float3(0, -0.27f, 0.02f), C, zh, w) * blinkOf(0.25f, key) * 1.5f;
    } else if (C.kind > 2 && C.kind < 6) {
      float3 ec = float3(0.5f, 0.72f, 1); float2 back = -C.ex.xy; int n = C.kind == 3 ? 3 : C.kind == 4 ? 4 : 2;
      for (int j = 0; j < n && !(C.kind < 5 && d.x < 0.3f); j++) {
        float a = TAU * (0.25f + j / 3.0f), q = j & 1 ? 1 : -1; bool side = j > 1;
        float3 e = C.kind == 3 ? float3(-0.965f, 0.07f * cos(a), 0.07f * sin(a)) : C.kind == 4 ? (side ? float3(-0.86f, -0.01f, q * 0.285f) : float3(-0.895f, 0.03f, q * 0.085f)) : float3(-0.86f, 0, 0.12f * q);
        float r = C.kind == 3 ? 0.042f : C.kind == 4 ? (side ? 0.036f : 0.054f) : 0.13f; float3 s = ov(e, C.ex, C.ey, C.ez); if (C.kind < 5 && (d.x < s.x - 0.32f || abs(d.y - s.y) > 0.6f)) { continue; } float vis = s.z > zh - 0.06f ? 1 : 0, t, t2;
        float th = C.kind == 5 ? C.thr : 1.0f; if (th < 0.01f) { continue; } float long_ = C.kind == 5 ? 0.4f + 1.9f * th : 0.8f, b = beam(d - s.xy, back * long_, r, t), c = beam(d - s.xy, back * long_ * 0.45f, r * 0.45f, t2);
        float flick = 0.94f + 0.06f * rn(float3(t * 8 - time * 2.5f, j, 0));
        g += th * vis * flick * (ec * b * (1 - t) * (1 - t) * 0.26f + float3(0.85f, 0.94f, 1) * c * (1 - t2) * (1 - t2) * 0.6f);
        float2 z = d - s.xy; g += min(th * 1.5f, 1.0f) * vis * ec * (0.35f * exp(-dot(z, z) / (r * r * 3)) + 0.05f * exp(-dot(z, z) / (r * r * 30)) * (C.kind == 5 ? 0.5f : smoothstep(-0.32f, -0.2f, z.x)));
      }
      if (C.kind == 3) { g += lampAt(d, float3(1.01f, 0, 0), C, zh, w) * blinkOf(0, key) * 1.5f + red * lampAt(d, float3(-0.5f, 0.36f, 0), C, zh, w) * blinkOf(0.4f, key) + red * lampAt(d, float3(-0.5f, 0, 0.45f), C, zh, w) * 0.6f + grn * lampAt(d, float3(-0.5f, 0, -0.45f), C, zh, w) * 0.6f; }
      if (C.kind == 4) { g += lampAt(d, float3(0.98f, 0, 0), C, zh, w) * blinkOf(0, key) * 1.5f + red * lampAt(d, float3(-0.22f, 0.345f, 0.03f), C, zh, w) * blinkOf(0.4f, key) + red * lampAt(d, float3(-0.4f, 0, 0.34f), C, zh, w) * 0.6f + grn * lampAt(d, float3(-0.4f, 0, -0.34f), C, zh, w) * 0.6f; }
    }
    return g;
  }
  // How much of the screen each craft's tiles cover, in its own size: left, bottom, right, top.
  static float4 reachOf(Craft C) { return C.kind == 5 ? float4(-3.2f, -3.2f, 3.2f, 3.2f) : C.kind > 2 && C.kind < 5 && !C.wreck ? float4(-1.15f, -0.72f, 1.95f, 0.72f) : C.kind == 1 ? float4(-1.15f, -1.15f, 1.15f, 1.15f) : float4(-1.2f, -1.2f, 1.2f, 1.2f); }
  float4 paintCraft2(float2 sp, float2 step_, Craft C) {
    if (!C.on) { return 0; }
    float hgt = max(size.y, 1.0f); float2 d = ((sp - size * 0.5f) / hgt - C.c) / C.R, e = step_ / hgt / C.R; float zh = -100; float4 sum = 0;
    if (any(mask != 0)) {
      // Two looks. On one same face they share their colour; where they land on different things, two more.
      Hit h[4]; const float2 at[4] = {float2(-1.5f, -0.5f), float2(1.5f, 0.5f), float2(0.5f, -1.5f), float2(-0.5f, 1.5f)}; int n = 2, m = 2;
      for (int i = 0; i < n; i++) {
        h[i] = trace(d + e * at[i], C, zh);
        if (i == 1) {
          if (h[0].id != h[1].id) { n = m = 4; }
          else if (h[0].id < 0) { m = 0; }
          else { float3 dn = h[0].n - h[1].n; if (h[0].in_ == h[1].in_ && dot(dn, dn) < 0.06f) { m = 1; h[0].p = (h[0].p + h[1].p) * 0.5f; h[0].q = (h[0].q + h[1].q) * 0.5f; h[0].n = normalize(h[0].n + h[1].n); h[0].sh = (h[0].sh + h[1].sh) * 0.5f; } }
        }
      }
      for (int i = 0; i < m; i++) { float4 c = sane(shadeHit(h[i], C)); sum += float4((1 - exp(-1.15f * c.rgb)) * c.a, c.a); }
      n = max(m, 1);
      sum /= n;
    }
    float4 b = reachOf(C); float fd = C.kind == 5 ? smoothstep(3.2f, 2.6f, length(d)) : smoothstep(0.0f, 0.2f, min(min(d.x - b.x, b.z - d.x), min(d.y - b.y, b.w - d.y)));
    float3 g = 1 - exp(-1.15f * craftGlow(d, C, zh) * fd);
    return float4(sum.rgb + g * (1 - sum.rgb), sum.a);        // light adds to what's behind it
  }
  // x, y: solids that can show in this tile. z, w: solids that can shade it.
  uint4 craftTile(uint i, Craft C) {
    const float N = 40; uint2 m = 0, sh = 0;
    float4 b = reachOf(C); float2 t = float2(i % uint(N), i / uint(N)), cell = (b.zw - b.xy) / N, lo = b.xy + t * cell, mid = lo + cell * 0.5f, half_ = cell * 0.5f + 0.004f;
    float2 l = C.L.xy, ln = normalize(float2(-l.y, l.x)); l = normalize(l); float2 sunAx[2] = {ln, l};
    for (int j = 0; j < C.n; j++) {
      Solid s = solid(C, j); if (s.m < -0.5f) { continue; }
      float k = s.k; float3 h = k < 0.5f || k == 8 || k == 12 || k == 13 ? s.h : k == 15 ? abs(s.h) + s.e.x : k == 4 ? float3(s.h.x) : k == 9 ? float3(s.h.x, s.h.y, s.h.x) : float3(0);
      if (h.x == 0) { float r = max(s.h.x, k == 14 ? 0.0f : s.h.z); h = k == 2 || k == 6 ? float3(r, s.h.y, r) : k == 3 || k == 7 ? float3(r, r, s.h.y) : float3(s.h.y, r, r); }
      float3 y = C.ey, z = C.ez; if (k != 15 && s.e.w != 0) { y = C.ey * s.e.z + C.ez * s.e.w; z = C.ez * s.e.z - C.ey * s.e.w; }
      float2 X = C.ex.xy * h.x, Y = y.xy * h.y, Z = z.xy * h.z, d = mid - (s.c.x * C.ex + s.c.y * C.ey + s.c.z * C.ez).xy;
      bool in = all(abs(d) < abs(X) + abs(Y) + abs(Z) + half_); float2 ax[3] = {X, Y, Z};
      for (int q = 0; q < 3 && in; q++) { float2 n = float2(-ax[q].y, ax[q].x); float w = length(n); if (w < 1e-4f) { continue; } n /= w; in = abs(dot(d, n)) < abs(dot(X, n)) + abs(dot(Y, n)) + abs(dot(Z, n)) + dot(half_, abs(n)); }
      float2 e; for (int q = 0; q < 2; q++) { float2 n = sunAx[q]; e[q] = abs(dot(X, n)) + abs(dot(Y, n)) + abs(dot(Z, n)) + dot(half_, abs(n)); }
      if (abs(dot(d, ln)) < e.x && dot(d, l) < e.y) { if (j < 32) { sh.x |= 1u << j; } else { sh.y |= 1u << (j - 32); } }
      if (in) { if (j < 32) { m.x |= 1u << j; } else { m.y |= 1u << (j - 32); } }
    }
    return uint4(m, sh);
  }
  // Where nothing solid shows, only tiles that catch a lamp or an engine's light are drawn.
  Corner craftCorner(uint v, uint i, uint4 tile, Craft C) {
    const float N = 40; float4 b = reachOf(C); float2 cell = (b.zw - b.xy) / N, lo = b.xy + float2(i % uint(N), i / uint(N)) * cell, mid = lo + cell * 0.5f;
    bool hide = !C.on;
    if (all(tile.xy == 0)) {
      bool lit = false;
      if (!C.wreck && C.kind == 0) { lit = lamp(mid, float3(1, 0, 0), C) || lamp(mid, float3(-1, 0, 0), C) || lamp(mid, float3(0, -0.27f, 0.02f), C); }
      else if (C.kind == 5) { float2 bk = -C.ex.xy * 3; float t = clamp(dot(mid, bk) / max(dot(bk, bk), 1e-4f), 0.0f, 1.0f); lit = (length(mid - bk * t) < 1.4f && C.thr > 0.01f) || length(mid) < 1.2f; }
      else if (!C.wreck && C.kind > 2) { lit = mid.x > 0.5f || length(mid) < 0.55f || lamp(mid, float3(1, 0, 0), C) || lamp(mid, float3(-0.5f, 0.36f, 0), C); }
      hide = hide || !lit;
    }
    float asp = size.x / max(size.y, 1.0f); float2 at = C.c + (lo + CORNER_at(v) * cell) * C.R;
    return corner_(float4(at.x * 2 / asp, at.y * 2, 0, 1), 2, hide);
  }
  static bool lamp(float2 d, float3 p, Craft C) { return length(d - (C.ex * p.x + C.ey * p.y + C.ez * p.z).xy) < 0.22f; }
