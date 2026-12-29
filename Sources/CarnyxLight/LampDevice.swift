import CarnyxCore
import Foundation
import IOKit.hid
import os

/// Runs the lighting of one connected device on a queue of its own, so that a slow device
/// does not hold up the others.
final class LampDevice: @unchecked Sendable {
    enum State: Equatable { case untouched, ready(lamps: Int), noPermission, failed }

    /// Called on the main queue.
    var onState: ((State) -> Void)?

    private let log = Logger(subsystem: "local.carnyx-light", category: "light")
    private let queue: DispatchQueue
    private let name: String
    private let hid: HIDTransport
    private let client: LampArrayClient
    private let voice: VoiceMeter

    private var settings = LightSettings()
    private var state = State.untouched
    private var opened = false
    private var controlling = false
    private var finished = false
    /// Changes with every new plan, so that a tick scheduled under the previous one does nothing.
    private var generation = 0

    private var phase = 0.0
    private var follower = LevelFollower()
    private var heardAt: UInt64 = 0
    private var lastTick = 0.0
    private var lastSend = 0.0
    private var shown: [[UInt8]] = []

    private let levelLock = OSAllocatedUnfairLock(initialState: 0.0)
    /// Voice level at this moment, without smoothing, for the meter in the panel.
    var level: Double { levelLock.withLock { $0 } }

    init?(service: io_service_t, name: String, layout: LampArrayLayout, voice: VoiceMeter) {
        guard let device = IOHIDDeviceCreate(kCFAllocatorDefault, service) else { return nil }
        hid = HIDTransport(device)
        client = LampArrayClient(layout: layout, transport: hid)
        self.name = name
        self.voice = voice
        queue = DispatchQueue(label: "carnyx.light", qos: .userInteractive)
    }

    func apply(_ settings: LightSettings) {
        queue.async {
            self.settings = settings
            self.plan()
        }
    }

    /// Takes the lighting over again, e.g. after sleep, when the device may have reset itself.
    func reassert() {
        queue.async {
            self.controlling = false
            self.shown = []
            // A device in native mode that nobody touched stays untouched.
            if self.opened { self.plan() }
        }
    }

    /// Gives the lighting back to the device and stops for good. Blocks until it is done.
    func finish() {
        queue.sync {
            guard !finished else { return }
            finished = true
            generation += 1
            if opened {
                for _ in 0..<5 {
                    if release() { break }
                    usleep(50_000)
                }
                hid.close()
            }
        }
    }

    /// The device is gone; there is nobody to give the lighting back to.
    func abandon() {
        queue.async {
            self.finished = true
            self.generation += 1
            self.hid.close()
        }
    }

    // MARK: Drawing

    private func plan() {
        generation += 1
        guard !finished else { return }
        guard open() else { return retry() }
        if settings.mode == .native {
            if !release() { retry() }
            return
        }
        tick(generation)
    }

    private func retry() {
        // Without permission nothing changes until the user acts, and then macOS restarts the app.
        guard state != .noPermission else { return }
        let g = generation
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.generation == g else { return }
            self.plan()
        }
    }

    private func open() -> Bool {
        if opened { return true }
        do {
            try hid.open()
            try client.load()
            opened = true
            log.notice("\(self.name, privacy: .public): \(self.client.lampCount) lamps, at most one update per \(self.client.minUpdateInterval) s")
            report(.ready(lamps: client.lampCount))
            return true
        } catch {
            log.error("\(self.name, privacy: .public): cannot open: \(String(describing: error), privacy: .public)")
            hid.close()
            report((error as? HIDTransport.Failure)?.code == kIOReturnNotPermitted ? .noPermission : .failed)
            return false
        }
    }

    private func tick(_ g: Int) {
        guard g == generation, !finished else { return }
        let start = now
        let frame = max(1.0 / 30, client.minUpdateInterval)

        // Settings may change faster than the device can follow, e.g. while a slider is dragged.
        let early = lastSend + frame - start
        if early > 0.001 { return next(g, after: early) }

        let dt = min(max(start - lastTick, 0), 0.1) // no jump after a pause
        lastTick = start
        phase += dt / Effects.period(speed: settings.speed)
        phase -= phase.rounded(.down)
        let level = settings.mode == .voice ? voiceLevel(dt: dt) : 0
        levelLock.withLock { $0 = settings.mode == .voice ? follower.instant : 0 }

        guard let colors = Effects.colors(settings, positions: client.positions, phase: phase, level: level) else { return }
        do {
            if !controlling {
                try client.setAutonomous(false)
                controlling = true
                shown = []
            }
            let bytes = colors.map(\.bytes)
            if bytes != shown || start - lastSend > 10 {
                try client.show(colors)
                shown = bytes
                lastSend = start
            }
        } catch {
            log.error("\(self.name, privacy: .public): \(String(describing: error), privacy: .public)")
            controlling = false
            return retry()
        }
        let spent = now - start
        // Leave a slow device some air between frames.
        next(g, after: settings.mode == .solid || settings.mode == .off ? 10 : max(frame - spent, spent / 4, 0.001))
    }

    private func next(_ g: Int, after delay: Double) {
        queue.asyncAfter(deadline: .now() + delay, flags: .enforceQoS) { [weak self] in self?.tick(g) }
    }

    private func voiceLevel(dt: Double) -> Double {
        let (loudness, time) = voice.loudness(since: heardAt)
        heardAt = time
        return follower.update(rms: loudness, dt: dt, sensitivity: settings.sensitivity)
    }

    private func release() -> Bool {
        do {
            try client.setAutonomous(true)
        } catch {
            log.error("\(self.name, privacy: .public): cannot return the lighting: \(String(describing: error), privacy: .public)")
            return false
        }
        controlling = false
        shown = []
        log.notice("\(self.name, privacy: .public): lighting returned to the device")
        return true
    }

    private func report(_ new: State) {
        guard new != state else { return }
        state = new
        DispatchQueue.main.async { self.onState?(new) }
    }

    private var now: Double { Double(DispatchTime.now().uptimeNanoseconds) / 1e9 }
}

/// Feature reports over IOKit.
private final class HIDTransport: LampTransport {
    struct Failure: Error, CustomStringConvertible {
        let code: IOReturn
        var description: String { "I/O error 0x" + String(UInt32(bitPattern: code), radix: 16) }
    }

    private let device: IOHIDDevice
    private var isOpen = false

    init(_ device: IOHIDDevice) { self.device = device }

    func open() throws {
        guard !isOpen else { return }
        try check(IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)))
        isOpen = true
    }

    func close() {
        guard isOpen else { return }
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        isOpen = false
    }

    func get(report id: UInt8, length: Int) throws -> [UInt8] {
        // Some devices always answer with a full 64-byte packet.
        var bytes = [UInt8](repeating: 0, count: max(length, 64))
        var count = CFIndex(bytes.count)
        try check(IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(id), &bytes, &count))
        return Array(bytes.prefix(count))
    }

    func set(report id: UInt8, _ bytes: [UInt8]) throws {
        try check(IOHIDDeviceSetReport(device, kIOHIDReportTypeFeature, CFIndex(id), bytes, bytes.count))
    }

    private func check(_ code: IOReturn) throws { if code != kIOReturnSuccess { throw Failure(code: code) } }
}
