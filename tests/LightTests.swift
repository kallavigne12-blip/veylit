// The living light: its timing, that it draws what it should, and that it
// leaves nothing behind. Draws off screen; no windows are shown.
// `LightTests --cost` also prints how long the GPU needs per frame.
import AppKit
import Metal

var failures = 0
func check(_ ok: Bool, _ what: String) { print(ok ? "  ok   \(what)" : "  FAIL \(what)"); if !ok { failures += 1 } }

MainActor.assumeIsolated {
    guard let r = LightRenderer(format: .bgra8Unorm) else { print("  skip (no Metal on this machine)"); exit(0) }

    var base = LightUniforms()
    base.W = 1440; base.H = 900; base.pillX = 720; base.pillW = 190; base.pillH = 32; base.pillR = 12

    func at(_ e: LightScore.Reaction, _ t: Double, side: ChargerSide = .left) -> LightUniforms {
        var u = base; u.side = side.rawValue; LightScore.apply(e, at: t, to: &u); return u
    }
    func texture(_ w: Int, _ h: Int) -> MTLTexture {
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: w, height: h, mipmapped: false)
        d.usage = [.renderTarget]; d.storageMode = r.device.hasUnifiedMemory ? .shared : .managed
        return r.device.makeTexture(descriptor: d)!
    }
    @discardableResult func draw(_ u: LightUniforms, _ t: MTLTexture) -> Double {
        let b = r.queue.makeCommandBuffer()!
        r.encode(u, into: t, b)
        if t.storageMode == .managed { let blit = b.makeBlitCommandEncoder()!; blit.synchronize(resource: t); blit.endEncoding() }
        b.commit(); b.waitUntilCompleted()
        return (b.gpuEndTime - b.gpuStartTime) * 1000
    }
    let full = texture(1440, 900)
    var px = [UInt8](repeating: 0, count: 1440 * 900 * 4)
    func frame(_ u: LightUniforms) { draw(u, full); full.getBytes(&px, bytesPerRow: 1440 * 4, from: MTLRegionMake2D(0, 0, 1440, 900), mipmapLevel: 0) }
    func alpha(_ x: Int, _ y: Int) -> Int { Int(px[(y * 1440 + x) * 4 + 3]) }
    func brightest(_ xs: Range<Int>, _ ys: Range<Int>) -> Int { ys.reduce(0) { m, y in xs.reduce(m) { max($0, alpha($1, y)) } } }

    print("Timing")
    let rail = LightScore.railLength(at(.plugIn, 0))
    check(at(.plugIn, 0).plug < 1 && abs(at(.plugIn, 0.6).plug - rail) < 1, "plugging in travels the whole way to the island")
    check(at(.plugIn, LightScore.arrival).plug > rail * 0.95, "the battery opens as the light arrives")
    check(at(.unplug, 0).unplug > rail * 0.99 && at(.unplug, 0.5).unplug < rail * 0.02, "unplugging runs back out")
    for w in WakeStyle.allCases { check(at(.wake(w), 0).wake == 0 && at(.wake(w), LightScore.duration(.wake(w)) - 0.1).wake == 1, "\(w.name) starts covered and ends clear") }
    for e in [LightScore.Reaction.plugIn, .unplug, .glow(warm: false)] + WakeStyle.allCases.map { .wake($0) } {
        check(LightScore.duration(e) <= 1.5, "\(e) is over within a second and a half")
    }

    print("Drawing")
    frame(at(.plugIn, 0.12))
    check(brightest(0..<40, 300..<900) > 150, "light on the charger side")
    check(brightest(1300..<1440, 0..<900) == 0, "nothing on the other side")
    check(brightest(112..<1440, 112..<900) == 0, "nothing outside the edge strips")
    frame(at(.plugIn, 0.12, side: .right))
    check(brightest(1400..<1440, 300..<900) > 150 && brightest(0..<100, 200..<900) == 0, "mirrors for a charger on the right")
    frame(at(.plugIn, 0.12, side: .both))
    check(brightest(0..<40, 300..<900) > 150 && brightest(1400..<1440, 300..<900) > 150, "comes up both sides when unsure")
    for w in WakeStyle.allCases {
        frame(at(.wake(w), 0))
        var least = 255; for y in stride(from: 33, to: 900, by: 3) { for x in stride(from: 0, to: 1440, by: 3) { least = min(least, alpha(x, y)) } }
        check(least >= 252, "\(w.name) covers the screen at the start (least \(least))")
    }
    for (name, e) in [("plug in", LightScore.Reaction.plugIn), ("unplug", .unplug), ("glow", .glow(warm: true))] + WakeStyle.allCases.map({ ($0.name, .wake($0)) }) {
        frame(at(e, LightScore.duration(e) - 0.001))
        let left = brightest(0..<1440, 0..<900)
        check(left <= 6, "\(name) has faded out before it's taken away (most \(left)/255)")
    }

    print("Wake colour")
    let red = WakeTint.forBattery(5), green = WakeTint.forBattery(100)
    check(red == WakeTint.forBattery(0) && red.r > 0.9 && red.g < 0.3 && red.b < 0.3, "red when nearly empty")
    check(green.g > 0.8 && green.r < 0.3 && green.b < 0.5, "green when full")
    check(WakeTint.forBattery(nil) == green, "a Mac without a battery gets the full colour")
    let ladder = (0...100).map { WakeTint.forBattery($0) }
    check(zip(ladder, ladder.dropFirst()).allSatisfy { abs($0.r - $1.r) < 0.05 && abs($0.g - $1.g) < 0.05 && abs($0.b - $1.b) < 0.05 }, "changes gradually, never in jumps")
    check(zip(ladder, ladder.dropFirst()).allSatisfy { $1.r - $1.g <= $0.r - $0.g + 0.0001 }, "always moves from red towards green as it fills")
    for w in WakeStyle.allCases {
        for level in [5, 30, 60, 100] {
            let tint = WakeTint.forBattery(level)
            // Every lit pixel should be the tint, only brighter or dimmer.
            var worst: Float = 0, lit = 0
            for t in [0.15, 0.35, 0.6, 0.95] {
                var u = at(.wake(w), t); u.tint = tint; frame(u)
                for i in stride(from: 0, to: px.count, by: 4 * 7) {
                    let b = Float(px[i]) / 255, g = Float(px[i + 1]) / 255, r = Float(px[i + 2]) / 255, top = max(r, max(g, b))
                    guard top > 0.25 else { continue }
                    lit += 1
                    let k = top / max(tint.r, max(tint.g, tint.b))
                    worst = max(worst, abs(r - tint.r * k), abs(g - tint.g * k), abs(b - tint.b * k))
                }
            }
            check(lit > 500 && worst < 0.03, "\(w.name) at \(level)% is one colour (off by \(worst), \(lit) pixels)")
        }
    }

    print("Charger side")
    check(ChargerSide.portsOnlyOnLeft(model: "MacBookPro17,1") && ChargerSide.portsOnlyOnLeft(model: "Mac14,2"), "13-inch Pro and Air: left")
    check(!ChargerSide.portsOnlyOnLeft(model: "MacBookPro18,3"), "14-inch Pro has ports both sides")

    print("Clean up")
    check(LivingLight.shared.isIdle, "nothing exists before a reaction")
    LivingLight.shared.uncover(); LivingLight.shared.failsafe(); LivingLight.shared.finish()
    check(LivingLight.shared.isIdle, "stray calls do nothing")

    if CommandLine.arguments.contains("--cost") {
        func median(_ u: LightUniforms, _ t: MTLTexture) -> Double { (0..<80).map { _ in draw(u, t) }.sorted()[40] }
        let top = texture(2880, 224), side = texture(224, 1576)
        var u = at(.plugIn, 0.3); u.scale = 2
        print(String(format: "  power, edge strips at 2x: %.2f ms", median(u, top) + median(u, side)))
        for w in WakeStyle.allCases { print(String(format: "  \(w.name), whole screen at 1x: %.2f ms", median(at(.wake(w), 0.4), full))) }
    }
}
print(failures == 0 ? "Light: all passed" : "Light: \(failures) FAILED")
exit(failures == 0 ? 0 : 1)
