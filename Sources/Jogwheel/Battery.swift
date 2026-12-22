import IOKit.ps
import Observation
import SwiftUI

/// How much charge this Mac has left. A Mac without a battery counts as full and plugged in, which it is.
nonisolated struct Battery: Equatable, Sendable {
    var level = 1.0
    var isCharging = false
    var isPluggedIn = true

    /// From what macOS says about each power source.
    init(_ sources: [[String: Any]]) {
        guard let battery = sources.first(where: { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }),
              let left = battery[kIOPSCurrentCapacityKey] as? Int, let full = battery[kIOPSMaxCapacityKey] as? Int, full > 0 else { return }
        level = max(0, min(1, Double(left) / Double(full)))
        isPluggedIn = battery[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue
        isCharging = isPluggedIn && battery[kIOPSIsChargingKey] as? Bool == true
    }

    static func read() -> Battery {
        guard let all = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(all)?.takeRetainedValue() as? [CFTypeRef] else { return Battery([]) }
        return Battery(list.compactMap { IOPSGetPowerSourceDescription(all, $0)?.takeUnretainedValue() as? [String: Any] })
    }
}

@Observable final class BatteryMonitor {
    var battery = Battery.read()
    @ObservationIgnored private var source: CFRunLoopSource?

    /// macOS calls when the charge changes or the charger is plugged in or out.
    func start() {
        guard source == nil else { return }
        source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<BatteryMonitor>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                let now = Battery.read()
                if now != monitor.battery { monitor.battery = now }
            }
        }, Unmanaged.passUnretained(self).toOpaque())?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
    }

    func stop() {
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        source = nil
    }
}

/// The icon in the title bar, in the five states of the iPod's guide: red below 20%, part full, full, bolt, plug.
struct BatteryIcon: View {
    let battery: Battery

    private static let green = glossy(0xDDF8C8, 0xA1DE7D, 0x4F932D, 0x5EA43E)
    private static let red = glossy(0xF0B2A8, 0xE67357, 0xA3300B, 0xB3421C)
    private static let empty = glossy(0x54585B, 0x65676D, 0x717479, 0xA0A4A6)
    private static let edge = Color(hex: 0x4A4B49)

    /// Light above, dark below, with a hard line between them.
    private static func glossy(_ a: UInt32, _ b: UInt32, _ c: UInt32, _ d: UInt32) -> LinearGradient {
        LinearGradient(stops: [.init(color: Color(hex: a), location: 0), .init(color: Color(hex: b), location: 0.5),
                               .init(color: Color(hex: c), location: 0.5), .init(color: Color(hex: d), location: 1)], startPoint: .top, endPoint: .bottom)
    }

    var body: some View {
        HStack(spacing: 0) {
            ZStack(alignment: .leading) {
                Self.empty
                (battery.level < 0.2 && !battery.isPluggedIn ? Self.red : Self.green).frame(width: 16 * max(0.06, battery.level))
            }
            .frame(width: 16, height: 8)
            .overlay {
                if battery.isPluggedIn {
                    Image(systemName: battery.isCharging ? "bolt.fill" : "powerplug.fill").font(.system(size: 6.5, weight: .bold))
                        .foregroundStyle(Color(hex: 0x24331B))
                }
            }
            .padding(0.75)
            .background(Self.edge)
            Self.edge.frame(width: 1.5, height: 3.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Battery")
        .accessibilityValue("\(Int((battery.level * 100).rounded())) percent" + (battery.isCharging ? ", charging" : battery.isPluggedIn ? ", plugged in" : ""))
    }
}
