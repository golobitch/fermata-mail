#if DEBUG
import AppKit

/// `-snapshot <name>` (Debug builds only): a few seconds after launch, writes every visible
/// window to `/private/tmp/fermata-snapshots/<name>-<n>.png`, so layout can be compared with
/// the mock without screen-recording permission. `-snapshotSize 1100x700` first resizes the main
/// window's content to that size (the RF0-5 minimum-size check). `-snapshotQuit YES` quits once
/// they are written, so `scripts/snapshots.sh` can take one screen per launch.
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
        // Every window moves to the sharpest display, whichever it opened on, so two sets taken
        // while the person works on another display still compare pixel for pixel.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard let sharpest = NSScreen.screens.max(by: { $0.backingScaleFactor < $1.backingScaleFactor }) else { return }
            for window in NSApp.windows where window.isVisible && window.screen != sharpest {
                let area = sharpest.visibleFrame
                window.setFrameOrigin(NSPoint(x: area.midX - window.frame.width / 2, y: area.midY - window.frame.height / 2))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            for window in NSApp.windows { prepare(window) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil }
            takeSettled(windows) { pngs, settled, attempts in
                if !settled { print("snapshot: the windows still changed after \(attempts) takes; writing the last") }
                for (index, (window, png)) in zip(windows, pngs).enumerated() {
                    guard let png else { continue }
                    do {
                        let url = try write(png, name: name, index: index)
                        print("snapshot: \(url.path) \(window.title), \(attempts) takes")
                    } catch {
                        print("snapshot failed: \(error)")
                    }
                }
                if UserDefaults.standard.bool(forKey: "snapshotQuit") { exit(0) }
            }
        }
    }

    /// Ready to be taken: nothing has focus, since whether a launch from a shell makes the app
    /// active varies and a focused field draws its prompt, its caret and its height differently;
    /// and the layout is up to date.
    @MainActor static func prepare(_ window: NSWindow) {
        window.makeFirstResponder(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }

    /// Takes the windows once they hold still: each take is prepared, and two takes `interval`
    /// apart must match byte for byte. Gives up after `attempts` takes and hands back the last,
    /// with `settled` false, so a window caught mid-change (a late layout, a caret) is not
    /// written. A state that holds still yet differs between launches is the view's to fix, as the
    /// notes field in `calendar-week` was (`Theme.lines`, DM2 review).
    @MainActor static func takeSettled(_ windows: [NSWindow], attempts: Int = 10, interval: TimeInterval = 0.3,
                                       completion: @escaping @MainActor (_ pngs: [Data?], _ settled: Bool, _ attempts: Int) -> Void) {
        func take(_ count: Int, previous: [Data?]?) {
            windows.forEach(prepare)
            let pngs = windows.map { image(of: $0)?.representation(using: .png, properties: [:]) }
            if let previous, previous == pngs, !pngs.contains(nil) {
                completion(pngs, true, count)
            } else if count >= attempts {
                completion(pngs, false, count)
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + interval) { take(count + 1, previous: pngs) }
            }
        }
        take(1, previous: nil)
    }

    /// The window's content as it shows. A message body is in it too: WebKit draws a page in
    /// another process, yet `cacheDisplay` takes it in (checked in dark mode, DM2 step 1).
    @MainActor static func image(of window: NSWindow) -> NSBitmapImageRep? {
        guard let view = window.contentView, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return nil }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        return bitmap
    }
}
#endif
