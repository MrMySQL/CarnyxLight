import CarnyxCore
import SwiftUI

@main
@MainActor
enum Main {
    private static let delegate = AppDelegate()

    static func main() {
        NSApplication.shared.delegate = delegate
        NSApplication.shared.setActivationPolicy(.accessory)
        NSApplication.shared.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = LightModel()
    private lazy var panel = PanelController(model: model)
    private var signals: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_: Notification) {
        if DeveloperAids.run(model: model, panel: { panel }) { return }
        // A polite kill or a logout must also give the lighting back.
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { MainActor.assumeIsolated { NSApp.terminate(nil) } }
            source.resume()
            signals.append(source)
        }
        _ = panel
        model.start()
    }

    func applicationWillTerminate(_: Notification) { model.finish() }
}

/// The menu bar icon and the panel under it.
///
/// This is not SwiftUI's `MenuBarExtra`, because its window keeps the largest height it ever had
/// and leaves empty space around the content after switching to a shorter mode.
@MainActor
final class PanelController: NSObject {
    let popover = NSPopover()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)

    init(model: LightModel) {
        super.init()
        item.button?.image = NSImage(systemSymbolName: "mic.fill", accessibilityDescription: "Carnyx Light")
        item.button?.target = self
        item.button?.action = #selector(toggle)
        let content = NSHostingController(rootView: PanelView(model: model))
        content.sizingOptions = .preferredContentSize
        popover.contentViewController = content
        popover.behavior = .transient
        popover.animates = false
    }

    @objc func toggle() {
        if popover.isShown { return popover.performClose(nil) }
        guard let button = item.button else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }
}
