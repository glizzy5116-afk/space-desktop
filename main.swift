// Space Desktop: the starship-window scene, drawn live behind the desktop icons.
import AppKit
import IOKit.ps
import Metal
import QuartzCore
import ServiceManagement

struct Uniforms {
  var size = SIMD2<Float>(), res = SIMD2<Float>()
  var time: Float = 0, slotK: Float = 0, slotT: Float = 0, strip: Float = 0
  var starFrac = SIMD4<Float>(), starInt = SIMD4<Float>()
  var milkyShift: Float = 0, seed: Float = 0, pad1: Float = 0, pad2: Float = 0
  var skyGo = SIMD4<Float>()
}

let SLOT = 112.0, BANDS = 64, KEYS = 16384.0
/// The scene's clock, in doubles, so it stays smooth after weeks of running.
final class Clock {
  static let shared = Clock()
  var k: Double, t = 0.0, run = 0.0, last: CFTimeInterval?
  init() {
    // Each launch opens on a fresh stretch of the endless sequence.
    k = (Date().timeIntervalSince1970 / SLOT).rounded(.down).truncatingRemainder(dividingBy: KEYS)
    run = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100_000)
    // For testing: open on one visitor, part way through.
    if let s = ProcessInfo.processInfo.environment["SPACE_K"], let v = Double(s) { k = v; t = 35 }
  }
  var late = 0, worst = 0.0   // for SPACE_STATS: frames that came more than half a beat late
  func tick(_ now: CFTimeInterval) {
    if let l = last { let d = now - l; if d > 0.05 { late += 1 }; worst = max(worst, d) }
    if let l = last { let d = min(max(now - l, 0), 0.1); t += d; run += d }
    last = now
    if t >= SLOT { t -= SLOT; k = (k + 1).truncatingRemainder(dividingBy: KEYS) }
  }
  func next() { k = (k + 1).truncatingRemainder(dividingBy: KEYS); t = 0 }
  func fill(_ u: inout Uniforms) {
    u.slotK = Float(k); u.slotT = Float(t)
    // Steady within a visit; the wrap falls between visitors.
    u.time = Float(k.truncatingRemainder(dividingBy: 90) * SLOT + t)
    for (i, s) in [(9.0, 2.5), (22, 8), (60, 30), (150, 95)].enumerated() {
      let q = run * s.1 / s.0, f = q.rounded(.down)
      u.starFrac[i] = Float(q - f); u.starInt[i] = Float(f.truncatingRemainder(dividingBy: 8192))
    }
    u.milkyShift = Float((run * 1.2).truncatingRemainder(dividingBy: 120_000))
    u.seed = Float(run.truncatingRemainder(dividingBy: 7))
  }
}

/// The asteroids: each is sculpted into maps of its surface, a few tiles a frame, before any field arrives.
/// After a field has passed, the whole set is made again, so the next one has all new rocks.
final class RockBank {
  static var shared: RockBank?
  struct Size { let px, count: Int; let maps: [MTLTexture], stage: [MTLTexture] }
  let sizes: [Size], sculpt: MTLRenderPipelineState, recipe, probe: MTLComputePipelineState, data, kind: MTLBuffer
  var generation: UInt32, next = 0, tile = 0, done = false, wasField = false
  var probed = -1.0
  static let formats: [MTLPixelFormat] = [.rgba8Unorm, .rgba8Unorm, .rg16Unorm]
  // The order of work: the lone giant's own map, then large and small in turn, so a field met early still has a mix.
  let order: [(Int, Int)] = [(2, 0)] + (0..<12).flatMap { [(0, $0), (1, $0 * 2), (1, $0 * 2 + 1)] }
  init(dev: MTLDevice, lib: MTLLibrary, generation: UInt32) throws {
    self.generation = generation
    func maps(_ px: Int, _ n: Int?) -> [MTLTexture] { RockBank.formats.map { f in
      let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: px, height: px, mipmapped: true)
      d.usage = n == nil || n == 1 ? [.renderTarget, .shaderRead] : [.shaderRead]; d.storageMode = .private
      if let n { d.textureType = .type2DArray; d.arrayLength = n }
      return dev.makeTexture(descriptor: d)! } }
    let giant = maps(2048, 1)   // sculpted in place
    sizes = [Size(px: 1024, count: 12, maps: maps(1024, 12), stage: maps(1024, nil)), Size(px: 512, count: 24, maps: maps(512, 24), stage: maps(512, nil)), Size(px: 2048, count: 1, maps: giant, stage: giant)]
    let d = MTLRenderPipelineDescriptor(); d.vertexFunction = lib.makeFunction(name: "vs_full"); d.fragmentFunction = lib.makeFunction(name: "fs_sculpt")
    for (i, f) in RockBank.formats.enumerated() { d.colorAttachments[i].pixelFormat = f }
    sculpt = try dev.makeRenderPipelineState(descriptor: d)
    recipe = try dev.makeComputePipelineState(function: lib.makeFunction(name: "rock_recipe")!)
    probe = try dev.makeComputePipelineState(function: lib.makeFunction(name: "visitor_kind")!)
    data = dev.makeBuffer(length: 4096, options: .storageModePrivate)!; kind = dev.makeBuffer(length: 64, options: .storageModeShared)!
  }
  var field: Bool { let k = kind.contents().load(as: Float.self); return k > 2.5 && k < 3.5 }
  /// Asks what kind of visitor this is, and where it will be at two moments.
  func ask(_ cb: MTLCommandBuffer, _ now: Uniforms) {
    guard let e = cb.makeComputeCommandEncoder() else { return }
    e.setComputePipelineState(probe)
    for i in 0..<2 {
      var u = now; u.slotT = i == 0 ? 0 : 100
      e.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0); e.setBuffer(kind, offset: i * 32, index: 1)
      e.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1))
    }
    e.endEncoding()
  }
  /// Where the visitor's middle is at a moment, in screen heights.
  func middle(_ t: Double) -> SIMD2<Float> {
    let v = kind.contents().bindMemory(to: SIMD4<Float>.self, capacity: 4), f = Float(t / 100)
    return SIMD2(v[0].y + (v[2].y - v[0].y) * f, v[1].z + (v[3].z - v[1].z) * f)
  }
  /// When the first meteor lands on this world, and how many leave a scar. Below 0: none.
  func plan(_ u: Uniforms) -> SIMD2<Float> {
    let v = kind.contents().bindMemory(to: SIMD4<Float>.self, capacity: 4), a = v[0], b = v[2], wish = v[1]
    guard ProcessInfo.processInfo.environment["SPACE_CALM"] == nil /* testing: no strikes */, a.w == u.slotK, b.w == u.slotK, wish.y > 0, abs(b.y - a.y) > 0.01 else { return SIMD2(-1, 0) }
    return SIMD2((wish.x * u.size.x / u.size.y - a.y) / (b.y - a.y) * 100, wish.y)
  }
  /// Once a frame. `u` is for the current visitor.
  func step(_ cb: MTLCommandBuffer, _ u: inout Uniforms, tiles: Int) {
    let k = Clock.shared.k
    if probed != k { probed = k; ask(cb, u) }
    if field { wasField = true }
    // A fresh set once the field has gone; nothing on show changes while one is in view.
    else if wasField && done && Clock.shared.t > 3 { wasField = false; done = false; next = 0; tile = 0; generation &+= 1 }
    let hit = plan(u).x, t = Float(Clock.shared.t), busy = hit > 0 && t > hit - 3 && t < hit + 22   // a strike is playing: the next rocks can wait
    if !done && !(busy && tiles == 1) { for _ in 0..<tiles where !done { work(cb) } }
    // A field whose rocks aren't all made yet (just launched, or skipped ahead): go on to the next visitor.
    if field && !done && probed == k && Clock.shared.t > 0.2 && ProcessInfo.processInfo.environment["SPACE_K"] == nil { Clock.shared.next(); kind.contents().storeBytes(of: 0, as: Float.self) }
    // All or nothing: which rock uses which map must never change while they are in view.
    u.pad1 = done ? 12 : 0; u.pad2 = done ? 24 : 0
    // Worlds use the same two numbers for their meteor strikes: when the first lands, and how many leave a scar.
    if !field { let p = plan(u); u.pad1 = p.x; u.pad2 = p.y }
  }
  private func work(_ cb: MTLCommandBuffer) {
    let (s, layer) = order[next], z = sizes[s], side = 128, across = z.px / side
    if tile == 0, let e = cb.makeComputeCommandEncoder() {
      var id = SIMD2<UInt32>(s == 2 ? 1000 : UInt32(next), generation)
      e.setComputePipelineState(recipe); e.setBuffer(data, offset: 0, index: 1); e.setBytes(&id, length: 8, index: 2)
      e.dispatchThreads(MTLSize(width: 1, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 1, height: 1, depth: 1)); e.endEncoding()
    }
    let rp = MTLRenderPassDescriptor()
    for (i, t) in z.stage.enumerated() { rp.colorAttachments[i].texture = t; rp.colorAttachments[i].loadAction = tile == 0 ? .dontCare : .load; rp.colorAttachments[i].storeAction = .store }
    let e = cb.makeRenderCommandEncoder(descriptor: rp)!
    var n = Float(z.px)
    e.setRenderPipelineState(sculpt); e.setFragmentBuffer(data, offset: 0, index: 1); e.setFragmentBytes(&n, length: 4, index: 2)
    e.setScissorRect(MTLScissorRect(x: tile % across * side, y: tile / across * side, width: side, height: side))
    e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    tile += 1
    guard tile == across * across, let b = cb.makeBlitCommandEncoder() else { return }
    for (i, t) in z.stage.enumerated() {
      b.generateMipmaps(for: t)
      if s != 2 { b.copy(from: t, sourceSlice: 0, sourceLevel: 0, to: z.maps[i], destinationSlice: layer, destinationLevel: 0, sliceCount: 1, levelCount: t.mipmapLevelCount) }
    }
    b.endEncoding(); tile = 0; next += 1
    if next == order.count { done = true }
  }
}

/// The gas (clouds, galaxies, supernova shells) is costly to work out in depth, so a whole view is made every KEY seconds,
/// a few tiles a frame, ahead of time. What shows is the two views either side of now, slid to match and blended.
final class GasViews {
  static let KEY = Double(ProcessInfo.processInfo.environment["SPACE_KEY"] ?? "") ?? 0.6
  var c: [MTLTexture] = [], z: [MTLTexture] = [], k = -1.0, step = -1, done = 0.0
}

final class Painter {
  let gas = GasViews()
  static var line: MTLCommandQueue?   // one queue, so every screen can share the rocks
  let dev: MTLDevice, queue: MTLCommandQueue
  var pipes: [String: MTLRenderPipelineState] = [:]
  let surfA, surfB, ring, rim: MTLTexture
  var nebula: MTLTexture!, skies: [MTLTexture] = [], skyStep = -1, skyRows = 0, puffs: MTLTexture!
  var bandKey = -1.0, band = 0, frames = 0
  /// Clouds: pixels per point. 2 looks the same as 1 and costs double.
  static let cloud = Double(ProcessInfo.processInfo.environment["SPACE_CLOUD"] ?? "") ?? 1.2
  var laterTime = 0.0, gpuTime = 0.0, gpuFrames = 0
  static let wait = Double(ProcessInfo.processInfo.environment["SPACE_WAIT"] ?? "") ?? 0.0585
  var showAt = 0.0, shown: [Double] = []   // when the frame should reach the screen: always the same delay, however long it took to draw

  init(dev: MTLDevice, source: String) throws {
    self.dev = dev; queue = Painter.line ?? dev.makeCommandQueue()!; Painter.line = queue
    surfA = Painter.tex(dev, 4096, 2048, .rgba8Unorm, mips: true); surfB = Painter.tex(dev, 4096, 2048, .rgba16Unorm, mips: true)
    ring = Painter.tex(dev, 4096, 1, .rgba16Unorm); rim = Painter.tex(dev, 512, 1, .rgba8Unorm)
    let opt = MTLCompileOptions(); opt.mathMode = .safe
    let lib = try dev.makeLibrary(source: source, options: opt)
    func pipe(_ name: String, _ v: String, _ f: String, _ fmt: MTLPixelFormat, blend: Bool = false) throws {
      let d = MTLRenderPipelineDescriptor()
      d.vertexFunction = lib.makeFunction(name: v); d.fragmentFunction = lib.makeFunction(name: f)
      let c = d.colorAttachments[0]!; c.pixelFormat = fmt
      if blend && (name == "star" || name == "gem") {  // light added under the same film curve as the sky
        c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .oneMinusDestinationColor; c.destinationRGBBlendFactor = .one
        c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one
      } else if name == "strike" {  // lays light over the ground and dims what is beneath, colour by colour
        c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .source1Color
        c.sourceAlphaBlendFactor = .zero; c.destinationAlphaBlendFactor = .one
      } else if blend {
        c.isBlendingEnabled = true
        c.sourceRGBBlendFactor = .one; c.sourceAlphaBlendFactor = .one
        c.destinationRGBBlendFactor = .oneMinusSourceAlpha; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
      }
      pipes[name] = try dev.makeRenderPipelineState(descriptor: d)
    }
    if RockBank.shared == nil { RockBank.shared = try RockBank(dev: dev, lib: lib, generation: args.contains("--shot") || args.contains("--film") ? UInt32(ProcessInfo.processInfo.environment["SPACE_GEN"] ?? "1")! : UInt32(Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1e9))) }
    let vd = MTLTextureDescriptor(); vd.textureType = .type3D; vd.pixelFormat = .rgba8Unorm; vd.width = 128; vd.height = 128; vd.depth = 128; vd.usage = [.shaderRead, .shaderWrite]; vd.storageMode = .private
    puffs = dev.makeTexture(descriptor: vd)!
    let bp = try dev.makeComputePipelineState(function: lib.makeFunction(name: "gas_block")!), bc = queue.makeCommandBuffer()!, be = bc.makeComputeCommandEncoder()!
    be.setComputePipelineState(bp); be.setTexture(puffs, index: 0)
    be.dispatchThreads(MTLSize(width: 128, height: 128, depth: 128), threadsPerThreadgroup: MTLSize(width: 8, height: 8, depth: 4)); be.endEncoding(); bc.commit()
    try pipe("mapA", "vs_strip", "fs_mapA", .rgba8Unorm)
    try pipe("mapB", "vs_strip", "fs_mapB", .rgba16Unorm)
    try pipe("ring", "vs_full", "fs_ring", .rgba16Unorm)
    try pipe("rim", "vs_full", "fs_rim", .rgba8Unorm)
    try pipe("nebula", "vs_full", "fs_nebula", .rgba16Float)
    let gd = MTLRenderPipelineDescriptor(); gd.vertexFunction = lib.makeFunction(name: "vs_tile"); gd.fragmentFunction = lib.makeFunction(name: "fs_gas")
    gd.colorAttachments[0].pixelFormat = .rgba16Float; gd.colorAttachments[1].pixelFormat = .r16Float
    pipes["gas"] = try dev.makeRenderPipelineState(descriptor: gd)
    try pipe("sky", "vs_full", "fs_sky", .rgba16Float)
    try pipe("view", "vs_full", "fs_view", .bgra8Unorm)
    try pipe("visit", "vs_visit", "fs_visit", .bgra8Unorm, blend: true)
    try pipe("strike", "vs_strike", "fs_strike", .bgra8Unorm, blend: true)
    try pipe("star", "vs_star", "fs_star", .bgra8Unorm, blend: true)
    try pipe("gem", "vs_gem", "fs_gem", .bgra8Unorm, blend: true)
    try pipe("rock", "vs_rock", "fs_rock", .bgra8Unorm, blend: true)
    try pipe("dust", "vs_dust", "fs_dust", .bgra8Unorm, blend: true)
    try pipe("station", "vs_station", "fs_station", .bgra8Unorm, blend: true)
    try pipe("craft", "vs_craft", "fs_craft", .bgra8Unorm, blend: true)
    craftSteps = try ["craft_plan", "craft_kit", "craft_tiles"].map { try dev.makeComputePipelineState(function: lib.makeFunction(name: $0)!) }
    crafts = [12 * 256, 64 * 64, 1600 * 16].map { dev.makeBuffer(length: $0, options: .storageModePrivate)! }
  }
  var craftSteps: [MTLComputePipelineState] = [], crafts: [MTLBuffer] = []   // spacecraft: where they are, their solids, their tiles
  static func tex(_ dev: MTLDevice, _ w: Int, _ h: Int, _ f: MTLPixelFormat, shared: Bool = false, mips: Bool = false) -> MTLTexture {
    let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: f, width: max(w, 1), height: max(h, 1), mipmapped: mips)
    d.usage = [.renderTarget, .shaderRead]; d.storageMode = shared ? .shared : .private
    return dev.makeTexture(descriptor: d)!
  }

  static let SKYKEY = 16.0, SKYEDGE = 48.0
  /// The Milky Way drifts about a point a second, so each picture of it is made over many seconds, a few rows a frame,
  /// then slid along. What shows is the two either side of now, blended.
  func paintSky(_ cb: MTLCommandBuffer, _ later: MTLCommandBuffer, _ u: inout Uniforms, _ h: Int, all: Bool) {
    let K = Painter.SKYKEY, run = Clock.shared.run, now = Int(run / K), f = run / K - Double(now)
    func rows(_ step: Int, _ from: Int, _ to: Int, in cb: MTLCommandBuffer) {
      guard to > from else { return }
      let t = skies[step % 3], rp = MTLRenderPassDescriptor(); rp.colorAttachments[0].texture = t; rp.colorAttachments[0].loadAction = .load; rp.colorAttachments[0].storeAction = .store
      let e = cb.makeRenderCommandEncoder(descriptor: rp)!; var v = u
      v.milkyShift = Float((Double(step) * K * 1.2).truncatingRemainder(dividingBy: 120_000)); v.res = SIMD2(Float(t.width), Float(t.height)); v.skyGo.w = Float(Painter.SKYEDGE)
      e.setRenderPipelineState(pipes["sky"]!); e.setVertexBytes(&v, length: MemoryLayout<Uniforms>.stride, index: 0); e.setFragmentBytes(&v, length: MemoryLayout<Uniforms>.stride, index: 0)
      e.setScissorRect(MTLScissorRect(x: 0, y: from, width: t.width, height: to - from)); e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3); e.endEncoding()
    }
    if skyStep < 0 || now < skyStep || now > skyStep + 1 || (all && now != skyStep) { skyStep = now; skyRows = 0; rows(now, 0, h, in: cb); rows(now + 1, 0, h, in: cb) }
    else if now == skyStep + 1 { rows(now + 1, skyRows, h, in: cb); skyStep = now; skyRows = 0 }
    let want = min(Int(f * 1.04 * Double(h)) + 2, h)
    rows(now + 2, skyRows, want, in: later); skyRows = max(want, skyRows)
    u.skyGo = SIMD4(Float(f * K * 1.2), Float((f - 1) * K * 1.2), Float(f), Float(Painter.SKYEDGE))
  }
  func paintGas(_ cb: MTLCommandBuffer, _ later: MTLCommandBuffer, _ u0: Uniforms, _ w: Int, _ h: Int, all: Bool) {
    let bank = RockBank.shared!, K = GasViews.KEY, t = Clock.shared.t, kind = bank.kind.contents().load(as: Float.self), on = [4, 9, 12].contains(kind)
    func encode(_ cb: MTLCommandBuffer, _ a: [MTLTexture], _ load: MTLLoadAction, _ f: (MTLRenderCommandEncoder) -> Void) {
      let rp = MTLRenderPassDescriptor()
      for (i, x) in a.enumerated() { rp.colorAttachments[i].texture = x; rp.colorAttachments[i].loadAction = load; rp.colorAttachments[i].storeAction = .store; rp.colorAttachments[i].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0) }
      let e = cb.makeRenderCommandEncoder(descriptor: rp)!; f(e); e.endEncoding()
    }
    if !on { encode(cb, [nebula], .clear) { _ in }; gas.k = -1; if !gas.c.isEmpty && Clock.shared.t > 5 { gas.c = []; gas.z = [] }; return }
    if gas.c.isEmpty || gas.c[0].width != w || gas.c[0].height != h {
      gas.c = (0..<3).map { _ in Painter.tex(dev, w, h, .rgba16Float) }; gas.z = (0..<3).map { _ in Painter.tex(dev, w, h, .r16Float) }; gas.k = -1
    }
    // Paints tiles `from` to `to` (of 1000) of the view for one step.
    func tiles(_ step: Int, _ from: Double, _ to: Double, in cb: MTLCommandBuffer) {
      let i = step % 3; var u = u0; let at = Double(step) * K
      u.slotT = Float(at); u.time = Float(Clock.shared.k.truncatingRemainder(dividingBy: 90) * SLOT + at); u.res = SIMD2(Float(w), Float(h)); u.seed = Float((Double(step) * 0.618034).truncatingRemainder(dividingBy: 1))
      encode(cb, [gas.c[i], gas.z[i]], .load) { e in
        var part = SIMD2(Float(from), Float(to))
        e.setRenderPipelineState(pipes["gas"]!); e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0); e.setVertexBytes(&part, length: 8, index: 1)
        e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0); e.setFragmentTexture(puffs, index: 15)
        for (i, r) in [surfA, surfB, ring, rim].enumerated() { e.setFragmentTexture(r, index: i) }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: 1000)
      }
    }
    let now = Int(t / K), f = t / K - Double(now)
    if gas.k != Clock.shared.k || now < gas.step || now > gas.step + 1 || all {
      gas.k = Clock.shared.k; gas.step = now; gas.done = 0; tiles(now, 0, 1000, in: cb); tiles(now + 1, 0, 1000, in: cb)
    } else if now == gas.step + 1 {
      if gas.done < 1000 { tiles(now + 1, gas.done, 1000, in: cb) }
      gas.step = now; gas.done = 0
    }
    let want = min((f * 1060).rounded(.down) + 8, 1000)
    if want > gas.done { tiles(now + 2, gas.done, want, in: later); gas.done = want }
    let here = bank.middle(t), a = here - bank.middle(Double(now) * K), b = here - bank.middle(Double(now + 1) * K)
    encode(cb, [nebula], kind == 4 ? .dontCare : .clear) { e in
      if kind != 4 {  // galaxies and shells fill part of the screen: leave the rest alone
        let v = bank.kind.contents().bindMemory(to: SIMD4<Float>.self, capacity: 4), H = Double(h), r = Double(v[0].z) * 2.3 * H
        let cx = Double(w) / 2 + Double(here.x) * H, cy = H / 2 - Double(here.y) * H
        let x0 = min(max(Int(cx - r), 0), w - 1), x1 = min(max(Int(cx + r), x0 + 1), w), y0 = min(max(Int(cy - r), 0), h - 1), y1 = min(max(Int(cy + r), y0 + 1), h)
        e.setScissorRect(MTLScissorRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0))
      }
      var u = u0, go = SIMD4(a.x, a.y, b.x, b.y), m = Float(f); u.res = SIMD2(Float(w), Float(h))
      e.setRenderPipelineState(pipes["nebula"]!); e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0); e.setFragmentBytes(&go, length: 16, index: 1); e.setFragmentBytes(&m, length: 4, index: 2)
      for (i, s) in [now % 3, (now + 1) % 3].enumerated() { e.setFragmentTexture(gas.c[s], index: i * 2); e.setFragmentTexture(gas.z[s], index: i * 2 + 1) }
      e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
  }

  /// `allBands` paints the visitor's whole surface at once (stills, first frame).
  func draw(into target: MTLTexture, points: CGSize, allBands: Bool = false, present: MTLDrawable? = nil, wait: Bool = false) {
    // Galaxies and shells are small and finely drawn; clouds fill the screen and are soft.
    let kindNow = RockBank.shared!.kind.contents().load(as: Float.self), fine = (kindNow > 8.5 && kindNow < 9.5) || (kindNow > 11.5 && kindNow < 12.5)
    let w = Int(points.width * (fine ? 1.6 : Painter.cloud)), h = Int(points.height * (fine ? 1.6 : Painter.cloud))
    if nebula == nil || nebula.width != w || nebula.height != h {
      nebula = Painter.tex(dev, w, h, .rgba16Float)
    }
    let skyW = Int((points.width + 2 * Painter.SKYEDGE) * 2), skyH = Int(points.height * 2)
    if skies.isEmpty || skies[0].width != skyW || skies[0].height != skyH {
      skies = (0..<3).map { _ in Painter.tex(dev, skyW, skyH, .rgba16Float) }; skyStep = -1  // full sharpness, or its grain shows a weave
    }
    var u = Uniforms(); Clock.shared.fill(&u)
    u.size = SIMD2(Float(points.width), Float(points.height))
    if bandKey != Clock.shared.k { bandKey = Clock.shared.k; band = 0 }
    // The frame itself goes first; work for later frames waits behind it, so it never delays the screen.
    guard let cb = queue.makeCommandBuffer(), let later = queue.makeCommandBuffer() else { return }
    let bank = RockBank.shared!
    bank.step(cb, &u, tiles: allBands ? 0 : 1)
    paintSky(cb, later, &u, skyH, all: allBands)
    let reads = [surfA, surfB, ring, rim, nebula!, skies[skyStep % 3]], sky2 = skies[(skyStep + 1) % 3]
    func pass(_ t: MTLTexture, load: MTLLoadAction, _ draws: [(String, Int)]) {
      let rp = MTLRenderPassDescriptor()
      rp.colorAttachments[0].texture = t; rp.colorAttachments[0].loadAction = load; rp.colorAttachments[0].storeAction = .store
      let e = cb.makeRenderCommandEncoder(descriptor: rp)!
      u.res = SIMD2(Float(t.width), Float(t.height))
      e.setVertexBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
      e.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
      for (i, r) in reads.enumerated() where r !== t { e.setFragmentTexture(r, index: i); e.setVertexTexture(r, index: i) }
      e.setFragmentTexture(sky2, index: 16); e.setVertexTexture(sky2, index: 16)
      for (name, inst) in draws {
        if name == "star" {
          e.setRenderPipelineState(pipes[name]!)
          for (cell, odds, bright, streak, seed) in [(9, 0.1, 0.5, 1, 0), (22, 0.16, 0.85, 1.15, 17), (60, 0.2, 1.3, 2.2, 31), (150, 0.22, 1.5, 5.5, 47)] as [(Float, Float, Float, Float, Float)] {
            let cols = (u.size.x / cell).rounded(.up) + 3, rows = (u.size.y / cell).rounded(.up) + 2
            var l = [SIMD4(cell, odds, bright, streak), SIMD4(seed, cols, 0, 0)]
            e.setVertexBytes(&l, length: 32, index: 1)
            e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: Int(cols * rows) * 2)
          }
          continue
        }
        e.setRenderPipelineState(pipes[name]!)
        if name == "station" || name == "craft" { for (i, b) in crafts.enumerated() { e.setVertexBuffer(b, offset: 0, index: i + 1); e.setFragmentBuffer(b, offset: 0, index: i + 1) } }
        if name == "gem" { e.setVertexTexture(puffs, index: 15) }
        if name == "rock" { for (i, t) in bank.sizes.flatMap({ $0.maps }).enumerated() { e.setFragmentTexture(t, index: 6 + i) } }
        e.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: ["station", "gem", "strike", "visit", "rock", "dust", "craft"].contains(name) || name.hasPrefix("map") ? 6 : 3, instanceCount: inst)
      }
      e.endEncoding()
    }
    // The surface is painted once per visitor, a strip a frame, before it comes into view.
    if band == 0 { pass(ring, load: .dontCare, [("ring", 1)]) }
    for _ in 0..<(allBands ? BANDS : 1) where band < BANDS {
      u.strip = Float(band)
      pass(surfA, load: .load, [("mapA", 1)]); pass(surfB, load: .load, [("mapB", 1)])
      band += 1
      // Smaller copies of the finished surface keep tiny rocks from sparkling.
      if band == BANDS, let b = cb.makeBlitCommandEncoder() { b.generateMipmaps(for: surfA); b.generateMipmaps(for: surfB); b.endEncoding() }
    }
    pass(rim, load: .dontCare, [("rim", 1)])
    paintGas(cb, later, u, w, h, all: allBands)
    let manMade = bank.kind.contents().load(as: Float.self) > 12.5
    if manMade, let e = cb.makeComputeCommandEncoder() {
      u.res = SIMD2(Float(target.width), Float(target.height)); e.setBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
      for (i, b) in crafts.enumerated() { e.setBuffer(b, offset: 0, index: i + 1) }
      for (i, n) in [12, 64, 1600].enumerated() { e.setComputePipelineState(craftSteps[i]); e.dispatchThreads(MTLSize(width: n, height: 1, depth: 1), threadsPerThreadgroup: MTLSize(width: 32, height: 1, depth: 1)) }
      e.endEncoding()
    }
    pass(target, load: .dontCare, [("view", 1), ("star", 0)] + ([4, 12].contains(bank.kind.contents().load(as: Float.self)) ? [("gem", 56)] : []) + [("visit", 12)] + (!bank.field && u.pad1 > 0 ? [("strike", 8)] : []) + [("dust", 9000), ("rock", 420)] + (manMade ? [("station", 1600), ("craft", 12)] : []))
    frames += 1
    if let p = present {
      if ProcessInfo.processInfo.environment["SPACE_STATS"] != nil { p.addPresentedHandler { d in let t = d.presentedTime; DispatchQueue.main.async { if t > 0 { self.shown.append(t) } } } }
      if showAt > 0 { cb.present(p, atTime: showAt) } else { cb.present(p) }
    }
    cb.addCompletedHandler { [weak self] b in
      let d = b.gpuEndTime - b.gpuStartTime
      DispatchQueue.main.async { self?.gpuTime += d; self?.gpuFrames += 1 }
    }
    cb.commit()
    later.addCompletedHandler { [weak self] b in let d = b.gpuEndTime - b.gpuStartTime; DispatchQueue.main.async { self?.gpuTime += d; self?.laterTime += d } }
    later.commit()
    if wait { later.waitUntilCompleted() }
  }
}

final class SpaceView: NSView {
  let painter: Painter, metal = CAMetalLayer()
  var link: CADisplayLink?
  init(frame: NSRect, painter: Painter) {
    self.painter = painter
    super.init(frame: frame)
    wantsLayer = true
    metal.device = painter.dev; metal.pixelFormat = .bgra8Unorm; metal.framebufferOnly = true
    metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB); metal.isOpaque = true; metal.maximumDrawableCount = 3
    metal.backgroundColor = CGColor(red: 0.05, green: 0.02, blue: 0.09, alpha: 1)
    layer = metal
  }
  required init?(coder: NSCoder) { fatalError() }
  func start() {
    guard link == nil else { return }
    Clock.shared.last = nil
    let l = displayLink(target: self, selector: #selector(step))
    l.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 30, preferred: 30)
    l.add(to: .main, forMode: .common); link = l
  }
  func stop() { link?.invalidate(); link = nil }
  @objc func step(_ l: CADisplayLink) { Clock.shared.tick(l.timestamp); painter.showAt = Painter.wait > 0 ? l.timestamp + Painter.wait : 0; render() }
  func render() {
    let s = window?.backingScaleFactor ?? 2
    let px = CGSize(width: bounds.width * s, height: bounds.height * s)
    if metal.drawableSize != px { metal.contentsScale = s; metal.drawableSize = px }
    guard let d = metal.nextDrawable() else { return }
    painter.draw(into: d.texture, points: bounds.size, allBands: painter.frames == 0, present: d)
  }
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
  let source: String
  var windows: [NSWindow] = []
  var item: NSStatusItem!
  var asleep = false
  let prefs = UserDefaults.standard
  var paused: Bool { get { prefs.bool(forKey: "paused") } set { prefs.set(newValue, forKey: "paused") } }
  var onBattery: Bool { get { prefs.bool(forKey: "onBattery") } set { prefs.set(newValue, forKey: "onBattery") } }
  init(source: String) { self.source = source }

  func applicationDidFinishLaunching(_ n: Notification) {
    prefs.register(defaults: ["onBattery": true])
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    item.button?.image = NSImage(systemSymbolName: "moon.stars", accessibilityDescription: "Space Desktop")
    let m = NSMenu(); m.delegate = self; item.menu = m
    build()
    let nc = NotificationCenter.default, ws = NSWorkspace.shared.notificationCenter
    nc.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { _ in self.build() }
    nc.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { _ in self.update() }
    nc.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { _ in self.update() }
    for (n, v) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
      ws.addObserver(forName: n, object: nil, queue: .main) { _ in self.asleep = v; self.update() }
    }
    let src = IOPSNotificationCreateRunLoopSource({ _ in DispatchQueue.main.async { (NSApp.delegate as? App)?.update() } }, nil).takeRetainedValue()
    CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
    if ProcessInfo.processInfo.environment["SPACE_STATS"] != nil {
      Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { _ in
        for w in self.windows { let v = w.contentView as! SpaceView, p = v.painter
          print(String(format: "k %.0f t %.0f fps %.1f gpu %.2f ms running %d rocks %d field %d set %d late %d worst %.0f ms", Clock.shared.k, Clock.shared.t, Double(p.gpuFrames) / 5, p.gpuTime / Double(max(p.gpuFrames, 1)) * 1000, v.link == nil ? 0 : 1, RockBank.shared!.done ? 1 : 0, RockBank.shared!.field ? 1 : 0, Int(RockBank.shared!.generation), Clock.shared.late, Clock.shared.worst * 1000)); fflush(stdout)
          let gaps = zip(p.shown.dropFirst(), p.shown).map { Int((($0 - $1) * 60).rounded()) }; print(String(format: "  of which for later frames %.1f ms", p.laterTime / Double(max(p.gpuFrames, 1)) * 1000)); p.laterTime = 0; print("  on screen for (60ths):", Dictionary(grouping: gaps, by: { $0 }).mapValues(\.count).sorted { $0.key < $1.key }.map { "\($0.key)x\($0.value)" }.joined(separator: " ")); p.shown = p.shown.suffix(1)
          p.gpuTime = 0; p.gpuFrames = 0; Clock.shared.late = 0; Clock.shared.worst = 0 }
      }
    }
  }
  func build() {
    for w in windows { (w.contentView as? SpaceView)?.stop(); w.orderOut(nil) }
    windows = NSScreen.screens.compactMap { s in
      guard let dev = MTLCreateSystemDefaultDevice(), let p = try? Painter(dev: dev, source: source) else { return nil }
      let w = NSWindow(contentRect: s.frame, styleMask: .borderless, backing: .buffered, defer: false)
      // One step above the wallpaper, so a wallpaper change can never land on top; still beneath the icons.
      w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 1)
      w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
      w.ignoresMouseEvents = true; w.isReleasedWhenClosed = false; w.hasShadow = false; w.backgroundColor = .black
      w.contentView = SpaceView(frame: NSRect(origin: .zero, size: s.frame.size), painter: p)
      w.setFrame(s.frame, display: true); w.orderFront(nil)
      (w.contentView as! SpaceView).render()
      return w
    }
    update()
  }
  var batteryNow: Bool {
    let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
    return (IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String?) == kIOPSBatteryPowerValue
  }
  let forced = ProcessInfo.processInfo.environment["SPACE_FORCE"] != nil  // testing only: draw even when hidden
  func update() {
    let go = !paused && !asleep && !(batteryNow && !onBattery) && !ProcessInfo.processInfo.isLowPowerModeEnabled
    for w in windows { let v = w.contentView as! SpaceView
      if (go && w.occlusionState.contains(.visible)) || forced { v.start() } else { v.stop() } }
  }
  func menuNeedsUpdate(_ m: NSMenu) {
    m.removeAllItems()
    func add(_ t: String, _ s: Selector, on: Bool = false) { let i = NSMenuItem(title: t, action: s, keyEquivalent: ""); i.target = self; i.state = on ? .on : .off; m.addItem(i) }
    add(paused ? "Resume" : "Pause", #selector(togglePause))
    add("Next Visitor", #selector(nextVisitor))
    m.addItem(.separator())
    add("Keep Moving on Battery", #selector(toggleBattery), on: onBattery)
    add("Start at Login", #selector(toggleLogin), on: SMAppService.mainApp.status == .enabled)
    m.addItem(.separator())
    add("Quit Space Desktop", #selector(quit))
  }
  @objc func togglePause() { paused.toggle(); update() }
  @objc func nextVisitor() { Clock.shared.next() }
  @objc func toggleBattery() { onBattery.toggle(); update() }
  @objc func toggleLogin() {
    do { if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() } }
    catch { NSAlert(error: error).runModal() }
  }
  @objc func quit() { NSApp.terminate(nil) }
}

let args = CommandLine.arguments
if args.count >= 2, args[1] == "--login" {
  // --login [on|off]: the same switch as the Start at Login menu item; with neither, just reports it.
  let me = SMAppService.mainApp
  do { if args.last == "on" { try me.register() } else if args.last == "off" { try me.unregister() } } catch { print("\(error)"); exit(1) }
  print(me.status == .enabled ? "login: on" : me.status == .requiresApproval ? "login: needs approval in System Settings" : "login: off")
  exit(0)
}
let here = Bundle.main.path(forResource: "space", ofType: "metal") ?? "space.metal"
var source = try! String(contentsOfFile: here, encoding: .utf8)
// For testing: hold a lone asteroid in the middle of the picture, so its turning can be compared frame by frame.
if ProcessInfo.processInfo.environment["SPACE_CENTRE"] != nil { source = source.replacingOccurrences(of: "return astGeo(0, k, slotT, asp);", with: "float4 q = astGeo(0, k, slotT, asp); return float4(0, 0, q.z, 1);") }
if ProcessInfo.processInfo.environment["SPACE_CENTRE"] != nil { source = source.replacingOccurrences(of: "return float4(cx, y0 + slope * cx, R, on > 0.5f ? ty : -1.0f);", with: "if (ty > 12.5f) { return float4(0, 0, R, ty); } return float4(cx, y0 + slope * cx, R, on > 0.5f ? ty : -1.0f);") }
let noRocks = ProcessInfo.processInfo.environment["SPACE_NOROCKS"] != nil  // testing: don't wait for the asteroids
if args.count >= 2, args[1] == "--strikes" {
  // --strikes: lists which of the first 400 visitors get a meteor strike, and when it lands.
  let p = try! Painter(dev: MTLCreateSystemDefaultDevice()!, source: source), b = RockBank.shared!
  var u = Uniforms(), close = 0; u.size = SIMD2(1440, 900)
  for k in 0..<400 {
    Clock.shared.k = Double(k); u.slotK = Float(k); let cb = p.queue.makeCommandBuffer()!; b.ask(cb, u); cb.commit(); cb.waitUntilCompleted()
    let v = b.kind.contents().bindMemory(to: SIMD4<Float>.self, capacity: 4), s = b.plan(u)
    if [0, 1, 2, 5, 10].contains(Int(v[0].x)) && v[0].z >= 0.13 { close += 1; if s.x > 0 { print("k\(k) kind \(Int(v[0].x)) R \(v[0].z) at \(s.x) scars \(Int(s.y))") } }
  }
  print("close worlds:", close); exit(0)
}
if args.count >= 2, args[1] == "--kinds" {
  // --kinds: every visitor's kind for the first 400 (4 cloud, 9 galaxy, 12 supernova shell), with its size and height.
  let p = try! Painter(dev: MTLCreateSystemDefaultDevice()!, source: source), b = RockBank.shared!
  var u = Uniforms(); u.size = SIMD2(1440, 900)
  for k in 0..<400 {
    u.slotK = Float(k); let cb = p.queue.makeCommandBuffer()!; b.ask(cb, u); cb.commit(); cb.waitUntilCompleted()
    let v = b.kind.contents().bindMemory(to: SIMD4<Float>.self, capacity: 4); print(k, Int(v[0].x), v[0].z)
  }
  exit(0)
}
if args.count >= 6, args[1] == "--film" {
  // --film <folder> <k> <start> <frames> [every]: plays the real thing off screen at full size and times it; saves every nth frame.
  let dev = MTLCreateSystemDefaultDevice()!, p = try! Painter(dev: dev, source: source), pts = CGSize(width: 1680, height: 1050), t = Painter.tex(dev, 3360, 2100, .bgra8Unorm, shared: true)
  let every = args.count > 6 ? Int(args[6])! : 0, n = Int(args[5])!
  while !noRocks && !RockBank.shared!.done { let cb = p.queue.makeCommandBuffer()!; var u = Uniforms(); RockBank.shared!.step(cb, &u, tiles: 16); cb.commit(); cb.waitUntilCompleted() }
  Clock.shared.k = Double(args[3])!; Clock.shared.t = Double(args[4])!; Clock.shared.run = 5000 + Clock.shared.k * 112
  p.draw(into: t, points: pts, allBands: true, wait: true); p.draw(into: t, points: pts, allBands: true, wait: true)
  var ms: [Double] = []
  for i in 0..<n {
    Clock.shared.t += 1 / 30.0; Clock.shared.run += 1 / 30.0; RunLoop.main.run(until: Date()); p.gpuTime = 0; p.gpuFrames = 0
    p.draw(into: t, points: pts, wait: true); while p.gpuFrames == 0 { RunLoop.main.run(until: Date().addingTimeInterval(0.001)) }
    ms.append(p.gpuTime * 1000)
    if every > 0 && i % every == 0 {
      var bytes = [UInt8](repeating: 0, count: 3360 * 2100 * 4); t.getBytes(&bytes, bytesPerRow: 3360 * 4, from: MTLRegionMake2D(0, 0, 3360, 2100), mipmapLevel: 0)
      let ctx = CGContext(data: &bytes, width: 3360, height: 2100, bitsPerComponent: 8, bytesPerRow: 3360 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
      try! NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .jpeg, properties: [.compressionFactor: 0.9])!.write(to: URL(fileURLWithPath: String(format: "%@/f%04d.jpg", args[2], i / every)))
    }
  }
  if ProcessInfo.processInfo.environment["SPACE_EACH"] != nil { print(ms.suffix(48).map { String(format: "%.0f", $0) }.joined(separator: " ")) }
  let s = ms.dropFirst(min(15, n / 3)).sorted(); print("k\(args[3])", String(format: "mean %.1f  median %.1f  95%% %.1f  worst %.1f ms", s.reduce(0, +) / Double(s.count), s[s.count / 2], s[s.count * 95 / 100], s.last!)); exit(0)
}
if args.count >= 5, args[1] == "--shot" {
  // --shot <folder> <time> <k> [<k> ...]: stills, for checking the look.
  let dev = MTLCreateSystemDefaultDevice()!, p: Painter
  do { p = try Painter(dev: dev, source: source) } catch { print("\(error)".prefix(5000)); exit(1) }
  let pts = CGSize(width: 1440, height: 900), t = Painter.tex(dev, 2880, 1800, .bgra8Unorm, shared: true)
  let g0 = DispatchTime.now()
  while !noRocks && !RockBank.shared!.done { let cb = p.queue.makeCommandBuffer()!; var u = Uniforms(); RockBank.shared!.step(cb, &u, tiles: 16); cb.commit(); cb.waitUntilCompleted(); if cb.error != nil { print(cb.error!); exit(1) } }
  print(String(format: "rocks sculpted in %.1f s", Double(DispatchTime.now().uptimeNanoseconds - g0.uptimeNanoseconds) / 1e9))
  for a in args[4...] {
    let kt = a.split(separator: "@").map { Double($0)! }, k = kt[0]   // k, or k@seconds
    Clock.shared.k = k; Clock.shared.t = kt.count > 1 ? kt[1] : Double(args[3])!; Clock.shared.run = 5000 + k * 112; p.frames = 0
    p.draw(into: t, points: pts, allBands: true, wait: true)
    p.frames = 1; p.draw(into: t, points: pts, wait: true)
    for _ in 0..<12 { p.frames = 1; p.draw(into: t, points: pts, wait: true) }  // wakes the GPU up to full speed
    let g = DispatchTime.now(); p.frames = 1; p.draw(into: t, points: pts, wait: true)
    let ms = Double(DispatchTime.now().uptimeNanoseconds - g.uptimeNanoseconds) / 1e6
    var bytes = [UInt8](repeating: 0, count: 2880 * 1800 * 4)
    t.getBytes(&bytes, bytesPerRow: 2880 * 4, from: MTLRegionMake2D(0, 0, 2880, 1800), mipmapLevel: 0)
    let ctx = CGContext(data: &bytes, width: 2880, height: 1800, bitsPerComponent: 8, bytesPerRow: 2880 * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.9])!.write(to: URL(fileURLWithPath: "\(args[2])/k\(a).jpg"))
    print("k\(a)", String(format: "%.1f ms", ms))
  }
  exit(0)
}
let app = NSApplication.shared, delegate = App(source: source)
app.setActivationPolicy(.accessory); app.delegate = delegate; app.run()
