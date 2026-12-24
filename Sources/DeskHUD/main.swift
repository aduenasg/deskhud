import AppKit

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
    MainActor.assumeIsolated {
        Snapshot.run(output: args[i + 1], wallpaper: i + 2 < args.count ? args[i + 2] : nil)
    }
    exit(0)
}

// Claude Code status line → `DeskHUD --save-claude-limits` (JSON on standard input).
// Saves only the plan limits (`rate_limits`) for the Claude widget; nothing else is stored.
if args.contains("--save-claude-limits") {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    if let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let rl = obj["rate_limits"] {
        let out: [String: Any] = ["rate_limits": rl, "saved_at": Date().timeIntervalSince1970]
        let file = ClaudeLimits.file
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let json = try? JSONSerialization.data(withJSONObject: out) { try? json.write(to: file, options: .atomic) }
    }
    exit(0)
}

// Diagnostics: `DeskHUD --claude-limits` prints what is left of the Claude plan and exits.
if args.contains("--claude-limits") {
    guard let l = ClaudeLimits.load() else { print(L("No data yet: open Claude Code so its status line can save it.", "Sin datos: abre Claude Code para que la barra de estado los guarde.")); exit(1) }
    let now = Date()
    for (name, lim) in [(L("Session (5 h)", "Sesión (5 h)"), l.session), (L("Week", "Semana"), l.week)] {
        guard let lim else { continue }
        print("\(name): \(Int(lim.remaining(at: now).rounded())) % " + L("left", "libre"), lim.resetsAt.map { "· " + L("resets", "se renueva") + " \(fmtUntil($0, from: now))" } ?? "")
    }
    if let s = l.savedAt { print(L("Read", "Leído") + " \(fmtAgo(s, from: now))") }
    exit(0)
}

// Test: `DeskHUD --test-resize` simulates dragging a widget corner and checks that it resizes.
if let i = args.firstIndex(of: "--test-resize") {
    MainActor.assumeIsolated { ResizeSelfTest.run(output: i + 1 < args.count ? args[i + 1] : nil) }
    exit(0)
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon
app.run()
