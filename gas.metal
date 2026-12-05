
  // Gas with real depth: clouds, spiral galaxies and supernova shells are volumes the eye looks into, not pictures.
  // The eye sits EYE screen-heights back, so near parts slide past faster and the view swings round as they go by.
  texture3d<float> vol;
  static float igNoise(float2 p) { return fract(52.9829189f * fract(dot(p, float2(0.06711056f, 0.00583715f)))); }
  float4 puff(float3 p) { return vol.sample(wrapS, p, level(0)); }
  static float3x3 turnBy(float yaw, float pitch, float roll) {
    float a = cos(yaw), b = sin(yaw), c = cos(pitch), d = sin(pitch), e = cos(roll), f = sin(roll);
    return float3x3(float3(e, f, 0), float3(-f, e, 0), float3(0, 0, 1)) * float3x3(float3(1, 0, 0), float3(0, c, d), float3(0, -d, c)) * float3x3(float3(a, 0, -b), float3(0, 1, 0), float3(b, 0, a));
  }
  constant static constexpr float EYE = 1.2f;
  float zs = 0, zw = 0;   // how far off what this pixel shows is, on average
  void seen(float w, float z) { zs += w * z; zw += w; }
  static float lum(float3 c) { return c.x + c.y + c.z; }

  // How much lit gas (x) and dark dust (y) is at a place in the cloud; z is a slow change of hue.
  float3 gasAt(float3 p, float sd, bool fine) {
    float3 e = p / float3(1.35f, 0.82f, 0.9f); float m = 1 - dot(e, e);
    if (m <= 0) { return 0; }
    float3 o = float3(sd * 0.137f, sd * 0.071f, sd * 0.193f);
    float4 w = puff(p * 0.17f + o + float3(0, 0, time * 0.0004f));
    float3 q = p * float3(0.42f, 0.5f, 0.5f) + (w.xyz - 0.5f) * 0.42f + o.zxy;
    m -= max(w.w - 0.42f, 0.0f) * 2.6f; if (m <= 0) { return 0; }   // a ragged outline
    float4 n = puff(q), n1 = puff(q * 2.7f + 0.31f);
    float g = n.x * 0.55f + n1.y * 0.27f, d = n.y * 0.54f + n1.x * 0.28f;
    float eg = 0.455f + (1 - g_smoothstep(0.0f, 0.7f, m)) * 0.2f, ed = 0.535f + (1 - g_smoothstep(0.0f, 0.7f, m)) * 0.14f;
    if (g < eg - 0.2f && d < ed - 0.2f) { return 0; }   // nothing fine detail could bring back
    if (fine) { float4 n2 = puff(q * 7.3f + 0.17f + (n1.xyz - 0.5f) * 0.12f); float4 n3 = puff(q * 17 + 0.4f); g += (n2.z - 0.5f) * 0.18f + (n3.x - 0.5f) * 0.13f + 0.1f; d += (n2.x - 0.5f) * 0.2f + (n3.y - 0.5f) * 0.13f + 0.1f; } else { g += 0.1f; d += 0.1f; }
    float env = g_smoothstep(0.0f, 0.7f, m);
    g = g_smoothstep(0.455f, 0.66f, g - (1 - env) * 0.2f) * env;
    d = g_smoothstep(0.535f, 0.63f, d - (1 - env) * 0.14f) * env;
    return float3(g, d, w.w);
  }
  static float3x3 cloudTurn(float time, float sd, float u, float v) { return turnBy(time * 0.004f + sd, (u - 0.5f) * 0.5f, (v - 0.5f) * 0.9f); }
  // Stars inside the cloud: place and strength. The first three light the gas round them.
  float4 sunIn(int i, float sd) { float f = sd * 3 + i * 7.7f; float3 q = float3(h1(f), h1(f + 1), h1(f + 2)) - 0.5f; float b = h1(f + 3);
    return i < 3 ? float4(q * float3(1.2f, 0.7f, 0.8f), 1 - 0.22f * i) : float4(q * float3(2.1f, 1.15f, 1.3f), 0.04f + 0.4f * b * b * b * b); }
  // One of those stars as a point on the screen, dimmed by whatever gas stands in front of it. at: screen-heights; w of col: size.
  struct Gem { float2 at; float4 col; float pw; };
  Gem gem(int i) {
    Gem o; o.at = 0; o.col = 0; o.pw = 0; float asp = size.x / max(size.y, 1.0f); float4 v = place(asp); float sd = h1(slot().x + 9.1f) * 37; bool cl = v.w > 3.5f && v.w < 4.5f, sh = v.w > 11.5f && v.w < 12.5f;
    if (!cl && !(sh && i == 0)) { return o; }
    float3 c = float3(v.xy, EYE); float T = 1, warm = h1(sd + i);
    if (cl) {
      float3x3 M = cloudTurn(time, sd, h1(sd + 4), h1(sd + 5)); float4 q = sunIn(i, sd); float3 ro = transpose(M) * (-c) / v.z, p = q.xyz, d = ro - p; float L = min(length(d), 1.7f), dt = L / 26; d = normalize(d);
      float tau = 0; for (int k = 0; k < 26; k++) { float3 x = gasAt(p + d * dt * (k + 0.5f), sd, true); tau += (x.x * 1.2f + x.y * 12) * dt; }
      T = exp(-tau); c += M * p * v.z; o.pw = q.w;
    } else { o.pw = 0.8f; warm = 0; }
    if (c.z < 0.12f) { return o; }
    o.at = c.xy * EYE / c.z;
    o.col = float4(mix(float3(0.7f, 0.83f, 1), float3(1, 0.8f, 0.58f), warm * warm) * T * g_smoothstep(asp * 0.5f + v.z * 1.58f, asp * 0.5f + v.z * 1.15f, abs(v.x)), EYE / c.z);
    return o;
  }
  float4 cloud3(float2 s, float4 v, float sd, float asp, float jit) {
    float3 c = float3(v.xy, EYE), rd = normalize(float3(s, EYE)); float fz = rd.z * v.z;
    float3x3 M = cloudTurn(time, sd, h1(sd + 4), h1(sd + 5)), I = transpose(M);
    float3 ro = I * (-c) / v.z; rd = I * rd;
    float3 k = float3(1.35f, 0.82f, 0.9f), a = ro / k, b = rd / k;
    float A = dot(b, b), B = dot(a, b), D = B * B - A * (dot(a, a) - 1);
    if (D <= 0) { return 0; }
    D = sqrt(D); float t0 = max((-B - D) / A, 0.05f), t1 = (-B + D) / A;
    if (t1 <= t0) { return 0; }
    // Hot young stars inside light the gas round them.
    float3 sun[3]; float pw[3]; for (int i = 0; i < 3; i++) { float4 q = sunIn(i, sd); sun[i] = q.xyz; pw[i] = q.w; }
    const int N = 48; float dt = (t1 - t0) / N, T = 1, t = t0 + dt * jit; float3 sum = 0;
    float hue = h1(sd + 8.8f);
    float3 far = mix(float3(0.85f, 0.06f, 0.2f), float3(0.62f, 0.08f, 0.34f), hue), near = mix(float3(0.05f, 0.5f, 0.62f), float3(0.08f, 0.32f, 0.8f), hue), hot = float3(1, 0.6f, 0.27f);
    for (int i = 0; i < N && T > 0.02f; i++, t += dt) {
      float3 p = ro + rd * t, g = gasAt(p, sd, true);
      if (g.x + g.y > 0.004f) {
        float3 dir = 0; float lit = 0, prox = 0;
        for (int j = 0; j < 3; j++) { float3 l = sun[j] - p; float r2 = dot(l, l), f = pw[j] / (0.07f + r2 * 2.2f); dir += l * f / sqrt(r2 + 1e-4f); lit += f; prox = max(prox, pw[j] / (1 + r2 * 9)); }
        // Thinner toward the light means this side faces it: that is what gives the billows their shape.
        float3 h = T * (g.x + g.y) < 0.03f ? g : gasAt(p + dir / (length(dir) + 1e-4f) * 0.13f, sd, false);
        float face = exp(-(h.x * 1.3f + h.y * 3.4f)) * 1.7f + 0.07f;
        float3 col = mix(far, near, clamp(g_smoothstep(0.42f, 0.62f, g.z) * 0.75f + prox * 0.5f, 0.0f, 1.0f));
        col = mix(col, hot, g_smoothstep(0.35f, 0.95f, g.x * face) * g_smoothstep(0.15f, 0.6f, prox) * 0.85f);
        float3 em = col * g.x * g.x * (0.25f + lit * 0.62f) * face + float3(0.8f, 0.33f, 0.2f) * g.y * lit * face * face * 0.5f + float3(0.3f, 0.12f, 0.36f) * g.y * (0.4f + face);
        float ab = exp(-(g.x * 1.7f + g.y * 22) * dt);
        seen(T * (lum(em) * dt + (1 - ab)), t * fz); sum += T * em * dt * 2.1f; T *= ab;
      }
    }
    float edge = g_smoothstep(asp * 0.5f + v.z * 1.58f, asp * 0.5f + v.z * 1.15f, abs(v.x));
    return float4(sum, 1 - T) * edge;
  }

  // A disc of stars with thickness: dust hangs in front of the far side, and the arms stand up out of it.
  float4 galaxy3(float2 s, float4 v, float sd, float jit) {
    float3 rd = normalize(float3(s, EYE)), ro = -float3(v.xy, EYE) / v.z;
    float far2 = dot(ro, ro) - dot(ro, rd) * dot(ro, rd); if (far2 > 1.7f) { return 0; }
    float inc = mix(0.62f, 1.22f, h1(sd + 2.2f)), roll = h1(sd + 1.1f) * TAU;
    float3 N = float3(sin(inc) * float2(cos(roll), sin(roll)), -cos(inc)), U = normalize(cross(N, float3(0.3f, 1, 0.2f))), V = cross(N, U);
    float rn = dot(rd, N), on = dot(ro, N), side = on > 0 ? 1.0f : -1.0f, gr = max(abs(rn), 0.1f);
    float arms = 2, pitch = mix(3.6f, 5.4f, h1(sd + 6)), spin = time * 0.004f;
    // The bulge: a ball of old stars, part in front of the disc, part behind.
    float tc = -dot(ro, rd), tp = -on / (rn + (rn < 0 ? -1e-4f : 1e-4f)), bd = sqrt(far2 + 0.0006f);
    float3 bulge = float3(1, 0.8f, 0.56f) * (exp(-bd * 15) * 2.6f + exp(-bd * 6) * 0.3f) + float3(1, 0.93f, 0.8f) * exp(-far2 * 2600) * 2;
    float ahead = g_smoothstep(-0.16f, 0.16f, tp - tc);
    float3 sum = bulge * ahead; float T = 1; bool mid = false;
    // March along the ray where it is inside both the disc's slab and the ball round it, with samples closer
    // together where it crosses the middle plane. (Bending grazing rays to a fixed angle drew long streaks.)
    const int L = 30; const float H = 0.13f; float sr = 1e-4f * (rn < 0 ? -1 : 1);
    float tA = (side * H - on) / (rn + sr), tB = (-side * H - on) / (rn + sr), ch = sqrt(max(1.69f - far2, 0.0f));
    if (abs(rn) < 1e-3f) { tA = -1e9f; tB = 1e9f; }
    float t0 = max(min(tA, tB), tc - ch), t1 = min(max(tA, tB), tc + ch); bool split = tp > t0 && tp < t1;
    for (int i = 0; i < L && t1 > t0; i++) {
      float u = (i + jit) / L, t, dt;
      if (split) { float x = u < 0.5f ? 1 - 2 * u : 2 * u - 1, span = u < 0.5f ? tp - t0 : t1 - tp;
        t = tp + (u < 0.5f ? -1 : 1) * span * x * (0.35f + 0.65f * x); dt = span * (0.35f + 1.3f * x) * 2 / L; }
      else { t = mix(t0, t1, u); dt = (t1 - t0) / L; }
      float wt = dt, h = on + rn * t;
      if (!mid && t > tp) { mid = true; sum += T * bulge * (1 - ahead); }
      float3 p = ro + rd * t;
      float2 x = float2(dot(p, U), dot(p, V)); float r = length(x);
      if (r > 1.3f) { continue; }
      float phi = atan2(x.y, x.x) + spin, lr = log(r + 0.03f), w = arms * phi - pitch * lr;
      float4 wob = puff(float3(x * 0.8f, 0.2f) + sd * 0.11f), str = puff(float3(w / TAU, lr * 0.45f + sd, h * 1.2f + 0.4f)), fin = puff(float3(x * 3.4f, h * 4 + sd));
      w += (wob.x - 0.5f) * 2.6f;
      float arm = pow(0.5f + 0.5f * cos(w), 2.2f) + 0.35f * pow(0.5f + 0.5f * cos(w * 2 + 2.6f + wob.z * 3), 3.0f) * g_smoothstep(0.2f, 0.5f, r), z = h - (wob.y - 0.5f) * 0.05f * g_smoothstep(0.1f, 0.5f, r);   // the plane itself ripples
      float fade = g_smoothstep(1.3f, 0.75f, r), disk = exp(-r * 2.5f) * fade;
      float old = disk * exp(-abs(z) / 0.032f) * (0.35f + 0.65f * arm);
      float young = disk * arm * exp(-z * z / 0.0007f) * g_smoothstep(0.06f, 0.24f, r) * (0.15f + 1.7f * g_smoothstep(0.4f, 0.75f, str.x * 0.55f + fin.y * 0.45f));
      float pink = g_smoothstep(0.62f, 0.78f, fin.x * 0.6f + str.y * 0.4f) * arm * g_smoothstep(0.14f, 0.35f, r) * disk * exp(-z * z / 0.0005f);
      float lane = pow(0.5f + 0.5f * cos(w + 0.95f), 3.0f);
      float dust = (lane * 0.9f + 0.25f) * g_smoothstep(0.42f, 0.66f, str.z * 0.45f + fin.x * 0.3f + str.x * 0.3f) * exp(-z * z / 0.0003f) * g_smoothstep(0.05f, 0.16f, r) * exp(-r * 1.6f) * fade;
      sum += T * wt * (float3(1, 0.8f, 0.6f) * old * 19 + float3(0.46f, 0.66f, 1) * young * 62 + float3(1, 0.26f, 0.42f) * pink * 150);
      T *= exp(-dust * 85 * wt);
    }
    seen(1, EYE + (tp > 0 && tp < 1e3f ? clamp((tp * rd.z * v.z - EYE) * g_smoothstep(1.3f, 0.2f, length(ro + rd * tp)), -0.7f, 0.9f) : 0.0f));
    // Its brightest star clusters, as points in the plane.
    float3 q = ro + rd * tp; float2 x = float2(dot(q, U), dot(q, V)); float r = length(x), cs = cos(spin), sn = sin(spin);
    if (tp > 0 && r < 1.2f) {
      float phi = atan2(x.y, x.x) + spin, w = arms * phi - pitch * log(r + 0.03f) + (puff(float3(x * 0.8f, 0.2f) + sd * 0.11f).x - 0.5f) * 2.6f;
      float2 g = float2(x.x * cs - x.y * sn, x.x * sn + x.y * cs) * 46, id = floor(g), o = float2(h2(id + sd), h2(id + sd + 31)) * 0.6f + 0.2f;
      float2 e = (g - id - o); float on2 = step(1 - 0.5f * pow(0.5f + 0.5f * cos(w), 1.5f) * exp(-r * 0.8f), h2(id + 77 + sd));
      sum += (T * 0.6f + 0.4f) * on2 * exp(-dot(e, e) * 60) * mix(float3(0.65f, 0.8f, 1), float3(1, 0.65f, 0.7f), step(0.75f, h2(id + 5))) * 0.55f * g_smoothstep(1.2f, 0.7f, r) * h2(id + 9);
    }
    return float4(sum * 0.5f, (1 - T) * 0.85f) * g_smoothstep(1.7f, 1.2f, far2);
  }

  // A star's blown-off shell: hollow, so its near and far walls show through one another.
  float4 shell3(float2 s, float4 v, float sd, float jit) {
    float3 rd = normalize(float3(s, EYE)), ro = -float3(v.xy, EYE) / v.z;
    float tc = -dot(ro, rd), m2 = dot(ro, ro) - tc * tc; const float RO = 1.25f; if (m2 > RO * RO) { return 0; }
    float3x3 I = transpose(turnBy(time * 0.012f + sd, mix(0.3f, 1.1f, h1(sd + 3)), h1(sd + 4) * TAU)); float rd0 = rd.z; ro = I * ro; rd = I * rd;
    float hw = sqrt(RO * RO - m2), kind = h1(sd + 12.3f), wild = step(0.5f, kind);   // from tidy planetary shell to torn supernova
    float lobes = h1(sd + 5.5f) * (1 - wild * 0.6f);
        const int N = 58; float dt = 2 * hw / N, t = tc - hw + dt * jit, T = 1; float3 sum = 0;
    for (int i = 0; i < N; i++, t += dt) {
      float3 p = ro + rd * t; float r = length(p); if (r > RO || r < 0.02f) { continue; }
      float3 d = p / r; float ax = d.y * d.y;
      float4 a = puff(p * 0.16f + sd * 0.13f), b = puff(p * 0.5f + (a.xyz - 0.5f) * 0.3f + sd * 0.21f), c = puff(p * 1.35f + (b.xyz - 0.5f) * 0.22f), e = puff(p * 3.3f + (c.xyz - 0.5f) * 0.1f);
      float Rs = mix(0.62f, mix(0.5f, 0.92f, ax), lobes) + (a.x - 0.5f) * mix(0.35f, 0.6f, wild) + (b.y - 0.5f) * mix(0.16f, 0.3f, wild);
      float q = r - Rs; float3 col; float em, ab;
      if (wild < 0.5f) {
        // Planetary: a barrel of gas, thick round the waist and thin at the ends, in layers of colour, with a faint outer halo.
        float waist = exp(-ax * mix(3.2f, 1.4f, lobes)), lump = 0.25f + 2.1f * g_smoothstep(0.62f, 0.9f, c.z * 0.4f + e.z * 0.35f + b.x * 0.35f);
        float skin = exp(-q * q / (q < 0 ? 0.016f : 0.0035f)) * (0.12f + 0.88f * waist) * lump;
        float4 ray = puff(d * 0.7f + sd * 0.3f);
        float halo = g_smoothstep(0.0f, 0.1f, q) * exp(-q * 5.5f) * g_smoothstep(0.42f, 0.7f, ray.x * 0.6f + ray.z * 0.4f) * g_smoothstep(RO, 0.9f, r) * 0.3f;
        // Dark knots with tails pointing away from the star.
        float knots = g_smoothstep(0.66f, 0.8f, puff(d * 2.1f + sd).x * 0.7f + c.y * 0.3f) * exp(-q * q / 0.012f);
        col = mix(float3(0.1f, 0.5f, 0.95f), float3(0.12f, 0.8f, 0.66f), g_smoothstep(-0.26f, -0.1f, q)); col = mix(col, float3(0.95f, 0.72f, 0.3f), g_smoothstep(-0.07f, 0.0f, q) * 0.8f); col = mix(col, float3(1, 0.17f, 0.13f), g_smoothstep(0.0f, 0.07f, q));
        em = skin * 2.5f * (1 - knots * 0.7f) + halo; ab = skin * 0.9f + knots * 5;
      } else {
        // Supernova: the torn star, a tangle of glowing threads round a pale blue heart.
        float web = g_smoothstep(0.75f, 0.93f, b.z * 0.36f + c.z * 0.42f + e.z * 0.22f), deep = exp(-q * q / (q < 0 ? 0.07f : 0.008f));
        float heart = g_smoothstep(0.1f, -0.5f, q) * (0.1f + 0.9f * b.x * b.x * 2);
        float th = web * deep * 8, hz = deep * 0.14f * (0.3f + c.x);
        col = mix(float3(1, 0.5f, 0.16f), float3(0.95f, 0.14f, 0.12f), g_smoothstep(-0.18f, 0.05f, q + (c.w - 0.5f) * 0.5f)); col = mix(col, float3(0.35f, 0.8f, 0.75f), g_smoothstep(0.5f, 0.8f, b.w * 0.6f + c.y * 0.4f) * 0.7f);
        em = th + hz; ab = web * deep * 7;
        sum += T * dt * float3(0.3f, 0.5f, 1) * heart * 0.75f;
      }
      seen(T * dt * (em + 0.01f), t * rd0 * v.z);
      sum += T * dt * col * em; T *= exp(-ab * dt);
    }
    return float4(sum * 0.8f, (1 - T) * 0.8f) * g_smoothstep(RO * RO, RO * RO * 0.8f, m2);
  }
  float4 gas(Pixel px, float jit) {
    float hgt = max(size.y, 1.0f), asp = size.x / hgt; float2 s = (px.point - size * 0.5f) / hgt; float4 v = place(asp); float sd = h1(slot().x + 9.1f) * 37;
    if (v.w > 3.5f && v.w < 4.5f) { return cloud3(s, v, sd, asp, jit); }
    if (v.w > 8.5f && v.w < 9.5f) { return galaxy3(s, v, sd, jit); }
    if (v.w > 11.5f && v.w < 12.5f) { return shell3(s, v, sd, jit); }
    return 0;
  }

  // Two finished views, each slid to where its gas is now (near gas further than far), and blended.
  static float4 slide(texture2d<float> c, texture2d<float> z, float2 uv, float2 go, float2 toUV) {
    float2 at = uv - go * toUV;
    for (int i = 0; i < 2; i++) { at = uv - go * toUV * (EYE / max(z.sample(clampS, at, level(0)).x, 0.25f)); }
    float2 e = 0.65f / float2(c.get_width(), c.get_height());   // a small even blur takes out the grain of the sampling
    return (c.sample(clampS, at + e, level(0)) + c.sample(clampS, at - e, level(0)) + c.sample(clampS, at + float2(e.x, -e.y), level(0)) + c.sample(clampS, at + float2(-e.x, e.y), level(0))) / 4;
  }
  // The noise behind all of it, worked out once into a small solid block that repeats without a seam.
  static float3 knot(int3 c, int per, uint seed) { c = ((c % per) + per) % per; return unit(mixBits(uint4(uint(c.x), uint(c.y), uint(c.z), seed))).xyz * 2 - 1; }
  static float swirl(float3 p, int per, uint seed) {
    float3 i = floor(p), f = p - i, u = f * f * f * (f * (f * 6 - 15) + 10); float r[8];
    for (int k = 0; k < 8; k++) { int3 o = int3(k & 1, (k >> 1) & 1, k >> 2); r[k] = dot(normalize(knot(int3(i) + o, per, seed) + 1e-4f), f - float3(o)); }
    return mix(mix(mix(r[0], r[1], u.x), mix(r[2], r[3], u.x), u.y), mix(mix(r[4], r[5], u.x), mix(r[6], r[7], u.x), u.y), u.z);
  }
  static float4 block(float3 p) {
    float4 o = 0; float a = 0.5f; int per = 4;
    for (int i = 0; i < 4; i++) { float3 q = p * per; float x = swirl(q, per, 11 + i), y = swirl(q, per, 31 + i), z = swirl(q, per, 51 + i), w = swirl(q, per, 71 + i);
      o += a * float4(x, y, (1 - abs(z) * 2.4f) * 0.5f, w); a *= 0.5f; per *= 2; }
    return clamp(float4(o.x * 1.15f + 0.5f, o.y * 1.15f + 0.5f, o.z * 1.5f + 0.3f, o.w * 1.15f + 0.5f), 0.0f, 1.0f);
  }
