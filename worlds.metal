
  // ---- Worlds and moons: the desktop's own surfaces, air, clouds and rings. ----
  // Maps: A = square root of colour (keeps dark seas free of steps), and city lights. B = cloud, height (0.5 + 2h), water, high cloud.

  float fb(float3 p, int n) { float v = 0, a = 0.5f, t = 0;
    for (int i = 0; i < n; i++) { v += a * rn(p); t += a; a *= 0.5f; p = rot3(p) * 2.03f + 13.7f; } return v / t; }
  float ridged(float3 p, int n) { float v = 0, a = 0.5f, t = 0, w = 1;
    for (int i = 0; i < n; i++) { float r = 1 - abs(2 * rn(p) - 1); r *= r; v += a * r * w; w = clamp(r * 1.6f, 0.0f, 1.0f); t += a; a *= 0.5f; p = rot3(p) * 2.07f + 9.1f; } return v / t; }
  float3 fb3(float3 p, int n) { return float3(fb(p, n), fb(p + 31.7f, n), fb(p + 67.3f, n)) - 0.5f; }
  static float3 onBall(float lat, float lon) { return float3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon)); }
  static float3 around(float3 p, float3 c, float a) { float s = sin(a), k = cos(a); return p * k + cross(c, p) * s + c * dot(c, p) * (1 - k); }
  static float3 ballAt(float2 uv) { return onBall((uv.y - 0.5f) * 3.14159265f, (uv.x - 0.5f) * TAU); }
  bool mine(float ty) { return ty < 2.5f || (ty > 4.5f && ty < 5.5f) || (ty > 9.5f && ty < 10.5f); }
  bool ringed(float ty, float key) { return (ty > 0.5f && ty < 1.5f) || (ty > 4.5f && ty < 5.5f && h1(key + 6.6f) < 0.5f); }
  // x tilt toward us, y its cosine, z roll.
  float3 ringTilt(float key) { float t = mix(0.12f, 0.42f, h1(key + 6.1f)); return float3(t, sqrt(1 - t * t), (h1(key + 6.9f) - 0.5f) * 0.6f); }

  // Land and sea. x height above the sea, y mountains, z moisture.
  float3 landOf(float3 P, float sd) {
    float3 w = fb3(P * 1.9f + sd, 5);
    float h = fb(P * 1.45f + w * 1.1f + sd + 3, 10) - 0.515f;
    float mt = ridged(P * 5.2f + w * 1.5f + sd + 17, 8) * smoothstep(0.42f, 0.62f, fb(P * 2.3f + w + sd + 41, 4)) * smoothstep(0.0f, 0.05f, h);
    return float3(h, mt, fb(P * 2.8f + w * 0.8f + sd + 23, 6));
  }
  // Weather: storms wind the cloud noise round themselves.
  float2 weather(float3 P, float sd) {
    float3 Q = P; float storm = 0, eye = 0;
    for (int i = 0; i < 9; i++) {
      float s = i & 1 ? 1 : -1, la = s * mix(0.28f, 1.0f, h1(sd + i * 3.7f)), lo = h1(sd + i * 5.3f + 1) * TAU, r = mix(0.15f, 0.36f, h1(sd + i * 7.1f + 2));
      float3 C = onBall(la, lo); float d = length(P - C) / r;
      if (d < 1) { float k = (1 - d) * (1 - d); Q = around(Q, C, s * 3.4f * k); 
        float3 X = normalize(cross(C, float3(0, 1, 0.01f))), Y = cross(C, X), v = P - C; float a = atan2(dot(v, Y), dot(v, X)), arm = 0.5f + 0.5f * sin(a * 2 + s * log(max(d, 0.02f)) * 4.2f + i + (fb(P * 7 + sd, 4) - 0.5f) * 5);
        storm = max(storm, k * mix(arm * 1.5f - 0.3f, 1.0f, smoothstep(0.3f, 0.08f, d))); eye = max(eye, r < 0.26f ? smoothstep(0.07f, 0.03f, d) : 0.0f); }
    }
    float3 w = fb3(Q * 2.2f + sd + 50, 5);
    float la = abs(P.y), belt = 0.09f * smoothstep(0.16f, 0.02f, abs(P.y - 0.06f)) - 0.07f * smoothstep(0.2f, 0.36f, la) * smoothstep(0.62f, 0.45f, la) + 0.05f * smoothstep(0.55f, 0.75f, la);
    float big = fb(Q * float3(1.9f, 2.9f, 1.9f) + w * 1.5f + sd + 60, 5);
    float det = fb(Q * float3(6, 8.5f, 6) + w * 3.0f + sd + 80, 9) * 0.6f + fb(P * 9 + w * 2.0f + sd + 85, 8) * 0.4f;
    float c = big * 0.62f + det * 0.5f + belt + storm * 0.17f;
    float low = smoothstep(0.55f, 0.86f, c) * (1 - eye);
    float hi = smoothstep(0.5f, 0.78f, fb(Q * float3(3.2f, 11, 3.2f) + w * 4.5f + sd + 90, 8)) * smoothstep(0.42f, 0.6f, big);
    return float2(low, hi);
  }
  // Rust world: basins, craters of every size, shield volcanoes, one great canyon. y = how old and cratered.
  float2 rustH(float3 P, float sd) {
    float3 w = fb3(P * 1.6f + sd, 4), q = P + w * 0.3f;
    float old = smoothstep(0.4f, 0.58f, fb(P * 1.25f + w * 0.6f + sd + 21, 5));
    float h = (fb(q * 1.5f + sd + 3, 10) - 0.5f) * 0.11f + ridged(q * 4 + sd + 5, 8) * 0.012f * old;
    float c = bowls(P * 2.3f + sd, 1) / 2.3f * 0.35f + bowls(P * 5.1f + sd, 2) / 5.1f * 0.5f + bowls(P * 11.3f + sd, 3) / 11.3f * 0.6f + bowls(P * 24 + w * 3 + sd, 4) / 24 * 0.6f * smoothstep(0.35f, 0.6f, rn(P * 5 + sd)) + bowls(P * 51 + w * 5 + sd, 5) / 51 * 0.6f * smoothstep(0.4f, 0.7f, rn(P * 9 + sd + 3));
    h += c * mix(0.22f, 1.0f, old);
    for (int i = 0; i < 4; i++) {
      float3 C = onBall((h1(sd + i * 2.3f) - 0.4f) * 1.1f, h1(sd + 9) * TAU + i * 0.45f + h1(sd + i * 4.1f) * 0.3f); float r = i == 0 ? 0.24f : 0.13f, d = length(P - C + w * 0.02f) / r;
      if (d < 1.6f) { h += r * (0.17f * exp(-d * d * 3.2f) - 0.05f * smoothstep(0.13f, 0.1f, d)); }
    }
    float can = abs(fb(P * float3(0.7f, 1.9f, 0.7f) + w * 0.35f + sd + 44, 9) - 0.5f), where = smoothstep(0.5f, 0.6f, fb(P * 1.1f + sd + 71, 3)) * smoothstep(0.5f, 0.3f, abs(P.y));
    h -= 0.014f * (smoothstep(0.03f, 0.004f, can) + 0.5f * smoothstep(0.06f, 0.02f, can)) * 0.8f * where;
    return float2(h, old);
  }
  // Ice world: long cracks that run as arcs round the globe, each a pair of ridges. x height, y stain, z broken ground.
  float3 iceH(float3 P, float sd) {
    float3 w = fb3(P * 1.7f + sd, 5) + fb3(P * 9 + sd, 3) * 0.05f; float h = 0, st = 0;
    for (int i = 0; i < 34; i++) {
      float a = h1(sd + i * 3.1f) * TAU, y = h1(sd + i * 5.7f + 2) * 2 - 1, r = sqrt(1 - y * y), t = h1(sd + i * 9.1f + 4);
      float3 N = float3(cos(a) * r, y, sin(a) * r);
      float d = abs(dot(P + w * (0.13f + 0.1f * t), N) - (h1(sd + i * 2.9f) - 0.5f) * 1.2f), wd = mix(0.0016f, 0.0075f, t * t * t);
      if (d < wd * 5) {
        float on = smoothstep(0.42f, 0.56f, rn(P * 1.5f + i * 7.7f + sd));
        h += on * wd * (0.4f * exp(-pow((d - wd) / (wd * 0.45f), 2.0f)) - 0.25f * exp(-d * d / (wd * wd * 0.16f)));
        st = max(st, on * mix(0.55f, 1.0f, t) * smoothstep(wd * 5, wd * 0.7f, d) * mix(0.45f, 1.0f, smoothstep(wd * 2.4f, wd * 1.2f, d)));
      }
    }
    float ch = smoothstep(0.585f, 0.64f, fb(P * 2.4f + w * 0.9f + sd + 33, 7));
    h += (fb(P * 4 + sd, 9) - 0.5f) * 0.012f + ch * (ridged(P * 26 + sd, 5) - 0.4f) * 0.006f + (bowls(P * 6 + sd, 7) / 6 * 0.18f + bowls(P * 19 + sd, 8) / 19 * 0.3f) * 0.5f;
    return float3(h, st, ch);
  }
  // Gas giant: alternating jets shear the noise, and oval storms stir it.
  float3 gasCol(float3 P, float sd) {
    float3 Q = P; float white = 0, red = 0, rim = 0;
    for (int i = 0; i < 26; i++) {
      bool great = i == 0; float s = i & 1 ? 1 : -1;
      float la = great ? -0.38f : i < 10 ? -0.66f + (h1(sd + i) - 0.5f) * 0.05f : s * mix(0.12f, 1.15f, h1(sd + i * 3.7f));
      float lo = great ? 1.2f + sd : i < 10 ? sd + i * 0.63f + h1(sd + i * 2.2f) * 0.3f : h1(sd + i * 5.3f + 1) * TAU, r = great ? 0.2f : i < 10 ? 0.055f : mix(0.035f, 0.11f, pow(h1(sd + i * 7.1f + 2), 2.0f));
      float3 C = onBall(la, lo), v = P - C; float d = length(float3(v.x, v.y * 1.75f, v.z)) / r;
      if (d < 1.5f) { float k = smoothstep(1.5f, 0.0f, d); Q = around(Q, C, (la < 0 ? -1.0f : 1.0f) * (great ? 7.0f : 4.5f) * k * k);
        if (great) { red = smoothstep(0.92f, 0.6f, d); rim = smoothstep(1.45f, 1.0f, d) * smoothstep(0.75f, 0.95f, d); } else if (i < 10) { white = max(white, smoothstep(0.95f, 0.45f, d)); } }
    }
    float lat = asin(clamp(Q.y, -1.0f, 1.0f)), jet = sin(lat * 15 + sd) * 0.55f + sin(lat * 33 + sd * 2) * 0.25f;
    Q = around(Q, float3(0, 1, 0), jet);
    float3 w = fb3(Q * float3(3.5f, 9, 3.5f) + sd, 5), w2 = fb3(Q * float3(9, 22, 9) + w * 2.2f + sd + 9, 5);
    float edge = 0.4f + 0.6f * abs(cos(lat * 15 + sd));
    float l = lat + (w.x * 0.11f + w2.x * 0.055f) * edge;
    float b = rn(float3(l * 4.4f + 20, sd, 1)) * 0.5f + rn(float3(l * 10.5f + 40, sd, 2)) * 0.34f + rn(float3(l * 27 + 60, sd, 3)) * 0.16f;
    b = smoothstep(0.27f, 0.73f, b);
    float kind = h1(sd + 4.4f);   // some are creamier, some ruddier
    float3 c = mix(float3(0.33f, 0.17f, 0.1f), float3(0.56f, 0.35f, 0.2f), smoothstep(0.0f, 0.3f, b));
    c = mix(c, mix(float3(0.74f, 0.58f, 0.4f), float3(0.72f, 0.5f, 0.32f), kind), smoothstep(0.25f, 0.55f, b));
    c = mix(c, float3(0.88f, 0.82f, 0.7f), smoothstep(0.55f, 0.88f, b));
    float fil = fb(Q * float3(7, 55, 7) + w * 5 + w2 * 7 + sd + 20, 7), knot = fb(Q * float3(24, 42, 24) + w2 * 9 + sd + 30, 6);
    c *= 0.78f + 0.44f * fil; c = mix(c, c * float3(0.72f, 0.66f, 0.62f), smoothstep(0.48f, 0.74f, knot) * 0.55f); c = mix(c, float3(0.9f, 0.86f, 0.78f), smoothstep(0.52f, 0.8f, 1 - knot) * 0.4f * edge);
    // Blue-grey festoons along the equator's edge; greyer, mottled poles.
    c = mix(c, float3(0.3f, 0.34f, 0.4f), smoothstep(0.53f, 0.68f, fb(Q * float3(5, 9, 5) + w * 2 + sd + 77, 6)) * smoothstep(0.1f, 0.03f, abs(abs(lat) - 0.13f)) * 0.75f);
    c = mix(c, float3(0.4f, 0.38f, 0.37f) * (0.65f + 0.7f * knot), smoothstep(0.75f, 1.2f, abs(lat)) * 0.75f);
    c = mix(c, float3(0.88f, 0.84f, 0.76f) * (0.8f + 0.4f * fil), white * 0.8f);
    c = mix(c, float3(0.85f, 0.78f, 0.67f), rim * 0.6f);
    c = mix(c, mix(float3(0.6f, 0.25f, 0.13f), float3(0.74f, 0.42f, 0.27f), fil), red * 0.85f);
    return c;
  }

  float4 mapA(float2 uv) {
    float4 sl = slot(); float ty = sl.z, sd = h1(sl.x + 9.1f) * 37; if (!mine(ty)) { return mapA0(uv); }
    float3 P = ballAt(uv), c; float extra = 0, al = abs(P.y);
    if (ty < 0.5f) {
      float3 g = landOf(P, sd); float h = g.x, n = fb(P * 11 + sd, 6);
      float lt = al + (fb(P * 4 + sd + 12, 6) - 0.5f) * 0.36f;       // climate belts with ragged edges
      if (h < 0) {
        c = mix(float3(0.03f, 0.13f, 0.15f), float3(0.008f, 0.035f, 0.075f), smoothstep(0.0f, 0.022f, -h));
        c = mix(c, float3(0.0035f, 0.012f, 0.036f), smoothstep(0.015f, 0.1f, -h)) * (0.85f + 0.3f * n);
      } else {
        float wet = g.z + (n - 0.5f) * 0.25f, el = h * 2.2f + g.y * 0.4f;
        float3 grass = mix(float3(0.15f, 0.135f, 0.06f), float3(0.062f, 0.085f, 0.03f), smoothstep(0.4f, 0.54f, wet));
        float3 wood = mix(float3(0.026f, 0.052f, 0.018f), float3(0.035f, 0.052f, 0.028f), smoothstep(0.3f, 0.7f, lt));
        c = mix(grass, wood, smoothstep(0.47f, 0.6f, wet));
        float dry = smoothstep(0.13f, 0.27f, lt) * smoothstep(0.58f, 0.4f, lt) * smoothstep(0.56f, 0.44f, wet);
        float3 sand = mix(float3(0.4f, 0.27f, 0.15f), float3(0.56f, 0.44f, 0.29f), fb(P * 6 + sd + 8, 6)); sand = mix(sand, float3(0.3f, 0.17f, 0.1f), smoothstep(0.5f, 0.66f, fb(P * 9 + sd + 15, 6)) * 0.7f);
        c = mix(c, sand, dry);
        c = mix(c, float3(0.15f, 0.135f, 0.1f), smoothstep(0.62f, 0.76f, lt));                         // tundra
        c = mix(c, float3(0.2f, 0.165f, 0.13f) * (0.7f + 0.6f * n), smoothstep(0.22f, 0.5f, g.y) * 0.85f);  // bare rock
        c = mix(c, float3(0.8f, 0.82f, 0.86f), smoothstep(0.0f, 0.12f, el * 0.7f + lt * 0.62f - 0.68f));  // snow line falls toward the poles
        c *= 0.84f + 0.32f * fb(P * 34 + sd, 5);
        // Cities gather on mild, low, fairly wet ground and along coasts.
        extra = smoothstep(0.5f, 0.68f, fb(P * 7 + sd + 99, 5) + smoothstep(0.03f, 0.0f, h) * 0.13f) * (1 - dry * 0.8f) * smoothstep(0.35f, 0.1f, g.y) * smoothstep(0.75f, 0.58f, lt);
      }
      float floe = fb(P * 16 + sd + 5, 7), ice = h < 0 ? smoothstep(0.86f, 0.9f, al + (floe - 0.5f) * 0.3f + (fb(P * 3 + sd, 4) - 0.5f) * 0.12f) : smoothstep(0.82f, 0.88f, al + (floe - 0.5f) * 0.2f);
      c = mix(c, float3(0.76f, 0.81f, 0.87f) * (0.9f + 0.2f * n), ice);
    } else if (ty < 1.5f) { c = gasCol(P, sd);
    } else if (ty < 2.5f) {
      float2 g = rustH(P, sd); float3 w = fb3(P * 2.2f + sd + 60, 5);
      float dust = fb(P * 2.1f + w * 1.2f + sd + 11, 8), n = fb(P * 13 + w * 2 + sd, 7);
      float dark = smoothstep(0.49f, 0.6f, fb(P * float3(1.5f, 2.1f, 1.5f) + w * 1.3f + sd + 4, 9) + (n - 0.5f) * 0.12f);
      c = mix(float3(0.36f, 0.175f, 0.09f), float3(0.62f, 0.375f, 0.215f), smoothstep(0.3f, 0.7f, dust));
      c = mix(c, float3(0.5f, 0.23f, 0.11f), smoothstep(0.5f, 0.7f, fb(P * 4.5f + w + sd + 31, 6)) * 0.5f);
      c = mix(c, float3(0.135f, 0.088f, 0.068f), dark * 0.82f);
      c *= 0.8f + 0.4f * n;
      // Lava plains and canyon lands, wind streaks, dark sand in crater floors, pale dust thrown round the rims.
      float3 w2 = fb3(P * 8 + w * 3 + sd + 5, 4); float vein = ridged(P * 6.5f + w * 2.2f + sd + 90, 9), streak = fb(P * float3(16, 60, 16) + w2 * 9 + sd + 14, 6);
      c *= 0.78f + 0.75f * vein; c = mix(c, c * float3(0.62f, 0.57f, 0.55f), smoothstep(0.5f, 0.66f, fb(P * 5.5f + w2 * 2.4f + sd + 66, 9)) * 0.75f); c *= 0.84f + 0.32f * streak;
      float pits = (bowls(P * 5.1f + sd, 2) + bowls(P * 11.3f + sd, 3)) * mix(0.35f, 1.0f, g.y); c *= clamp(1 + pits * 3.2f, 0.6f, 1.35f);
      float ca = atan2(P.z, P.x), cap = al + (fb(P * 9 + sd + 2, 6) - 0.5f) * 0.11f;
      float trough = smoothstep(0.6f, 0.95f, sin(ca * 2 + (1 - al) * 190 + n * 5)) * smoothstep(0.999f, 0.985f, al);
      c = mix(c, mix(float3(0.84f, 0.83f, 0.82f), float3(0.55f, 0.36f, 0.25f), trough * 0.55f), smoothstep(0.93f, 0.945f, cap));
    } else if (ty < 6) {
      float lat = asin(clamp(P.y, -1.0f, 1.0f)); float3 Q = around(P, float3(0, 1, 0), sin(lat * 5 + sd) * 0.6f);
      float3 C = onBall(-0.36f, sd * 2), v = P - C; float d = length(float3(v.x, v.y * 1.9f, v.z)) / 0.17f; if (d < 1.6f) { float k = smoothstep(1.6f, 0.0f, d); Q = around(Q, C, -5 * k * k); }
      float3 w = fb3(Q * float3(1.8f, 5, 1.8f) + sd, 5);
      float l = lat + w.x * 0.16f, b = rn(float3(l * 3.1f + 20, sd, 1)) * 0.6f + rn(float3(l * 9 + 40, sd, 2)) * 0.28f + rn(float3(l * 24 + 60, sd, 3)) * 0.12f;
      float hue = h1(sd + 2.2f);   // deep blue to pale sea-green
      float3 deep = mix(float3(0.045f, 0.13f, 0.42f), float3(0.12f, 0.33f, 0.43f), hue), pale = mix(float3(0.17f, 0.36f, 0.68f), float3(0.36f, 0.62f, 0.66f), hue);
      c = mix(deep, pale, smoothstep(0.25f, 0.75f, b));
      c *= 0.86f + 0.28f * fb(Q * float3(4, 42, 4) + w * 4 + sd + 8, 7);
      c = mix(c, pale * 1.12f, smoothstep(0.85f, 1.35f, abs(lat)) * 0.45f);
      c = mix(c, deep * 0.5f, smoothstep(1.0f, 0.45f, d) * mix(0.8f, 0.35f, hue));
    } else {
      float3 g = iceH(P, sd); float n = fb(P * 7 + sd + 3, 8), big = fb(P * 1.9f + fb3(P * 2 + sd, 4) + sd + 9, 7);
      c = mix(float3(0.56f, 0.6f, 0.64f), float3(0.82f, 0.82f, 0.79f), smoothstep(0.3f, 0.65f, n));
      c = mix(c, float3(0.66f, 0.54f, 0.4f), smoothstep(0.47f, 0.68f, big) * 0.6f);
      c = mix(c, float3(0.4f, 0.235f, 0.145f), g.z * 0.6f * (0.5f + n));
      c = mix(c, float3(0.36f, 0.195f, 0.115f), clamp(g.y, 0.0f, 1.0f) * 0.78f * (0.6f + 0.8f * fb(P * 5 + sd + 50, 4)));
      c *= 0.88f + 0.24f * fb(P * 40 + sd, 5);
    }
    return float4(sqrt(clamp(c, 0.0f, 1.0f)), extra);
  }
  float4 mapB(float2 uv) {
    float4 sl = slot(); float ty = sl.z, sd = h1(sl.x + 9.1f) * 37; if (!mine(ty)) { return mapB0(uv); }
    float3 P = ballAt(uv); float h = 0, water = 0; float2 cl = 0;
    if (ty < 0.5f) { float3 g = landOf(P, sd); water = smoothstep(0.0006f, -0.0006f, g.x); h = max(g.x, 0.0f) * 0.1f + g.y * 0.03f; cl = weather(P, sd);
    } else if (ty < 1.5f) { h = 0;
    } else if (ty < 2.5f) { h = rustH(P, sd).x; cl.y = smoothstep(0.54f, 0.8f, fb(P * float3(3, 6, 3) + fb3(P * 2 + sd, 4) * 2 + sd + 7, 8)) * 0.35f * smoothstep(0.1f, 0.5f, abs(P.y));
    } else if (ty < 6) {
      float lat = asin(clamp(P.y, -1.0f, 1.0f)); float3 Q = around(P, float3(0, 1, 0), sin(lat * 5 + sd) * 0.6f), w = fb3(Q * float3(2, 7, 2) + sd + 70, 5);
      float s = fb(Q * float3(4.5f, 46, 4.5f) + w * float3(5, 8, 5) + sd + 80, 8), where = smoothstep(0.5f, 0.66f, fb(Q * float3(1.7f, 7, 1.7f) + w + sd + 90, 5));
      float3 v = P - onBall(-0.47f, sd * 2 + 0.05f); float d = length(float3(v.x, v.y * 3.2f, v.z)) / 0.2f;   // bright companion below the dark spot
      cl.x = smoothstep(0.46f, 0.74f, s) * max(where, smoothstep(1.0f, 0.2f, d)) * 0.85f;
    } else { h = iceH(P, sd).x; }
    return float4(cl.x, 0.5f + h * 2, water, cl.y);
  }
  // Rings: a faint inner ring, a bright broad one, the great gap, then an outer ring with a thread-thin gap. x density, y warmth.
  float4 ringLine(float2 uv) {
    float4 rg = ringsOf(); float rd = 1.2f + uv.x * 1.2f, sd = h1(slot().x + 9.1f) * 37, t = (rd - rg.x) / (rg.y - rg.x);
    if (t < 0 || t > 1) { return 0; }
    float fine = rn(float3(rd * 22, 0.5f, sd)) * 0.36f + rn(float3(rd * 61, 1.5f, sd)) * 0.28f + rn(float3(rd * 150, 2.5f, sd)) * 0.2f + rn(float3(rd * 390, 3.5f, sd)) * 0.16f;
    fine = smoothstep(0.2f, 0.8f, fine);
    float body = t < 0.2f ? mix(0.06f, 0.3f, t * 5) * (0.5f + fine) : t < 0.63f ? mix(0.62f, 1.0f, fine) : t < 0.685f ? 0.05f + 0.1f * smoothstep(0.6f, 0.9f, fine) : mix(0.42f, 0.68f, fine);
    body *= smoothstep(0.0f, 0.02f, t) * smoothstep(1.0f, 0.992f, t) * (1 - 0.9f * smoothstep(0.006f, 0.003f, abs(t - 0.925f)));
    return float4(body, t < 0.2f ? 0.3f : 0.45f + 0.4f * fine - 0.35f * smoothstep(0.6f, 0.7f, t), 0, 1);
  }
  // Averaged over what one pixel covers, so thin ringlets don't shimmer.
  float2 ringAt(float rd, float fp) { float2 s = 0; for (int i = -2; i <= 2; i++) { s += ringProf.sample(clampS, float2((rd + fp * i * 0.25f - 1.2f) / 1.2f, 0.5f), level(0)).rg; } return s / 5; }

  float4 at(texture2d<float> t, float3 m, float lod) { float2 u = sph(m); return t.sample(wrapS, float2(u.x, 1 - u.y), level(lod)); }
  // Close up, the height map is read smoothly, or its own pixels would show in the light.
  float hAt(float3 m, float lod) {
    float2 u = sph(m); u.y = 1 - u.y; if (lod > 0.3f) { return (surfB.sample(wrapS, u, level(lod)).g - 0.5f) * 0.5f; }
    float2 sz = float2(surfB.get_width(), surfB.get_height()), q = u * sz - 0.5f, f = fract(q), b = q - f;
    float2 w0 = (1 - f) * (1 - f) * (1 - f) / 6, w1 = (4 - 6 * f * f + 3 * f * f * f) / 6, w3 = f * f * f / 6, w2 = 1 - w0 - w1 - w3, g0 = w0 + w1, g1 = w2 + w3;
    float2 p0 = (b + w1 / g0 - 0.5f) / sz, p1 = (b + w3 / g1 + 1.5f) / sz;
    float s = g0.y * (g0.x * surfB.sample(wrapS, p0, level(0)).g + g1.x * surfB.sample(wrapS, float2(p1.x, p0.y), level(0)).g)
            + g1.y * (g0.x * surfB.sample(wrapS, float2(p0.x, p1.y), level(0)).g + g1.x * surfB.sample(wrapS, p1, level(0)).g);
    return (s - 0.5f) * 0.5f;
  }
  // Detail finer than the maps, fading out before it would be smaller than a pixel.
  float grain3(float3 m, float px) { float v = 0, f = 260;
    for (int i = 0; i < 4; i++) { float k = smoothstep(0.55f, 0.2f, f * px); if (k <= 0) { break; } v += (rn(m * f + i * 5.3f) - 0.5f) * k * 260 / f; f *= 1.93f; m = rot3(m); } return v; }

  float3 worldTurn(float3 n, float ty, float key, float sd, bool near) {
    float sp = time * (ty > 0.5f && ty < 1.5f ? 0.02f : near ? 0.006f : 0.011f) + sd;
    if (ringed(ty, key)) {    // the globe leans with its rings
      float3 t = ringTilt(key); float c = cos(t.z), s = sin(t.z); float3 q = float3(n.x * c + n.y * s, -n.x * s + n.y * c, n.z);
      return spin(float3(q.x, q.y * t.y + q.z * t.x, q.z * t.y - q.y * t.x), sp, 0);
    }
    // Close passes look down on the middle latitudes rather than the pole.
    float a = near ? mix(0.75f, 1.15f, h1(key + 3.8f)) : (h1(key + 3.8f) - 0.5f) * 0.5f, c = cos(a), s = sin(a);
    float r = (h1(key + 5.2f) - 0.5f) * 0.8f, cr = cos(r), sr = sin(r); float3 q = float3(n.x * cr + n.y * sr, n.y * cr - n.x * sr, n.z);
    return spin(float3(q.x, q.y * c - q.z * s, q.y * s + q.z * c), sp, 0);
  }

  float4 world(float ty, float2 d, float rr, float3 L, float key, float sd, float aa) {
    bool rings = ringed(ty, key); float px = aa / 1.3f;
    if (rr > (rings ? 5.4f : 1.3f)) { return 0; }
    float r = sqrt(rr), z = sqrt(max(1 - rr, 0.0f)), cov = smoothstep(1 + px * 0.5f, 1 - px, r);
    bool earth = ty < 0.5f, gas = ty > 0.5f && ty < 1.5f, rust = ty > 1.5f && ty < 2.5f, blue = ty > 4.5f && ty < 5.5f, ice = ty > 9.5f, near = px < 0.0011f && 1 / (px * size.y * 2) > 0.6f;
    float3 n = r < 1 ? float3(d, z) : float3(d / r, 0); float ndl = dot(n, L);
    // Air: colour, thickness seen straight down, depth of the glow past the edge.
    float3 air = earth ? float3(0.2f, 0.43f, 1.0f) : blue ? mix(float3(0.22f, 0.48f, 1.0f), float3(0.42f, 0.82f, 0.95f), h1(sd + 2.2f)) : rust ? float3(0.86f, 0.56f, 0.38f) : float3(0.86f, 0.72f, 0.54f);
    float thick = earth ? 0.075f : blue ? 0.1f : rust ? 0.028f : gas ? 0.03f : 0, deep = earth ? 0.0105f : blue ? 0.012f : rust ? 0.008f : 0.006f;
    float3 low = earth ? float3(1.0f, 0.4f, 0.14f) : blue ? float3(0.55f, 0.6f, 0.9f) : rust ? float3(0.5f, 0.56f, 0.72f) : float3(0.9f, 0.5f, 0.28f);
    float3 airLit = mix(low * 0.75f, air, smoothstep(-0.04f, 0.24f, ndl)) * smoothstep(-0.16f, 0.3f, ndl);
    float3 col = 0;
    if (cov > 0) {
      float3 m = worldTurn(n, ty, key, sd, near), lm = worldTurn(L, ty, key, sd, near), lt = lm - m * ndl;    // lt: along the ground toward the sun
      float foot = px / max(pow(max(z, 0.001f), 0.8f), 0.07f), lod = max(log2(652 * foot), 0.0f), e = max(0.0017f, foot);
      float4 A = at(surfA, m, lod), B = at(surfB, m, lod); float3 alb = A.rgb * A.rgb; float land = 1 - B.b;
      float3 dusk = mix(float3(1.0f, 0.5f, 0.26f), float3(1), smoothstep(0.0f, 0.28f, ndl)); if (ice) { dusk = 1; }
      float lit = ndl, shade = 1;
      if (!gas && !blue) {
        float k = earth ? 1.5f * land : rust ? 1.45f : 1.0f, h0 = hAt(m, lod);
        float up = (hAt(normalize(m + lt * e), lod) - h0) / e;
        float g0 = 0;
        if (foot < 0.0021f) { float ge = max(foot, 0.0005f); g0 = grain3(m, foot); up += (grain3(m + lt * ge, foot) - g0) / ge * (earth ? 0.0004f : ice ? 0.0006f : 0.0004f); }
        lit = ndl - up * k * smoothstep(0.04f, 0.32f, z);   // ground seen edge-on would sparkle
        // Crater rims and mountains throw shadows when the sun is low.
        if (ndl < 0.45f && ndl > -0.06f && land > 0.02f) { float worst = 0, sl = max(ndl, 0.02f);
          for (int i = 1; i <= 6; i++) { float s = e * 1.6f * i * (1 + i * 0.35f); float3 q = m + lt * s; worst = max(worst, (hAt(normalize(q), max(lod, 0.31f)) - h0) * 1.6f * k - s * sl + s * s * 0.5f); }
          shade = 1 - smoothstep(0.0f, 0.0035f, worst) * 0.9f; }
        alb *= 1 + g0 * (earth ? 0.4f * land : 0.16f);
        lit = clamp(lit, 0.0f, 1.2f) * smoothstep(-0.07f, 0.06f, ndl);
      } else { lit = clamp(lit + 0.02f, 0.0f, 1.2f) * smoothstep(-0.1f, 0.1f, ndl); float g = fb(m * float3(70, 420, 70) + sd, 3) - 0.5f; alb *= 1 + g * 0.16f * smoothstep(0.004f, 0.0012f, foot); }
      col = alb * dusk * pow(lit, rust || ice ? 0.9f : 0.95f) * shade * 1.35f;
      if (earth || blue || rust) {
        float3 drift = float3(0, 1, 0); float turn = -time * 0.0022f; float3 cm = around(m, drift, turn), cl = around(lt, drift, turn);
        float4 c0 = at(surfB, cm, lod), cs = at(surfB, normalize(cm + cl * 0.011f), lod), c1 = at(surfB, normalize(cm + cl * 0.0045f), lod);
        float puff = 0; if (foot < 0.003f) { float3 q = cm * (blue ? float3(60, 300, 60) : float3(75)) + sd; q += (float3(rn(q * 0.5f), rn(q * 0.5f + 17), rn(q * 0.5f + 39)) - 0.5f) * 2.4f; puff = (fb(q, 5) - 0.5f) * smoothstep(0.003f, 0.001f, foot); }
        float lo = clamp(c0.r + puff * 0.75f * smoothstep(0.0f, 0.3f, c0.r) * (1.15f - c0.r), 0.0f, 1.0f), hi = clamp(c0.a * (1 + puff), 0.0f, 1.0f);
        col *= 1 - clamp(cs.r * 0.62f + cs.a * 0.15f, 0.0f, 0.7f) * smoothstep(0.0f, 0.2f, ndl) * (blue ? 0.5f : 1);
        if (earth) {
          float3 hv = normalize(L + float3(0, 0, 1)); float nh = max(dot(n, hv), 0.0f), chop = fb(m * 30 + sd, 4), fres = 0.04f + 0.96f * pow(1 - z, 5.0f);
          float gl = (pow(nh, mix(90.0f, 260.0f, chop)) * 0.85f + pow(nh, 22.0f) * 0.1f) * B.b * smoothstep(0.0f, 0.12f, ndl);
          col += dusk * float3(1, 0.93f, 0.8f) * gl * (1 + fres * 3) * (1 - cs.r * 0.8f) + air * fres * B.b * 0.1f * smoothstep(0.0f, 0.4f, ndl);
          float night = smoothstep(0.02f, -0.14f, ndl);
          if (night > 0) {
            float f = min(420.0f, 0.4f / foot), dots = smoothstep(0.62f, 0.9f, rn(m * f) * 0.6f + rn(m * f * 0.37f + 5) * 0.5f);
            col += float3(1.0f, 0.62f, 0.28f) * night * A.a * land * (0.05f + dots * 0.85f) * (1 - lo * 0.85f) * 0.55f;
            // Faint green curtains round the poles.
            float la = abs(m.y) + (fb(m * 2.6f + time * 0.004f, 3) - 0.5f) * 0.09f, cur = smoothstep(0.86f, 0.9f, la) * smoothstep(0.955f, 0.905f, la);
            col += mix(float3(0.12f, 0.75f, 0.36f), float3(0.4f, 0.2f, 0.6f), smoothstep(0.9f, 0.95f, la)) * cur * night * smoothstep(0.35f, 0.75f, fb(m * float3(13, 3, 13) + float3(time * 0.02f, 0, 0), 4)) * 0.16f;
          }
        }
        // Cloud tops: bright toward the sun, grey behind, thicker means whiter.
        float relief_ = clamp((c0.r - c1.r) * 2.2f, -0.5f, 0.35f) * smoothstep(1.0f, 0.3f, ndl), top = pow(clamp(ndl + 0.05f, 0.0f, 1.0f), 0.8f);
        float3 white = (blue ? mix(float3(0.75f, 0.85f, 0.95f), air, 0.2f) : rust ? float3(0.85f, 0.78f, 0.72f) : float3(0.93f, 0.95f, 0.98f)) * dusk * top * (0.9f + relief_ + puff * 0.6f);
        col = mix(col, white * 1.12f, hi * (earth ? 0.5f : 0.8f)); col = mix(col, white * mix(0.82f, 1.2f, lo * lo), smoothstep(0.0f, 0.75f, lo) * 0.96f);
      }
      if (gas || blue) { col *= pow(max(z, 0.001f), gas ? 0.3f : 0.22f); }
      if (rings) {      // the rings' shadow falls on the globe, and they light its night side a little
        float3 t3 = ringTilt(key); float cr = cos(t3.z), sr = sin(t3.z);
        float3 Q = float3(d.x * cr + d.y * sr, -d.x * sr + d.y * cr, z), Lr = float3(L.x * cr + L.y * sr, -L.x * sr + L.y * cr, L.z), N = float3(0, t3.y, t3.x);
        float den = dot(Lr, N), t = -dot(Q, N) / (abs(den) > 0.001f ? den : 0.001f);
        if (t > 0) { float k = gas ? 0.9f : 0.35f; col *= 1 - ringAt(length(Q + Lr * t), px * 3 + 0.004f).x * k * 0.85f; }
        col += alb * 0.012f * smoothstep(0.1f, -0.3f, ndl) * z;
      }
      // Looking through more air toward the edge.
      float tau = thick / (z + 0.085f); col = col * exp(-tau * (1.15f - air * 0.6f)) + airLit * (1 - exp(-tau * 1.3f)) * (earth || blue ? 0.82f : 0.6f);
    }
    float3 rgb = col * cov; float a = cov;
    if (thick > 0 && r > 1 - px * 2) {
      float hgt = max(r - 1, 0.0f), s = smoothstep(1.13f, 1.06f, r), k = thick / (thick + 0.02f);
      float3 glow = airLit * (exp(-hgt / deep) * 0.62f + exp(-hgt / (deep * 3.2f)) * 0.1f) * k * s * (earth || blue ? 1.0f : 0.5f); glow *= mix(float3(1), air, smoothstep(0.0f, deep * 3, hgt));
      rgb += glow * (1 - cov); a += (1 - cov) * clamp(max(glow.x, max(glow.y, glow.z)) * 0.55f, 0.0f, 0.9f);
    }
    if (rings) {
      float3 t3 = ringTilt(key); float tl = t3.x, ct = t3.y, cr = cos(t3.z), sr = sin(t3.z);
      float rx = d.x * cr + d.y * sr, ry = (-d.x * sr + d.y * cr) / tl, rd = length(float2(rx, ry));
      if (rd > 1.2f && rd < 2.4f) {
        float fp = px * length(float2(rx, ry / tl)) / rd; float2 R = ringAt(rd, fp); float dens = R.x * (gas ? 0.97f : 0.4f);
        float front = ry < 0 ? 1 : 0, ra = clamp(dens, 0.0f, 1.0f) * (1 - (1 - front) * cov);
        float3 Lr = float3(L.x * cr + L.y * sr, -L.x * sr + L.y * cr, L.z), P3 = float3(rx, ry * tl, -ry * ct); float t = -dot(P3, Lr);
        float sh = 1 - (t > 0 ? smoothstep(1.02f, 0.985f, length(P3 + Lr * t)) * 0.97f : 0);
        float up = 0.42f + 0.95f * abs(dot(Lr, float3(0, ct, tl)));
        float3 tint = gas ? mix(float3(0.5f, 0.46f, 0.43f), float3(0.9f, 0.78f, 0.62f), R.y) : mix(float3(0.36f, 0.38f, 0.42f), float3(0.5f, 0.5f, 0.52f), R.y);
        rgb = tint * up * (0.45f + 0.7f * R.x) * sh * ra + rgb * (1 - ra); a = ra + a * (1 - ra);
      }
    }
    return float4(rgb, a);
  }

  // Moons: grey and cratered, sulphur yellow, pale ice, or dark rust, each with its own ground.
  float moonH(float3 m, float sd, float px) {
    float h = (fb(m * 2 + sd, 5) - 0.5f) * 0.1f + bowls(m * 1.9f + sd, 1) / 1.9f * 0.32f + bowls(m * 4.3f + sd, 2) / 4.3f * 0.6f;
    if (px < 0.03f) { h += bowls(m * 9.1f + sd, 3) / 9.1f * 0.7f; } if (px < 0.014f) { h += bowls(m * 19 + sd, 4) / 19 * 0.75f; } if (px < 0.006f) { h += bowls(m * 41 + sd, 5) / 41 * 0.8f; } return h;
  }
  float4 moon(float2 d, float3 L, float sd, float aa) {
    float rr = dot(d, d), px = aa / 1.3f; if (rr > 1.1f) { return 0; }
    float r = sqrt(rr), z = sqrt(max(1 - rr, 0.0f)), cov = smoothstep(1 + px * 0.5f, 1 - px, r); if (cov <= 0) { return 0; }
    float3 n = float3(d, z); float ndl = dot(n, L); if (ndl < -0.1f) { return float4(0, 0, 0, cov); }
    float sk = fract(sd * 0.137f) * 40, kind = h1(sd + 3.3f); float3 m = spin(n, sk + time * 0.004f, 0.3f), lm = spin(L, sk + time * 0.004f, 0.3f), lt = lm - m * ndl;
    bool sulphur = kind > 0.62f && kind < 0.78f, icy = kind >= 0.78f, dark = kind < 0.14f;
    float e = max(px * 0.8f, 0.0035f), h0 = moonH(m, sk, px), up = (moonH(m + lt * e, sk, px) - h0) / e * (sulphur ? 0.22f : icy ? 0.5f : 0.85f);
    float maria = smoothstep(0.47f, 0.6f, fb(m * 1.3f + fb3(m * 2 + sk, 3) * 0.8f + sk + 8, 6)), t = fb(m * 7 + sk + 3, 6);
    float3 alb = mix(float3(0.34f, 0.33f, 0.31f), float3(0.125f, 0.122f, 0.125f), maria * 0.85f) * (0.65f + 0.7f * t);
    if (sulphur) { alb = mix(float3(0.62f, 0.52f, 0.24f), float3(0.56f, 0.3f, 0.12f), smoothstep(0.42f, 0.62f, t)); alb = mix(alb, float3(0.72f, 0.7f, 0.6f), maria * 0.6f); alb = mix(alb, float3(0.06f, 0.045f, 0.035f), smoothstep(0.68f, 0.76f, fb(m * 6 + sk + 30, 3))); }
    if (icy) { alb = mix(float3(0.6f, 0.63f, 0.66f), float3(0.42f, 0.36f, 0.3f), maria * 0.6f) * (0.75f + 0.5f * t); }
    if (dark) { alb *= float3(0.95f, 0.66f, 0.5f); }
    // Young craters splash bright rays.
    for (int i = 0; i < 4 && !sulphur; i++) { float3 C = onBall((h1(sk + i * 2.7f) - 0.5f) * 2, h1(sk + i * 4.9f) * TAU), v = m - C; float q = length(v); if (q > 0.8f) { continue; }
      float3 X = normalize(cross(C, float3(0.3f, 0.9f, 0.2f))), Y = cross(C, X); float a = atan2(dot(v, Y), dot(v, X)), ray = pow(0.5f + 0.5f * sin(a * 7 + i * 3 + sin(a * 3 + i) * 2), 3.0f);
      alb += alb * (smoothstep(0.07f, 0.03f, q) * 0.6f + ray * smoothstep(0.7f, 0.05f, q) * 0.4f * (0.4f + t)); }
    float lit = clamp(ndl - up, 0.0f, 1.15f) * smoothstep(-0.05f, 0.07f, ndl);
    return float4(alb * pow(lit, 0.85f) * 1.5f * cov, cov);
  }
