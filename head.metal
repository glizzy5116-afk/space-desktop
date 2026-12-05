#include <metal_stdlib>
using namespace metal;
struct Uniforms {
  float2 size; float2 res;      // points, pixels of the target
  float time, slotK, slotT, strip;
  float4 starFrac, starInt;     // per star layer
  float milkyShift, seed, pad1, pad2;
  float4 skyGo;                 // the two Milky Way pictures: how far each has slid, the blend, and their spare edge (points)
};
struct Pixel { float2 uv, point; };
struct Corner { float4 at; float b; bool hide; };
static Corner corner_(float4 at, float b, bool hide) { Corner c; c.at = at; c.b = b; c.hide = hide; return c; }
constant float ROCKS = 420;
constant float ROCKPAD = 1.03125f;   // margin round each rock's unfolded map
constexpr sampler rockS(filter::linear, mip_filter::linear, address::clamp_to_edge);
constant float BIGROCKS = 12, SMALLROCKS = 24;
//CONSTS
constexpr sampler wrapS(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler clampS(filter::linear, address::clamp_to_edge);
template <typename V> V g_smoothstep(V a, V b, V x) { V t = clamp((x - a) / (b - a), V(0), V(1)); return t * t * (3 - 2 * t); }
static float g_pow(float a, float b) { return pow(abs(a), b); }
static float3 g_pow(float3 a, float b) { return pow(abs(a), float3(b)); }
template <typename V> V g_sqrt(V x) { return sqrt(max(x, V(0))); }
template <typename V> V g_log(V x) { return log(max(x, V(1e-30))); }
template <typename V> V g_normalize(V v) { return v / max(length(v), 1e-20); }
static float g_mod(float a, float b) { return a - b * floor(a / b); }
static float g_atan(float y, float x) { return atan2(y, x); }

struct Space {
  float2 size; float time, slotK, slotT, strip_; float4 starFrac, starInt; float milkyShift;
  texture2d<float> surfA, surfB, ringProf, rimProf, nebula, sky; texture2d<float> sky2; float4 skyGo;
  // Targets store y down; the scene's y points up.
  float4 tap_surfA(float2 p) { return surfA.sample(wrapS, float2(p.x, 1 - p.y), level(0)); }
  float4 tap_surfB(float2 p) { return surfB.sample(wrapS, float2(p.x, 1 - p.y), level(0)); }
  float4 tap_ringProf(float2 p) { return ringProf.sample(clampS, p, level(0)); }
  float4 tap_rimProf(float2 p) { return rimProf.sample(wrapS, p, level(0)); }
  float4 tap_nebula(float2 p) { return nebula.sample(clampS, float2(p.x, 1 - p.y), level(0)); }
  float4 tap_sky(float2 p) {
    float w = size.x + 2 * skyGo.w, x = p.x * size.x + skyGo.w;
    return mix(sky.sample(clampS, float2((x + skyGo.x) / w, 1 - p.y), level(0)), sky2.sample(clampS, float2((x + skyGo.y) / w, 1 - p.y), level(0)), skyGo.z);
  }
  // Layer by its seed: 0, 17, 31, 47. x = part of a cell, y = whole cells.
  float2 starShift(float seed) { int i = seed < 8 ? 0 : seed < 24 ? 1 : seed < 40 ? 2 : 3; return float2(starFrac[i], starInt[i]); }
