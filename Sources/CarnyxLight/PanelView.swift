import CarnyxCore
import SwiftUI

struct PanelView: View {
    @ObservedObject var model: LightModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.devices.isEmpty {
                Text("No devices with controllable lighting").font(.headline)
                Hint("Connect a device that supports LampArray (Windows Dynamic Lighting) and it will appear here automatically.")
            } else {
                deviceList
                Divider()
                if let device = model.selected { DeviceSettings(model: model, device: device).id(device.id) }
            }
            Divider()
            footer
        }
        .padding(16)
        .frame(width: 300)
    }

    private var deviceList: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(model.devices) { device in
                let chosen = device.id == model.selected?.id
                Button { model.selectedID = device.id } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(device.name).fontWeight(chosen ? .semibold : .regular).lineLimit(1)
                            Text(device.settings.mode.title).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if case .ready(let lamps) = device.state {
                            Text(lamps == 1 ? "1 lamp" : "\(lamps) lamps").font(.caption).foregroundStyle(.secondary)
                        } else if device.state != .untouched {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        }
                    }
                    .padding(.horizontal, 8).padding(.vertical, 5)
                    .background(chosen && model.devices.count > 1 ? Color.accentColor.opacity(0.18) : .clear, in: .rect(cornerRadius: 6))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(chosen ? .isSelected : [])
            }
        }
        .padding(.horizontal, -8)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Toggle("Launch at login", isOn: $model.launchAtLogin).toggleStyle(.checkbox)
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }
            }
            if let error = model.loginError { Hint(error) }
        }
    }
}

private extension LightMode {
    var title: String {
        switch self {
        case .native: "Built-in effect"
        case .solid: "Solid color"
        case .cycle: "Color cycle"
        case .voice: "Voice"
        case .off: "Lighting off"
        }
    }
}

/// Modes and colors of one device.
private struct DeviceSettings: View {
    @ObservedObject var model: LightModel
    let device: ConnectedDevice
    @State private var editing: Swatch?
    @State private var visible = false

    /// Which color the sliders under the swatches belong to.
    enum Swatch: Equatable { case cycle(Int), quiet, loud }

    private var settings: LightSettings { device.settings }
    private var mode: LightMode { settings.mode }

    private func bind<T>(_ path: WritableKeyPath<LightSettings, T>) -> Binding<T> {
        Binding(get: { settings[keyPath: path] }, set: { value in model.change(device.id) { $0[keyPath: path] = value } })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            problem
            ForEach(LightMode.allCases, id: \.self) { value in
                row(value)
                if mode == value, value != .native, value != .off {
                    VStack(alignment: .leading, spacing: 10) {
                        switch value {
                        case .native, .off: EmptyView()
                        case .solid: ColorSliders(color: bind(\.solid))
                        case .cycle: cycleDetails
                        case .voice: voiceDetails
                        }
                    }
                    .padding(.leading, 24)
                }
            }
            LabeledSlider("Brightness", value: bind(\.brightness)).disabled(mode == .native || mode == .off)
        }
        .onChange(of: mode) { editing = nil }
    }

    @ViewBuilder private var problem: some View {
        switch device.state {
        case .untouched, .ready: EmptyView()
        case .noPermission:
            Hint("macOS is blocking control of this device. Turn on Carnyx Light under Input Monitoring, then reopen the app.")
            Button("Open privacy settings") { openPrivacy("ListenEvent") }
        case .failed:
            Hint("The device is not responding to lighting commands. Retrying every second.")
        }
    }

    private func row(_ value: LightMode) -> some View {
        Button { model.change(device.id) { $0.mode = value } } label: {
            HStack(spacing: 8) {
                Image(systemName: mode == value ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(mode == value ? Color.accentColor : .secondary)
                Text(value.title)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(mode == value ? .isSelected : [])
    }

    @ViewBuilder private var cycleDetails: some View {
        let count = settings.cycle.count
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in swatch(.cycle(i), settings.cycle[i], label: "Color \(i + 1)") }
            if count < LightSettings.colorCount.upperBound {
                Button {
                    model.change(device.id) {
                        var next = $0.cycle[$0.cycle.count - 1]
                        next.hue = (next.hue + 0.2).truncatingRemainder(dividingBy: 1)
                        $0.cycle.append(next)
                    }
                    editing = .cycle(count)
                } label: { Image(systemName: "plus.circle").font(.title2) }
                    .buttonStyle(.plain).help("Add a color")
            }
            Spacer()
            if case .cycle(let i) = editing, count > LightSettings.colorCount.lowerBound, i < count {
                Button {
                    editing = nil
                    model.change(device.id) { $0.cycle.remove(at: i) }
                } label: { Image(systemName: "trash") }
                    .buttonStyle(.plain).help("Remove the selected color")
            }
        }
        if case .cycle(let i) = editing, i < count {
            ColorSliders(color: Binding(
                get: { i < settings.cycle.count ? settings.cycle[i] : LampColor(hue: 0) },
                set: { color in model.change(device.id) { if i < $0.cycle.count { $0.cycle[i] = color } } }
            ))
        } else {
            Hint("Click a color to change it")
        }
        LabeledSlider("Speed", value: bind(\.speed))
        Picker("Lamps", selection: bind(\.wave)) {
            Text("together").tag(false)
            Text("wave").tag(true)
        }
        .pickerStyle(.segmented)
    }

    @ViewBuilder private var voiceDetails: some View {
        HStack(spacing: 8) {
            Text("quiet").font(.caption).foregroundStyle(.secondary)
            swatch(.quiet, settings.quiet, label: "Quiet color")
            Spacer()
            Text("loud").font(.caption).foregroundStyle(.secondary)
            swatch(.loud, settings.loud, label: "Loud color")
        }
        switch editing {
        case .quiet: ColorSliders(color: bind(\.quiet))
        case .loud: ColorSliders(color: bind(\.loud))
        default: Hint("Click a color to change it")
        }
        LabeledSlider("Sensitivity", value: bind(\.sensitivity))
        Picker("Microphone", selection: $model.microphoneID) {
            Text("Automatic").tag(String?.none)
            ForEach(model.microphones) { Text($0.name).tag(String?.some($0.id)) }
            if let id = model.microphoneID, !model.microphones.contains(where: { $0.id == id }) {
                Text("Not connected").tag(String?.some(id))
            }
        }
        switch model.voiceState {
        case .listening, .off:
            // The closed panel stays alive in memory, so the meter must stop by itself.
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !visible)) { _ in
                LevelMeter(level: model.level(of: device.id))
            }
            .accessibilityLabel("Voice level")
            .background(WindowVisibility(visible: $visible))
        case .denied:
            Hint("No microphone access, so the lighting cannot hear your voice.")
            Button("Open privacy settings") { openPrivacy("Microphone") }
        case .microphoneMissing: Hint("The selected microphone is not connected.")
        case .failed: Hint("Could not start listening to the microphone. Switch modes to try again.")
        }
    }

    private func openPrivacy(_ section: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(section)")!)
    }

    private func swatch(_ id: Swatch, _ color: LampColor, label: String) -> some View {
        Button { editing = editing == id ? nil : id } label: {
            Circle().fill(color.view)
                .overlay(Circle().strokeBorder(editing == id ? Color.primary : Color.primary.opacity(0.2), lineWidth: editing == id ? 2 : 1))
                .frame(width: 24, height: 24)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// A row of segments like on a mixing desk. It jumps straight to the current value.
private struct LevelMeter: View {
    let level: Double
    private static let count = 28

    var body: some View {
        Canvas { context, size in
            let gap = 2.0
            let width = (size.width - gap * Double(Self.count - 1)) / Double(Self.count)
            let lit = Int((min(max(level, 0), 1) * Double(Self.count)).rounded())
            for i in 0..<Self.count {
                let share = Double(i) / Double(Self.count)
                let color: Color = share < 0.65 ? .green : share < 0.85 ? .yellow : .red
                let segment = CGRect(x: Double(i) * (width + gap), y: 0, width: width, height: size.height)
                context.fill(Path(roundedRect: segment, cornerRadius: 1.5), with: .color(i < lit ? color : .primary.opacity(0.12)))
            }
        }
        .frame(height: 14)
        .accessibilityElement()
        .accessibilityValue("\(Int(level * 100)) %")
    }
}

private struct Hint: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
    }
}

private struct ColorSliders: View {
    @Binding var color: LampColor

    var body: some View {
        VStack(spacing: 8) {
            GradientSlider(label: "Hue", value: $color.hue,
                           colors: (0...6).map { LampColor(hue: Double($0) / 6).view })
            GradientSlider(label: "Saturation", value: $color.saturation,
                           colors: [.white, LampColor(hue: color.hue).view])
            GradientSlider(label: "Color brightness", value: $color.value,
                           colors: [.black, LampColor(hue: color.hue, saturation: color.saturation).view])
        }
    }
}

private struct GradientSlider: View {
    let label: String
    @Binding var value: Double
    let colors: [Color]
    private let knob = 16.0

    var body: some View {
        GeometryReader { geo in
            let travel = max(geo.size.width - knob, 1)
            ZStack(alignment: .leading) {
                Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15)))
                    .frame(height: 12)
                Circle().fill(.white).shadow(radius: 1.5).frame(width: knob, height: knob).offset(x: value * travel)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value = min(max(($0.location.x - knob / 2) / travel, 0), 1) })
        }
        .frame(height: knob)
        .help(label)
        .accessibilityElement()
        .accessibilityLabel(label)
        .accessibilityValue("\(Int(value * 100)) %")
        .accessibilityAdjustableAction { value = min(max(value + ($0 == .increment ? 0.05 : -0.05), 0), 1) }
    }
}

private struct LabeledSlider: View {
    let title: String
    @Binding var value: Double

    init(_ title: String, value: Binding<Double>) {
        self.title = title
        _value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Slider(value: $value, in: 0...1).labelsHidden().accessibilityLabel(title)
        }
    }
}

private extension LampColor {
    var view: Color {
        let c = rgb
        return Color(.sRGB, red: c.r, green: c.g, blue: c.b)
    }
}

/// Tells whether the window around this view is on screen.
private struct WindowVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> Probe {
        let probe = Probe()
        probe.onChange = { visible = $0 }
        return probe
    }

    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        var onChange: ((Bool) -> Void)?
        private var observer: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let observer { NotificationCenter.default.removeObserver(observer) }
            observer = nil
            if let window {
                observer = NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.report() }
                }
            }
            // Not during the view update that is going on right now.
            DispatchQueue.main.async { [weak self] in self?.report() }
        }

        private func report() { onChange?(window?.occlusionState.contains(.visible) ?? false) }
    }
}
