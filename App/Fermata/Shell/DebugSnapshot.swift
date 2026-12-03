#if DEBUG
import AppKit

/// `-snapshot <name>` (Debug builds only): a few seconds after launch, writes every visible
/// window to `/private/tmp/fermata-snapshots/<name>-<n>.png`, so layout can be compared with
/// the mock without screen-recording permission. `-snapshotSize 1100x700` first resizes the main
/// window's content to that size (the RF0-5 minimum-size check).
enum DebugSnapshot {
    /// Outside the app's container, which macOS keeps other apps (a shell included) from reading.
    /// Debug builds carry a sandbox exception for this folder only (`scripts/generate-project.sh`).
    static let directory = URL(filePath: "/private/tmp/fermata-snapshots", directoryHint: .isDirectory)

    static func write(_ png: Data, name: String, index: Int) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(name)-\(index).png")
        try png.write(to: url)
        return url
    }

    /// A window's content view; a panel's whole frame. An alert's content view caches its icon
    /// alone, without its text or buttons (the quit question, `send-quit`).
    static func capturedView(of window: NSWindow) -> NSView? {
        guard let content = window.contentView else { return nil }
        return window is NSPanel ? content.superview ?? content : content
    }

    static func scheduleIfRequested() {
        guard let name = UserDefaults.standard.string(forKey: "snapshot") else { return }
        if let size = UserDefaults.standard.string(forKey: "snapshotSize") {
            let parts = size.split(separator: "x").compactMap { Double($0) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                if parts.count == 2, let main = NSApp.windows.first(where: { $0.identifier?.rawValue == WindowID.main || $0.title == "Fermata" }) {
                    main.setContentSize(NSSize(width: parts[0], height: parts[1]))
                }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil }
            for (index, window) in windows.enumerated() {
                guard let view = capturedView(of: window),
                    let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds)
                else { continue }
                view.cacheDisplay(in: view.bounds, to: bitmap)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { continue }
                do {
                    let url = try write(png, name: name, index: index)
                    print("snapshot: \(url.path) \(Int(view.bounds.width))x\(Int(view.bounds.height)) \(window.title)")
                } catch {
                    print("snapshot failed: \(error)")
                }
            }
            // Once taken, the quit question (`send-quit`) goes as Don’t Quit, so the run can be
            // stopped like any other, not in the middle of quitting.
            if NSApp.modalWindow != nil { NSApp.abortModal() }
        }
    }
}
#endif
