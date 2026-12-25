import Foundation
import AppKit

// Claude plan limits (5-hour session and week), exactly as Claude Code passes them to its status line.
// The status line hook (~/.claude/deskhud-statusline.sh, set up by the installer) saves them to
// ~/Library/Application Support/DeskHUD/claude-limits.json on every update.
// So they only refresh while Claude Code is running.

struct PlanLimit: Equatable {
    let usedPercent: Double      // 0…100
    let resetsAt: Date?

    /// What is left, in %. If the window has already reset, everything is left.
    func remaining(at now: Date) -> Double {
        if let r = resetsAt, r <= now { return 100 }
        return max(0, min(100, 100 - usedPercent))
    }
}

struct ClaudeLimits: Equatable {
    var session: PlanLimit?      // 5-hour window
    var week: PlanLimit?         // 7-day window
    var savedAt: Date?

    static var file: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/DeskHUD/claude-limits.json")
    }

    static func load() -> ClaudeLimits? {
        guard let data = try? Data(contentsOf: file),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let rl = root["rate_limits"] as? [String: Any] else { return nil }

        func date(_ v: Any?) -> Date? {
            if let n = v as? NSNumber { return Date(timeIntervalSince1970: n.doubleValue) }
            if let s = v as? String {
                if let n = Double(s) { return Date(timeIntervalSince1970: n) }
                return ISO8601DateFormatter().date(from: s)
            }
            return nil
        }
        func limit(_ key: String) -> PlanLimit? {
            guard let o = rl[key] as? [String: Any], let used = (o["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            return PlanLimit(usedPercent: used, resetsAt: date(o["resets_at"]))
        }
        return ClaudeLimits(session: limit("five_hour"), week: limit("seven_day"), savedAt: date(root["saved_at"]))
    }
}

@MainActor
final class ClaudeLimitsStore: ObservableObject {
    @Published var limits: ClaudeLimits?
    @Published var now = Date()
    private var timer: Timer?

    func start() {
        refresh()
        let t = Timer(timeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        t.tolerance = 5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        limits = ClaudeLimits.load()
        now = Date()
    }

    // MARK: - Open Claude Code in a folder

    private static let lastFolderKey = "DeskHUD.claude.lastFolder"

    /// Asks for a folder and opens a new terminal window running `claude` in it.
    func openClaudeInFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        if let last = UserDefaults.standard.string(forKey: Self.lastFolderKey) {
            panel.directoryURL = URL(fileURLWithPath: last)
        }
        panel.message = L("Where do you want to open Claude Code?", "¿Dónde quieres abrir Claude Code?")
        panel.prompt = L("Open Claude here", "Abrir Claude aquí")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: Self.lastFolderKey)
        Self.launchClaude(in: url)
    }

    /// Writes a one-shot .command script and opens it with the default terminal app
    /// (Terminal, or whatever handles .command files). No Automation permission needed.
    static func launchClaude(in folder: URL) {
        func quote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let script = """
        #!/bin/zsh -l
        rm -f -- "$0"
        export PATH="$HOME/.local/bin:$HOME/.claude/local:/opt/homebrew/bin:/usr/local/bin:$PATH"
        cd -- \(quote(folder.path)) || exit 1
        clear
        if command -v claude >/dev/null 2>&1; then
          claude
        else
          echo "\(L("Claude Code isn't installed (the claude command wasn't found).", "Claude Code no está instalado (no se encontró el comando claude)."))"
        fi
        exec /bin/zsh -l
        """
        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("deskhud-claude-\(UUID().uuidString.prefix(8)).command")
        do {
            try script.write(to: file, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch {
            NSSound.beep(); return
        }
        NSWorkspace.shared.open(file)
    }
}

// MARK: - Formato

/// "in 38 min", "in 2 h 10 min", "Thursday at 14:00"
func fmtUntil(_ d: Date, from now: Date) -> String {
    let s = Int(d.timeIntervalSince(now))
    if s <= 0 { return "ya" }
    if s < 3600 { return L("in", "en") + " \(max(1, s / 60)) min" }
    if s < 24 * 3600 { return L("in", "en") + " \(s / 3600) h \(String(format: "%02d", (s % 3600) / 60)) min" }
    let f = DateFormatter()
    f.locale = Config.locale
    f.timeZone = TimeZone.current
    f.dateFormat = L("EEEE 'at' HH:mm", "EEEE 'a las' HH:mm")
    return L("on ", "el ") + f.string(from: d)
}

/// "now", "5 min ago", "2 h ago", "3 days ago"
func fmtAgo(_ d: Date, from now: Date) -> String {
    let s = Int(now.timeIntervalSince(d))
    if s < 90 { return L("now", "ahora") }
    if s < 3600 { return L("\(s / 60) min ago", "hace \(s / 60) min") }
    if s < 86400 { return L("\(s / 3600) h ago", "hace \(s / 3600) h") }
    return L("\(s / 86400) days ago", "hace \(s / 86400) días")
}
