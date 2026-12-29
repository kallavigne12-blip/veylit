// The colour of the wake effect: one colour, chosen by how full the battery is.
// Red when it's nearly empty, then orange, yellow and green as it fills. The
// steps between are blended, so 60% and 90% don't look the same.

import Foundation
import IOKit.ps

struct WakeTint: Equatable {
    var r: Float, g: Float, b: Float

    /// Battery percentages and their colours, lowest first.
    static let stops: [(level: Float, tint: WakeTint)] = [
        (10, WakeTint(r: 1.00, g: 0.20, b: 0.16)),      // red
        (30, WakeTint(r: 1.00, g: 0.52, b: 0.10)),      // orange
        (55, WakeTint(r: 1.00, g: 0.84, b: 0.16)),      // yellow
        (100, WakeTint(r: 0.18, g: 0.92, b: 0.38)),     // green
    ]

    /// `nil` is a Mac without a battery: it's always on full power, so it gets the full colour.
    static func forBattery(_ level: Int?) -> WakeTint {
        let x = Float(level ?? 100)
        guard let above = stops.firstIndex(where: { x <= $0.level }) else { return stops[stops.count - 1].tint }
        guard above > 0 else { return stops[0].tint }
        let a = stops[above - 1], b = stops[above], k = (x - a.level) / (b.level - a.level)
        func mix(_ p: Float, _ q: Float) -> Float { p + (q - p) * k }
        return WakeTint(r: mix(a.tint.r, b.tint.r), g: mix(a.tint.g, b.tint.g), b: mix(a.tint.b, b.tint.b))
    }

    /// Reads the battery itself. The level the island keeps can be hours old when the Mac has just woken.
    static var now: WakeTint { forBattery(batteryPercent()) }

    static func batteryPercent() -> Int? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        for source in list {
            guard let d = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  d[kIOPSTypeKey as String] as? String == kIOPSInternalBatteryType as String,
                  let now = d[kIOPSCurrentCapacityKey as String] as? Int,
                  let full = d[kIOPSMaxCapacityKey as String] as? Int, full > 0 else { continue }
            return min(max(Int(Double(now) / Double(full) * 100), 0), 100)
        }
        return nil
    }
}

extension LightUniforms {
    var tint: WakeTint {
        get { WakeTint(r: tintR, g: tintG, b: tintB) }
        set { tintR = newValue.r; tintG = newValue.g; tintB = newValue.b }
    }
}
