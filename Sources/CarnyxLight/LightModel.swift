import AppKit
import CarnyxCore
import ServiceManagement

/// A connected device as the panel shows it.
struct ConnectedDevice: Identifiable, Equatable {
    let id: String
    let name: String
    var settings: LightSettings
    var state = LampDevice.State.untouched
}

@MainActor
final class LightModel: ObservableObject {
    @Published private(set) var devices: [ConnectedDevice] = []
    @Published var selectedID: String?
    @Published private(set) var microphones: [Microphone] = []
    /// `nil` means the automatic choice.
    @Published var microphoneID: String? {
        didSet {
            guard microphoneID != oldValue else { return }
            defaults.set(microphoneID, forKey: "microphone")
            updateVoice()
        }
    }
    @Published private(set) var voiceState = VoiceMeter.State.off
    @Published private(set) var loginError: String?

    private let defaults = UserDefaults.standard
    private let finder = DeviceFinder()
    private let voice = VoiceMeter()
    private var store: DeviceStore
    private var running: [String: LampDevice] = [:]
    /// Keys of the lamp arrays each piece of hardware brought along.
    private var keys: [UInt64: [String]] = [:]
    private var wake: NSObjectProtocol?
    private var demo = false

    init() {
        store = DeviceStore(json: defaults.string(forKey: "devices"), legacyJSON: defaults.string(forKey: "settings"))
        microphoneID = defaults.string(forKey: "microphone")
        finder.onFound = { [weak self] found in MainActor.assumeIsolated { self?.add(found) } }
        finder.onLost = { [weak self] id in MainActor.assumeIsolated { self?.remove(id) } }
        voice.onState = { [weak self] state in MainActor.assumeIsolated { self?.voiceState = state } }
        voice.onMicrophones = { [weak self] list in MainActor.assumeIsolated { self?.microphones = list } }
    }

    func start() {
        finder.start()
        voice.announce()
        wake = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.running.values.forEach { $0.reassert() }
                self?.voice.restart(after: 1)
            }
        }
    }

    func finish() {
        voice.configure(listening: false, source: .automatic(devices: []))
        running.values.forEach { $0.finish() }
    }

    // MARK: Devices

    var selected: ConnectedDevice? { devices.first { $0.id == selectedID } ?? devices.first }

    func level(of id: String) -> Double { demo ? 0.7 : running[id]?.level ?? 0 }

    func change(_ id: String, _ edit: (inout LightSettings) -> Void) {
        guard let i = devices.firstIndex(where: { $0.id == id }) else { return }
        var new = devices[i].settings
        edit(&new)
        guard new != devices[i].settings else { return }
        devices[i].settings = new
        guard !demo else { return }
        store.save(new, for: id)
        defaults.set(store.json, forKey: "devices")
        running[id]?.apply(new)
        updateVoice()
    }

    private func add(_ found: FoundDevice) {
        for layout in found.layouts {
            guard let lamp = LampDevice(service: found.service, name: found.name, layout: layout, voice: voice) else { continue }
            let key = DeviceStore.key(vendor: found.vendor, product: found.product, serial: found.serial, taken: Set(running.keys))
            lamp.onState = { [weak self] state in
                MainActor.assumeIsolated {
                    guard let self, let i = self.devices.firstIndex(where: { $0.id == key }) else { return }
                    self.devices[i].state = state
                }
            }
            running[key] = lamp
            keys[found.registryID, default: []].append(key)
            let saved = store.settings(for: key)
            devices.append(ConnectedDevice(id: key, name: found.name, settings: saved ?? LightSettings()))
            devices.sort { ($0.name, $0.id) < ($1.name, $1.id) }
            // A device nobody configured yet is only listed, not touched.
            if let saved { lamp.apply(saved) }
        }
        updateVoice()
    }

    private func remove(_ registryID: UInt64) {
        for key in keys.removeValue(forKey: registryID) ?? [] {
            running.removeValue(forKey: key)?.abandon()
            devices.removeAll { $0.id == key }
        }
        updateVoice()
    }

    private func updateVoice() {
        voice.configure(listening: devices.contains { $0.settings.mode == .voice },
                        source: microphoneID.map { .fixed($0) } ?? .automatic(devices: devices.map(\.name)))
    }

    /// Made-up devices for checking the panel: nothing is saved and no microphone is opened.
    func fillForDemo(_ list: [ConnectedDevice]) {
        demo = true
        devices = list
        microphones = [Microphone(id: "1", name: "ROG CARNYX")]
    }

    // MARK: Login item

    var launchAtLogin: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            objectWillChange.send()
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                loginError = nil
            } catch {
                loginError = error.localizedDescription
            }
        }
    }
}
