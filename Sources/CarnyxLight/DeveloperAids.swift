import CarnyxCore
import SwiftUI

/// Checks of the panel with made-up devices. They never touch hardware or saved settings.
///
///     CarnyxLight --snapshot file.png voice cycle   draws the panel for devices in these modes
///     CarnyxLight --panel-check                     opens the panel, switches modes, compares sizes and load
@MainActor
enum DeveloperAids {
    /// Returns `false` when the app was started normally.
    static func run(model: LightModel, panel: () -> PanelController) -> Bool {
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--snapshot"), i + 1 < arguments.count {
            fill(model, arguments[(i + 2)...].compactMap(LightMode.init))
            snapshot(model, to: arguments[i + 1])
            exit(0)
        }
        if arguments.contains("--panel-check") {
            fill(model, [.native])
            let panel = panel()
            // The menu bar needs a moment to place the icon.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { Task { exit(await check(model, panel) ? 0 : 1) } }
            return true
        }
        return false
    }

    private static func fill(_ model: LightModel, _ modes: [LightMode]) {
        let names = ["ROG CARNYX", "Keyboard", "Monitor"]
        model.fillForDemo(modes.enumerated().map { n, mode in
            var s = LightSettings()
            s.mode = mode
            return ConnectedDevice(id: "\(n)", name: names[n % names.count], settings: s, state: .ready(lamps: [2, 101, 30][n % 3]))
        })
    }

    private static func check(_ model: LightModel, _ panel: PanelController) async -> Bool {
        panel.toggle()
        var good = true
        try? await Task.sleep(for: .seconds(0.3))
        guard let view = panel.popover.contentViewController?.view, let window = view.window else {
            print("the panel is not open")
            return false
        }
        let top = window.frame.maxY
        for mode in [LightMode.cycle, .native, .voice, .solid, .voice, .native, .cycle, .solid, .off, .voice, .native] {
            model.change("0") { $0.mode = mode }
            // The top edge must stay under the menu bar all the time, not only in the end.
            var strayed = 0.0, strayedFor = 0
            for _ in 0..<40 {
                try? await Task.sleep(for: .milliseconds(10))
                let off = abs(window.frame.maxY - top)
                strayed = max(strayed, off)
                if off >= 1 { strayedFor += 1 }
            }
            let needed = NSHostingController(rootView: PanelView(model: model)).sizeThatFits(in: CGSize(width: 300, height: 10_000)).height
            let ok = abs(view.frame.height - needed) < 1 && window.frame.height - needed < 30 && strayed < 1
            good = good && ok
            print(ok ? "ok  " : "BAD ", mode.rawValue, "needed", needed, "content", view.frame.height, "window", window.frame.height,
                  "top edge off by", strayed, "in \(strayedFor) of 40 looks", panel.popover.isShown ? "" : "CLOSED", window.isVisible ? "" : "HIDDEN", NSApp.isActive ? "" : "inactive", "bottom", window.frame.minY)
        }
        // The voice meter redraws constantly; it must rest once the panel is closed.
        model.change("0") { $0.mode = .voice }
        let open = await load()
        panel.toggle()
        try? await Task.sleep(for: .seconds(0.5))
        let closed = await load()
        print(closed < 1 ? "ok  " : "BAD ", String(format: "processor load: open %.1f %%, closed %.1f %%", open, closed))
        return good && closed < 1
    }

    /// Processor load of this process over two seconds, in percent of one core.
    private static func load() async -> Double {
        func used() -> Double {
            var u = rusage()
            getrusage(RUSAGE_SELF, &u)
            return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
        }
        let start = used()
        try? await Task.sleep(for: .seconds(2))
        return (used() - start) / 2 * 100
    }

    private static func snapshot(_ model: LightModel, to path: String) {
        let view = NSHostingView(rootView: PanelView(model: model).background(Color(nsColor: .windowBackgroundColor)))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: view.fittingSize), styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
