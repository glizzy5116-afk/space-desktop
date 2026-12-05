};

#define TEX texture2d<float> surfA [[texture(0)]], texture2d<float> surfB [[texture(1)]], texture2d<float> ringProf [[texture(2)]], texture2d<float> rimProf [[texture(3)]], texture2d<float> nebula [[texture(4)]], texture2d<float> sky [[texture(5)]], texture2d<float> sky2 [[texture(16)]]
#define SPACE Space s{u.size, u.time, u.slotK, u.slotT, u.strip, u.starFrac, u.starInt, u.milkyShift, surfA, surfB, ringProf, rimProf, nebula, sky, sky2, u.skyGo}
struct VOut { float4 pos [[position]]; float b [[flat]]; };
static Pixel px(float4 pos, constant Uniforms& u) { float2 uv = float2(pos.x / u.res.x, 1 - pos.y / u.res.y); return Pixel{uv, uv * u.size}; }
static float4 ok(float4 c) { return select(c, float4(0), isnan(c) || isinf(c)); }
// A trace of noise hides the 8-bit steps in the dark gradients.
static float3 dither(float2 p, float seed) {
  float3 n = fract(sin(float3(dot(p, float2(12.9898, 78.233)), dot(p, float2(39.346, 11.135)), dot(p, float2(73.156, 52.235))) + seed) * 43758.5453);
  return (n - 0.5) / 255.0;
}
vertex VOut vs_full(uint v [[vertex_id]]) { VOut o; o.pos = float4(v == 1 ? 3 : -1, v == 2 ? 3 : -1, 0, 1); o.b = 0; return o; }
static VOut place(Corner c) { VOut o; o.pos = c.hide ? float4(2, 2, 2, 1) : c.at; o.b = c.b; return o; }
vertex VOut vs_strip(uint v [[vertex_id]], constant Uniforms& u [[buffer(0)]]) {
  float2 c = CORNER_at(v); VOut o; o.pos = float4(c.x * 2 - 1, -1 + 2 * (u.strip + c.y) / BANDS, 0, 1); o.b = 0; return o; }
vertex VOut vs_visit(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return place(s.quad(v, i)); }
vertex VOut vs_craft(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return place(s.craftQuad(v, i)); }
fragment float4 fs_mapA(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return ok(s.mapA(px(in.pos, u).uv)); }
fragment float4 fs_mapB(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return ok(s.mapB(px(in.pos, u).uv)); }
fragment float4 fs_ring(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return ok(s.pass_ringProf(px(in.pos, u))); }
fragment float4 fs_rim(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return ok(s.pass_rimProf(px(in.pos, u))); }
// One view of the gas takes several frames to work out: a scatter of small tiles each time. strip: which tiles.
vertex VOut vs_tile(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], constant float2& part [[buffer(1)]]) {
  uint x = i % 40, y = i / 40, g = (i * 377) % 1000; float2 c = (float2(x, y) + CORNER_at(v)) / float2(40, 25);
  VOut o; o.b = 0; o.pos = float(g) >= part.x && float(g) < part.y ? float4(c * 2 - 1, 0, 1) : float4(2, 2, 2, 1); return o; }
struct Gas { float4 c [[color(0)]]; float z [[color(1)]]; };
fragment Gas fs_gas(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX, texture3d<float> vol [[texture(15)]]) { SPACE; s.vol = vol; Gas o;
  o.c = clamp(ok(s.gas(px(in.pos, u), fract(Space::igNoise(in.pos.xy) + u.seed))), 0, float4(6, 6, 6, 1)); o.z = s.zw > 1e-4f ? s.zs / s.zw : Space::EYE; if (isnan(o.z) || isinf(o.z)) { o.z = Space::EYE; } return o; }
fragment float4 fs_nebula(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], constant float4& go [[buffer(1)]], constant float& f [[buffer(2)]],
    texture2d<float> c0 [[texture(0)]], texture2d<float> z0 [[texture(1)]], texture2d<float> c1 [[texture(2)]], texture2d<float> z1 [[texture(3)]]) {
  float2 uv = in.pos.xy / u.res, k = float2(u.size.y / u.size.x, -1);
  return mix(Space::slide(c0, z0, uv, go.xy, k), Space::slide(c1, z1, uv, go.zw, k), f); }
kernel void gas_block(texture3d<float, access::write> o [[texture(0)]], uint3 i [[thread_position_in_grid]]) { o.write(Space::block((float3(i) + 0.5f) / float(o.get_width())), i); }
fragment float4 fs_sky(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; Pixel p = px(in.pos, u); p.point.x += (p.uv.x * 2 - 1) * u.skyGo.w; p.uv.x = p.point.x / u.size.x; return clamp(ok(s.pass_sky(p)), 0, 1); }
fragment float4 fs_view(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return float4(ok(s.pass_view(px(in.pos, u))).rgb + dither(in.pos.xy, u.seed), 1); }
fragment float4 fs_visit(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return ok(s.paintVisitor(px(in.pos, u).point, in.b)); }
// Each frame, once: where every craft is and how it's turned, the main one's solids, and what each tile can show.
kernel void craft_plan(uint i [[thread_position_in_grid]], device Space::Craft* o [[buffer(1)]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; auto C = s.craftOf(i); C.pw = 1 / (C.R * u.res.y); o[i] = C; }
kernel void craft_kit(uint i [[thread_position_in_grid]], const device Space::Craft* c [[buffer(1)]], device Space::Solid* o [[buffer(2)]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; if (int(i) < c[2].n) { o[i] = s.solid(c[2], i); } }
kernel void craft_tiles(uint i [[thread_position_in_grid]], const device Space::Craft* c [[buffer(1)]], const device Space::Solid* k [[buffer(2)]], device uint4* o [[buffer(3)]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; s.kit = k; o[i] = c[2].on ? s.craftTile(i, c[2]) : uint4(0); }
fragment float4 fs_craft(VOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], const device Space::Craft* c [[buffer(1)]], TEX) { SPACE;
  return ok(s.paintCraft2(px(in.pos, u).point, u.size / u.res * 0.25, c[int(in.b)])); }
struct ROut { float4 pos [[position]]; float b [[flat]]; float3 geo [[flat]]; float3 m0 [[flat]]; float3 m1 [[flat]]; float3 m2 [[flat]]; float3 L [[flat]]; };
vertex ROut vs_rock(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE;
  ROut o; float3 g = 0, l = 0; float3x3 t = float3x3(1); Corner c = s.rockQuad(v, i, g, t, l); o.pos = c.hide ? float4(2, 2, 2, 1) : c.at; o.b = c.b; o.geo = g; o.m0 = t[0]; o.m1 = t[1]; o.m2 = t[2]; o.L = l; return o; }
fragment float4 fs_rock(ROut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX, texture2d_array<float> a0 [[texture(6)]], texture2d_array<float> b0 [[texture(7)]], texture2d_array<float> r0 [[texture(8)]],
    texture2d_array<float> a1 [[texture(9)]], texture2d_array<float> b1 [[texture(10)]], texture2d_array<float> r1 [[texture(11)]],
    texture2d_array<float> a2 [[texture(12)]], texture2d_array<float> b2 [[texture(13)]], texture2d_array<float> r2 [[texture(14)]]) { SPACE;
  // The nearest rocks have a large map each; the rest share the smaller ones. pad1, pad2: how many are sculpted.
  float n = ROCKS - 1 - in.b; bool big = (n < BIGROCKS && u.pad1 > 0) || u.pad2 < 1;
  if (u.pad1 < 1) { return 0; }
  float3x3 m = float3x3(in.m0, in.m1, in.m2); s.lone = n < 0.5f && s.single();
  if (s.lone) {  // its own, finest map, and four samples a pixel so nothing crawls as it turns
    s.rA = a2; s.rB = b2; s.rR = r2; s.lay = 0; float2 p = px(in.pos, u).point, q = u.size / u.res * 0.25; float4 c = 0;
    for (int i = 0; i < 4; i++) c += ok(s.paintRock(p + q * float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1) + q * float2(i & 2 ? 0.5 : -0.5, i & 1 ? -0.5 : 0.5), in.b, u.res.y * 2, in.geo, m, in.L));
    return c / 4;
  }
  if (big) { s.rA = a0; s.rB = b0; s.rR = r0; s.lay = fmod(n + floor(u.slotK), u.pad1); } else { s.rA = a1; s.rB = b1; s.rR = r1; s.lay = fmod(n, u.pad2); }
  return ok(s.paintRock(px(in.pos, u).point, in.b, u.res.y, in.geo, m, in.L)); }
// Works out one rock's recipe, and tells the app what kind of visitor is on.
kernel void rock_recipe(device Space::RockData& o [[buffer(1)]], constant uint2& id [[buffer(2)]]) { Space::RockData d; d.make(id.x, id.y); o = d; }
// Asked twice, at two moments: from where the world is at each, the app works out when a strike should land.
kernel void visitor_kind(device float4* o [[buffer(1)]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; float4 p = s.place(u.size.x / u.size.y); float ty = s.slot().z; o[0] = float4(ty, p.x, p.z, u.slotK); o[1] = float4(s.strikeWish(ty, s.slotK, p.z), p.y, 0); }
fragment Space::RockMap fs_sculpt(VOut in [[stage_in]], constant Space::RockData& d [[buffer(1)]], constant float& n [[buffer(2)]]) { return Space::sculpt(in.pos.xy / n, 6.2832f / n, &d); }
struct DOut { float4 pos [[position]]; float2 q; float3 col [[flat]]; };
vertex DOut vs_dust(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE;
  auto d = s.dot_(i); float2 c = CORNER_at(v) * 2 - 1; DOut o; o.q = c * 2.2; o.col = d.col;
  float2 at = d.at + c * d.r * 2.2; o.pos = d.r > 0 ? float4(at.x * 2 * u.size.y / u.size.x, at.y * 2, 0, 1) : float4(2, 2, 2, 1); return o; }
fragment float4 fs_dust(DOut in [[stage_in]]) { return float4(in.col * exp(-dot(in.q, in.q) * 1.1), 0); }
struct SOut { float4 pos [[position]]; uint4 mask [[flat]]; };
vertex SOut vs_station(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], const device Space::Craft* c [[buffer(1)]], const device uint4* m [[buffer(3)]], TEX) { SPACE;
  SOut o; Corner q = s.craftCorner(v, i, m[i], c[2]); o.pos = q.hide ? float4(2, 2, 2, 1) : q.at; o.mask = m[i]; return o; }
fragment float4 fs_station(SOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], const device Space::Craft* c [[buffer(1)]], const device Space::Solid* k [[buffer(2)]], TEX) { SPACE; s.mask = in.mask.xy; s.shade = in.mask.zw; s.kit = k;
  return ok(s.paintCraft2(px(in.pos, u).point, u.size / u.res * 0.25, c[2])); }
// One layer of stars: cell size, odds, brightness, streak; seed and columns.
struct Layer { float4 a; float4 b; };
struct TOut { float4 pos [[position]]; float2 dv; float4 a [[flat]]; float4 b [[flat]]; float2 k [[flat]]; float dim [[flat]]; };
vertex TOut vs_star(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], constant Layer& l [[buffer(1)]], TEX) { SPACE;
  TOut o; o.pos = float4(2, 2, 2, 1); uint n = i & 1, j = i >> 1, cols = uint(l.b.y); int2 c = int2(int(j % cols), int(j / cols)) - 1;
  float2 sh = s.starShift(l.b.x); uint4 k = Space::starBits(c + int2(int(sh.y), 0), uint(l.b.x), n);
  o.a = Space::unit(k); o.k = l.a.zw; o.dim = 0; o.b = 0; o.dv = 0; if (o.a.x > l.a.y * 0.5) { return o; }
  o.b = Space::unit(Space::mixBits(k));
  float2 at = (float2(c) + o.a.yz - float2(sh.x, 0)) * l.a.x; float r = Space::starReach(o.a.w);
  o.dv = (CORNER_at(v) * 2 - 1) * r * float2(l.a.w, 1);
  float2 uv = at / u.size; o.dim = 1 - s.tap_nebula(uv).a * (l.b.x < 24 ? 1 : l.b.x < 40 ? 0.4 : 0);   // gas hides the stars behind it; the nearest drift past in front
  o.pos = float4((at + o.dv) / u.size * 2 - 1, 0, 1); return o; }
fragment float4 fs_star(TOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE;
  float r = Space::starReach(in.a.w), e = length(in.dv / float2(in.k.y, 1)) / r;
  return float4(1 - exp(s.starLight(in.dv, in.a, in.b, in.k.x, in.k.y) * in.dim * smoothstep(1.0, 0.7, e) * -1.15), 0); }

// Stars inside a gas cloud, and the one at the heart of a supernova shell.
struct GOut { float4 pos [[position]]; float2 dv; float3 col [[flat]]; float pw [[flat]]; };
vertex GOut vs_gem(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], TEX, texture3d<float> vol [[texture(15)]]) { SPACE; s.vol = vol;
  GOut o; Space::Gem g = s.gem(int(i)); o.col = g.col.rgb; o.pw = g.pw; o.dv = (CORNER_at(v) * 2 - 1) * mix(14.0, 64.0, saturate(g.pw));
  float tw = 1 + 0.12 * sin(u.time * (0.8 + s.h1(i * 3.3) * 1.2) + i * 2.1); o.col *= tw;
  float2 at = g.at * u.size.y + o.dv; o.pos = g.pw > 0 && max3(o.col.x, o.col.y, o.col.z) > 0.004 ? float4(at / u.size * 2, 0, 1) : float4(2, 2, 2, 1); return o; }
fragment float4 fs_gem(GOut in [[stage_in]]) {
  float r2 = dot(in.dv, in.dv), r = sqrt(r2), R = mix(14.0, 64.0, saturate(in.pw)), p = in.pw; float2 e = abs(in.dv);
  float l = exp(-r2 * mix(0.9, 0.3, p)) * (0.4 + 3.5 * p) + p * 1.1 / (1 + r2 * 0.09) * exp(-r * 0.09) + p * p * 0.5 * (exp(-e.x * 0.13 - e.y * e.y * 2.5) + exp(-e.y * 0.13 - e.x * e.x * 2.5));
  return float4(1 - exp(-1.15 * l * smoothstep(1.0, 0.5, r / R) * mix(in.col, float3(max3(in.col.x, in.col.y, in.col.z)), exp(-r2 * 0.25))), 0); }

// Meteor strikes: each its own small patch over the world it hits.
struct KOut { float4 pos [[position]]; uint i [[flat]]; float4 e [[flat]]; float2 go [[flat]]; float3 at [[flat]]; };
vertex KOut vs_strike(uint v [[vertex_id]], uint i [[instance_id]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; s.plan = float2(u.pad1, u.pad2); s.go = float2(1, 0);
  KOut o; Corner c = s.strikeQuad(v, i, o.e, o.at); o.pos = c.hide ? float4(2, 2, 2, 1) : c.at; o.i = i; o.go = s.go; return o; }
fragment Space::Layer2 fs_strike(KOut in [[stage_in]], constant Uniforms& u [[buffer(0)]], TEX) { SPACE; return s.paintStrike(px(in.pos, u).point, int(in.i), in.e, in.go, in.at); }
