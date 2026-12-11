#!/usr/bin/env python3
"""Turns the Claude app's space.ts into Metal source (space.metal) for Space Desktop.
Usage: convert.py <space.ts> <space.metal>"""
import re, sys
src = open(sys.argv[1]).read()
src = re.sub(r"import \{.*?\} from 'claude-code/shader'\n", '', src, flags=re.S)
src = re.sub(r'//[^\n]*', '', src)
src = re.sub(r"import type .*\n", '', src)
# The app picks its own opening place in the sequence (Clock in main.swift).
src, n = re.subn(r'const offer = values\(.*?\nconst opened = .*?\n', '', src, flags=re.S)
assert n == 1, 'opening changed'
# The clock comes from the app in exact parts, so nothing jitters after days running.
src, n = re.subn(r'const T = time \+ 6\n\s*const n = floor\(T / SLOT\)\n\s*let lt = T - n \* SLOT\n\s*const k = n \+ opened\(\)', 'const k = slotK\n  const lt = slotT', src)
assert n == 1, 'slot() changed'
src, n = re.subn(r'const q = vec2\(\(pt \+ vec2\(time \* speed, 0\)\) / cell\)\n\s*const id = vec2\(floor\(q\) \+ vec2\(opened\(\), 0\)\)',
                 'const q = vec2(pt / cell + vec2(starShift(seed).x, 0))\n  const id = vec2(floor(q) + vec2(starShift(seed).y, 0))', src)
assert n == 1, 'stars() changed'
src, n = re.subn(r'pt \+ vec2\(time \* 1\.2 \+ opened\(\) \* 9, 0\)', 'pt + vec2(milkyShift, 0)', src)
assert n == 1, 'milkyWay() changed'

# Desktop-only touches: glows fade out before their quad ends, and craft cast shadows on themselves.
def patch(old, new):
    global src
    assert src.count(old) == 1, 'scene changed near: ' + old
    src = src.replace(old, new)
patch('return vec4(rgb, clamp(cov + glow * 0.6, 0, 1))', 'const fd = smoothstep(3.6, 2, r)\n  return vec4(rgb * fd, clamp(cov + glow * 0.6, 0, 1) * fd)')
patch('const a = clamp((ion + dust + coma) * 0.5, 0, 1)\n  return vec4(rgb, a)', 'const a = clamp((ion + dust + coma) * 0.5, 0, 1)\n  const fd = smoothstep(-0.05, -0.02, along) * smoothstep(0.55, 0.28, along) * smoothstep(0.09, 0.05, abs(across))\n  return vec4(rgb * fd, a * fd)')
# Everything man-made comes from crafts.py and craft.metal; only its path through the scene is kept.
for name in ('partA', 'partB', 'shadowOf', 'hitPart', 'gridLine', 'seams', 'shadeCraft', 'craft', 'craftPaint', 'paintCraft'):
    src, n = re.subn(r'function %s\(.*?\n\}\n' % name, '', src, flags=re.S)
    if n == 0: src, n = re.subn(r'const %s = \(.*\n' % name, '', src)
    assert n == 1, name
src, n = re.subn(r'const PARTS = table\(\[.*?\n\]\)\n', '', src, flags=re.S)
assert n == 1
src += '\nfunction stationTurn(key: number): vec3 {\n  return vec3(time * 0.015 + key, mix(0.3, 0.7, h1(key + 2.2)), (h1(key + 3.3) - 0.5) * 0.6)\n}\n'
patch('hide: g.w < 0.5 || v.w < 12.5 }', 'hide: g.w < 0.5 || v.w < 12.5 || (inst > 1.5 && inst < 2.5) }')
patch('R = mix(0.07, 0.16, r1)', 'R = mix(0.15, 0.27, r1)')
# The rest come closer too: there's now something to see.
patch('R = mix(0.05, 0.1, r1)\n', 'R = mix(0.1, 0.17, r1)\n')
patch('R = mix(0.05, 0.11, r1)\n', 'R = mix(0.09, 0.17, r1)\n')
patch('R = mix(0.09, 0.18, r1)\n', 'R = mix(0.16, 0.235, r1)\n')
patch('R = mix(0.08, 0.14, r1)\n', 'R = mix(0.13, 0.2, r1)\n')
# Asteroids have their own pass.
patch('show = g.w\n  } else if (ty > 6.5', 'show = 0\n  } else if (ty > 6.5')
# Finer streaks in the comet's tails.
patch('const ray = 0.6 + 0.4 * n2(vec2(t * 18 - time * 0.25, across / max(wI, 0.0005) * 1.3 + key))',
      'const iu = across / max(wI, 0.0005)\n  const ray = 0.35 + 0.4 * n2(vec2(t * 18 - time * 0.25, iu * 1.3 + key)) + 0.35 * n2(vec2(t * 30 - time * 0.5, iu * 4.2 + key + 7)) + 0.25 * n2(vec2(t * 46 - time * 0.8, iu * 9 + key + 13))')
patch('const dust = exp(-pow(bend / wD, 2)) * exp(-t / 0.22) * smoothstep(-0.01, 0.03, along)',
      'const bu = bend / wD\n  const dust = exp(-bu * bu) * exp(-t / 0.22) * smoothstep(-0.01, 0.03, along) * (0.62 + 0.4 * n2(vec2(bu * 4 + t * 9, t * 5 - time * 0.05 + key)) + 0.3 * n2(vec2(bu * 10 + t * 16, t * 9 - time * 0.09 + key + 4)))')
# Clouds get three more octaves of fine detail.
f = re.search(r'function fbm2\(.*?\n\}\n', src, re.S).group(0)
assert 'i < 5' in f
src = src.replace(f, f + f.replace('fbm2(', 'fbm2h(').replace('i < 5', 'i < 8'))
patch('smoothstep(0.3, 0.85, fbm2(', 'smoothstep(0.3, 0.85, fbm2h(')
patch('smoothstep(0.5, 0.76, fbm2(', 'smoothstep(0.5, 0.76, fbm2h(')
# The scene's own noise repeats as a weave far along the scroll; this one doesn't.
patch('const grain = n2(vec2(g * 0.9)) * n2(vec2(g * 0.37 + 7))', 'const grain = grit(vec2(g.x * 0.62 - g.y * 0.47, g.x * 0.47 + g.y * 0.62)) * grit(vec2(g.x * 0.23 + g.y * 0.31, g.y * 0.23 - g.x * 0.31))')
# Galaxies and supernova shells come closer; gas.metal draws them, and the clouds, as volumes.
patch('R = mix(0.2, 0.32, r1)', 'R = mix(0.34, 0.5, r1)')
patch('reach = 1.2\n', 'reach = 1.6\n')
patch('R = mix(0.2, 0.3, r1)', 'R = mix(0.26, 0.4, r1)')
patch('reach = 1.3\n', 'reach = 1.7\n')
# Ground texture finer than the surface map, on rocky and icy worlds.
patch('const micro = 0\n    const surfLit', 'const micro = ty < 0.5 || (ty > 1.5 && ty < 2.5) || (ty > 9.5 && ty < 10.5) ? (n3(vec3(m * 130)) + n3(vec3(m * 310)) * 0.7 - 0.85) * (ty < 0.5 ? 0.07 : 0.14) * (1 - B.b) : 0\n    const surfLit')
patch('const BANDS = 32', 'const BANDS = 64')

# The black hole, toned down (11 Dec 2026): it looked too well defined for a real one. The shadow's edge
# is soft, the photon ring faint and blurred, the lensed far side of the disc hugs the shadow instead of haloing it
# in neat rings, the disc is dimmer, dustier and patchy. Lensing keeps the haze's brightness (only bends it);
# only stars caught in the lens brighten. The black core is half the shadow, with the bent sky around it.
src, n = re.subn(r'function hole\(.*?\n\}\n', """function hole(s: vec2, hgt: number, v: vec4, key: number): vec4 {
  const R = v.z
  const d = vec2((s - vec2(v.x, v.y)) / R)
  const rr = max(dot(d, d), 0.0001)
  const r = sqrt(rr)
  const thetaE = 1.45
  const fade = 1 - smoothstep(3.6, 5.6, r)
  const src = vec2(d * (1 - thetaE * thetaE / rr))
  const look = vec2(mix(d, src, fade))
  const pt = vec2((vec2(v.x, v.y) + look * R) * hgt + size * 0.5)
  const mag = min(abs(1 / max(abs(1 - pow(thetaE / r, 4)), 0.1)), 2.2)
  const uvh = vec2(pt / size)
  const mwh = sky.sample(uvh)
  const haze = vec3(mix(vec3(0.066, 0.018, 0.112), vec3(0.027, 0.01, 0.058), uvh.y) + vec3(mwh.r, mwh.g, mwh.b))
  let col = vec3(haze + (skyAt(pt) - haze) * mix(1, max(mag, 0.6), fade * 0.85))
  const shadow = smoothstep(0.36, 0.6, r)
  col = vec3(col * shadow * shadow)
  const tilt = 0.17
  const x = d.x
  const y = d.y / tilt
  const rd = length(vec2(x, y))
  const phi = atan(y, x + 0.000001)
  const lt = slot().y
  const beam = pow(clamp(1 - 0.8 * x / max(rd, 0.001), 0.12, 2), 2.6)
  const hotC = vec3(mix(vec3(0.75, 0.34, 0.13), vec3(0.95, 0.78, 0.6), smoothstep(2.6, 1.3, rd)))
  const dust = 0.35 + 0.65 * smoothstep(0.3, 0.75, n2(vec2(phi * 3 + lt * 0.3 / pow(max(rd, 0.5), 1.5) + key * 1.7, rd * 0.9 + key)))
  const pa = atan(d.y, d.x + 0.000001)
  const arc = (0.55 + 0.45 * n2(vec2(pa * 3 + lt * 0.4 + key, r * 1.5))) * smoothstep(0.92, 1.12, r) * exp(-pow((r - 1.2) / 0.32, 2)) * 0.32
  col = vec3(col + hotC * arc * pow(abs(d.y) / r, 1.5) * dust)
  const ring = exp(-pow((r - 0.6) / 0.05, 2)) * 0.12
  col = vec3(col + vec3(0.9, 0.72, 0.55) * ring * (0.5 + 0.5 * dust))
  const sp = lt / pow(max(rd, 0.5), 1.5)
  const wisp = 0.5 + 0.35 * n2(vec2(phi * 6 + sp * 0.5 + key, rd * 1.1)) + 0.25 * n2(vec2(phi * 14 + sp * 0.8, rd * 2.4 + key))
  const disc = smoothstep(1.1, 1.7, rd) * smoothstep(4.4, 2.0, rd) * pow(1.3 / max(rd, 0.5), 2.2) * wisp * beam
  const front = y < 0 ? 1 : 0
  const seen = front > 0.5 ? 1 : smoothstep(0.55, 0.7, r)
  col = vec3(col + hotC * disc * seen * 0.6 * dust)
  const a = 1 - smoothstep(5.5, 5.95, r)
  return vec4(col * a, a)
}
""", src, flags=re.S)
assert n == 1, 'hole'

# Stars come from extra.metal: scattered freely, where the scene's own sit near the middle of grid squares.
src, n = re.subn(r'function stars\(.*?\n\}\n', '', src, flags=re.S)
assert n == 1
# The view leaves its stars to the app, which draws each as its own dot; only the black hole's lens still asks per pixel.
v = src.index('const view = picture(')
tail_, n = re.subn(r'  col = vec3\(col \+ stars\(.*\n', '', src[v:])
assert n == 4
src = src[:v] + tail_
# The Milky Way's clouds use the better random too.
f = re.search(r'function fbm2\(.*?\n\}\n', src, re.S).group(0)
src = src.replace(f, f + f.replace('fbm2(', 'fbmSky(').replace('n2(', 'grit('))
patch('const cloud = fbm2(vec2(g * 0.0028))', 'const cloud = fbmSky(vec2(g * 0.0028))')
patch('smoothstep(0.45, 0.7, fbm2(vec2(g * 0.006 + 31)))', 'smoothstep(0.45, 0.7, fbmSky(vec2(g * 0.006 + 31)))')

# Planets and moons: worlds.metal has the desktop's own. The scene's maps stay for rocks and stars.
for name in ('world', 'moon'):
    src, n = re.subn(r'function %s\(.*?\n\}\n' % name, '', src, flags=re.S)
    assert n == 1, name
for name in ('mapA', 'mapB'):
    patch('function %s(' % name, 'function %s0(' % name)
patch('return vec4(clamp(ringDensityRaw(rd, rg.x, rg.y, h1(slot().x + 9.1) * 37), 0, 1), 0, 0, 1)', 'return ringLine(p.uv)')
# Moons of ringed worlds circle outside the rings, in their plane.
patch('h1(key + i * 3.1 + 12.7) * 0.45', 'h1(key + i * 3.1 + 12.7) * 0.45 + (ringed(slot().z, key) ? (slot().z < 1.5 ? 0.85 : 0.45) : 0)')
patch('return vec4(cos(ph) * a, sin(ph) * a * 0.16, mr, sin(ph) < 0 ? 1 : 0)', """const rt = ringTilt(key)
  if (ringed(slot().z, key)) {
    const ox = cos(ph) * a
    const oy = sin(ph) * a * rt.x
    return vec4(ox * cos(rt.z) - oy * sin(rt.z), ox * sin(rt.z) + oy * cos(rt.z), mr, sin(ph) < 0 ? 1 : 0)
  }
  return vec4(cos(ph) * a, sin(ph) * a * 0.16, mr, sin(ph) < 0 ? 1 : 0)""")

import crafts
consts = [crafts.metal()]
src = re.sub(r'function strip\(.*?\n\}\n', '', src, flags=re.S)
src = re.sub(r'\bvertex\b', 'vtx', src)
def table(m):
    nums = re.findall(r'\[([^\[\]]+)\]', m.group(2))
    w = len(nums[0].split(','))
    body = ', '.join('float%d(%s)' % (w, r) for r in nums)
    consts.append('constant float%d %s_[%d] = {%s};' % (w, m.group(1), len(nums), body))
    consts.append('static float%d %s_at(float i) { return %s_[clamp(int(i), 0, %d)]; }' % (w, m.group(1), m.group(1), len(nums) - 1))
    return ''
src = re.sub(r'const (\w+) = table\(\[(.*?)\]\)\n', table, src, flags=re.S)
src = re.sub(r'\b(PARTS|CORNER)\.at\(', r'\1_at(', src)
def num(m):
    consts.append('constant float %s = %s;' % (m.group(1), m.group(2))); return ''
src = re.sub(r'^const ([A-Z]+) = ([\d.]+)$', num, src, flags=re.M)

# Passes: picture and buffers with a body become functions; the rest is the app's job.
src = re.sub(r'^export default .*$', '', src, flags=re.M)
src = re.sub(r'^const \w+ = shapes\(.*$', '', src, flags=re.M)
src = re.sub(r'^const \w+ = buffer\(\{[^}]*\}\)$', '', src, flags=re.M)
src = re.sub(r'^const sky = buffer\(\{[^}]*\}, p => (.*)\)$', r'function pass_sky(p: Pixel): vec4 {\n  return \1\n}', src, flags=re.M)
src = re.sub(r'^const (\w+) = (?:buffer\(\{[^}]*\}, |picture\()p => \{\n(.*?)^\}\)$', r'function pass_\1(p: Pixel): vec4 {\n\2}', src, flags=re.M | re.S)

T = {'number': 'float', 'vec2': 'float2', 'vec3': 'float3', 'vec4': 'float4', 'Pixel': 'Pixel'}
def params(p):
    out = []
    for a in filter(None, (x.strip() for x in p.split(','))):
        n, t = a.split(':'); out.append(T[t.strip()] + ' ' + n.strip())
    return ', '.join(out)
RET = {'h1': 'float', 'h2': 'float', 'h3': 'float', 'rot3': 'float3', 'orbitOf': 'float', 'detail': 'float', 'orient': 'float3', 'unorient': 'float3', 'blinkOf': 'float', 'ov': 'float3'}
src = re.sub(r'^const (\w+) = \(([^)]*)\) => (.*)$', lambda m: '%s %s(%s) {\n  return %s\n}' % (RET[m.group(1)], m.group(1), params(m.group(2)), m.group(3)), src, flags=re.M)
src = re.sub(r'^function (\w+)\(([^)]*)\)(?:: (\w+))? \{', lambda m: '%s %s(%s) {' % (T[m.group(3)] if m.group(3) else 'Corner', m.group(1), params(m.group(2))), src, flags=re.M)
def corner(m):
    h = re.search(r'hide: (.*)$', m.group(1)); b = re.search(r'\bb: (\w+)', m.group(1))
    at = re.match(r'at: (vec4\(.*?, 0, 1\))', m.group(1)).group(1)
    return 'return corner_(%s, %s, %s)' % (at, b.group(1) if b else '0', h.group(1) if h else 'false')
src = re.sub(r'return \{ (.*) \}$', corner, src, flags=re.M)

src = re.sub(r'for \(const (\w+) of range\((\d+)\)\)', r'for (float \1 = 0; \1 < \2; \1 += 1)', src)
src = re.sub(r'for \(let (\w+) = 0; \w+ < (\d+); \w+\+\+\)', r'for (float \1 = 0; \1 < \2; \1 += 1)', src)
src = re.sub(r'\bvec([234])\b', r'float\1', src)
src = re.sub(r'\b(const|let) ', 'auto ', src)
src = re.sub(r'\b(\w+)\.sample\(', r'tap_\1(', src)
for f in ('smoothstep', 'pow', 'sqrt', 'normalize', 'mod', 'atan', 'log'):
    src = re.sub(r'\b%s\(' % f, 'g_%s(' % f, src)
# Whole numbers are floats here.
def fl(s): return re.sub(r'(?<![\w.])(\d+(?:\.\d+)?)(?![\w.\]])', lambda m: (m.group(1) if '.' in m.group(1) else m.group(1) + '.0') + 'f', s)
src = fl(src)
consts = consts[:1] + [re.sub(r'= ([\d.]+);$', lambda m: '= %sf;' % (m.group(1) if '.' in m.group(1) else m.group(1) + '.0'), c) for c in consts[1:]]
# Semicolons: a statement ends at a line end unless the line opens or continues something.
out, depth = [], 0
lines = src.split('\n')
for i, l in enumerate(lines):
    s = l.rstrip(); nxt = next((x.strip() for x in lines[i + 1:] if x.strip()), '')
    depth += s.count('(') - s.count(')')
    if s.strip() and not s.endswith(('{', '}', ',', '(', '?', ':', '&&', '||', '+', '-', '*', '/', '=')) and depth == 0 and not re.match(r'[?:&|+*/]|- ', nxt):
        s += ';'
    out.append(s)
src = '\n'.join(out)

HEAD = open(__file__.replace('convert.py', 'head.metal')).read()
EXTRA = open(__file__.replace('convert.py', 'extra.metal')).read()
WORLDS = open(__file__.replace('convert.py', 'worlds.metal')).read()
EXTRA += open(__file__.replace('convert.py', 'craft.metal')).read() + open(__file__.replace('convert.py', 'gas.metal')).read() + open(__file__.replace('convert.py', 'strikes.metal')).read() + WORLDS + open(__file__.replace('convert.py', 'rocks.metal')).read()
TAIL = open(__file__.replace('convert.py', 'tail.metal')).read()
open(sys.argv[2], 'w').write(HEAD.replace('//CONSTS', '\n'.join(consts)) + src + EXTRA + TAIL)
