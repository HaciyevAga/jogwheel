import CoreAudio
import Foundation

/// Tells headphones that are gone from every other change of where sound goes.
nonisolated struct HeadphoneWatch: Sendable {
    struct Output: Equatable, Sendable { var device: AudioObjectID, isHeadphones: Bool }

    private var output: Output?
    /// Headphones that sound has just moved away from, though they are still connected.
    private var left: (device: AudioObjectID, at: Double)?

    /// Call after every change. True if the headphones in use were unplugged or disconnected.
    mutating func areGone(now: Output?, connected: Set<AudioObjectID>, at time: Double) -> Bool {
        let before = output
        output = now
        if let before, before.isHeadphones {
            if !connected.contains(before.device) { return true }
            // Older Macs have one device for the speakers and the headphone jack.
            if let now, now.device == before.device { return !now.isHeadphones }
            left = (before.device, time)
        } else if let gone = left, !connected.contains(gone.device) {
            // macOS may move the sound first and drop the headphones a moment later. After longer than that, the user had moved it.
            left = nil
            return time - gone.at < 1
        }
        return false
    }
}

/// Watches the Mac's sound output. AVAudioPlayer plays on through the speakers when headphones go away.
/// macOS 27 seems to have a pause of its own, but only for Bluetooth. Pausing twice does no harm.
final class Headphones {
    var onGone: () -> Void = {}
    private var watch = HeadphoneWatch()
    private var jacks: Set<AudioObjectID> = []

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    func start() {
        listen(to: kAudioHardwarePropertyDefaultOutputDevice, of: Self.system)
        listen(to: kAudioHardwarePropertyDevices, of: Self.system)
        check()
    }

    private func listen(to property: AudioObjectPropertySelector, of object: AudioObjectID, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        AudioObjectAddPropertyListenerBlock(object, &address, .main) { [weak self] _, _ in MainActor.assumeIsolated { self?.check() } }
    }

    private func check() {
        let output = Self.output
        if let output, Self.transport(of: output.device) == kAudioDeviceTransportTypeBuiltIn, jacks.insert(output.device).inserted {
            listen(to: kAudioDevicePropertyDataSource, of: output.device, kAudioObjectPropertyScopeOutput)
        }
        if watch.areGone(now: output, connected: Self.connected, at: ProcessInfo.processInfo.systemUptime) { onGone() }
    }

    // MARK: Asking macOS

    static var output: HeadphoneWatch.Output? {
        guard let device = read(kAudioHardwarePropertyDefaultOutputDevice, of: system).first, device != kAudioObjectUnknown else { return nil }
        let isHeadphones = switch transport(of: device) {
        // 'hdpn' is the headphone jack.
        case kAudioDeviceTransportTypeBuiltIn: read(kAudioDevicePropertyDataSource, of: device, kAudioObjectPropertyScopeOutput).first == 0x6864_706E
        // These could be speakers too. Nothing tells them apart, and music that jumps to the Mac is just as unwelcome then.
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB: true
        default: false
        }
        return .init(device: device, isHeadphones: isHeadphones)
    }
    static var connected: Set<AudioObjectID> { Set(read(kAudioHardwarePropertyDevices, of: system)) }
    private static func transport(of device: AudioObjectID) -> UInt32? { read(kAudioDevicePropertyTransportType, of: device).first }

    /// All the properties used here are lists of 32-bit numbers, most with only one.
    private static func read(_ property: AudioObjectPropertySelector, of object: AudioObjectID, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> [UInt32] {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain), size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(object, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var values = [UInt32](repeating: 0, count: Int(size) / MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &values) == noErr else { return [] }
        return Array(values.prefix(Int(size) / MemoryLayout<UInt32>.size))
    }
}
