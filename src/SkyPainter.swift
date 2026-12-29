// The sky behind the locked screen: where the sun and the moon are, and a picture
// of the sky for that moment. The clouds come from layered noise, the colours from
// how high the sun is, so nothing is downloaded and no picture ships with the app.

import Foundation

struct SkyMoment: Equatable, Sendable {
    /// How high the sun is, in degrees, and how high it gets that day.
    var altitude: Double, highest: Double
    /// 0 at sunrise, 1 at sunset.
    var day: Double
    /// 0 is a new moon, 0.5 a full one, and 0.75 the last quarter.
    var moon: Double

    init(altitude: Double, highest: Double, day: Double, moon: Double) { (self.altitude, self.highest, self.day, self.moon) = (altitude, highest, day, moon) }

    init(_ date: Date, latitude: Double, longitude: Double) {
        let d = date.timeIntervalSince1970 / 86400 - 10957.5       // days since noon on 1 January 2000
        let rad = Double.pi / 180
        let g = (357.529 + 0.98560028 * d) * rad
        let l = (280.459 + 0.98564736 * d + 1.915 * sin(g) + 0.020 * sin(2 * g)) * rad
        let tilt = 23.439 * rad
        let declination = asin(sin(tilt) * sin(l)), ascension = atan2(cos(tilt) * sin(l), cos(l))
        let sidereal = (280.46062 + 360.98564737 * d + longitude) * rad
        var hour = (sidereal - ascension).truncatingRemainder(dividingBy: 2 * .pi)
        if hour > .pi { hour -= 2 * .pi } else if hour < -.pi { hour += 2 * .pi }
        let lat = latitude * rad
        altitude = asin(sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(hour)) / rad
        highest = 90 - abs(latitude - declination / rad)
        // Half the daylight, as an angle. -0.83° is where the edge of the sun touches the horizon.
        let half = acos(max(-1, min(1, (sin(-0.83 * rad) - sin(lat) * sin(declination)) / (cos(lat) * cos(declination)))))
        day = half > 0.01 ? (hour + half) / (2 * half) : 0.5
        let age = (date.timeIntervalSince1970 - 947_182_440) / 86400 / 29.530588853
        moon = age - age.rounded(.down)
    }

    /// Where the sun is drawn. Across is 0 to 1.6, down is 0 to 1. It stays under the dots, the clock and the widgets.
    var sun: (x: Double, y: Double) {
        let x = 0.14 + 0.75 * max(-0.2, min(1.2, day))
        guard altitude > 0 else { return (x, 0.88 - altitude * 0.03) }
        return (x, 0.88 - 0.43 * sin(altitude * .pi / 180) / max(0.05, sin(highest * .pi / 180)))
    }
}

struct SkyPicture: Sendable {
    var width: Int, height: Int
    /// Red, green, blue and an unused byte for each dot, from the top left.
    var pixels: [UInt8]

    /// A tiny version. Stretched back out it is the same sky, heavily blurred: what the glass of the widgets shows.
    func small(_ step: Int = 30) -> SkyPicture {
        let w = width / step, h = height / step
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h { for x in 0..<w { for c in 0..<3 {
            var sum = 0
            for j in 0..<step { for i in 0..<step { sum += Int(pixels[((y * step + j) * width + x * step + i) * 4 + c]) } }
            out[(y * w + x) * 4 + c] = UInt8(sum / (step * step))
        } } }
        return SkyPicture(width: w, height: h, pixels: out)
    }

    /// The tiny version made larger with soft curves, so the glass shows no squares when it's stretched.
    func glass(_ step: Int = 30, _ grow: Int = 6) -> SkyPicture {
        let s = small(step), w = s.width * grow, h = s.height * grow
        func weights(_ i: Int, _ count: Int) -> [(Int, Float)] {
            let at = (Float(i) + 0.5) / Float(grow) - 0.5, base = at.rounded(.down), t = at - base
            let k: [Float] = [(1 - t) * (1 - t) * (1 - t) / 6, (3 * t * t * t - 6 * t * t + 4) / 6, (-3 * t * t * t + 3 * t * t + 3 * t + 1) / 6, t * t * t / 6]
            return (0..<4).map { (max(0, min(count - 1, Int(base) + $0 - 1)), k[$0]) }
        }
        let across = (0..<w).map { weights($0, s.width) }
        var out = [UInt8](repeating: 255, count: w * h * 4)
        for y in 0..<h {
            let down = weights(y, s.height)
            for x in 0..<w { for c in 0..<3 {
                var sum: Float = 0
                for (j, a) in down { for (i, b) in across[x] { sum += Float(s.pixels[(j * s.width + i) * 4 + c]) * a * b } }
                out[(y * w + x) * 4 + c] = UInt8(max(0, min(255, sum.rounded())))
            } }
        }
        return SkyPicture(width: w, height: h, pixels: out)
    }
}

enum SkyPainter {
    typealias RGB = SIMD3<Float>

    struct Colours {
        /// From the top of the sky to the horizon.
        var sky: [RGB], lit: RGB, shade: RGB, glow: RGB
    }

    static let stops: [Float] = [0, 0.45, 0.72, 1]
    static let sunrise = Colours(sky: [hex(0x3d5f94), hex(0x8b9cbc), hex(0xe3b7a4), hex(0xf7cf9c)], lit: hex(0xffdcc0), shade: hex(0x77789a), glow: hex(0xffe0a8))
    static let sunset = Colours(sky: [hex(0x28345f), hex(0x6f5b86), hex(0xd2826c), hex(0xf4ae67)], lit: hex(0xffb28a), shade: hex(0x49446e), glow: hex(0xffcf86))
    static let noon = Colours(sky: [hex(0x1d528f), hex(0x467fb8), hex(0x78a6cc), hex(0xa9cbe2)], lit: hex(0xffffff), shade: hex(0x8ba3bd), glow: hex(0xfff6dc))
    static let night = Colours(sky: [hex(0x050a1a), hex(0x0c1731), hex(0x15233f), hex(0x24375a)], lit: hex(0x46587d), shade: hex(0x0c152b), glow: hex(0xc9d6f5))

    static func hex(_ v: Int) -> RGB { RGB(Float(v >> 16 & 255), Float(v >> 8 & 255), Float(v & 255)) / 255 }
    static func mix(_ a: RGB, _ b: RGB, _ t: Float) -> RGB { a + (b - a) * t }
    static func smooth(_ a: Float, _ b: Float, _ v: Float) -> Float { let t = max(0, min(1, (v - a) / (b - a))); return t * t * (3 - 2 * t) }

    static func colours(_ m: SkyMoment) -> Colours {
        let low = m.day < 0.5 ? sunrise : sunset, a = Float(m.altitude)
        // Golden from just under the horizon to a few degrees over it, then into blue or into the night.
        let (to, t) = a >= 1 ? (noon, smooth(2, 13, a)) : (night, smooth(-1, -11, a))
        return Colours(sky: zip(low.sky, to.sky).map { mix($0, $1, t) }, lit: mix(low.lit, to.lit, t), shade: mix(low.shade, to.shade, t), glow: mix(low.glow, to.glow, t))
    }

    // MARK: noise

    private static let side = 512
    private static let table: [Float] = {
        var s: UInt64 = 7
        return (0..<(side * side)).map { _ in
            s &+= 0x9E3779B97F4A7C15
            var z = s
            z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
            return Float((z ^ (z >> 31)) >> 40) / Float(1 << 24)
        }
    }()

    @inline(__always) private static func noise(_ x: Float, _ y: Float, _ t: UnsafePointer<Float>) -> Float {
        let fx0 = x.rounded(.down), fy0 = y.rounded(.down)
        let xi = Int(fx0), yi = Int(fy0), m = side - 1
        var fx = x - fx0, fy = y - fy0
        fx = fx * fx * fx * (fx * (fx * 6 - 15) + 10); fy = fy * fy * fy * (fy * (fy * 6 - 15) + 10)
        let r0 = (yi & m) * side, r1 = ((yi + 1) & m) * side, c0 = xi & m, c1 = (xi + 1) & m
        let a = t[r0 + c0] * (1 - fx) + t[r0 + c1] * fx, b = t[r1 + c0] * (1 - fx) + t[r1 + c1] * fx
        return a * (1 - fy) + b * fy
    }

    @inline(__always) private static func layers(_ x: Float, _ y: Float, _ n: Int, _ t: UnsafePointer<Float>) -> Float {
        var x = x, y = y, sum: Float = 0, a: Float = 0.5
        for i in 0..<n {
            sum += a * noise(x + Float(i) * 17.3, y + Float(i) * 9.1, t)
            (x, y) = ((0.8 * x - 0.6 * y) * 2.03, (0.6 * x + 0.8 * y) * 2.03)
            a *= 0.5
        }
        return sum
    }

    @inline(__always) private static func cloud(_ u: Float, _ v: Float, _ t: UnsafePointer<Float>) -> Float {
        let w = layers(u * 0.8 + 5, v * 0.8, 4, t)
        return layers(u + w * 1.1, v + w * 0.9, 8, t)
    }

    // MARK: painting

    /// `cover` is how much of the sky has clouds, 0 to 1. `gloom` greys the picture for rain and snow.
    /// `drift` moves the clouds along: the same number always gives the same clouds.
    static func paint(_ m: SkyMoment, cover: Double, gloom: Double, drift: Double, width: Int = 1440, height: Int = 900) -> SkyPicture {
        let c = colours(m), sun = m.sun, wide = Float(width) / Float(height)
        let sx = Float(sun.x), sy = Float(sun.y), dark = smooth(-3, -10, Float(m.altitude))
        let moonAt = (x: Float(0.3), y: Float(0.44)), angle = Float(m.moon) * 2 * .pi
        let moonOn = dark * smooth(0.02, 0.06, (1 - cos(angle)) / 2)
        let cosT: Float = cos(24 * .pi / 180), sinT: Float = sin(24 * .pi / 180)
        // Golden when it's low, and gone once it has set.
        let disc = mix(hex(0xffdc98), hex(0xfffdf2), smooth(3, 14, Float(m.altitude))), up = smooth(-1.4, 0, Float(m.altitude))
        let source = dark > 0.5 ? moonAt : (x: sx, y: sy)
        let ahead: Float = m.altitude > 8 ? -0.12 : 0.12
        // From a few wisps to a closed sky.
        let k = Float(max(0, min(1, cover))), low: Float = k < 0.3 ? 0.56 - 0.09 * k / 0.3 : 0.47 - 0.25 * (k - 0.3) / 0.7
        let grey = hex(0x26304a), g = Float(max(0, min(1, gloom))) * 0.42, shift = Float(drift.truncatingRemainder(dividingBy: 400))
        var stars = [Float](repeating: 0, count: width * height)
        if dark > 0 {
            for i in 0..<520 {
                let x = 1 + Int(table[i * 3] * Float(width - 3)), y = 1 + Int(table[i * 3 + 1] * 0.85 * Float(height - 3))
                let b = pow(table[i * 3 + 2], 3) * dark
                stars[y * width + x] += b * 0.9
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] { stars[(y + dy) * width + x + dx] += b * 0.22 }
            }
        }
        var out = [UInt8](repeating: 255, count: width * height * 4)
        out.withUnsafeMutableBufferPointer { buffer in
            table.withUnsafeBufferPointer { noiseBuffer in
                stars.withUnsafeBufferPointer { starBuffer in
                    let px = Shared(buffer.baseAddress!), t = noiseBuffer.baseAddress!, star = starBuffer.baseAddress!
                    let seeds = Shared(UnsafeMutablePointer(mutating: t)), points = Shared(UnsafeMutablePointer(mutating: star))
                    let work: @Sendable (Int) -> Void = { row in
                        let t = UnsafePointer(seeds.p), star = UnsafePointer(points.p)
                        let y = Float(row) / Float(height)
                        var i = 0
                        while i < 2, y > stops[i + 1] { i += 1 }
                        let base = mix(c.sky[i], c.sky[i + 1], (y - stops[i]) / (stops[i + 1] - stops[i]))
                        let e = 1.16 - y, v = 1.9 / e + 11, fade = smooth(1.03, 0.70, y) * (0.93 - 0.2 * dark)
                        for col in 0..<width {
                            let x = Float(col) / Float(width) * wide
                            var p = base
                            // The glow around the sun, or a smaller one around the moon.
                            let d = hypotf(x - sx, y - sy)
                            p = mix(p, c.glow, min(1, (0.55 * expf(-d / 0.16) + 0.2 * expf(-d / 0.5)) * (1 - dark)))
                            p += RGB(repeating: star[row * width + col])
                            if d < 0.04 { p = mix(p, disc, smooth(0.036, 0.032, d) * up) }
                            if moonOn > 0 {
                                let ox = (x - moonAt.x) / 0.034, oy = (y - moonAt.y) / 0.034, r = hypotf(ox, oy)
                                p = mix(p, c.glow, 0.28 * expf(-r * 0.034 / 0.09) * moonOn)
                                if r < 1.04 {
                                    let mx = ox * cosT + oy * sinT, my = -ox * sinT + oy * cosT
                                    let z = max(0, 1 - r * r).squareRoot()
                                    let light = smooth(-0.05, 0.35, mx * sinf(angle) - z * cosf(angle))
                                    let face = hex(0xf3efe2) * (0.72 + 0.42 * layers(mx * 2 + 30, my * 2 + 9, 5, t))
                                    p = mix(p, face * light + p * (1 - light) * 0.9, smooth(1.02, 0.96, r) * moonOn)
                                }
                            }
                            if fade > 0 {
                                let u = (x - 0.8) / e * 1.5 + 20 + shift
                                let q = cloud(u, v, t), a = smooth(low, low + 0.23, q) * fade
                                if a > 0.002 {
                                    let side = max(-1, min(1, (source.x - x) / 0.35)) * 0.10
                                    let light = max(0, min(1, 0.62 + (q - cloud(u + side, v + ahead, t)) * 5 - smooth(0.55, 0.85, q) * 0.35))
                                    // Thin cloud in front of the sun glows, instead of turning it grey.
                                    let through = 0.75 * expf(-(d / 0.07) * (d / 0.07)) * up
                                    p = mix(p, mix(mix(c.shade, c.lit, light), disc, through), a)
                                }
                            }
                            p = mix(p, grey, g)
                            // A little grain, so the smooth parts don't show bands.
                            let grain = (t[(row * 131 + col * 7) & (side * side - 1)] - 0.5) * 0.012
                            let o = (row * width + col) * 4
                            px.p[o] = UInt8(max(0, min(1, p.x + grain)) * 255)
                            px.p[o + 1] = UInt8(max(0, min(1, p.y + grain)) * 255)
                            px.p[o + 2] = UInt8(max(0, min(1, p.z + grain)) * 255)
                        }
                    }
                    DispatchQueue.concurrentPerform(iterations: height, execute: work)
                }
            }
        }
        return SkyPicture(width: width, height: height, pixels: out)
    }

    /// Each row writes only its own dots, so they can be painted side by side.
    private struct Shared<T>: @unchecked Sendable { let p: UnsafeMutablePointer<T>; init(_ p: UnsafeMutablePointer<T>) { self.p = p } }
}
