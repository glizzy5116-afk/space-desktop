
  // ---- Asteroids as true solids: each is cut from flat faces, then worn, bitten, cratered and cracked,
  // then sculpted once into a small map of its whole surface (distance from the middle, colour, slope). The scene
  // traces that map, so every rock keeps its real corners, hollows and shadows at little cost. ----
  // Materials: 0 sooty carbon, 1 grey stone, 2 tan stone, 3 rust-red iron ore, 4 nickel-iron metal,
  // 5 stone with gold or copper veins, 6 dirty ice, 7 black glassy basalt with sulphur, 8 green crystal in metal.
  struct RockData {
    float4 cut[16]; float4 pit[9]; float4 bite[3]; float4 look, marks;
    int kind, shape, pits; float sd, soft, rough, strata, twin; float3 layer; uint id, key;
    float4 rnd4(uint j) { return unit(mixBits(uint4(id, key + 17u, j * 2654435761u, id * 31u + j))); }
    static float3 dirOf(float4 r) { float z = r.x * 2 - 1, a = r.y * TAU; return float3(sqrt(max(1 - z * z, 0.0f)) * float2(cos(a), sin(a)), z); }
    static float smax(float a, float b, float k) { float h = max(k - abs(a - b), 0.0f) / k; return max(a, b) + h * h * k * 0.25f; }
    void make(uint i, uint k) {
      id = i; key = k;
      float4 r = rnd4(0), q = rnd4(1), w = rnd4(2); look = rnd4(90); marks = rnd4(91);
      sd = r.x * 60; bool lone = i >= 1000;
      // A field is the wreck of one parent body: one material and make, broken many ways. A lone asteroid can be anything.
      float4 fam = unit(mixBits(uint4(k, 77u, 3u, 1u))), fa2 = unit(mixBits(uint4(k, 78u, 5u, 2u)));
      if (!lone) { q.w = fam.x; look.xy = clamp(fam.yz + (look.xy - 0.5f) * 0.2f, 0.0f, 1.0f); marks.x = fam.w; r.z = fract(fa2.x + (r.z - 0.5f) * 0.12f); q.y += 0.07f; }
      strata = q.w < 0.4f ? 1 : 0;
      float m = fract((k & 4095u) * 0.618034f + (lone ? 0.45f : 0.0f)); if (!lone) { m *= 0.97f; }   // never the same kind twice running
      kind = m < 0.16f ? 0 : m < 0.31f ? 1 : m < 0.45f ? 2 : m < 0.59f ? 3 : m < 0.73f ? 4 : m < 0.82f ? 5 : m < 0.90f ? 6 : m < 0.97f ? 7 : 8;
      // Shapes: 0 jagged shard, 1 blocky, 2 worn smooth, 3 heap of rubble.
      float s = r.z;
      shape = kind == 4 || kind == 8 ? (s < 0.65f ? 2 : 1) : kind == 7 ? (s < 0.75f ? 0 : 1) : kind == 0 ? (s < 0.4f ? 3 : s < 0.7f ? 2 : 1) : kind == 6 ? (s < 0.5f ? 0 : 2) : s < 0.36f ? 0 : s < 0.66f ? 1 : s < 0.83f ? 2 : 3;
      if (kind < 2 && shape == 3) { shape = 1; }   // heaps of round boulders look like bubbles in grey
      soft = shape == 0 ? 0.018f : shape == 1 ? 0.05f : shape == 2 ? 0.24f : 0.14f;
      rough = shape == 0 ? 1.25f : shape == 1 ? 0.9f : shape == 2 ? 0.5f : 0.75f;
      float3 ax = float3(1, mix(0.52f, 0.95f, r.w), mix(0.5f, 0.9f, q.x));
      if (shape == 0) { ax.yz *= 0.86f; }
      if (lone) { ax.yz = max(ax.yz, 0.62f); }   // thin blades fray, seen close
      twin = shape != 0 && q.y < 0.16f ? 1 : 0;
      float big = 0;
      for (int j = 0; j < 16; j++) {
        float z = 1 - (2 * j + 1) / 16.0f, a = j * 2.39996f + sd; float4 t = rnd4(uint(10 + j));
        float3 n = normalize(float3(sqrt(1 - z * z) * float2(cos(a), sin(a)), z) + (t.xyz - 0.5f) * 0.75f);
        float h = mix(shape == 2 ? 0.74f : 0.58f, 0.92f, t.w);
        n /= ax; float l = length(n); cut[j] = float4(n / l, h / l); big = max(big, cut[j].w);
      }
      layer = dirOf(w);
      pits = shape == 0 ? 4 : 9;
      for (int j = 0; j < pits; j++) {
        float4 t = rnd4(uint(40 + j)); float3 d = dirOf(t), n; float at = surf(d, n);
        float rr = (j == 0 ? 0.34f : j < 3 ? 0.22f : 0.13f) * mix(0.6f, 1.15f, t.z);
        pit[j] = float4(d * at, rr);
      }
      // Great bites, where something once broke off.
      for (int j = 0; j < 3; j++) {
        float4 t = rnd4(uint(60 + j)); float3 d = dirOf(t), n; float at = surf(d, n), rr = mix(lone ? 0.6f : 0.35f, 0.9f, t.z);
        bite[j] = t.w < (shape == 2 ? 0.3f : 0.6f) ? float4(d * at + n * rr * 0.72f, rr) : float4(9, 9, 9, 0.1f);
      }
    }
    float surf(float3 d, thread float3& n) { float b = 9; n = d; for (int j = 0; j < 16; j++) { float c = dot(d, cut[j].xyz); if (c > 0.02f && cut[j].w / c < b) { b = cut[j].w / c; n = cut[j].xyz; } } return min(b, 1.0f); }
  };
  struct Rock {
    constant RockData* D; float px, amp = 1;
    int kind, shape, pits; float sd, soft, rough, strata, twin; float3 layer;
    void load(constant RockData* d, float p) { D = d; px = p; kind = d->kind; shape = d->shape; pits = d->pits; sd = d->sd; soft = d->soft; rough = d->rough; strata = d->strata; twin = d->twin; layer = d->layer; }
    float4 rnd4(uint j) { return unit(mixBits(uint4(D->id, D->key + 17u, j * 2654435761u, D->id * 31u + j))); }
    static float smax(float a, float b, float k) { return RockData::smax(a, b, k); }
    float hull(float3 p) { float d = length(p) - 1.02f; for (int j = 0; j < 16; j++) { d = smax(d, dot(p, D->cut[j].xyz) - D->cut[j].w, soft); } return d; }
    // Boulders: rounded lumps packed over the solid.
    static float heap(float3 p, float k) {
      p = float3(0.36f * p.x + 0.48f * p.y - 0.8f * p.z, -0.8f * p.x + 0.6f * p.y, 0.48f * p.x + 0.64f * p.y + 0.6f * p.z);
      p += (float3(rn(p * 1.3f + 5), rn(p * 1.3f + 17), rn(p * 1.3f + 29)) - 0.5f) * 0.7f;
      float3 c = floor(p - 0.5f); float h = 0;
      for (int j = 0; j < 8; j++) {
        float3 b = c + float3(j & 1, (j >> 1) & 1, j >> 2), q = fract((b + k) * float3(0.1031f, 0.103f, 0.0973f)); q += dot(q, q.yxz + 33.33f); q = fract((q.xxy + q.yxx) * q.zyx);
        float3 e = p - b - 0.5f - (q - 0.5f) * 0.55f; float rr = 0.28f + 0.34f * q.x;
        e = abs(e) * (0.8f + 0.5f * q.yzx); float l = mix(length(e), max(e.x, max(e.y, e.z)) * 1.25f, 0.25f);
        h = max(h, (1 - l * l / (rr * rr)) * rr);
      }
      return h;
    }
    // Broken stone: flat faces that join along straight edges, with no gaps, like a cut gem gone rough.
    static float facets(float3 p, float k) {
      p = float3(0.36f * p.x + 0.48f * p.y - 0.8f * p.z, -0.8f * p.x + 0.6f * p.y, 0.48f * p.x + 0.64f * p.y + 0.6f * p.z) + k * 7.3f;
      p += 0.35f * (float3(rn(p * 0.6f), rn(p * 0.6f + 13), rn(p * 0.6f + 29)) - 0.5f);
      float3 i = floor(p), f = p - i;
      // Walk from one corner of the cell to the other along the largest part first: four corners, blended straight, make a flat face.
      float3 a = f.x >= f.y ? (f.x >= f.z ? float3(1, 0, 0) : float3(0, 0, 1)) : (f.y >= f.z ? float3(0, 1, 0) : float3(0, 0, 1));
      float3 z = f.x < f.y ? (f.x < f.z ? float3(1, 0, 0) : float3(0, 0, 1)) : (f.y < f.z ? float3(0, 1, 0) : float3(0, 0, 1)); if (all(a == z)) { z = a.zxy; }
      float hi = max(f.x, max(f.y, f.z)), lo = min(f.x, min(f.y, f.z)), md = f.x + f.y + f.z - hi - lo;
      return corner3(i) * (1 - hi) + corner3(i + a) * (hi - md) + corner3(i + 1 - z) * (md - lo) + corner3(i + 1) * lo - 0.5f;
    }
    static float corner3(float3 b) { float3 q = fract(b * float3(0.1031f, 0.103f, 0.0973f)); q += dot(q, q.yxz + 33.33f); return fract((q.x + q.y) * q.z); }
    // The solid that is traced. Units: the rock's own radius.
    float solid(float3 p) {
      float wob = (rn(p * 2.1f + sd) - 0.5f) * 0.13f;
      float d;
      if (twin > 0.5f) {
        // Two bodies that drifted together, with rubble filling the neck.
        float a = hull((p - float3(0.33f, 0.04f, 0)) / 0.62f) * 0.62f, b = hull((p.yzx - float3(-0.04f, 0.03f, -0.42f)) / 0.5f) * 0.5f, h = max(0.3f - abs(a - b), 0.0f) / 0.3f;
        return min(a, b) - h * h * 0.075f + wob * 0.6f + (px < 0.12f ? chips(p) : 0);
      }
      d = hull(p) + wob;
      for (int j = 0; j < 3; j++) { d = smax(d, D->bite[j].w - length(p - D->bite[j].xyz) + wob * 0.7f, soft * 0.6f + 0.015f); }
      if (px < 0.2f) {
        for (int j = 0; j < pits; j++) {
          float rr = D->pit[j].w, l = length(p - D->pit[j].xyz) / rr * (1 + wob * 1.6f); if (l > 1.7f) { continue; }
          d += rr * (l < 1 ? 0.40f * (1 - l * l) : 0) - rr * 0.09f * exp(-(l - 1.02f) * (l - 1.02f) * 22);
        }
        d += chips(p);
      }
      return d;
    }
    float chips(float3 p) { return amp > 0 ? chips0(p) * amp : 0; }
    float chips0(float3 p) {
      float d = 0;
      if (shape == 3) { d -= heap(p * 4.2f + sd, 3) / 4.2f * 0.44f - 0.025f; }
      else if (kind == 4 || kind == 8) { d += facets(p * 2.7f + sd, 5) * 0.13f + facets(p * 6.3f + sd, 6) * 0.045f + heap(p * 3.6f + sd, 5) / 3.6f * 0.1f * smoothstep(0.35f, 0.8f, rn(p * 1.6f + sd + 13)); }     // torn metal, with a few shallow thumbprints
else if (kind < 2) { d += (facets(p * 2.5f + sd, 1) * 0.15f + facets(p * 5.6f + sd, 2) * 0.075f) * (shape == 2 ? 0.5f : 1.0f); }
else {
        float r = abs(rn(p * 4.3f + sd + 5) * 2 - 1); d += (0.42f - r) * 0.035f * rough;
        if (shape < 2) {
          // Flat broken faces meeting at hard creases.
          float3 w = p + (float3(rn(p * 1.7f + sd + 31), rn(p * 1.7f + sd + 47), rn(p * 1.7f + sd + 59)) - 0.5f) * 0.5f;
          float3 a = abs(fract(float3(dot(w, float3(1.31f, 0.72f, -0.94f)), dot(w, float3(-0.83f, 1.22f, 1.07f)), dot(w, float3(0.69f, -1.13f, 1.29f))) + sd) - 0.5f);
          float3 b = px < 0.08f ? abs(fract(float3(dot(w, float3(2.1f, -2.9f, 1.6f)), dot(w, float3(3.1f, 1.7f, -1.9f)), dot(w, float3(-1.5f, 2.3f, 3.2f))) + sd * 1.7f) - 0.5f) : float3(0.25f);
          d += (max(a.x, max(a.y, a.z)) - 0.38f) * 0.16f * rough + (max(b.x, max(b.y, b.z)) - 0.38f) * 0.065f * rough;
          if (strata > 0.5f) {
            float u = dot(p, layer) * 5 + rn(p * 1.3f + sd) * 1.6f; u += rn(float3(u * 0.9f, sd, 2)) * 1.6f; float f = fract(u);
            d += (smoothstep(0.0f, 0.5f, f) * smoothstep(1.0f, 0.72f, f) - 0.6f) * 0.013f * smoothstep(0.35f, 0.6f, rn(p * 1.9f + sd + 71));
          }
        }
      }
      return d;
    }
    // Texture too fine to trace, only lit. Each size fades out before it would sparkle.
    float fine(float3 p) {
      float h = 0, f = 9, a = 0.030f * rough;
      bool metal = kind == 4 || kind == 8;
      if (kind < 2) {
        // Grey stone: smaller broken faces, then plain grit. No curling lines and few pits, which read as something liquid.
        float w = shape == 2 ? 0.5f : 1.0f;
        if (px < 0.05f) { h += facets(p * 12 + sd, 3) * 0.06f * w * smoothstep(0.05f, 0.02f, px); }
        if (px < 0.02f) { h += facets(p * 27 + sd, 4) * 0.026f * w * smoothstep(0.02f, 0.008f, px); }
        for (int i = 0; i < 5; i++) { float k = smoothstep(0.4f, 0.15f, f * px); if (k <= 0) { break; } h += (rn(p * f + sd + i * 7.1f) - 0.5f) * a * 0.5f * k; f *= 2.13f; a *= 0.56f; }
        if (px < 0.04f) { h += bowls(p * 3.1f + sd, 2) / 3.1f * 0.3f * smoothstep(0.04f, 0.02f, px); }
        return h;
      }
      if (metal) { a *= 0.28f; }
      for (int i = 0; i < 6; i++) {
        float k = smoothstep(0.5f, 0.2f, f * px); if (k <= 0) { break; }
        float n = rn(p * f + sd + i * 7.1f); h += (shape < 2 && i < 4 ? 0.5f - abs(2 * n - 1) : n - 0.5f) * a * k;
        f *= 2.03f; a *= 0.53f;
      }
      if (!metal && px < 0.04f) {
        h += bowls(p * 6.3f + sd, 2) / 6.3f * 0.5f * smoothstep(0.04f, 0.02f, px);
        if (px < 0.02f) { h += bowls(p * 14.7f + sd, 4) / 14.7f * 0.5f * smoothstep(0.02f, 0.01f, px); }
        if (shape != 2 && px < 0.025f) { h += heap(p * 17 + sd, 8) / 17 * 0.45f * smoothstep(0.5f, 0.62f, rn(p * 2.4f + sd + 3)) * smoothstep(0.025f, 0.012f, px); }
      }
      return h;
    }
    float3 slope(float3 p, float e, bool full) {
      const float2 k = float2(1, -1); float3 g = 0, o[4] = {k.xyy, k.yyx, k.yxy, k.xxx};
      for (int i = 0; i < 4; i++) { float3 q = p + o[i] * e; g += o[i] * (solid(q) - (full ? fine(q) : 0)); }
      return normalize(g);
    }
  };

  struct RockMap { float4 a [[color(0)]]; float4 b [[color(1)]]; float2 r [[color(2)]]; };
  // The whole surface unfolded onto a square (octahedral), with a margin that repeats what lies over the fold.
  static float3 unfold(float2 uv) {
    float2 e = (uv * 2 - 1) * ROCKPAD; if (abs(e.x) > 1) { e = float2((e.x > 0 ? 2 : -2) - e.x, -e.y); } if (abs(e.y) > 1) { e = float2(-e.x, (e.y > 0 ? 2 : -2) - e.y); }
    float3 v = float3(e, 1 - abs(e.x) - abs(e.y)); if (v.z < 0) { v.xy = (1 - abs(v.yx)) * select(float2(-1), float2(1), v.xy >= 0); } return normalize(v);
  }
  static float2 fold(float3 v) {
    v /= abs(v.x) + abs(v.y) + abs(v.z); float2 e = v.z >= 0 ? v.xy : (1 - abs(v.yx)) * select(float2(-1), float2(1), v.xy >= 0); return e / ROCKPAD * 0.5f + 0.5f;
  }
  static RockMap sculpt(float2 uv, float texel, constant RockData* D) {
    Rock k; k.load(D, texel); float px = texel; float3 dir = unfold(uv); float t = 1.25f;
    // First the bare shape. Where its walls fall away steeply, the chipping is eased off: cut there, it would fray into hairs.
    k.amp = 0; for (int i = 0; i < 40; i++) { float h = k.solid(dir * t); if (h < 0.0008f) { break; } t -= h * 0.62f; if (t < 0.12f) { break; } }
    k.amp = smoothstep(0.12f, 0.62f, dot(k.slope(dir * t, 0.05f, false), dir)); t = min(t + 0.1f, 1.25f);
    for (int i = 0; i < 48; i++) { float h = k.solid(dir * t); if (h < 0.0006f) { break; } t -= h * 0.5f; if (t < 0.12f) { break; } }
    float3 p = dir * t; float e = max(texel * 0.75f, 0.0016f);
    float3 n0 = k.slope(p, max(e * 2, 0.012f), false), n = k.slope(p, e, true);
    float ao = clamp(0.5f * k.solid(p + n0 * 0.1f) / 0.1f + 0.5f * k.solid(p + n0 * 0.28f) / 0.28f, 0.0f, 1.0f);
    // ---- What it is made of. ----
    float4 q = k.D->look, w = k.D->marks; float sd = k.sd;
    float big = rn(p * 1.9f + sd + 2), mid = rn(p * 5.3f + sd + 4), sm = px < 0.06f ? rn(p * 17 + sd) : 0.5f, gr = px < 0.016f ? rn(p * 52 + sd) : 0.5f;
    float mot = (big - 0.5f) * 0.7f + (mid - 0.5f) * 0.6f + (sm - 0.5f) * 0.45f + (gr - 0.5f) * 0.35f;
    float3 alb, f0 = 0.035f; float gl = 0.75f, met = 0; float tone = mix(0.78f, 1.28f, q.x);
    float bands = 0.5f + 0.5f * sin(dot(p, k.layer) * 17 + big * 7 + mid * 3);
    if (k.kind == 0) { alb = mix(float3(0.050f, 0.048f, 0.052f), float3(0.085f, 0.074f, 0.064f), q.y) * tone; alb *= 1 + mot * 0.9f; alb = mix(alb, float3(0.2f, 0.19f, 0.185f), smoothstep(0.72f, 0.8f, sm * 0.5f + mid * 0.5f) * 0.6f); }
    else if (k.kind == 1) { alb = mix(float3(0.115f, 0.118f, 0.128f), float3(0.17f, 0.163f, 0.152f), q.y) * tone * (1 + mot * 0.75f); }
    else if (k.kind == 2) { alb = mix(float3(0.34f, 0.25f, 0.155f), float3(0.37f, 0.30f, 0.22f), q.y) * tone * (1 + mot); alb = mix(alb, alb * float3(0.55f, 0.48f, 0.45f), bands * 0.6f); }
    else if (k.kind == 3) {
      float rust = smoothstep(0.3f, 0.65f, big * 0.55f + mid * 0.45f);
      alb = mix(float3(0.105f, 0.06f, 0.05f), mix(float3(0.235f, 0.095f, 0.06f), float3(0.28f, 0.16f, 0.095f), q.y), rust) * tone * (1 + mot * 0.8f);
      alb = mix(alb, float3(0.085f, 0.075f, 0.08f), smoothstep(0.62f, 0.9f, bands) * 0.75f); gl = mix(0.5f, 0.8f, rust); f0 = 0.06f;
    } else if (k.kind == 4) {
      // Bare nickel-iron, with darker heat-crust in the hollows and a trace of rust.
      float crust = smoothstep(0.5f, 0.78f, big * 0.6f + (1 - ao) * 0.45f + (sm - 0.5f) * 0.35f);
      float3 steel = mix(float3(0.56f, 0.54f, 0.52f), float3(0.60f, 0.50f, 0.39f), q.y);
      met = 1 - crust * 0.85f; f0 = mix(steel * (1 + mot * 0.35f), float3(0.06f), crust);
      alb = mix(float3(0.02f), mix(float3(0.07f, 0.058f, 0.05f), float3(0.2f, 0.09f, 0.045f), smoothstep(0.55f, 0.75f, mid)), crust); gl = mix(0.5f, 0.68f, crust) + (sm - 0.5f) * 0.2f + (gr - 0.5f) * 0.12f;
    } else if (k.kind == 5) {
      alb = mix(float3(0.13f, 0.12f, 0.125f), float3(0.23f, 0.2f, 0.18f), q.y) * tone * (1 + mot);
      float v1 = abs(rn(p * 2.6f + sd + 11 + (mid - 0.5f) * 0.35f) - 0.5f), v2 = abs(rn(p * 5.1f + sd + 23) - 0.5f);
      float wd = 0.018f + px * 0.6f, vein = max(smoothstep(wd * 1.7f, wd * 0.5f, v1), smoothstep(wd * 1.5f, wd * 0.4f, v2) * 0.7f) * smoothstep(0.35f, 0.55f, big + (sm - 0.5f) * 0.4f) * min(1.0f, 0.03f / (px + 0.01f));
      float3 ore = w.x < 0.45f ? float3(0.95f, 0.66f, 0.26f) : w.x < 0.75f ? float3(0.86f, 0.46f, 0.31f) : float3(0.2f, 0.52f, 0.47f);
      met = vein * (w.x < 0.75f ? 0.9f : 0.2f); f0 = mix(f0, ore, met); alb = mix(alb, ore * 0.35f, vein); gl = mix(0.75f, 0.36f, vein);
    } else if (k.kind == 6) {
      float dirt = smoothstep(0.38f, 0.62f, big * 0.6f + mid * 0.4f + (1 - ao) * 0.12f);
      alb = mix(mix(float3(0.46f, 0.56f, 0.64f), float3(0.58f, 0.6f, 0.6f), q.y), float3(0.13f, 0.105f, 0.09f), dirt * 0.88f) * (1 + mot * 0.45f); gl = mix(0.3f, 0.8f, dirt); f0 = 0.04f;
    } else if (k.kind == 7) {
      alb = float3(0.034f, 0.034f, 0.041f) * (1 + mot); gl = 0.36f + 0.3f * mid; f0 = 0.055f;
      float su = smoothstep(0.56f, 0.7f, big * 0.5f + mid * 0.5f + (sm - 0.5f) * 0.25f) * (0.35f + 0.65f * w.x);
      alb = mix(alb, mix(float3(0.42f, 0.33f, 0.07f), float3(0.4f, 0.2f, 0.06f), q.y), su * 0.8f); gl = mix(gl, 0.85f, su);
    } else {
      float c1 = px < 0.06f ? rn(p * 27 + sd) : 0.5f, c2 = px < 0.03f ? rn(p * 49 + sd + 4) : 0.5f, cr = smoothstep(0.47f - px * 3, 0.55f + px * 3, c1 * 0.6f + c2 * 0.4f + (big - 0.5f) * 0.25f);
      met = 1 - cr; f0 = mix(float3(0.5f, 0.47f, 0.43f), float3(0.07f), cr); alb = mix(float3(0.03f), mix(float3(0.052f, 0.062f, 0.034f), float3(0.10f, 0.082f, 0.045f), c2) * (0.7f + mid * 0.7f), cr); gl = mix(0.5f, 0.32f, cr);
      met = 1 - cr; f0 = mix(float3(0.55f, 0.53f, 0.5f), float3(0.07f), cr); alb = mix(float3(0.02f), mix(float3(0.17f, 0.2f, 0.045f), float3(0.28f, 0.2f, 0.05f), c2) * 1.2f, cr); gl = mix(0.36f, 0.2f, cr);
    }
    // Crater floors gather dark dust; rims and corners are scraped pale.
    float edge = clamp((k.solid(p - n0 * 0.05f) + 0.05f) / 0.05f, -1.0f, 1.0f);
    alb *= 1 + (1 - met) * clamp(edge * 0.7f, -0.25f, 0.4f);
    if (k.twin < 0.5f) {
      // A fresh strike throws out bright rays; a scorch leaves black soot streaks round burnt, glassy ground.
      if (w.y < 0.3f && k.kind != 4 && k.kind != 8) {
        float3 v = p - k.D->pit[1].xyz; float r = length(v) / k.D->pit[1].w; float3 u = normalize(v + 0.0001f);
        float ray = smoothstep(0.45f, 0.75f, rn(u * 5 + sd)) * smoothstep(4.0f, 1.0f, r) + smoothstep(1.35f, 0.7f, r);
        alb = mix(alb, alb * 1.7f + 0.05f, clamp(ray, 0.0f, 1.0f) * 0.6f);
      }
      if (w.z < 0.5f) {
        for (int j = 0; j < (w.z < 0.2f ? 2 : 1); j++) {
          int c = j == 0 ? 0 : 2; float3 v = p - k.D->pit[c].xyz; float r = length(v) / k.D->pit[c].w; float3 u = normalize(v + 0.0001f);
          float st = rn(u * 4.5f + sd + 8) * 0.6f + rn(u * 11 + sd) * 0.4f;
          float soot = smoothstep(1.1f + 2.4f * st * st * 1.6f, 0.55f, r + (sm - 0.5f) * 0.25f);
          alb = mix(alb, float3(0.012f, 0.011f, 0.012f), soot * 0.9f); f0 = mix(f0, float3(0.04f), soot * 0.85f); met *= 1 - soot * 0.85f;
          float melt = smoothstep(0.75f, 0.35f, r); gl = mix(gl, 0.3f, melt * 0.8f); alb += float3(0.012f, 0.006f, 0.004f) * smoothstep(0.35f, 0.1f, abs(r - 0.85f)) * soot;
        }
      }
    }
    alb = max(alb, 0.004f);
    RockMap m; m.a = float4(sqrt(clamp(mix(alb, f0, met), 0.0f, 1.0f)), clamp(gl, 0.0f, 1.0f)); m.b = float4(n * 0.5f + 0.5f, ao); m.r = float2(t / 1.3f, met); return m;
  }
  texture2d_array<float> rA, rB, rR; float lay, lodR; bool lone;
  float reach(float3 p) { return length(p) - rR.sample(rockS, fold(p), uint(lay), level(lodR)).r * 1.3f; }

  // m: the rock's own axes, as seen from here. It turns as one rigid body, about one steady axis.
  float4 paintRock(float2 sp, float inst, float pxh, float3 g, float3x3 m, float3 L) {
    float hgt = max(size.y, 1.0f); float2 d = ((sp - size * 0.5f) / hgt - g.xy) / g.z;
    if (dot(d, d) > 1.29f) { return 0; }
    float px = 1 / (g.z * pxh), texel = 6.2832f / rA.get_width(), lod = clamp(log2(px / texel), 0.0f, 3.0f); lodR = lod;
    // Seen from a real distance, not from infinitely far: near parts loom and the far side tucks away, so it reads as solid.
    float3 eye = float3(0, 0, 4.5f), ray = normalize(float3(d, 0) - eye); float b = dot(eye, ray), q0 = b * b - 20.25f + 1.28f;
    if (q0 <= 0) { return 0; }
    float z0 = sqrt(q0), end = 2 * z0;
    float3 ro = m * (eye + ray * (-b - z0)), rd = m * ray, l = m * L;
    // Short steps, and the crossing pinned down exactly, or the outline would change with the angle.
    float t = 0, near = 9, tn = 0, prev = 0; bool hit = false; int steps = lone ? 100 : px > 0.12f ? 16 : px > 0.03f ? 44 : 80; float k = lone ? 0.42f : 0.5f, least = lone ? px * 1.5f : max(px * 0.4f, 0.012f);
    for (int i = 0; i < steps; i++) {
      float h = reach(ro + rd * t);
      if (h < 0) { float lo = prev, hi = t; for (int j = 0; j < 7; j++) { float c = (lo + hi) * 0.5f; if (reach(ro + rd * c) < 0) { hi = c; } else { lo = c; } } t = hi; hit = true; break; }
      if (h < near) { near = h; tn = t; }
      prev = t; t += max(h * k, least); if (t > end) { break; }
    }
    float cov = hit ? 1 : smoothstep(px * (lone ? 0.5f : 1.1f), 0.0f, near);
    if (cov <= 0.004f) { return 0; }
    float3 p = ro + rd * (hit ? t : tn), V = -rd; float2 uv = fold(p); uint ly = uint(lay);
    float4 A = rA.sample(rockS, uv, ly, level(lod)), B = rB.sample(rockS, uv, ly, level(lod));
    float3 base = A.rgb * A.rgb, n = normalize(B.xyz * 2 - 1); float gl = A.a, ao = B.w, met = rR.sample(rockS, uv, ly, level(lod)).g;
    if (lone) {
      // Grit fixed in the rock itself, so steep walls, where the map is stretched thin, stay crisp.
      float am = (1 - met * 0.8f) * 0.28f; float3 q = p * 70; float g0 = rn(q), g1 = rn(q * 0.43f + 9);
      n = normalize(n + am * 0.5f * (float3(rn(q + float3(0.5f, 0, 0)), rn(q + float3(0, 0.5f, 0)), rn(q + float3(0, 0, 0.5f))) - g0)); base *= 1 + am * ((g0 - 0.5f) * 0.5f + (g1 - 0.5f) * 0.5f);
    }
    if (dot(n, V) < 0.02f) { n = normalize(n + V * (0.02f - dot(n, V))); }
    float3 nb = normalize(rB.sample(rockS, uv, ly, level(max(lod, log2(0.09f / texel)))).xyz * 2 - 1);   // the lie of the land, without its grit
    float wrap = 0.16f * (1 - met), nl = max((dot(normalize(n * 0.5f + nb * 0.5f), l) + wrap) / (1 + wrap), 0.0f), sh = 1; nl *= mix(1.0f, smoothstep(0.0f, 0.3f, nl), 1 - met);   // dusty ground fades into shade, never snaps to black
    if (nl > 0 && px < 0.14f) {
      // Only the rock's larger forms cast shadows, with soft edges. Shadows from every bump would crawl as it turns, and the ground seem to boil.
      lodR = max(lod + 1, log2(0.05f / texel)); float3 up = normalize(p);
      float s = 0.05f, lift = 0.03f + px; float3 q = p + up * max(-reach(p), 0.0f) + normalize(nb + up) * lift;   // start above the smoothed ground, or dips would count as buried
      int ns = lone ? 22 : 14;
      for (int i = 0; i < ns; i++) { float h = reach(q + l * s); sh = min(sh, 0.5f + 0.5f * h / (0.16f * s + 0.012f)); if (sh <= 0 || s > 1.4f) { break; } s += clamp(h * 0.7f, lone ? 0.02f : 0.03f, 0.2f); }
      sh = clamp(sh, 0.0f, 1.0f); sh = sh * sh * (3 - 2 * sh);
    }
    // A field is one family of rock, with only slight differences of tone.
    float4 tw = rnd(uint(inst) + 7000u, slotK); base *= lone ? float3(1) : (0.88f + 0.24f * tw.x) * mix(float3(1.02f, 1, 0.97f), float3(0.98f, 1, 1.03f), tw.y);
    float3 alb = base * (1 - met), f0 = mix(float3(0.04f), base, met); ao = 0.15f + 0.85f * ao;
    // ---- Light. ----
    float nv = max(dot(n, V), 0.02f); float3 h = normalize(l + V); float nh = max(dot(n, h), 0.0f), vh = max(dot(V, h), 0.0f);
    float a = clamp(gl * gl + px * 1.2f, 0.03f, 1.0f), aa = a * a, dd = nh * nh * (aa - 1) + 1, D = aa / (3.1416f * dd * dd);
    float gk = a * 0.5f, G = 1 / (4 * (nl * (1 - gk) + gk) * (nv * (1 - gk) + gk) + 0.001f);
    float3 F = f0 + (1 - f0) * pow(1 - vh, 5.0f);
    // Dust scatters back evenly, so lit ground stays bright almost to the edge, as on the Moon.
    float dif = mix(nl, 1.6f * nl / (nl + nv + 0.15f), 0.45f * smoothstep(0.4f, 0.8f, gl));
    float3 sun = float3(1, 0.965f, 0.91f) * 3.5f;
    float3 col = sun * sh * ((alb + f0 * met * 0.2f) * dif * 0.92f + min(F * D * G, 5.0f) * nl * 0.75f);
    // Faint light from the purple sky, so the dark side still has a form.
    float3 R = reflect(-V, n), up = normalize(m * float3(0.3f, -0.5f, 0.6f)), back = normalize(m * float3(-L.x, -0.2f, -0.25f));
    float3 sky1 = mix(float3(0.19f, 0.155f, 0.25f), float3(0.085f, 0.06f, 0.13f), met);
    col += sky1 * ao * (alb * (0.55f + 0.45f * dot(n, up)) + (f0 + (1 - f0) * pow(1 - nv, 5.0f) * (1 - gl)) * (0.35f + 1.3f * smoothstep(0.0f, 0.9f, dot(R, up))));
    col += float3(0.16f, 0.11f, 0.24f) * pow(1 - nv, 3.0f) * max(dot(n, back), 0.0f) * ao * (alb * 1.2f + f0 * 0.5f);
    float far = smoothstep(0.02f, 0.003f, g.z); col *= mix(1.0f, 0.75f, far);
    return float4((1 - exp(col * -1.15f)) * cov, cov);
  }
