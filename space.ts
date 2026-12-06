// Impulse-window view. Layered stars and a faint Milky Way slide past; one
// visitor at a time drifts across: an Earth-like world, a ringed gas giant, a
// Mars-like world, an ice giant, asteroids, or a nebula. Worlds may carry moons
// and rings, and pass at different distances. Each world's surface is painted
// into a 2048x1024 map a strip a frame, then sampled sharp at full resolution.
import type { Buffer } from 'claude-code/shader'
import {
  abs, atan, buffer, clamp, cos, dot, exp, first, floor, fract, frame, length, log, max, min, mix, mod,
  normalize, picture, pow, range, shader, shapes, sin, size, smoothstep, sqrt, table, time, values, vec2, vec3, vec4,
} from 'claude-code/shader'

const TAU = 6.2831853
const h1 = (n: number) => fract(sin(n * 12.9898 + 78.233) * 43758.5453)
const h2 = (p: vec2) => fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453)
const h3 = (p: vec3) => fract(sin(dot(p, vec3(127.1, 311.7, 74.7))) * 43758.5453)

function n2(p: vec2): number {
  const i = vec2(floor(p))
  const f = vec2(fract(p))
  const u = vec2(f * f * (3 - 2 * f))
  const a = h2(i)
  const b = h2(vec2(i + vec2(1, 0)))
  const c = h2(vec2(i + vec2(0, 1)))
  const d = h2(vec2(i + vec2(1, 1)))
  return mix(mix(a, b, u.x), mix(c, d, u.x), u.y)
}

function n3(p: vec3): number {
  const i = vec3(floor(p))
  const f = vec3(fract(p))
  const u = vec3(f * f * (3 - 2 * f))
  const a = h3(i)
  const b = h3(vec3(i + vec3(1, 0, 0)))
  const c = h3(vec3(i + vec3(0, 1, 0)))
  const d = h3(vec3(i + vec3(1, 1, 0)))
  const e = h3(vec3(i + vec3(0, 0, 1)))
  const g = h3(vec3(i + vec3(1, 0, 1)))
  const k = h3(vec3(i + vec3(0, 1, 1)))
  const l = h3(vec3(i + vec3(1, 1, 1)))
  return mix(mix(mix(a, b, u.x), mix(c, d, u.x), u.y), mix(mix(e, g, u.x), mix(k, l, u.x), u.y), u.z)
}

const rot3 = (p: vec3) => vec3(0.8 * p.y + 0.6 * p.z, -0.8 * p.x + 0.36 * p.y - 0.48 * p.z, -0.6 * p.x - 0.48 * p.y + 0.64 * p.z)

function fbm2(p0: vec2): number {
  let p = vec2(p0)
  let v = 0
  let a = 0.5
  for (let i = 0; i < 5; i++) {
    v += a * n2(p)
    p = vec2(vec2(0.8 * p.x - 0.6 * p.y, 0.6 * p.x + 0.8 * p.y) * 2.03 + 17.1)
    a *= 0.5
  }
  return v / 0.97
}

// Eight octaves: used only while painting the surface maps.
function fbm8(p0: vec3): number {
  let p = vec3(p0)
  let v = 0
  let a = 0.5
  for (let i = 0; i < 8; i++) {
    v += a * n3(p)
    p = vec3(rot3(p) * 2.02 + 11.3)
    a *= 0.5
  }
  return v / 0.996
}

function fbm3s(p0: vec3): number {
  let p = vec3(p0)
  let v = 0
  let a = 0.5
  for (let i = 0; i < 3; i++) {
    v += a * n3(p)
    p = vec3(rot3(p) * 2.07 + 5.7)
    a *= 0.5
  }
  return v / 0.875
}

function spin(n: vec3, a: number, tilt: number): vec3 {
  const m = vec3(n.x * cos(a) + n.z * sin(a), n.y, -n.x * sin(a) + n.z * cos(a))
  return vec3(m.x * cos(tilt) - m.y * sin(tilt), m.x * sin(tilt) + m.y * cos(tilt), m.z)
}

// A body-frame direction to its place on the surface map.
function sph(m: vec3): vec2 {
  const u = atan(m.z, m.x + 0.000001) / TAU + 0.5
  const v = atan(m.y, sqrt(m.x * m.x + m.z * m.z) + 0.000001) / 3.14159265 + 0.5
  return vec2(u, clamp(v, 0.001, 0.999))
}

// The slot: k, time into it, the type, and a key for its randoms.
const SLOT = 112
// Where in the endless sequence this run opens. The mod offers a new place every
// few minutes; the scene takes the one on offer as it starts and keeps it.
const offer = values({ start: [0, 1023] })
const opening: Buffer = buffer({ size: [1, 1], float: 32 }, () => {
  const held = opening.at(vec2(0))
  return first || held.a < 0.5 ? vec4(floor(offer.start + 0.5), 0, 0, 1) : held
})
const opened = () => opening.at(vec2(0)).r
function slot(): vec4 {
  const T = time + 6
  const n = floor(T / SLOT)
  let lt = T - n * SLOT
  const k = n + opened()
  // 17 kinds; the lava world (11) is retired, so 11 and up shift by one.
  const t0 = mod(k * 5 + floor(h1(floor(k / 17) + 3.7) * 17), 17)
  const ty = t0 > 10.5 ? t0 + 1 : t0
  return vec4(k, lt, ty, k)
}

// Moons: how many (0 to 2), and their orbit size, in planet radii.
function moonsOf(ty: number, key: number): number {
  if (ty > 2.5 && ty < 4.5) {
    return 0
  }
  if (ty > 5.5 && ty < 9.5) {
    return 0
  }
  if (ty > 11.5) {
    return 0
  }
  const r = h1(key + 8.3)
  return ty > 0.5 && ty < 1.5 ? 1 + floor(r * 1.99) : floor(r * 2.6)
}
const orbitOf = (i: number, key: number) => 1.75 + i * 1.15 + h1(key + i * 3.1 + 12.7) * 0.45

// Where the visitor is: center x, y, radius, and the type (-1 when nothing).
function place(asp: number): vec4 {
  const sl = slot()
  const lt = sl.y
  const ty = sl.z
  const key = sl.w
  const r1 = h1(key + 0.31)
  const r2 = h1(key + 1.7)
  const r3 = h1(key + 2.9)
  const r4 = h1(key + 4.3)
  const r5 = h1(key + 5.9)
  let R = 0.2
  let dur = 70
  let reach = 1.15
  let y0 = (r2 - 0.5) * 0.55
  let span = SLOT
  // r1 is nearness: near worlds are bigger and cross faster.
  if (ty < 0.5) {
    R = mix(0.07, 0.3, r1 * r1)
    dur = mix(104, 74, r1)
  } else if (ty < 1.5) {
    R = mix(0.08, 0.24, r1 * r1)
    dur = mix(104, 76, r1)
    reach = 2.3
  } else if (ty < 2.5) {
    R = mix(0.05, 0.19, r1 * r1)
    dur = mix(100, 68, r1)
  } else if (ty < 3.5) {
    R = 0.05
    dur = SLOT - 6
  } else if (ty < 4.5) {
    R = 0.75
    dur = 104
    reach = 1.6
    y0 = (r2 - 0.5) * 0.3
  } else if (ty > 6.5 && ty < 7.5) {
    // A black hole: R is the shadow; the lens reaches six times further.
    R = mix(0.035, 0.06, r1)
    dur = 104
    reach = 6
  } else if (ty > 7.5 && ty < 8.5) {
    // A comet: a tiny nucleus with a long tail.
    R = 0.01
    dur = mix(104, 84, r1)
    reach = 55
  } else if (ty > 8.5 && ty < 9.5) {
    // A distant spiral galaxy.
    R = mix(0.2, 0.32, r1)
    dur = 104
    reach = 1.2
    y0 = (r2 - 0.5) * 0.4
  } else if (ty > 9.5 && ty < 11.5) {
    // An icy moon or a lava world.
    R = mix(0.06, 0.2, r1 * r1)
    dur = mix(104, 76, r1)
  } else if (ty > 12.5) {
    // Spacecraft: station, probe, rocket stage, starship, battle wreck.
    if (ty < 13.5) {
      R = mix(0.07, 0.16, r1)
      dur = mix(104, 80, r1)
    } else if (ty < 14.5) {
      R = mix(0.05, 0.1, r1)
      dur = 104
    } else if (ty < 15.5) {
      R = mix(0.05, 0.11, r1)
      dur = mix(100, 78, r1)
    } else if (ty < 16.5) {
      R = mix(0.09, 0.18, r1)
      dur = mix(104, 86, r1)
    } else {
      R = mix(0.08, 0.14, r1)
      dur = 104
    }
    reach = 1.4
  } else if (ty > 11.5) {
    // A planetary nebula: a glowing shell round a dying star.
    R = mix(0.2, 0.3, r1)
    dur = 104
    reach = 1.3
  } else if (ty > 5.5) {
    // A nearby star.
    R = mix(0.035, 0.11, r1)
    dur = mix(104, 80, r1)
    reach = 3.6
  } else {
    R = mix(0.07, 0.26, r1 * r1)
    dur = mix(104, 74, r1)
    reach = 2.0
  }
  if ((ty < 0.5 || (ty > 4.5 && ty < 5.5) || (ty > 1.5 && ty < 2.5)) && r5 < 0.3) {
    // A near pass: a big world along the bottom, only its upper arc in view.
    R = mix(0.7, 0.85, r1)
    y0 = -0.5 - R * 0.62
    dur = 104
  }
  const nm = moonsOf(ty, key)
  const far = nm > 0.5 ? orbitOf(nm - 1, key) + 0.25 : 0
  const st = 3 + r3 * max(span - dur - 4, 0)
  const u = (lt - st) / dur
  const ext = R * max(reach, far) + 0.03
  const cx = mix(asp * 0.5 + ext, -asp * 0.5 - ext, u)
  const slope = (r4 - 0.5) * 0.25
  const on = u > 0 && u < 1 ? 1 : 0
  return vec4(cx, y0 + slope * cx, R, on > 0.5 ? ty : -1)
}

function sunOf(key: number): vec3 {
  return vec3(normalize(vec3(mix(-0.95, 0.65, h1(key + 7.1)), mix(0.1, 0.45, h1(key + 7.7)), 0.42)))
}

// ---- Surface maps -------------------------------------------------------
// A: albedo. B: cloud, height, water, 1.

function mapA(uv: vec2): vec4 {
  const sl = slot()
  const ty = sl.z
  const sd = h1(sl.x + 9.1) * 37
  const lon = (uv.x - 0.5) * TAU
  const lat = (uv.y - 0.5) * 3.14159265
  const P = vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
  let c = vec3(0.3)
  if (ty < 0.5) {
    const wq = vec3(fbm3s(vec3(P * 2 + sd)), fbm3s(vec3(P * 2 + sd + 5.1)), fbm3s(vec3(P * 2 + sd + 9.7)))
    const h = fbm8(vec3(P * 1.5 + wq * 0.8 + sd))
    const sea = 0.52
    const al = abs(P.y)
    if (h < sea) {
      const depth = smoothstep(0, 0.14, sea - h)
      c = mix(vec3(0.035, 0.1, 0.14), vec3(0.004, 0.014, 0.042), depth)
    } else {
      const moist = fbm3s(vec3(P * 3 + sd + 20))
      const ridge = 1 - abs(2 * fbm3s(vec3(P * 7 + sd + 3)) - 1)
      const elev = (h - sea) / 0.3
      const warm = 1 - al * 1.15 - elev * 0.6
      let g = mix(vec3(0.17, 0.16, 0.09), vec3(0.045, 0.075, 0.03), smoothstep(0.42, 0.62, moist))
      const dryBelt = smoothstep(0.12, 0.3, al) * smoothstep(0.62, 0.42, al)
      g = mix(g, vec3(0.46, 0.36, 0.22), dryBelt * smoothstep(0.55, 0.38, moist))
      g = mix(g, vec3(0.2, 0.19, 0.16), smoothstep(0.4, 0.15, warm))
      g = mix(g, vec3(0.28, 0.25, 0.22), smoothstep(0.5, 0.85, ridge) * smoothstep(0.2, 0.7, elev))
      g = mix(g, vec3(0.03, 0.04, 0.025), smoothstep(0.3, 0.0, elev) * 0.25)
      c = g
    }
    const ice = smoothstep(0.8, 0.86, al + (h - 0.5) * 0.25)
    c = mix(c, vec3(0.78, 0.81, 0.85), ice)
  } else if (ty < 1.5) {
    const turb = fbm8(vec3(P * vec3(2.5, 1.2, 2.5) + sd))
    const fine = fbm3s(vec3(P * vec3(10, 30, 10) + sd))
    const lw = lat + (turb - 0.5) * 0.2 + (fine - 0.5) * 0.04
    const b1 = 0.5 + 0.5 * sin(lw * (12 + h1(sd) * 6) + sd)
    const b2 = 0.5 + 0.5 * sin(lw * 31 + 2 + sd)
    c = mix(vec3(0.8, 0.74, 0.63), vec3(0.56, 0.43, 0.31), smoothstep(0.3, 0.8, b1))
    c = mix(c, vec3(0.35, 0.26, 0.2), smoothstep(0.72, 0.97, b2) * 0.5)
    c = mix(c, vec3(0.5, 0.5, 0.52), smoothstep(0.55, 0.85, abs(P.y)) * 0.6)
    c = vec3(c * (0.88 + 0.22 * fine))
    const Pc = vec3(normalize(vec3(cos(-0.38) * cos(1.2 + sd), sin(-0.38), cos(-0.38) * sin(1.2 + sd))))
    const q = vec3(P - Pc)
    const sd2 = length(vec3(q.x, q.y * 2.2, q.z)) / 0.13
    const swirl = 0.5 + 0.5 * sin(sd2 * 9 + turb * 6)
    c = mix(c, mix(vec3(0.7, 0.38, 0.25), vec3(0.85, 0.65, 0.5), swirl * smoothstep(0.2, 1, sd2)), smoothstep(1, 0.75, sd2))
  } else if (ty < 2.5) {
    const h = fbm8(vec3(P * 2 + sd))
    const maria = fbm3s(vec3(P * 1.2 + sd + 4))
    c = mix(vec3(0.2, 0.1, 0.055), vec3(0.6, 0.36, 0.2), h)
    c = mix(c, vec3(0.13, 0.08, 0.06), smoothstep(0.5, 0.35, maria) * 0.6)
    c = mix(c, vec3(0.85, 0.83, 0.8), smoothstep(0.88, 0.93, abs(P.y) + (h - 0.5) * 0.15))
  } else if (ty < 3.5) {
    const h = fbm8(vec3(P * 2.5 + sd))
    c = mix(vec3(0.13, 0.12, 0.11), vec3(0.36, 0.33, 0.29), h)
    c = vec3(c * (0.85 + 0.3 * fbm3s(vec3(P * 18 + sd))))
  } else if (ty > 9.5 && ty < 10.5) {
    // Icy moon: bright ice crossed by rust-brown cracks, some chaos terrain.
    c = mix(vec3(0.7, 0.66, 0.58), vec3(0.86, 0.84, 0.8), fbm8(vec3(P * 3 + sd)))
    const l1 = abs(fbm3s(vec3(P * 4 + sd)) - 0.5)
    const l2 = abs(fbm3s(vec3(P * 9 + sd + 3)) - 0.5)
    const crack = max(smoothstep(0.02, 0, l1), smoothstep(0.012, 0, l2) * 0.7)
    c = mix(c, vec3(0.5, 0.3, 0.19), crack * 0.85)
    c = mix(c, vec3(0.45, 0.34, 0.26), smoothstep(0.62, 0.7, fbm3s(vec3(P * 2 + sd + 5))) * 0.5)
  } else if (ty > 10.5 && ty < 11.5) {
    // Lava world: dark basalt crust (the glow lives in map B).
    c = mix(vec3(0.045, 0.04, 0.035), vec3(0.16, 0.13, 0.11), fbm8(vec3(P * 3 + sd)))
  } else if (ty > 5.5) {
    // Star surface: granulation with a few sunspots.
    const gran = fbm8(vec3(P * 22 + sd))
    // Real sunspots are small specks in loose groups, in two bands either side of the equator:
    // a dark umbra ringed by a greyer penumbra, against a much bigger bright disc.
    const band = smoothstep(0.06, 0.16, abs(P.y)) * smoothstep(0.55, 0.38, abs(P.y))
    const group = smoothstep(0.62, 0.7, fbm3s(vec3(P * 1.8 + sd + 3))) * band
    const s = fbm3s(vec3(P * 11 + sd + 9))
    const pen = smoothstep(0.7, 0.73, s) * group
    const umb = smoothstep(0.77, 0.79, s) * group
    c = vec3(vec3(0.6 + 0.4 * gran) * (1 - pen * 0.3 - umb * 0.5))
  } else {
    const w = fbm8(vec3(P * vec3(2, 1, 2) + sd))
    const lw = lat + (w - 0.5) * 0.12
    c = mix(vec3(0.12, 0.24, 0.5), vec3(0.22, 0.38, 0.64), 0.5 + 0.35 * sin(lw * 11 + sd))
    c = mix(c, vec3(0.1, 0.18, 0.42), smoothstep(0.55, 0.9, abs(P.y)) * 0.4)
  }
  return vec4(c, 1)
}

function mapB(uv: vec2): vec4 {
  const sl = slot()
  const ty = sl.z
  const sd = h1(sl.x + 9.1) * 37
  const lon = (uv.x - 0.5) * TAU
  const lat = (uv.y - 0.5) * 3.14159265
  const P = vec3(cos(lat) * cos(lon), sin(lat), cos(lat) * sin(lon))
  let cloud = 0
  let hgt = 0.5
  let water = 0
  if (ty < 0.5) {
    const wq = vec3(fbm3s(vec3(P * 2 + sd)), fbm3s(vec3(P * 2 + sd + 5.1)), fbm3s(vec3(P * 2 + sd + 9.7)))
    const h = fbm8(vec3(P * 1.5 + wq * 0.8 + sd))
    water = h < 0.52 ? 1 : 0
    hgt = max(h, 0.52)
    const cw = fbm8(vec3(vec3(P.x * 2.4, P.y * 4.6, P.z * 2.4) + wq * 1.7 + sd + 40))
    const cirrus = fbm3s(vec3(vec3(P.x * 7, P.y * 26, P.z * 7) + wq * 2 + sd))
    cloud = clamp(smoothstep(0.5, 0.78, cw) + smoothstep(0.58, 0.75, cirrus) * 0.3, 0, 1)
  } else if (ty < 1.5) {
    hgt = 0.5
  } else if (ty < 2.5) {
    const h = fbm8(vec3(P * 2 + sd))
    const ridge = 1 - abs(2 * fbm3s(vec3(P * 9 + sd)) - 1)
    hgt = h * 0.8 + ridge * 0.2
    cloud = smoothstep(0.62, 0.8, fbm3s(vec3(P * 3 + sd + 7))) * 0.12
  } else if (ty < 3.5) {
    const h = fbm8(vec3(P * 2.5 + sd))
    const cn = n3(vec3(P * 7 + sd))
    const crater = smoothstep(0.6, 0.72, cn) - smoothstep(0.72, 0.8, cn) * 0.6
    hgt = h - crater * 0.12
  } else if (ty > 9.5 && ty < 10.5) {
    const l1 = abs(fbm3s(vec3(P * 4 + sd)) - 0.5)
    hgt = 0.5 + smoothstep(0.02, 0, l1) * 0.06 + fbm3s(vec3(P * 12 + sd)) * 0.05
  } else if (ty > 10.5 && ty < 11.5) {
    hgt = fbm8(vec3(P * 3 + sd))
    const l = abs(fbm3s(vec3(P * 5 + sd)) - 0.5)
    // b holds how much molten rock glows here.
    water = clamp(smoothstep(0.03, 0, l) + smoothstep(0.76, 0.86, fbm3s(vec3(P * 2.5 + sd + 9))), 0, 1)
  } else {
    const st = fbm3s(vec3(vec3(P.x * 3, P.y * 24, P.z * 3) + sd))
    cloud = smoothstep(0.62, 0.78, st) * 0.7
  }
  return vec4(cloud, hgt, water, 1)
}

const surfA = buffer({ size: [2048, 1024], filter: 'linear', wrap: 'repeat' })
const surfB = buffer({ size: [2048, 1024], filter: 'linear', wrap: 'repeat' })
const CORNER = table([[0, 0], [1, 0], [0, 1], [1, 0], [1, 1], [0, 1]])
const BANDS = 32
function strip(vertex: number) {
  const c = CORNER.at(vertex)
  const b = mod(frame, BANDS)
  return { at: vec4(c.x * 2 - 1, -1 + 2 * (b + c.y) / BANDS, 0, 1) }
}
const paintA = shapes({ count: 6, cover: 0.05, draw: 'triangles', into: surfA, clear: false }, v => strip(v), sp => mapA(vec2(sp.uv)))
const paintB = shapes({ count: 6, cover: 0.05, draw: 'triangles', into: surfB, clear: false }, v => strip(v), sp => mapB(vec2(sp.uv)))

// ---- Small per-frame profiles, so the full-screen pass only samples -------

function ringsOf(): vec4 {
  const sl = slot()
  const ty = sl.z
  return ty < 1.5 ? vec4(1.3, 2.25, 0.9, 0) : vec4(1.55, 1.95, 0.35, 0)
}
const ringProf = buffer({ size: [1024, 1], filter: 'linear' }, p => {
  const rg = ringsOf()
  const rd = 1.2 + p.uv.x * 1.2
  return vec4(clamp(ringDensityRaw(rd, rg.x, rg.y, h1(slot().x + 9.1) * 37), 0, 1), 0, 0, 1)
})
const rimProf = buffer({ size: [512, 1], filter: 'linear', wrap: 'repeat' }, p => {
  const key = slot().w
  const a1 = time * (0.15 + h1(key + 3.3) * 0.25) + key
  const a2 = time * 0.09 + key * 2
  const th = (p.uv.x - 0.5) * TAU
  const rimDir = spin(vec3(cos(th), sin(th), 0), a1, a2)
  return vec4(fbm3s(vec3(rimDir * 1.4 + key * 9)), 0, 0, 1)
})
const detail = (uv: vec2, k: number) => surfB.sample(vec2(uv * k)).g - 0.5

// ---- Drawing the visitor -------------------------------------------------

function ringDensityRaw(rd: number, inner: number, outer: number, sd: number): number {
  const edge = smoothstep(inner, inner + 0.05, rd) * smoothstep(outer, outer - 0.06, rd)
  const gapAt = mix(inner, outer, 0.62)
  const gap = 1 - smoothstep(gapAt - 0.03, gapAt, rd) * smoothstep(gapAt + 0.06, gapAt + 0.03, rd)
  const fine = 0.55 + 0.3 * n3(vec3(rd * 60, 0.5, sd)) + 0.15 * n3(vec3(rd * 220, 1.5, sd))
  return edge * gap * fine
}

function moon(d: vec2, L: vec3, sd: number, aa: number): vec4 {
  const rr = dot(d, d)
  if (rr > 1.1) {
    return vec4(0)
  }
  const r = sqrt(rr)
  const n = vec3(d.x, d.y, sqrt(max(1 - rr, 0)))
  const m = spin(n, sd * 6, 0.3)
  const tex = clamp(0.5 + detail(sph(m), 3) * 2.6, 0, 1)
  const alb = mix(vec3(0.16, 0.155, 0.15), vec3(0.48, 0.45, 0.42), tex)
  const lit = pow(clamp(dot(n, L), 0, 1), 0.8)
  const cov = smoothstep(1, 1 - aa, r)
  return vec4(alb * lit * 1.3 * cov, cov)
}

function world(ty: number, d: vec2, rr: number, L: vec3, key: number, sd: number, aa: number): vec4 {
  const reachSq = ty > 0.5 && ty < 1.5 ? 5.3 : ty > 4.5 ? 4.2 : 1.3
  if (rr > reachSq) {
    return vec4(0)
  }
  const r = sqrt(rr)
  const z = sqrt(max(1 - rr, 0))
  const n = vec3(d.x, d.y, z)
  const ndl = dot(n, L)
  const cov = smoothstep(1, 1 - aa, r)
  const hasRings = (ty > 0.5 && ty < 1.5) || (ty > 4.5 && ty < 5.5 && h1(key + 6.6) < 0.5)
  const tl = mix(0.12, 0.42, h1(key + 6.1))
  const ct = sqrt(1 - tl * tl)
  const roll = (h1(key + 6.9) - 0.5) * 0.6
  const inner = ty < 1.5 ? 1.3 : 1.55
  const outer = ty < 1.5 ? 2.25 : 1.95
  const ringK = ty < 1.5 ? 0.9 : 0.35
  let atmo = vec3(0.32, 0.55, 1)
  let atmoK = 0.9
  let col = vec3(0)
  if (cov > 0) {
    const tilt = ty < 1.5 ? 0.06 : 0.4
    const sp = time * (ty < 1.5 ? 0.02 : 0.011) + sd
    const m = spin(n, sp, tilt)
    const lm = spin(L, sp, tilt)
    const uv = sph(m)
    const A = surfA.sample(uv)
    const B = surfB.sample(uv)
    const alb = vec3(A.r, A.g, A.b)
    const hL = surfB.sample(sph(vec3(normalize(m + lm * 0.006)))).g
    const bumpK = ty < 0.5 ? 30 * (1 - B.b) : ty > 1.5 && ty < 2.5 ? 45 : ty > 9.5 ? 28 : 0
    const micro = 0
    const surfLit = clamp(ndl + (hL - B.g) * bumpK + micro, 0, 1)
    const dusk = vec3(mix(vec3(1, 0.55, 0.35), vec3(1), smoothstep(0, 0.3, ndl)))
    const tex = vec3(alb * (1 + micro))
    col = vec3(tex * dusk * pow(surfLit, 0.85) * 1.15)
    if (ty < 0.5 || (ty > 4.5 && ty < 5.5) || (ty > 1.5 && ty < 2.5)) {
      // Clouds drift over the ground and cast a faint shadow on it.
      const cuv = vec2(uv + vec2(time * 0.0012, 0))
      const cl = surfB.sample(cuv).r
      col = vec3(col * (1 - cl * 0.3))
      const cloudCol = vec3(vec3(0.86, 0.87, 0.89) * dusk * pow(clamp(ndl + 0.04, 0, 1), 0.75) * 1.1)
      col = vec3(mix(col, cloudCol, cl))
      if (ty < 0.5) {
        const hv = vec3(normalize(L + vec3(0, 0, 1)))
        const spec = pow(max(dot(n, hv), 0), 60) * 0.45 * B.b * (1 - cl) * smoothstep(0, 0.1, ndl)
        const night = smoothstep(0.03, -0.12, ndl)
        const city = smoothstep(0.82, 0.88, fract(B.g * 97)) * (1 - B.b) * (1 - cl) * smoothstep(0.75, 0.5, abs(m.y))
        col = vec3(col + vec3(1, 0.95, 0.85) * spec + vec3(1, 0.6, 0.25) * city * night * 0.35)
      }
    }
    if (ty > 0.5 && ty < 1.5) {
      col = vec3(col * pow(max(z, 0.001), 0.35))
      atmo = vec3(0.9, 0.78, 0.6)
      atmoK = 0.25
    } else if (ty > 1.5 && ty < 2.5) {
      atmo = vec3(0.95, 0.62, 0.42)
      atmoK = 0.3
    } else if (ty > 9.5 && ty < 10.5) {
      atmoK = 0.04
    } else if (ty > 10.5) {
      const lava = B.b
      col = vec3(col + vec3(1, 0.32, 0.06) * lava * 1.3 + vec3(1, 0.75, 0.35) * lava * lava * 0.5)
      atmo = vec3(0.9, 0.4, 0.15)
      atmoK = 0.25
    } else if (ty > 4.5) {
      col = vec3(col * pow(max(z, 0.001), 0.25))
      atmo = vec3(0.45, 0.72, 1)
      atmoK = 0.65
    }
    if (hasRings) {
      // The rings' shadow across the world.
      const cr = cos(-roll)
      const sr = sin(-roll)
      const Q = vec3(d.x * cr - d.y * sr, d.x * sr + d.y * cr, z)
      const Lr = vec3(L.x * cr - L.y * sr, L.x * sr + L.y * cr, L.z)
      const Nr = vec3(0, ct, tl)
      const den = dot(Lr, Nr)
      const t = -dot(Q, Nr) / (abs(den) > 0.001 ? den : 0.001)
      const H = vec3(Q + Lr * t)
      const rd = length(vec2(H.x, dot(H, vec3(0, tl, -ct))))
      const shade = t > 0 ? ringProf.sample(vec2((rd - 1.2) / 1.2, 0.5)).r * ringK * 0.8 : 0
      col = vec3(col * (1 - shade))
    }
  }
  const rim = pow(max(1 - z, 0), 4)
  const sunSide = smoothstep(-0.3, 0.6, ndl)
  col = vec3(col * (1 - rim * 0.25) + atmo * rim * sunSide * atmoK * 0.6)
  const dir = vec2(d / max(r, 0.0001))
  const halo = exp(-max(r - 1, 0) * 70) * smoothstep(-0.4, 0.5, dot(dir, vec2(L.x, L.y))) * (1 - cov) * atmoK
  let rgb = vec3(col * cov + atmo * halo * 0.45)
  let a = cov + halo * 0.2

  if (hasRings) {
    const cr = cos(roll)
    const sr = sin(roll)
    const rx = d.x * cr + d.y * sr
    const ry = (-d.x * sr + d.y * cr) / tl
    const rd = length(vec2(rx, ry))
    const dens = ringProf.sample(vec2((rd - 1.2) / 1.2, 0.5)).r * ringK
    const front = ry < 0 ? 1 : 0
    const ringA = clamp(dens, 0, 1) * (1 - (1 - front) * cov)
    // The world's shadow on the rings.
    const P3 = vec3(d.x, d.y, -ry * ct)
    const t = -dot(P3, L)
    const sh = 1 - (t > 0 ? smoothstep(1.03, 0.97, length(vec3(P3 + L * t))) * 0.92 : 0)
    const lightUp = 0.3 + 0.8 * abs(L.y * ct + L.z * tl)
    const tint = ty < 1.5 ? vec3(0.8, 0.72, 0.6) : vec3(0.45, 0.47, 0.5)
    const ringC = vec3(tint * lightUp * sh)
    rgb = vec3(ringC * ringA + rgb * (1 - ringA))
    a = ringA + a * (1 - ringA)
  }
  return vec4(rgb, a)
}

// An asteroid field: twelve rocks at different depths, each on its own pass.
function astGeo(i: number, k: number, lt: number, asp: number): vec4 {
  // Some passes are a single big rock instead of a field.
  const single = h1(k + 5.5) < 0.4 ? 1 : 0
  if (single > 0.5 && i > 0.5) {
    return vec4(0, 0, 0.01, 0)
  }
  const z = single > 0.5 ? 0.85 + h1(k + 0.2) * 0.15 : h1(k + i * 1.37 + 0.2)
  const R = single > 0.5 ? mix(0.06, 0.13, h1(k + 1.9)) : mix(0.012, 0.075, z * z)
  const dur = single > 0.5 ? mix(70, 50, h1(k + 1.9)) : mix(80, 34, z)
  const st = 2 + h1(k + i * 2.1 + 0.4) * max(SLOT - dur - 6, 0)
  const u = (lt - st) / dur
  const ext = R * 1.1 + 0.02
  const cx = mix(asp * 0.5 + ext, -asp * 0.5 - ext, u)
  const cy = (h1(k + i * 3.3 + 0.6) - 0.5) * 0.85 + (h1(k + 0.8) - 0.5) * 0.25 * cx
  return vec4(cx, cy, R, u > 0 && u < 1 ? 1 : 0)
}

// A passing star: limb-darkened disc with granulation, a corona and a soft bloom.
function sun(d: vec2, key: number, aa: number): vec4 {
  const rr = dot(d, d)
  const r = sqrt(rr)
  const t = h1(key + 2.2)
  const tint = t < 0.35 ? vec3(1, 0.5, 0.26) : t < 0.75 ? vec3(1, 0.84, 0.62) : vec3(0.74, 0.84, 1)
  const cov = smoothstep(1, 1 - aa, r)
  let disc = vec3(0)
  if (cov > 0) {
    const z = sqrt(max(1 - rr, 0))
    const m = spin(vec3(d.x, d.y, z), time * 0.01, 0.2)
    const g = surfA.sample(sph(m)).r
    const limb = pow(max(z, 0.0001), 0.5)
    disc = vec3(mix(tint * vec3(1, 0.7, 0.5), vec3(mix(tint, vec3(1), 0.55)), limb) * (0.55 + 0.75 * g) * (0.5 + 1.1 * limb))
  }
  const th = atan(d.y, d.x + 0.000001)
  const streamers = 0.75 + 0.25 * sin(th * 7 + time * 0.03) * sin(th * 3 - time * 0.02 + key)
  const out = max(r - 1, 0)
  const glow = (exp(-out * 10) * 0.9 * streamers + exp(-out * 2.2) * 0.35 + exp(-out * 0.7) * 0.08) * (1 - cov)
  const rgb = vec3(disc * cov + tint * glow * 1.4)
  return vec4(rgb, clamp(cov + glow * 0.6, 0, 1))
}


// ---- Black hole, comet, galaxy, planetary nebula -----------------------------

// The sky as the picture pass draws it, at any point (before tone mapping).
function skyAt(pt: vec2): vec3 {
  const uv = vec2(pt / size)
  let col = vec3(mix(vec3(0.066, 0.018, 0.112), vec3(0.027, 0.01, 0.058), uv.y))
  const mw = sky.sample(uv)
  col = vec3(col + vec3(mw.r, mw.g, mw.b))
  col = vec3(col + stars(pt, 9, 2.5, 0.1, 0.5, 1, 0))
  col = vec3(col + stars(pt, 22, 8, 0.16, 0.85, 1.15, 17))
  col = vec3(col + stars(pt, 60, 30, 0.2, 1.3, 2.2, 31))
  return vec3(col + stars(pt, 150, 95, 0.22, 1.5, 5.5, 47))
}

function diskGlow(rd: number, phi: number, key: number): number {
  const band = smoothstep(1.15, 1.35, rd) * smoothstep(4.6, 3.2, rd)
  const hot = pow(1.3 / max(rd, 0.5), 2.2)
  const swirl = n2(vec2(phi * 5 + time * 0.5 / pow(max(rd, 0.5), 1.5) + key, rd * 7))
  const fine = n2(vec2(phi * 14 + time * 0.9 / pow(max(rd, 0.5), 1.5), rd * 26 + key))
  return band * hot * (0.55 + 0.35 * swirl + 0.2 * fine)
}

// A black hole: the sky behind bends round it (an Einstein ring forms), a
// lensed accretion disc wraps over and under the shadow, one side brighter as
// it swings toward us, with a thin photon ring at the shadow's edge.
function hole(s: vec2, hgt: number, v: vec4, key: number): vec4 {
  const R = v.z
  const d = vec2((s - vec2(v.x, v.y)) / R)
  const rr = max(dot(d, d), 0.0001)
  const r = sqrt(rr)
  const thetaE = 1.45
  const fade = 1 - smoothstep(3.6, 5.6, r)
  const src = vec2(d * (1 - thetaE * thetaE / rr))
  const look = vec2(mix(d, src, fade))
  const pt = vec2((vec2(v.x, v.y) + look * R) * hgt + size * 0.5)
  const mag = min(abs(1 / max(abs(1 - pow(thetaE / r, 4)), 0.05)), 4)
  let col = vec3(skyAt(pt) * mix(1, mag, fade * 0.6))
  const shadow = smoothstep(0.96, 1.02, r)
  col = vec3(col * shadow)
  const tilt = 0.17
  const x = d.x
  const y = d.y / tilt
  const rd = length(vec2(x, y))
  const phi = atan(y, x + 0.000001)
  const beam = pow(clamp(1 - 0.7 * x / max(rd, 0.001), 0.2, 2), 2.4)
  const hotC = vec3(mix(vec3(1, 0.42, 0.12), vec3(1, 0.88, 0.72), smoothstep(3, 1.3, rd)))
  // The far side of the disc, lensed up over the top and under the bottom.
  const arc = diskGlow(r * 1.18, atan(d.y, d.x + 0.000001) * 0.5, key) * smoothstep(1, 1.08, r) * 0.75
  col = vec3(col + hotC * arc * (0.7 + 0.3 * abs(d.y) / r))
  const ring = exp(-pow((r - 1.03) / 0.022, 2)) * 0.9
  col = vec3(col + vec3(1, 0.85, 0.7) * ring)
  // The disc itself: the near half crosses in front of the shadow.
  const disc = diskGlow(rd, phi, key) * beam
  const front = y < 0 ? 1 : 0
  const seen = front > 0.5 ? 1 : smoothstep(1, 1.05, r)
  col = vec3(col + hotC * disc * seen * 1.3)
  const a = 1 - smoothstep(5.5, 5.95, r)
  return vec4(col * a, a)
}

function cometDir(key: number): vec2 {
  return vec2(normalize(vec2(1, (h1(key + 3.9) - 0.5) * 0.5)))
}

// A comet: bright coma, a straight blue ion tail and a curved, broader dust tail.
function comet(s: vec2, v: vec4, key: number): vec4 {
  const dir = cometDir(key)
  const q = vec2(s - vec2(v.x, v.y))
  const along = dot(q, dir)
  const across = dot(q, vec2(-dir.y, dir.x))
  const dq = length(q)
  const coma = exp(-dq / 0.004) * 1.4 + exp(-dq / 0.02) * 0.35
  const t = max(along, 0)
  const wI = 0.002 + t * 0.035
  const ray = 0.6 + 0.4 * n2(vec2(t * 18 - time * 0.25, across / max(wI, 0.0005) * 1.3 + key))
  const ion = exp(-pow(across / wI, 2)) * exp(-t / 0.3) * ray * smoothstep(-0.01, 0.02, along)
  const bend = across - t * t * 0.35 * (h1(key + 4.4) > 0.5 ? 1 : -1)
  const wD = 0.004 + t * 0.11
  const dust = exp(-pow(bend / wD, 2)) * exp(-t / 0.22) * smoothstep(-0.01, 0.03, along)
  const rgb = vec3(vec3(0.5, 0.72, 1) * ion * 0.55 + vec3(1, 0.9, 0.74) * dust * 0.45 + vec3(0.88, 0.95, 1) * coma)
  const a = clamp((ion + dust + coma) * 0.5, 0, 1)
  return vec4(rgb, a)
}

// A spiral galaxy seen at a tilt: a warm bulge, blue-white arms with pink star
// forming knots, dark dust lanes along the arms' inner edges.
function galaxy(d0: vec2, sd: number): vec4 {
  const roll = h1(sd + 1.1) * 3.14159265
  const incl = mix(0.3, 0.75, h1(sd + 2.2))
  const x = d0.x * cos(roll) + d0.y * sin(roll)
  const y = (-d0.x * sin(roll) + d0.y * cos(roll)) / incl
  const rg = length(vec2(x, y))
  if (rg > 1.4) {
    return vec4(0)
  }
  const phi = atan(y, x + 0.000001) + time * 0.002
  const lr = log(rg + 0.03)
  const wind = 2 * phi - 4.2 * lr
  const arm = pow(0.5 + 0.5 * cos(wind), 3)
  const clump = fbm2(vec2(x * 7 + sd, y * 7))
  const disk = exp(-rg * 3.2)
  const bulge = exp(-rg * 13) * 1.4
  const lane = smoothstep(0.55, 0.9, 0.5 + 0.5 * cos(wind + 0.7)) * exp(-rg * 2.2) * smoothstep(0.08, 0.25, rg)
  const knots = smoothstep(0.72, 0.85, n2(vec2(x * 40 + sd, y * 40))) * arm * smoothstep(0.15, 0.4, rg)
  let c = vec3(vec3(1, 0.84, 0.64) * bulge + vec3(0.72, 0.8, 1) * disk * (0.25 + 0.9 * arm) * (0.6 + 0.6 * clump))
  c = vec3(c * (1 - lane * 0.75) + vec3(1, 0.45, 0.62) * knots * disk * 1.2)
  const glow = vec3(c * 0.35 * smoothstep(1.4, 1.0, rg))
  return vec4(glow, clamp(lane * 0.4 + bulge * 0.3, 0, 0.6))
}

// A planetary nebula: a glowing shell, teal inside and red at the rim, with
// fine filaments and a faint white dwarf at the center.
function shell(d0: vec2, sd: number): vec4 {
  const e = vec2(d0 * vec2(1, 1.18))
  const rr = length(e)
  if (rr > 1.3) {
    return vec4(0)
  }
  const fil = fbm2(vec2(e * 6 + sd))
  const wisp = fbm2(vec2(e * 14 + sd + 5))
  const shellI = exp(-pow((rr - 0.55 - (fil - 0.5) * 0.12) / 0.16, 2)) * (0.55 + 0.6 * wisp)
  const inner = exp(-rr * 3.5) * 0.5 * (0.7 + 0.3 * fil)
  const halo = exp(-rr * 2.2) * 0.08 * fil
  let c = mix(vec3(0.2, 0.75, 0.78), vec3(1, 0.32, 0.25), smoothstep(0.35, 0.72, rr))
  c = vec3(c * (shellI + halo) + vec3(0.35, 0.85, 0.85) * inner)
  const dwarf = exp(-rr * rr * 4000) * 2
  c = vec3(c * 0.6 + vec3(0.9, 0.95, 1) * dwarf)
  return vec4(c, clamp(shellI * 0.15, 0, 0.3))
}

function moonGeo(i: number, key: number, R: number): vec4 {
  const ph = time * (0.035 + h1(key + i * 5.3) * 0.04) / (1 + i * 0.6) + h1(key + i * 2.9) * TAU
  const a = orbitOf(i, key)
  const mr = clamp(mix(0.06, 0.2, h1(key + i * 7.7)), 0.02 / R, 0.4)
  return vec4(cos(ph) * a, sin(ph) * a * 0.16, mr, sin(ph) < 0 ? 1 : 0)
}

function visitor(s: vec2, hgt: number, v: vec4, key: number, sd: number): vec4 {
  const ty = v.w
  const L = sunOf(key)
  const R = v.z
  const d = vec2((s - vec2(v.x, v.y)) / R)
  const rr = dot(d, d)
  const aa = 1.3 / (R * hgt * 2)

  if (ty > 2.5 && ty < 3.5) {
    // Asteroid: a tumbling lumpy outline over the rock map.
    const a1 = time * (0.15 + h1(key + 3.3) * 0.25) + key
    const a2 = time * 0.09 + key * 2
    const th = atan(d.y, d.x + 0.000001)
    const rad = 0.7 + 0.36 * rimProf.sample(vec2(th / TAU + 0.5 + h1(key + 0.9), 0.5)).r
    const r = sqrt(rr)
    const cov = smoothstep(rad, rad - aa * 1.5, r)
    if (cov <= 0) {
      return vec4(0)
    }
    const dn = vec2(d / rad)
    const n = vec3(normalize(vec3(dn.x, dn.y, sqrt(max(1 - dot(dn, dn), 0)) * 0.9 + 0.05)))
    const m = spin(n, a1, a2)
    const lm = spin(L, a1, a2)
    const uv = sph(m)
    const A = surfA.sample(uv)
    const hB = surfB.sample(uv).g
    const hL = surfB.sample(sph(vec3(normalize(m + lm * 0.01)))).g
    const micro = 0
    const dif = clamp(dot(n, L) + (hL - hB) * 70 + micro * 0.12, 0, 1)
    const col = vec3(vec3(A.r, A.g, A.b) * (pow(dif, 1.4) * 1.6 + 0.008))
    return vec4(col * cov, cov)
  }

  return world(ty, d, rr, L, key, sd, aa)
}

// ---- Spacecraft -------------------------------------------------------------
// Stations, probes, spent rocket stages, starships and wreckage, each built
// from boxes, cylinders and spheres and ray traced per pixel: sunlit, with
// self-shadowing, foil, solar cells, panel seams, lit windows and nav lights.
// Rows come in pairs: [center xyz, kind], [half sizes xyz (cylinders: radius,
// half length), material]. Kinds: 0 box, 1-3 cylinder along x/y/z, 4 sphere.
// Materials: 0 white hull, 1 gold foil, 2 solar cells, 3 radiator, 4 dark metal,
// 5 dish, 6 ship plating, 7 engine, 8 rocket paint.
const PARTS = table([
  // Station (0, 12 parts)
  [0, 0, 0, 0], [0.98, 0.035, 0.035, 4],
  [0, -0.09, 0, 3], [0.085, 0.34, 0, 0],
  [0, -0.09, 0.36, 4], [0.1, 0, 0, 0],
  [0, -0.09, 0.36, 1], [0.07, 0.2, 0, 0],
  [0, -0.09, -0.45, 3], [0.075, 0.11, 0, 1],
  [0, -0.2, 0.02, 2], [0.04, 0.06, 0, 0],
  [0.58, 0, 0, 0], [0.15, 0.004, 0.36, 2],
  [0.88, 0, 0, 0], [0.13, 0.004, 0.36, 2],
  [-0.58, 0, 0, 0], [0.15, 0.004, 0.36, 2],
  [-0.88, 0, 0, 0], [0.13, 0.004, 0.36, 2],
  [0.3, -0.045, -0.16, 0], [0.09, 0.003, 0.11, 3],
  [-0.3, -0.045, -0.16, 0], [0.09, 0.003, 0.11, 3],
  // Deep-space probe with a big dish and long booms (12, 8)
  [0, 0.05, 0, 2], [0.38, 0.025, 0, 5],
  [0, 0.17, 0, 2], [0.015, 0.1, 0, 4],
  [0, -0.06, 0, 0], [0.15, 0.06, 0.15, 1],
  [-0.55, -0.07, 0.05, 1], [0.012, 0.5, 0, 4],
  [0.4, -0.08, -0.05, 1], [0.012, 0.26, 0, 4],
  [0.72, -0.08, -0.05, 1], [0.04, 0.1, 0, 4],
  [0.05, -0.09, -0.4, 3], [0.012, 0.28, 0, 4],
  [0.05, -0.1, -0.7, 0], [0.06, 0.045, 0.05, 4],
  // Comms satellite (20, 7)
  [0, 0, 0, 0], [0.17, 0.17, 0.24, 1],
  [0.72, 0, 0, 0], [0.48, 0.004, 0.17, 2],
  [-0.72, 0, 0, 0], [0.48, 0.004, 0.17, 2],
  [0, 0, 0, 1], [0.014, 0.25, 0, 4],
  [0, 0, 0.28, 3], [0.17, 0.02, 0, 5],
  [0.1, 0.2, 0.08, 2], [0.08, 0.012, 0, 5],
  [0, 0.175, -0.08, 0], [0.15, 0.004, 0.12, 3],
  // Space telescope (27, 4)
  [0, 0, 0.05, 3], [0.17, 0.55, 0, 0],
  [0, 0, -0.6, 3], [0.19, 0.08, 0, 1],
  [0.32, 0, -0.15, 0], [0.13, 0.004, 0.3, 2],
  [-0.32, 0, -0.15, 0], [0.13, 0.004, 0.3, 2],
  // Spent rocket stage (31, 4)
  [0.05, 0, 0, 1], [0.17, 0.72, 0, 8],
  [0.84, 0, 0, 1], [0.168, 0.07, 0, 4],
  [-0.72, 0, 0, 1], [0.15, 0.05, 0, 4],
  [-0.86, 0, 0, 1], [0.11, 0.1, 0, 4],
  // Starship (35, 11)
  [0, 0, 0, 0], [0.62, 0.06, 0.07, 6],
  [0.72, 0, 0, 0], [0.2, 0.11, 0.16, 6],
  [0.96, 0, 0, 0], [0.05, 0.07, 0.1, 6],
  [-0.62, 0, 0, 0], [0.2, 0.13, 0.22, 6],
  [-0.25, 0, 0, 1], [0.15, 0.08, 0, 4],
  [-0.86, 0, 0.11, 1], [0.065, 0.05, 0, 7],
  [-0.86, 0, -0.11, 1], [0.065, 0.05, 0, 7],
  [-0.5, 0.19, 0, 0], [0.16, 0.07, 0.015, 6],
  [0.25, -0.1, 0, 0], [0.26, 0.04, 0.12, 4],
  [-0.15, 0, 0.25, 0], [0.2, 0.004, 0.16, 3],
  [-0.15, 0, -0.25, 0], [0.2, 0.004, 0.16, 3],
  // Shuttle (46, 3)
  [0, 0, 0, 0], [0.55, 0.13, 0.22, 0],
  [0.5, 0.04, 0, 0], [0.12, 0.08, 0.13, 4],
  [-0.6, 0, 0, 1], [0.09, 0.06, 0, 7],
])

function rotY(p: vec3, a: number): vec3 {
  return vec3(cos(a) * p.x + sin(a) * p.z, p.y, cos(a) * p.z - sin(a) * p.x)
}
function rotX(p: vec3, a: number): vec3 {
  return vec3(p.x, cos(a) * p.y - sin(a) * p.z, sin(a) * p.y + cos(a) * p.z)
}
function rotZ(p: vec3, a: number): vec3 {
  return vec3(cos(a) * p.x - sin(a) * p.y, sin(a) * p.x + cos(a) * p.y, p.z)
}
// Object frame to view, and back.
const orient = (p: vec3, g: vec3) => rotZ(rotX(rotY(p, g.x), g.y), g.z)
const unorient = (p: vec3, g: vec3) => rotY(rotX(rotZ(p, -g.z), -g.y), -g.x)

// A part's center and kind. Wreckage knocks some parts askew; a fragment
// (frag 1 white, 2 plating) is three plates made from its key.
function partA(off: number, i: number, key: number, wreck: number, frag: number): vec4 {
  if (frag > 0.5) {
    if (i < 0.5) {
      return vec4(0, 0, 0, 0)
    }
    return vec4((h1(key + i * 3.1) - 0.5) * 0.9, (h1(key + i * 5.7) - 0.5) * 0.35, (h1(key + i * 7.3) - 0.5) * 0.7, 0)
  }
  const a = PARTS.at((off + i) * 2)
  if (wreck > 0.5 && i > 0.5 && h1(key + i * 2.3 + 0.5) < 0.5) {
    return vec4(a.x + (h1(key + i * 1.1) - 0.5) * 0.25, a.y + (h1(key + i * 1.9) - 0.5) * 0.25, a.z + (h1(key + i * 2.7) - 0.5) * 0.25, a.w)
  }
  return a
}
function partB(off: number, i: number, key: number, wreck: number, frag: number): vec4 {
  if (frag > 0.5) {
    const sc = i < 0.5 ? 1 : 0.55
    const m = frag > 1.5 ? 6 : i > 1.5 && h1(key + 9.9) < 0.4 ? 2 : 0
    return vec4(mix(0.35, 0.9, h1(key + i * 4.3 + 1)) * sc, mix(0.02, 0.1, h1(key + i * 6.1 + 2)) * sc, mix(0.15, 0.5, h1(key + i * 8.9 + 3)) * sc, m)
  }
  const b = PARTS.at((off + i) * 2 + 1)
  if (wreck > 0.5 && i > 0.5 && h1(key + i * 1.3 + 0.2) < 0.28) {
    return vec4(b.x, b.y, b.z, -1)
  }
  if (wreck > 0.5 && b.w > 1.5 && b.w < 2.5) {
    // Torn solar wings.
    return vec4(b.x, b.y, b.z * mix(0.35, 1, h1(key + i * 3.7)), b.w)
  }
  return b
}

// Ray against one part: (t, normal), t huge on a miss.
function hitPart(ro: vec3, rd: vec3, pa: vec4, pb: vec4): vec4 {
  const miss = vec4(1000000, 0, 0, 1)
  if (pb.w < -0.5) {
    return miss
  }
  const o = vec3(ro - vec3(pa.x, pa.y, pa.z))
  const k = pa.w
  if (k < 0.5) {
    const inv = vec3(1 / (rd.x + 0.0000001), 1 / (rd.y + 0.0000001), 1 / (rd.z + 0.0000001))
    const hb = vec3(pb.x, pb.y, pb.z)
    const t1 = vec3((vec3(0) - hb - o) * inv)
    const t2 = vec3((hb - o) * inv)
    const tn = vec3(min(t1, t2))
    const tf = vec3(max(t1, t2))
    const t0 = max(max(tn.x, tn.y), tn.z)
    const t9 = min(min(tf.x, tf.y), tf.z)
    if (t9 < max(t0, 0)) {
      return miss
    }
    const n = tn.x >= t0 ? vec3(rd.x > 0 ? -1 : 1, 0, 0) : tn.y >= t0 ? vec3(0, rd.y > 0 ? -1 : 1, 0) : vec3(0, 0, rd.z > 0 ? -1 : 1)
    return vec4(t0, n.x, n.y, n.z)
  }
  if (k > 3.5) {
    const b = dot(o, rd)
    const c = dot(o, o) - pb.x * pb.x
    const disc = b * b - c
    if (disc < 0) {
      return miss
    }
    const t = 0 - b - sqrt(disc)
    if (t < 0) {
      return miss
    }
    const n = vec3(normalize(o + rd * t))
    return vec4(t, n.x, n.y, n.z)
  }
  const ax = k < 1.5 ? vec3(1, 0, 0) : k < 2.5 ? vec3(0, 1, 0) : vec3(0, 0, 1)
  const oa = dot(o, ax)
  const ra = dot(rd, ax)
  const orr = vec3(o - ax * oa)
  const rrr = vec3(rd - ax * ra)
  const a = dot(rrr, rrr)
  const b = dot(orr, rrr)
  const c = dot(orr, orr) - pb.x * pb.x
  let c0 = -1000000
  let c1 = 1000000
  if (a > 0.0000001) {
    const disc = b * b - a * c
    if (disc < 0) {
      return miss
    }
    c0 = (0 - b - sqrt(disc)) / a
    c1 = (sqrt(disc) - b) / a
  } else if (c > 0) {
    return miss
  }
  let s0 = -1000000
  let s1 = 1000000
  if (abs(ra) > 0.0000001) {
    const ta = (0 - pb.y - oa) / ra
    const tb = (pb.y - oa) / ra
    s0 = min(ta, tb)
    s1 = max(ta, tb)
  } else if (abs(oa) > pb.y) {
    return miss
  }
  const t0 = max(c0, s0)
  const t9 = min(c1, s1)
  if (t9 < max(t0, 0)) {
    return miss
  }
  const n = c0 > s0 ? vec3(normalize(orr + rrr * t0)) : vec3(ax * (ra > 0 ? -1 : 1))
  return vec4(t0, n.x, n.y, n.z)
}

function shadowOf(p: vec3, Lo: vec3, set: vec2, key: number, wreck: number, frag: number): number {
  let lit = 1
  for (const i of range(8)) {
    if (i < set.y) {
      const h = hitPart(p, Lo, partA(set.x, i, key, wreck, frag), partB(set.x, i, key, wreck, frag))
      if (h.x < 100) {
        lit = 0
      }
    }
  }
  return lit
}

// A thin grid line at whole numbers of x, w wide, faded when cells get tiny.
function gridLine(x: number, w: number): number {
  return 1 - smoothstep(0, w, min(fract(x), 1 - fract(x)))
}
function seams(p: vec3, n: vec3, f: number, pt: number): number {
  const w = max(pt * f * 0.9, 0.03)
  const amp = smoothstep(0.4, 0.12, pt * f)
  const s = max(max(gridLine(p.x * f, w) * (1 - abs(n.x)), gridLine(p.y * f, w) * (1 - abs(n.y))), gridLine(p.z * f, w) * (1 - abs(n.z)))
  return s * amp
}

function shadeCraft(m: number, n0: vec3, p: vec3, Lo: vec3, V: vec3, sh: number, key: number, wreck: number, pt: number): vec3 {
  let alb = vec3(0.7)
  let n = n0
  let ks = 0.25
  let shin = 30
  let spc = vec3(1)
  let em = vec3(0)
  if (m < 0.5) {
    alb = vec3(vec3(0.72) * (0.92 + 0.08 * h3(vec3(floor(p * 14)))) * (1 - 0.4 * seams(p, n, 14, pt)))
  } else if (m < 1.5) {
    // Crinkled foil: a jittered normal gives the tiny sharp glints.
    const j = vec3(n3(vec3(p * 45)), n3(vec3(p * 45 + 7)), n3(vec3(p * 45 + 13)))
    n = vec3(normalize(n + (j - vec3(0.5)) * 0.7))
    alb = vec3(0.72, 0.5, 0.16)
    ks = 1.1
    shin = 70
    spc = vec3(1, 0.8, 0.45)
  } else if (m < 2.5) {
    if (n.y > 0) {
      const cell = max(gridLine(p.x * 26, max(pt * 26, 0.05)), gridLine(p.z * 26, max(pt * 26, 0.05))) * smoothstep(0.5, 0.15, pt * 26)
      alb = vec3(mix(vec3(0.02, 0.03, 0.08), vec3(0.45, 0.46, 0.5), cell * 0.55))
      ks = 1.6
      shin = 220
      spc = vec3(0.75, 0.85, 1)
    } else {
      alb = vec3(0.45)
    }
  } else if (m < 3.5) {
    alb = vec3(vec3(0.8) * (1 - 0.12 * gridLine(p.x * 40, max(pt * 40, 0.08)) * smoothstep(0.5, 0.15, pt * 40)))
    ks = 0.12
    shin = 12
  } else if (m < 4.5) {
    alb = vec3(vec3(0.16 + 0.05 * h3(vec3(floor(p * 20)))) * (0.75 + 0.25 * seams(p, n, 22, pt)))
    ks = 0.5
    shin = 40
  } else if (m < 5.5) {
    alb = vec3(0.8)
    ks = 0.3
    shin = 25
  } else if (m < 6.5) {
    alb = vec3(vec3(0.34, 0.35, 0.38) * (0.85 + 0.15 * h3(vec3(floor(p * vec3(9, 16, 9)) + key))) * (1 - 0.45 * seams(p, n, 10, pt)))
    ks = 0.35
    shin = 35
    if (abs(n.z) > 0.7 && wreck < 0.5) {
      // Deck rows of windows, some lit.
      const g = vec2(p.x * 40, p.y * 30)
      const cid = vec2(floor(g))
      const lit = h2(cid + vec2(key, 3)) < 0.42 && mod(cid.y, 3) < 0.5 ? 1 : 0
      const inW = smoothstep(0.28, 0.33, fract(g.x)) * smoothstep(0.72, 0.67, fract(g.x)) * smoothstep(0.3, 0.38, fract(g.y)) * smoothstep(0.7, 0.62, fract(g.y))
      em = vec3(vec3(1, 0.78, 0.5) * lit * inW * 1.8 * smoothstep(0.5, 0.2, pt * 40))
    }
  } else if (m < 7.5) {
    alb = vec3(0.12)
    ks = 0.5
    shin = 40
    if (n.x < -0.5 && wreck < 0.5) {
      em = vec3(0.75, 0.88, 1) * 4
    }
  } else {
    // Rocket paint, sooty toward the engine and sun-faded in a band.
    alb = vec3(vec3(0.74) * mix(0.3, 1, smoothstep(-0.75, -0.15, p.x)) * (p.x > 0.32 && p.x < 0.4 ? 0.7 : 1))
    ks = 0.2
    shin = 20
  }
  if (wreck > 0.5) {
    const sc = smoothstep(0.45, 0.75, n3(vec3(p * 6 + key)))
    alb = vec3(alb * (1 - 0.8 * sc))
    em = vec3(em + vec3(1, 0.36, 0.08) * smoothstep(0.8, 0.9, n3(vec3(p * 14 + key + time * 0.3))) * sc * 2.2)
  }
  const dif = max(dot(n, Lo), 0) * sh
  const r = vec3(n * (2 * dot(n, Lo)) - Lo)
  const spec = dot(n0, Lo) > 0 ? pow(max(dot(r, V), 0), shin) * ks * sh : 0
  return vec3(alb * (dif * 1.5 + 0.012) + spc * spec * 1.5 + em)
}

const blinkOf = (ph: number, key: number) => (fract(time * 0.55 + ph + key) < 0.07 ? 1 : 0)

// A glow at a craft point (view frame, object units), hidden behind the hull.
function glowAt(d: vec2, pv: vec3, zh: number, w: number): number {
  const vis = pv.z > zh - 0.03 ? 1 : 0
  const q = vec2(d - vec2(pv.x, pv.y))
  const r2 = dot(q, q)
  return vis * (exp(-r2 / (w * w)) + exp(-r2 / (w * w * 40)) * 0.1)
}

// kind: 0 station, 1 probe, 2 rocket stage, 3 starship, 4 shuttle, 5 fragment.
const ov = (p: vec3, ex: vec3, ey: vec3, ez: vec3) => vec3(ex * p.x + ey * p.y + ez * p.z)

function craft(s: vec2, c: vec2, R: number, hgt: number, set: vec2, g: vec3, key: number, wreck: number, frag: number, kind: number): vec4 {
  const d = vec2((s - c) / R)
  const pt = 1 / (R * hgt)
  // The object's axes in the view frame, built once.
  const ex = orient(vec3(1, 0, 0), g)
  const ey = orient(vec3(0, 1, 0), g)
  const ez = orient(vec3(0, 0, 1), g)
  const L = sunOf(key)
  const Lo = vec3(dot(L, ex), dot(L, ey), dot(L, ez))
  const V = vec3(ex.z, ey.z, ez.z)
  const rd = vec3(0 - ex.z, 0 - ey.z, 0 - ez.z)
  let col = vec3(0)
  let cov = 0
  let zh = -100
  {
    const ro = vec3(d.x * ex.x + d.y * ex.y + 4 * ex.z, d.x * ey.x + d.y * ey.y + 4 * ey.z, d.x * ez.x + d.y * ez.y + 4 * ez.z)
    let bt = 1000000
    let bn = vec3(0, 0, 1)
    let bm = 0
    if (frag > 0.5) {
      for (const i of range(3)) {
        const pb = partB(0, i, key, 0, frag)
        const h = hitPart(ro, rd, partA(0, i, key, 0, frag), pb)
        if (h.x < bt) {
          bt = h.x
          bn = vec3(h.y, h.z, h.w)
          bm = pb.w
        }
      }
    } else {
      for (const i of range(12)) {
        if (i < set.y) {
          const pb = partB(set.x, i, key, wreck, 0)
          const h = hitPart(ro, rd, partA(set.x, i, key, wreck, 0), pb)
          if (h.x < bt) {
            bt = h.x
            bn = vec3(h.y, h.z, h.w)
            bm = pb.w
          }
        }
      }
    }
    if (bt < 100) {
      const p = vec3(ro + rd * bt)
      const sh = 1
      col = vec3(shadeCraft(bm, bn, p, Lo, V, sh, key, wreck, pt))
      cov = 1
      zh = max(zh, 4 - bt)
    }
  }
  let glow = vec3(0)
  const w = max(pt * 1.3, 0.008)
  if (kind < 0.5 && wreck < 0.5) {
    glow = vec3(glow + vec3(1, 0.15, 0.1) * glowAt(d, ov(vec3(1, 0, 0), ex, ey, ez), zh, w) * blinkOf(0, key))
    glow = vec3(glow + vec3(0.2, 1, 0.35) * glowAt(d, ov(vec3(-1, 0, 0), ex, ey, ez), zh, w) * blinkOf(0.5, key))
    glow = vec3(glow + vec3(1) * glowAt(d, ov(vec3(0, -0.27, 0.02), ex, ey, ez), zh, w) * blinkOf(0.25, key) * 1.5)
  } else if (kind > 2.5 && kind < 4.5 && wreck < 0.5) {
    const ship = kind < 3.5 ? 1 : 0
    const e1 = ov(vec3(ship > 0.5 ? -0.92 : -0.67, 0, ship > 0.5 ? 0.11 : 0), ex, ey, ez)
    const e2 = ov(vec3(-0.92, 0, -0.11), ex, ey, ez)
    const back = vec3(ov(vec3(-1, 0, 0), ex, ey, ez))
    const ec = vec3(0.6, 0.8, 1)
    // Engine glow and a faint wake behind it.
    for (const j of range(2)) {
      if (j < 0.5 || ship > 0.5) {
        const e = j < 0.5 ? e1 : e2
        glow = vec3(glow + ec * glowAt(d, e, zh, w * 1.6) * 2.2)
        const ab = vec2(back.x, back.y) * 0.7
        const q = vec2(d - vec2(e.x, e.y))
        const t = clamp(dot(q, ab) / max(dot(ab, ab), 0.0001), 0, 1)
        const dq = vec2(q - ab * t)
        glow = vec3(glow + ec * exp(-dot(dq, dq) / (w * w * 9)) * (1 - t) * 0.5 * (e.z > zh - 0.03 ? 1 : 0))
      }
    }
    if (ship > 0.5) {
      glow = vec3(glow + vec3(1) * glowAt(d, ov(vec3(1.01, 0, 0), ex, ey, ez), zh, w) * blinkOf(0, key) * 1.6)
      glow = vec3(glow + vec3(1, 0.15, 0.1) * glowAt(d, ov(vec3(-0.5, 0.27, 0), ex, ey, ez), zh, w) * blinkOf(0.4, key))
      glow = vec3(glow + vec3(1, 0.15, 0.1) * glowAt(d, ov(vec3(-0.15, 0, 0.42), ex, ey, ez), zh, w) * 0.5)
      glow = vec3(glow + vec3(0.2, 1, 0.35) * glowAt(d, ov(vec3(-0.15, 0, -0.42), ex, ey, ez), zh, w) * 0.5)
    }
  }
  const gl = (glow.x + glow.y + glow.z) / 3
  return vec4(col + glow, clamp(cov + gl * 0.6, 0, 1))
}

function shipAng(key: number): vec3 {
  return vec3(3.14159 + (h1(key + 2.2) - 0.5) * 0.7, mix(0.15, 0.45, h1(key + 3.3)), (h1(key + 4.4) - 0.5) * 0.3)
}

// Shuttles leave the starship's hangar in waves, one every 52 s. In some waves the
// four form up in a diamond below the ship and then fly on ahead of it together;
// in others they leave one at a time, well apart, each turning its own way (never
// more than about 57 degrees off the ship's heading) and burning off alone.
// shuttleWave: (age since this shuttle left the hangar, time into the wave, formation?, which shuttle).
function shuttleWave(inst: number, key: number, lt: number): vec4 {
  const P = 52
  const w = floor((lt - 26) / P)
  const wt = lt - 26 - w * P
  const i = inst - 3
  const wk = key + w * 7.31
  const form = h1(wk + 0.5) < 0.55 ? 1 : 0
  const t0 = form > 0.5 ? i * 2.4 : i * 12 + h1(wk + i * 1.9) * 3
  return vec4(wt - t0, wt, form, i)
}

// Where a shuttle is, from the ship's centre in ship sizes, which way its nose points on
// screen, and how hard its engines burn (-1: not out).
function shuttleFly(inst: number, key: number, lt: number): vec4 {
  const sw = shuttleWave(inst, key, lt)
  const a = sw.x
  const i = sw.w
  const g = shipAng(key)
  const nose = orient(vec3(1, 0, 0), g)
  const ahead = atan(nose.y, nose.x + 0.000001)
  const fw = vec2(normalize(vec2(nose.x, nose.y + 0.000001)))
  const up = vec2(0 - fw.y, fw.x)
  const dn = orient(vec3(0, -1, 0), g)
  const down = vec2(normalize(vec2(dn.x, dn.y - 0.2)))
  const hv = orient(vec3(0.25, -0.16, 0), g)
  const mouth = vec2(hv.x, hv.y)
  // Easing out of the hangar on thrusters, nose still the ship's way.
  const drift = 0.32 * smoothstep(0, 6, a)
  let p = vec2(mouth + down * drift)
  let head = ahead
  let thr = 0.18 * smoothstep(0, 1, a) * (1 - smoothstep(4, 6, a))
  if (sw.z > 0.5) {
    // A diamond: leader, two on its flanks, one behind.
    const back = i < 0.5 ? 0 : i < 2.5 ? 1 : 2
    const side = i > 0.5 && i < 1.5 ? 1 : i > 1.5 && i < 2.5 ? -1 : 0
    const slot = vec2(fw * (0.2 - back * 0.26) + up * side * 0.24)
    const gather = smoothstep(2, 9, a)
    const T = sw.y - 15
    const s = T > 0 ? 0.016 * T * T : 0
    p = vec2(p + (slot - down * 0.1) * gather + fw * s)
    thr = max(thr, 0.3 * smoothstep(2, 4, a) * (1 - smoothstep(8, 10, a)))
    thr = max(thr, smoothstep(-0.5, 1.5, T))
  } else {
    // Each its own way: anywhere but back into the ship.
    const turn = (h1(key + i * 3.7 + floor((lt - 26) / 52) * 1.3) - 0.5) * 2
    const tgt = ahead + turn
    const k = smoothstep(3, 8, a)
    head = ahead + turn * k
    const T = a - 6.5
    const s = T > 0 ? 0.02 * T * T : 0
    p = vec2(p + vec2(cos(tgt), sin(tgt)) * s)
    thr = max(thr, 0.35 * smoothstep(3, 4, a) * (1 - smoothstep(6, 7, a)))
    thr = max(thr, smoothstep(6, 7.5, a))
  }
  return vec4(p, head, a > 0 && a < 48 ? thr : -1)
}

// A shuttle seen three-quarters on, its nose turned to a screen heading.
function shuttleAng(head: number): vec3 {
  const b = vec3(0.55, 0.3, 0)
  const n = orient(vec3(1, 0, 0), b)
  return vec3(b.x, b.y, head - atan(n.y, n.x + 0.000001))
}

// Where each of the twelve quads goes for a craft pass: center, object scale,
// shown. Quad 2 is the craft; the rest are wreck fragments, shuttles or the
// debris of a battle.
function craftGeo(inst: number, v: vec4, key: number, k: number, lt: number, asp: number): vec4 {
  const ty = v.w
  if (inst > 1.5 && inst < 2.5) {
    return vec4(v.x, v.y, v.z, 1)
  }
  const r = vec3(h1(key + inst * 1.37), h1(key + inst * 2.71), h1(key + inst * 3.93))
  if (ty < 13.5 && h1(key + 6.2) < 0.4) {
    // A wrecked station's debris cloud, spreading slowly.
    const spread = 1 + lt * 0.006
    return vec4(v.x + (r.x - 0.5) * 2.8 * v.z * spread, v.y + (r.y - 0.5) * 1.5 * v.z * spread, v.z * mix(0.04, 0.13, r.z), 1)
  }
  if (ty > 15.5 && ty < 16.5 && inst > 2.5 && inst < 6.5 && h1(key + 4.4) < 0.65) {
    // Shuttle traffic leaving the hangar.
    const f = shuttleFly(inst, key, lt)
    const x = v.x + f.x * v.z
    const y = v.y + f.y * v.z
    const off = abs(x) > asp * 0.5 + 0.05 || abs(y) > 0.55
    return vec4(x, y, v.z * 0.09, f.w > -0.5 && !off ? 1 : 0)
  }
  if (ty > 16.5) {
    // A battle's debris field, at many depths.
    const z = r.z
    const R = mix(0.01, 0.04, z * z)
    const dur = mix(85, 36, z)
    const st = 2 + h1(key + inst * 2.1 + 0.4) * max(SLOT - dur - 6, 0)
    const u = (lt - st) / dur
    const ext = R * 1.3 + 0.02
    const cx = mix(asp * 0.5 + ext, -asp * 0.5 - ext, u)
    const cy = (h1(k + inst * 3.3 + 0.6) - 0.5) * 0.85 + (h1(k + 0.8) - 0.5) * 0.25 * cx
    return vec4(cx, cy, R, u > 0 && u < 1 ? 1 : 0)
  }
  return vec4(0, 0, 0.01, 0)
}

function craftPaint(s: vec2, hgt: number, inst: number, v: vec4, key: number, k: number, lt: number, asp: number): vec4 {
  const ty = v.w
  const geo = craftGeo(inst, v, key, k, lt, asp)
  if (geo.w < 0.5) {
    return vec4(0)
  }
  // Choose the part set, attitude and condition, then trace once.
  let set = vec2(0, 3)
  let fk = key + inst * 7.1
  let g = vec3(time * (0.05 + h1(fk) * 0.12) + inst, time * 0.03 * h1(fk + 1) + inst * 2, inst)
  let wreck = 1
  let frag = ty > 16.5 ? 2 : 1
  let kind = 5
  if (inst > 1.5 && inst < 2.5) {
    fk = key
    frag = 0
    wreck = 0
    if (ty < 13.5) {
      set = vec2(0, 12)
      g = vec3(time * 0.015 + key, mix(0.3, 0.7, h1(key + 2.2)), (h1(key + 3.3) - 0.5) * 0.6)
      wreck = h1(key + 6.2) < 0.4 ? 1 : 0
      kind = 0
    } else if (ty < 14.5) {
      const p = h1(key + 3.1)
      set = p < 0.4 ? vec2(12, 8) : p < 0.75 ? vec2(20, 7) : vec2(27, 4)
      g = vec3(time * 0.01 + key, mix(-0.4, 0.6, h1(key + 2.2)), (h1(key + 3.3) - 0.5) * 0.8)
      kind = 1
    } else if (ty < 15.5) {
      set = vec2(31, 4)
      g = vec3(time * 0.06 + key, time * 0.023 + key * 2, 0.4)
      kind = 2
    } else if (ty < 16.5) {
      set = vec2(35, 11)
      g = shipAng(key)
      kind = 3
    } else {
      set = vec2(35, 11)
      g = vec3(time * 0.012 + key, 0.5 + time * 0.007, 0.3)
      wreck = 1
      kind = 3
    }
  } else if (ty > 15.5 && ty < 16.5) {
    fk = key
    set = vec2(46, 3)
    g = shuttleAng(shuttleFly(inst, key, lt).z)
    wreck = 0
    frag = 0
    kind = 4
  }
  return craft(s, vec2(geo.x, geo.y), geo.z, hgt, set, g, fk, wreck, frag, kind)
}

// ---- Nebula ---------------------------------------------------------------

function cloudOf(d: vec2, sd: number): vec4 {
  const e = vec2(d * vec2(0.8, 1.35))
  const mask = exp(-dot(e, e) * 1.3)
  if (mask < 0.01) {
    return vec4(0)
  }
  const tt = time * 0.006
  const q = vec2(fbm2(vec2(d * 1.6 + sd * 3 + tt)), fbm2(vec2(d * 1.6 + sd * 3 + 5.2 - tt)))
  const den = smoothstep(0.3, 0.85, fbm2(vec2(d * 2.2 + q * 2.2 + sd)))
  let c = mix(vec3(0.75, 0.12, 0.3), vec3(0.1, 0.45, 0.56), smoothstep(0.35, 0.7, q.x))
  c = mix(c, vec3(1, 0.68, 0.4), smoothstep(0.6, 0.95, den) * smoothstep(0.8, 0.15, length(d)))
  const dust = smoothstep(0.5, 0.76, fbm2(vec2(d * 4 + q * 3 + sd + 9))) * mask
  const glow = vec3(c * den * den * mask * 0.75 * (1 - dust * 0.85))
  return vec4(glow, dust * 0.8)
}

const nebula = buffer({ scale: 0.5, filter: 'linear' }, p => {
  const hgt = max(size.y, 1)
  const asp = size.x / hgt
  const s = vec2((p.point - size * 0.5) / hgt)
  const v = place(asp)
  const d = vec2((s - vec2(v.x, v.y)) / v.z)
  const sd = h1(slot().x + 9.1) * 37
  if (v.w > 8.5 && v.w < 9.5) {
    return galaxy(d, sd)
  }
  if (v.w > 11.5 && v.w < 12.5) {
    return shell(d, sd)
  }
  if (v.w < 3.5 || v.w > 4.5) {
    return vec4(0)
  }
  return cloudOf(vec2((s - vec2(v.x, v.y)) / v.z), h1(slot().x + 9.1) * 37)
})

// ---- Sky ------------------------------------------------------------------

function stars(pt: vec2, cell: number, speed: number, dens: number, bright: number, streak: number, seed: number): vec3 {
  const q = vec2((pt + vec2(time * speed, 0)) / cell)
  const id = vec2(floor(q) + vec2(opened(), 0))
  const f = vec2(fract(q) - 0.5)
  const ha = h2(vec2(id + seed))
  if (ha > dens) {
    return vec3(0)
  }
  const hb = h2(vec2(id + seed + 1.3))
  const hc = h2(vec2(id + seed + 2.7))
  const hd = h2(vec2(id + seed + 4.1))
  const off = vec2((vec2(hb, hc) - 0.5) * 0.6)
  const dv = vec2((f - off) * cell)
  const e = vec2(dv.x / streak, dv.y)
  const r2 = dot(e, e)
  const mag = (pow(hd, 4) * 0.85 + 0.15) * bright
  const tw = 0.82 + 0.18 * sin(time * (0.6 + hb * 2) + hc * 40)
  let tint = mix(vec3(1, 0.76, 0.56), vec3(0.7, 0.8, 1), hc)
  tint = mix(tint, vec3(1), 0.45)
  const core = exp(-r2 * 1.4) * tw
  const glow = exp(-sqrt(r2) * 0.7) * 0.07 * pow(hd, 3) * bright
  return vec3(tint * (core * mag + glow))
}

// A faint Milky Way: a diagonal glow of unresolved stars, a warm core and dark
// dust lanes, drifting slower than the farthest stars.
function milkyWay(pt: vec2, uv: vec2): vec3 {
  const g = vec2(pt + vec2(time * 1.2 + opened() * 9, 0))
  const across = uv.y - 0.58 + 0.32 * (uv.x - 0.5)
  const band = exp(-across * across * 14)
  if (band < 0.02) {
    return vec3(0)
  }
  const cloud = fbm2(vec2(g * 0.0028))
  const lanes = smoothstep(0.45, 0.7, fbm2(vec2(g * 0.006 + 31))) * exp(-across * across * 60)
  const grain = n2(vec2(g * 0.9)) * n2(vec2(g * 0.37 + 7))
  const coreX = fract(g.x * 0.00025 + 0.3)
  const core = exp(-pow((coreX - 0.5) * 5, 2))
  const warm = vec3(mix(vec3(0.55, 0.5, 0.75), vec3(1, 0.8, 0.6), core))
  const glow = band * (0.35 + 0.65 * cloud) * (1 - lanes * 0.8) * (0.6 + core * 0.7)
  return vec3(warm * (glow * 0.078 + grain * glow * 0.115))
}

// Five quads: far moons, the world (or asteroid), near moons.
function quad(vertex: number, inst: number) {
  const hgt = max(size.y, 1)
  const asp = size.x / hgt
  const v = place(asp)
  const ty = v.w
  const key = slot().w
  const R = v.z
  let cx = v.x
  let cy = v.y
  let hx = 0
  let hy = 0
  let show = 0
  if (ty > 2.5 && ty < 3.5) {
    const g = astGeo(inst, slot().x, slot().y, asp)
    cx = g.x
    cy = g.y
    hx = g.z * 1.12
    hy = hx
    show = g.w
  } else if (ty > 6.5 && ty < 7.5) {
    hx = R * 6
    hy = hx
    show = inst > 1.5 && inst < 2.5 ? 1 : 0
  } else if (ty > 7.5 && ty < 8.5) {
    // The comet's quad runs from just ahead of the nucleus along its tail.
    const dir = cometDir(key)
    const c0 = CORNER.at(vertex)
    const along = mix(-0.05, 0.55, c0.x)
    const across = mix(-0.09, 0.09, c0.y)
    const px0 = v.x + dir.x * along - dir.y * across
    const py0 = v.y + dir.y * along + dir.x * across
    return { at: vec4(clamp(px0 * 2 / asp, -1.2, 1.2), clamp(py0 * 2, -1.2, 1.2), 0, 1), b: inst, hide: inst < 1.5 || inst > 2.5 }
  } else if (ty > 5.5 && ty < 6.5) {
    hx = R * 3.6
    hy = hx
    show = inst > 1.5 && inst < 2.5 ? 1 : 0
  } else if (ty > -0.5 && ty < 12.5 && (ty < 3.5 || (ty > 4.5 && ty < 5.5) || (ty > 9.5 && ty < 11.5))) {
    if (inst > 1.5 && inst < 2.5) {
      const rings = (ty > 0.5 && ty < 1.5) || (ty > 4.5 && ty < 5.5 && h1(key + 6.6) < 0.5)
      const tl = mix(0.12, 0.42, h1(key + 6.1))
      hx = rings ? 2.3 * R : 1.08 * R
      hy = rings ? max(1.08, 2.3 * tl + 0.7) * R : 1.08 * R
      show = 1
    } else {
      const i = inst < 1.5 ? inst : inst - 3
      const g = moonGeo(i, key, R)
      const want = inst > 2.5 ? 1 : 0
      if (i < moonsOf(ty, key) && abs(g.w - want) < 0.5) {
        cx = v.x + g.x * R
        cy = v.y + g.y * R
        hx = g.z * R * 1.1
        hy = hx
        show = 1
      }
    }
  }
  const c = CORNER.at(vertex)
  const x = clamp((cx + (c.x * 2 - 1) * hx) * 2 / asp, -1, 1)
  const y = clamp((cy + (c.y * 2 - 1) * hy) * 2, -1, 1)
  return { at: vec4(x, y, 0, 1), b: inst, hide: show < 0.5 }
}

function paintVisitor(sp: vec2, inst: number): vec4 {
  const hgt = max(size.y, 1)
  const s = vec2((sp - size * 0.5) / hgt)
  const v = place(size.x / hgt)
  const sl = slot()
  const key = sl.w
  let o = vec4(0)
  if (v.w > 2.5 && v.w < 3.5) {
    const g = astGeo(inst, sl.x, sl.y, size.x / hgt)
    o = visitor(s, hgt, vec4(g.x, g.y, g.z, 3), sl.x + inst * 0.37, 0)
  } else if (v.w > 6.5 && v.w < 7.5) {
    o = hole(s, hgt, v, key)
  } else if (v.w > 7.5 && v.w < 8.5) {
    o = comet(s, v, key)
  } else if (v.w > 5.5 && v.w < 6.5) {
    o = sun(vec2((s - vec2(v.x, v.y)) / v.z), key, 1.3 / (v.z * hgt * 2))
  } else if (inst > 1.5 && inst < 2.5) {
    o = visitor(s, hgt, v, key, h1(sl.x + 9.1) * 37)
  } else {
    const i = inst < 1.5 ? inst : inst - 3
    const g = moonGeo(i, key, v.z)
    const d = vec2((s - vec2(v.x, v.y)) / v.z)
    o = moon(vec2((d - vec2(g.x, g.y)) / g.z), sunOf(key), key + i * 13, 1.3 / (v.z * g.z * hgt * 2))
  }
  const c = vec3(vec3(o.r, o.g, o.b) / max(o.a, 0.0001))
  return vec4(vec3(1 - exp(c * -1.15)) * o.a, o.a)
}

const sky = buffer({ scale: 0.5, filter: 'linear' }, p => vec4(milkyWay(vec2(p.point), vec2(p.uv)), 1))

const visit = shapes({ count: 6, instances: 12, cover: 0.42, draw: 'triangles', blend: 'over' }, (v, i) => quad(v, i), sp => paintVisitor(vec2(sp.point), sp.b.x))

// Spacecraft get their own pass: they cost more per pixel but cover little.
function craftQuad(vertex: number, inst: number) {
  const hgt = max(size.y, 1)
  const asp = size.x / hgt
  const v = place(asp)
  const sl = slot()
  const g = craftGeo(inst, v, sl.w, sl.x, sl.y, asp)
  const ship = v.w > 15.5 && inst > 1.5 && inst < 2.5
  const shuttle = v.w > 15.5 && v.w < 16.5 && inst > 2.5 && inst < 6.5
  const hx = g.z * (ship ? 1.45 : shuttle ? 3.2 : 1.2)
  const hy = g.z * (ship ? 0.8 : shuttle ? 3.2 : 1.2)
  const sx = ship && v.w < 16.5 ? g.z * 0.3 : 0
  const c = CORNER.at(vertex)
  const x = clamp((g.x + sx + (c.x * 2 - 1) * hx) * 2 / asp, -1, 1)
  const y = clamp((g.y + (c.y * 2 - 1) * hy) * 2, -1, 1)
  return { at: vec4(x, y, 0, 1), b: inst, hide: g.w < 0.5 || v.w < 12.5 }
}
function paintCraft(sp: vec2, inst: number): vec4 {
  const hgt = max(size.y, 1)
  const s = vec2((sp - size * 0.5) / hgt)
  const v = place(size.x / hgt)
  const sl = slot()
  const o = craftPaint(s, hgt, inst, v, sl.w, sl.x, sl.y, size.x / hgt)
  const c = vec3(vec3(o.r, o.g, o.b) / max(o.a, 0.0001))
  return vec4(vec3(1 - exp(c * -1.15)) * o.a, o.a)
}
const crafts = shapes({ count: 6, instances: 12, cover: 0.1, draw: 'triangles', blend: 'over' }, (v, i) => craftQuad(v, i), sp => paintCraft(vec2(sp.point), sp.b.x))

const view = picture(p => {
  const pt = vec2(p.point)
  const uv = vec2(p.uv)
  const hgt = max(size.y, 1)
  const asp = size.x / hgt
  let col = vec3(mix(vec3(0.066, 0.018, 0.112), vec3(0.027, 0.01, 0.058), uv.y))
  const mw = sky.sample(uv)
  col = vec3(col + vec3(mw.r, mw.g, mw.b))
  col = vec3(col + stars(pt, 9, 2.5, 0.1, 0.5, 1, 0))
  col = vec3(col + stars(pt, 22, 8, 0.16, 0.85, 1.15, 17))
  col = vec3(col + stars(pt, 60, 30, 0.2, 1.3, 2.2, 31))
  col = vec3(col + stars(pt, 150, 95, 0.22, 1.5, 5.5, 47))
  const nb = nebula.sample(uv)
  col = vec3(col * (1 - nb.a) + vec3(nb.r, nb.g, nb.b))
  col = vec3(1 - exp(col * -1.15))
  return vec4(col, 1)
})

export default shader({ fps: 30, passes: [opening, surfA, surfB, paintA, paintB, ringProf, rimProf, nebula, sky, view, visit, crafts] })
