import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = SiftApp.shared
    func applicationDidFinishLaunching(_ n: Notification) {
        Fonts.register()
        if let s = NSScreen.main { Loader.shared.screenPixels = min(4096, max(s.frame.width, s.frame.height) * s.backingScaleFactor) }
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let s = self?.store, NSApp.modalWindow == nil, !(e.window?.firstResponder is NSText), e.window?.isSheet != true, e.window is NSPanel == false else { return e }
            let f = e.modifierFlags
            let digit = Self.digit(e.keyCode)
            let chars = f.contains(.option) || (f.contains(.shift) && !f.contains(.command) && !digit.isEmpty)
                ? digit : (e.charactersIgnoringModifiers ?? "").lowercased()
            return s.key(chars, code: e.keyCode, cmd: f.contains(.command), shift: f.contains(.shift), alt: f.contains(.option), ctrl: f.contains(.control), held: e.isARepeat) ? nil : e
        }
        // An empty toolbar makes the title area as tall as our top bar, so the window buttons line up with it.
        DispatchQueue.main.async { if let w = NSApp.windows.first { w.toolbar = NSToolbar(); w.toolbarStyle = .unified; w.titlebarSeparatorStyle = .none } }
        // The red button puts Sift away like Command-H: one click on the Dock icon brings everything back. It used to end the app without a word, which looked like a crash.
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { n in
            guard let w = n.object as? NSWindow, !(w is NSPanel), w.isSheet == false, let b = w.standardWindowButton(.closeButton) else { return }
            b.target = Self.away; b.action = #selector(Away.putAway(_:))
        }
        _ = Access.full     // the first look also puts Sift in the Full Disk Access list
        // In full screen the empty toolbar would only take space from the photo.
        let c = NotificationCenter.default
        c.addObserver(forName: NSWindow.willEnterFullScreenNotification, object: nil, queue: .main) { [store] n in (n.object as? NSWindow)?.toolbar?.isVisible = false; store.fullScreen = true }
        c.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { [store] n in (n.object as? NSWindow)?.toolbar?.isVisible = true; store.fullScreen = false }
        store.rescue()
        Shot.runIfAsked(store)
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let folder = urls.first(where: { $0.isFileURL && (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }) else { return }
        store.open(folder, reconcileOnOpen: false)
    }
    static func digit(_ c: UInt16) -> String { [18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6", 26: "7", 28: "8", 25: "9"][c] ?? "" }
    static let away = Away()
    func applicationWillTerminate(_ n: Notification) { store.quitting() }
    func applicationShouldTerminateAfterLastWindowClosed(_ a: NSApplication) -> Bool { true }
    /// Never quit in the middle of a copy.
    func applicationShouldTerminate(_ a: NSApplication) -> NSApplication.TerminateReply {
        if store.stage == .cull { store.saveNow() }
        guard store.pending > 0 else { return .terminateNow }
        store.say("Finishing \(Fmt.plural(store.pending, "file")) first")
        func wait() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { if self.store.pending > 0 { wait() } else { self.store.saveNow(); a.reply(toApplicationShouldTerminate: true) } } }
        wait(); return .terminateLater
    }
}

/// Closing the window hides Sift. Only Command-Q ends it.
final class Away: NSObject {
    @objc func putAway(_ sender: Any?) {
        let s = SiftApp.shared; if s.stage == .cull { s.saveNow() }; s.video.pause()
        // A full screen window has a space of its own: leave that first.
        guard let w = NSApp.windows.first(where: { $0.styleMask.contains(.fullScreen) }) else { NSApp.hide(nil); return }
        var o: NSObjectProtocol?
        o = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: w, queue: .main) { _ in o.map(NotificationCenter.default.removeObserver); NSApp.hide(nil) }
        w.toggleFullScreen(nil)
    }
}

enum Access {
    /// True once the user has switched Sift on under Full Disk Access.
    static var full: Bool { (try? FileHandle(forReadingFrom: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/com.apple.TCC/TCC.db")))?.closeFile() != nil }
    static func openSettings() { if SelfTest.quiet("System Settings") { return }; NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")!) }
}

@main struct Main {
    static func main() {
        if CommandLine.arguments.contains("--selftest") { SelfTest.run(); return }
        SiftApp.main()
    }
}
struct SiftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var d
    static let shared = Store(home: ProcessInfo.processInfo.environment["SIFT_HOME"].map { URL(fileURLWithPath: $0) })
    @ObservedObject private var store = SiftApp.shared
    var body: some Scene {
        Window(Brand.name, id: "main") { Root().environmentObject(store) }
            .windowStyle(.hiddenTitleBar).defaultSize(width: 1440, height: 900)
            .commands {
                CommandGroup(replacing: .newItem) { Button("Open Folder…") { store.chooseFolder() }.keyboardShortcut("o") }
                CommandGroup(replacing: .saveItem) { Button("Close Window") { AppDelegate.away.putAway(nil) }.keyboardShortcut("w") }
                CommandGroup(after: .appSettings) { Button(Access.full ? "Full Disk Access Is On" : "Turn On Full Disk Access…") { Access.openSettings() } }
                CommandGroup(replacing: .undoRedo) { Button("Undo") {
                    // While typing an album name, undo belongs to the text.
                    if let t = NSApp.keyWindow?.firstResponder as? NSTextView { t.undoManager?.undo() } else { store.undo() }
                }.keyboardShortcut("z") }
                CommandMenu("Photos") {
                    Toggle("Auto-advance after rating", isOn: $store.advanceAfterRating)
                }
                CommandGroup(replacing: .help) {
                    Button("All keys") { if store.guideStep == nil { store.showHelp = true } }
                    Button("Show the guide again") { store.showGuide() }
                        .disabled(store.stage != .cull || store.visible.isEmpty)
                }
            }
    }
}
