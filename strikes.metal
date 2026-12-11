
  // ---- Meteor strikes on worlds that pass close by. Each is fixed to the ground it hits and turns with it. ----
  float2 plan;   // x: when the first one lands, in seconds into the visit; below 0, none. y: how many may leave a scar.
  // Where on the screen this world should be when struck, and how many may leave a scar (0: none on this world).
  float2 strikeWish(float ty, float key, float R) {
    if (!mine(ty) || R < 0.13f) { return 0; }                        // only worlds near enough to see it happen
    if (h1(key + 14.2f) > (R > 0.6f ? 0.75f : 0.65f)) { return 0; }  // and not every one of those
    float q = h1(key + 16.7f); return float2(mix(0.2f, 0.4f, h1(key + 15.1f)), q < 0.45f ? 1 : q < 0.8f ? 2 : 3);
  }
  float4 ev[8]; float2 go;   // each strike: where it is on the disc, its size, its age. Worked out once a frame, not once a pixel.
  void strikesNow(float ty, float key, float sd, float R) {
    bool near = R > 0.6f, gas = ty > 0.5f && ty < 1.5f, ice = ty > 9.5f; float rate = gas ? 0.02f : near ? 0.006f : 0.011f;
    for (int i = 0; i < 8; i++) { ev[i] = float4(0, 0, 0, -99); }
    if (plan.x <= 0 || slotT < plan.x - 13) { return; }
    float3x3 M = float3x3(worldTurn(float3(1, 0, 0), ty, key, sd, near), worldTurn(float3(0, 1, 0), ty, key, sd, near), worldTurn(float3(0, 0, 1), ty, key, sd, near));
    float side = h1(key + 17.3f) < 0.5f ? -1 : 1;
    go = normalize(float2(side, near ? -0.22f - 0.3f * h1(key + 18.1f) : h1(key + 18.1f) * 1.2f - 0.9f));   // the way they all fall
    float2 home = near ? float2(-side * 0.04f + (h1(key + 19.9f) - 0.5f) * 0.24f, mix(0.76f, 0.85f, h1(key + 20.3f)))
                       : float2((h1(key + 19.9f) - 0.5f) * 0.6f, ringed(ty, key) ? mix(0.3f, 0.55f, h1(key + 20.3f)) : (h1(key + 20.3f) - 0.5f) * 0.7f);
    for (int i = 0; i < 8; i++) {
      bool lands = i < 3; if (lands && i >= int(plan.y)) { continue; } if (!lands && ice) { break; }
      float a1 = h1(key + i * 3.7f + 21.1f), a2 = h1(key + i * 5.3f + 22.7f), a3 = h1(key + i * 7.9f + 23.9f);
      float T = plan.x + (i == 0 ? 0 : lands ? i * 5.5f + a1 * 4 : -9 + a1 * 34), age = slotT - T;
      float S = (near ? mix(0.02f, 0.032f, a3) : mix(0.042f, 0.062f, a3)) * (i == 0 ? 1.0f : lands ? 0.6f : 0.16f), fall = lands ? 2.4f : 0.9f;
      if (age < -fall || (!lands && age > 2.5f)) { continue; }
      float2 at_ = home + (i == 0 ? float2(0) : lands ? float2(a1 - 0.5f, (a2 - 0.5f) * 0.5f) * (near ? 0.3f : 0.5f) : float2(a2 - 0.5f, (a3 - 0.5f) * 0.35f) * (near ? 0.9f : 0.9f));
      float l2 = dot(at_, at_); if (l2 > 0.86f) { at_ *= sqrt(0.86f / l2); l2 = 0.86f; }
      float3 seen = spin(M * float3(at_, sqrt(1 - l2)), -rate * age, 0) * M; if (seen.z < 0.02f) { continue; }
      ev[i] = float4(seen.xy, S, age);
    }
  }
  static float3 heat(float t) { t = max(t, 0.0f); return float3(3.4f * t, 2.3f * pow(t, 2.1f), 1.7f * pow(t, 4.2f)); }
  // M takes a direction as seen to the same spot on the ground. glow: light to add over the air.
  // One strike, as a layer: rgb is what it lays over the ground, w how much of the ground still shows through.
  float4 strike(int i, float4 ev_, float2 go, thread float3& glow, float2 d, float3 m, float3 lt, float ndl, float3 dusk, float foot, float px, float ty, float key, float sd, bool near) {
    bool earth = ty < 0.5f, gas = ty > 0.5f && ty < 1.5f, rust = ty > 1.5f && ty < 2.5f, blue = ty > 4.5f && ty < 5.5f, ice = ty > 9.5f, fluid = gas || blue;
    float day = pow(clamp(ndl + 0.06f, 0.0f, 1.0f), 0.8f), run = near ? 0.13f : 0.17f; float4 col = float4(0, 0, 0, 1);
    {
      float S = ev_.z, age = ev_.w;
      bool lands = i < 3; float fall = lands ? 2.4f : 0.9f; float2 e2 = d - ev_.xy; float ee = dot(e2, e2), far = max(S * (age > 0 && age < 5 ? 20.0f : age > 0 ? (fluid && lands ? 14.0f : 12.5f) : 4.0f), age < 14 ? run * fall * 1.05f + S : 0.0f); if (ee > far * far) { return col; }
      float e = sqrt(ee);
      // ---- Coming in: a burning head and its wake. Airless worlds see only a sunlit speck. ----
      if (age < 14 && dot(e2, go) < S * 4) {
        float w = max(S * 0.13f, px * 1.1f), back = run * max(-age, 0.0f), len = run * (lands ? 1.35f : 0.75f), born = smoothstep(-fall, -fall * 0.55f, age);
        float al = -dot(e2, go) - back, ac = dot(e2, float2(-go.y, go.x));
        if (!ice) {
          float f = clamp(al / len, 0.0f, 1.0f), ww = w * mix(1.0f, 0.35f, f) * (1 + smoothstep(0.0f, 0.1f, f) * 0.35f);
          float tail = al > -w ? exp(-f * 3.6f) * (1 - f) * exp(-ac * ac / (ww * ww)) : 0, gone = age < 0 ? 1 : exp(-age * (lands ? 1.8f : 2.6f));
          float ball = age < 0 ? exp(-(al * al + ac * ac) / (w * w * 3.2f)) + 0.12f * exp(-sqrt(al * al + ac * ac) / (w * 5)) : 0;
          glow += born * gone * (heat(0.92f - 0.6f * f) * tail * (lands ? 1.1f : 0.6f) + float3(2.6f, 2.3f, 1.9f) * ball * (lands ? 1.2f : 0.5f));
          if (lands && age < 16 && al > 0 && al < run * fall && abs(ac) < w * (3 + max(age, 0.0f) * 1.4f)) {    // the smoke it leaves hanging
            float g = clamp(al / (run * fall), 0.0f, 1.0f), t = max(age, 0.0f), wob = (rn(float3(al * 60, i, t * 0.12f)) - 0.5f) * w * (1 + t * 0.9f), sw = w * (0.8f + t * 0.32f);
            float smoke = al > 0 ? exp(-(ac + wob) * (ac + wob) / (sw * sw)) * (1 - g) * born * exp(-t / 5) * 0.5f * (0.5f + rn(float3(al * 130, i + 5, t * 0.2f))) : 0;
            col = mix(col, float4((fluid ? float3(0.2f, 0.17f, 0.15f) : float3(0.62f, 0.58f, 0.54f)) * dusk * day, 0), clamp(smoke, 0.0f, 0.75f));
          }
        } else if (age < 0) { glow += float3(1.5f, 1.4f, 1.25f) * born * exp(-(al * al + ac * ac) / (w * w * 0.9f)); }
      }
      if (age < 0 || !lands) { return col; }
      // ---- The flash: up softly, then away. It lights the country round it. ----
      float fl = smoothstep(0.0f, 0.3f, age) * exp(-age * 0.95f);
      if (fl > 0.002f && e < S * 20) { glow += fl * (float3(3.4f, 3.1f, 2.7f) * exp(-e * e / (S * S * 1.7f)) + float3(1.0f, 0.72f, 0.45f) * 0.42f * exp(-e / (S * 3.4f)) * smoothstep(S * 20, S * 9, e)); }
      // ---- On the ground. ----
      float3x3 M = float3x3(worldTurn(float3(1, 0, 0), ty, key, sd, near), worldTurn(float3(0, 1, 0), ty, key, sd, near), worldTurn(float3(0, 0, 1), ty, key, sd, near));
      float3 C = M * float3(ev_.xy, sqrt(max(1 - dot(ev_.xy, ev_.xy), 0.0f))), v = m - C; float q = length(v); if (q > S * (fluid ? 14.0f : age < 9 ? 12.5f : 10.0f)) { return col; }
      float3 X = normalize(cross(C, float3(0.3f, 0.9f, 0.2f))), Y = cross(C, X), G = M * float3(go, 0); float2 p = float2(dot(v, X), dot(v, Y)), down = normalize(float2(dot(G, X), dot(G, Y)));
      float2 u = p / max(q, 1e-5f); float fwd = dot(u, down), seed = h1(key + i * 5.3f + 22.7f) * 50 + i * 9, r = q / S * (1 - 0.24f * fwd) * (0.86f + 0.2f * rn(float3(u * 2.2f, seed + 7)) + 0.12f * rn(float3(u * 6.5f, seed + 8)));
      float sea = earth ? smoothstep(0.35f, 0.65f, at(surfB, C, 3).b) : 0;
      // A pressure wave racing out through the air.
      if (!ice) { float rs = S * (1.2f + age * 1.15f), wd = S * (0.16f + age * 0.035f), k = (q - rs) / wd; col *= 1 + (exp(-k * k) * 0.42f - exp(-(k + 1.7f) * (k + 1.7f)) * 0.2f) * exp(-age / 4.5f) * smoothstep(0.2f, 0.8f, age) * (fluid ? 0.45f : 1.0f); }
      // Thrown ground: rays and a blanket, settling outward from the crater.
      float grow = 1 - exp(-age / 5.5f), spoke = rn(float3(u * 3.6f, seed)) * 0.55f + rn(float3(u * 9.5f, seed + 3)) * 0.45f, reach_ = 1.4f + grow * (2.2f + 6.5f * spoke * spoke);
      if (!fluid && r < reach_ * 1.3f) {
        float n1 = fb(m / S * 1.6f + seed, 4), blanket = smoothstep(reach_, reach_ * 0.35f, r * (0.8f + 0.4f * n1)) * (1 - sea) * smoothstep(0.1f, 1.5f, age);
        float3 dirt = (ice ? float3(0.86f, 0.9f, 0.95f) : rust ? float3(0.075f, 0.036f, 0.026f) : float3(0.06f, 0.048f, 0.04f)) * dusk * day * 1.2f;
        col = mix(col, float4(dirt, 0), clamp(blanket * (ice ? 0.7f : 0.95f) * (0.6f + 0.8f * n1), 0.0f, 0.92f));
        // The crater: a raised rim catching the sun, a dark floor.
        float2 sun2 = float2(dot(lt, X), dot(lt, Y)); float rim = smoothstep(0.3f, 1.2f, age) * (1 - sea), bowl = r < 1.5f ? dot(u, sun2) * (smoothstep(0.25f, 0.75f, r) * smoothstep(1.0f, 0.85f, r) * -1.5f + smoothstep(0.92f, 1.06f, r) * smoothstep(1.5f, 1.1f, r) * 1.0f) : 0;
        col *= clamp(1 + bowl * rim, 0.15f, 2.2f); col *= 1 - 0.5f * smoothstep(0.95f, 0.6f, r) * rim * (ice ? 0.6f : 1.0f);
      }
      // The cloud it raises: dust, steam or ice spray.
      float dens = 0, thin = ice ? exp(-age / 9) : fluid ? exp(-age / 120) : exp(-age / 38);
      if (!fluid) {
      float R1 = S * (1.1f + (fluid ? 4.0f : ice ? 2.4f : 3.4f) * (1 - exp(-age / (fluid ? 8.0f : 6.5f))));
      float rq = q / R1 * (1 - 0.2f * fwd);
      if (rq < 1.65f && thin > 0.01f) {
      float3 b = float3(p / R1 * 2.6f, age * 0.06f) + seed; b.xy += (float2(rn(b * 1.3f), rn(b * 1.3f + 9)) - 0.5f) * 0.9f; if (fluid) { b.xy *= 0.8f; }
      float lump = fb(b, 5); dens = smoothstep(1.06f, fluid ? 0.3f : 0.62f, rq + (0.5f - lump) * (fluid ? 1.2f : 1.5f)) * smoothstep(0.1f, 1.4f, age) * thin;
      if (!fluid) { dens *= mix(1.0f, smoothstep(0.1f, 0.55f, rq), smoothstep(6.0f, 20.0f, age) * 0.8f); }  // clears from the middle, showing the crater
      if (dens > 0.004f) {
        float2 s2 = float2(dot(lt, X), dot(lt, Y)); float toward = fb(b + float3(s2 * 0.2f, 0), 3);
        float3 c = earth ? mix(float3(0.5f, 0.43f, 0.35f), float3(0.9f, 0.92f, 0.95f), sea) : rust ? float3(0.74f, 0.5f, 0.34f) : ice ? float3(0.9f, 0.94f, 1.0f) : gas ? float3(0.1f, 0.066f, 0.048f) : float3(0.035f, 0.055f, 0.1f);
        col = mix(col, float4(c * dusk * day * 1.25f * clamp(0.85f + (lump - toward) * (fluid ? 1.5f : 4.5f) + (lump - 0.5f) * 0.7f, 0.25f, 1.7f), 0), clamp(dens * (fluid ? 0.86f : ice ? 0.6f : 0.9f), 0.0f, 0.94f));
      }
      }
      }
      else {
        // On a giant: a brown or deep-blue haze high in the air, a soft core and a thinner crescent thrown downrange,
        // drawn out along the bands as the jets at different latitudes carry it apart. Never ink-black, never a hard edge.
        float3 Xe = normalize(cross(float3(0, 1, 0), C) + float3(1e-4f, 0, 0)), Yn = cross(C, Xe);
        float2 w = float2(dot(v, Xe), dot(v, Yn)) / S, dn = normalize(float2(dot(G, Xe), dot(G, Yn)) + 1e-5f);
        float lat = asin(clamp(m.y, -1.0f, 1.0f)), lat0 = asin(clamp(C.y, -1.0f, 1.0f));
        float jet = sin(lat * 15 + sd) * 0.55f + sin(lat * 33 + sd * 2) * 0.25f, jet0 = sin(lat0 * 15 + sd) * 0.55f + sin(lat0 * 33 + sd * 2) * 0.25f;
        w.x = (w.x + (jet - jet0) * age * (gas ? 0.5f : 0.35f)) / (1 + age * 0.01f); w.y /= 1 + age * 0.006f;
        float t = 1 - exp(-age / 7.0f), r0 = 1.0f + 2.1f * t, wl = length(w), rc = 2.4f + 3.6f * t;
        if (wl < rc * 1.15f + 1.6f + 2.0f * t && thin > 0.01f) {
        float haze = fb(float3(w * 0.55f, age * 0.02f) + seed, 3), fine = fb(float3(w * 1.6f, age * 0.03f) + seed + 4, 2);
        float core = exp(-pow(wl / (r0 * (0.8f + 0.45f * haze)), 2.2f));
        float cres = exp(-pow((wl - rc * (0.85f + 0.3f * haze)) / (0.7f + 0.9f * t), 2)) * pow(smoothstep(-0.7f, 0.95f, dot(w / max(wl, 1e-4f), dn) + (haze - 0.5f) * 0.9f), 1.6f);
        dens = (core * 0.85f + cres * 0.5f * t) * (0.7f + 0.6f * fine) * smoothstep(0.2f, 2.5f, age) * thin;
        if (dens > 0.004f) {
          float3 c = gas ? float3(0.24f, 0.155f, 0.1f) : float3(0.1f, 0.17f, 0.33f);
          col = mix(col, float4(c * dusk * day * 1.25f * (0.9f + 0.25f * (fine - 0.5f)), 0), clamp(dens, 0.0f, 0.62f));
        }
        }
      }
      // Melt: white-hot, then orange, then sullen red under a breaking crust.
      float cool = exp(-age / (fluid ? 3.2f : ice ? 4.5f : mix(15.0f, 4.0f, sea)));
      if (r < 1.7f) {
      float crust = fb(m / S * 3.1f + seed + 20, 5), seam = 1 - smoothstep(0.0f, 0.14f, abs(crust - 0.5f));
      float hot = smoothstep(1.05f, 0.2f, r + (crust - 0.5f) * 0.7f), temp = cool * (0.5f + 0.42f * mix(1.0f, seam, smoothstep(2.0f, 12.0f, age))) * hot;
      glow += heat(temp) * 0.85f * smoothstep(0.0f, 0.4f, age) * (1 - dens * 0.45f);
      }
      glow += float3(1.0f, 0.34f, 0.1f) * 0.22f * exp(-r * 0.75f) * cool;                // its light on the dust
      // Embers flung out along the rays.
      if (age < 8 && !fluid) {
        float fr = 1 + (1 - exp(-age / 2.1f)) * 6 * (0.3f + spoke), k = (r - fr) / (0.6f + age * 0.35f), bits = rn(float3(u * 85, seed + r * 2.6f)) * 0.6f + rn(m / S * 9 + seed) * 0.4f;
        glow += heat(0.5f * exp(-age / 2.4f)) * exp(-k * k) * smoothstep(0.64f, 0.82f, bits) * smoothstep(0.3f, 1.1f, age) * (ice ? 0.2f : 0.55f);
      }
    }
    return col;
  }
  // The patch of sky each strike needs.
  Corner strikeQuad(uint v, uint i, thread float4& e, thread float3& at_) {
    float asp = size.x / max(size.y, 1.0f); float4 p = place(asp); e = 0; at_ = p.xyz;
    if (plan.x <= 0 || p.w < -0.5f) { return corner_(float4(0), 0, true); }
    strikesNow(slot().z, slotK, h1(slotK + 9.1f) * 37, p.z); e = ev[i]; if (e.z <= 0) { return corner_(float4(0), 0, true); }
    float run = p.z > 0.6f ? 0.13f : 0.17f, fall = i < 3 ? 2.4f : 0.9f, S = e.z, age = e.w;
    float tq = slot().z; bool flq = (tq > 0.5f && tq < 1.5f) || (tq > 4.5f && tq < 5.5f);
    float spread = age < 0 ? S * 4 : S * (age < 5 ? 20 : i < 3 ? (flq ? 14.0f : 12.5f) : 4), way = age < (i < 3 ? 14 : 3) ? run * fall * 1.05f + S : 0;
    float2 lo = min(float2(-spread), -go * way - S * 2), hi = max(float2(spread), -go * way + S * 2), c = e.xy + mix(lo, hi, CORNER_at(v));
    c = clamp(c, -1.01f, 1.01f); return corner_(float4((p.x + c.x * p.z) * 2 / asp, (p.y + c.y * p.z) * 2, 0, 1), i, false);
  }
  struct Layer2 { float4 add [[color(0), index(0)]]; float4 keep [[color(0), index(1)]]; };
  Layer2 paintStrike(float2 sp, int i, float4 e, float2 go_, float3 P) {
    Layer2 o; o.add = 0; o.keep = 1; float hgt = max(size.y, 1.0f); float2 d = ((sp - size * 0.5f) / hgt - P.xy) / P.z; float rr = dot(d, d); if (rr > 1) { return o; }
    float ty = slot().z, key = slotK, sd = h1(slotK + 9.1f) * 37, z = sqrt(1 - rr), px = 1 / (P.z * hgt * 2); bool near = P.z > 0.6f, gas = ty > 0.5f && ty < 1.5f, blue = ty > 4.5f && ty < 5.5f;
    float3 L = sunOf(key), n = float3(d, z); float ndl = dot(n, L); float3 m = worldTurn(n, ty, key, sd, near), lt = worldTurn(L, ty, key, sd, near) - m * ndl;
    float3 dusk = ty > 9.5f ? float3(1) : mix(float3(1.0f, 0.5f, 0.26f), float3(1), smoothstep(0.0f, 0.28f, ndl)), glow = 0;
    float4 c = strike(i, e, go_, glow, d, m, lt, ndl, dusk, 0, px, ty, key, sd, near);
    if (gas || blue) { c.rgb *= pow(max(z, 0.001f), gas ? 0.3f : 0.22f); }
    c.rgb += max(c.w - 1, 0.0f) * 0.3f * pow(clamp(ndl + 0.05f, 0.0f, 1.0f), 0.8f) * dusk * (blue ? float3(0.3f, 0.55f, 1.0f) : float3(1, 0.9f, 0.8f));   // where the ground is brightened
    float edge = smoothstep(1.0f, 1 - px * 2, sqrt(rr)) * (ty < 9.5f ? 0.25f + 0.75f * smoothstep(0.0f, 0.35f, z) : 1);      // seen through more air near the rim
    if (ringed(ty, key)) { float3 t = ringTilt(key); edge *= smoothstep(-0.3f, -0.05f, -d.x * sin(t.z) + d.y * cos(t.z)); }
    float3 E = exp((c.rgb + glow) * edge * -1.15f); o.add = float4(1 - E, 0); o.keep = float4(E * mix(1.0f, min(c.w, 1.0f), edge), 1); return o;
  }
