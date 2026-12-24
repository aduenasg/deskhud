import Foundation

enum ProjectScanner {
    static var root: URL { Config.projectsFolder }

    /// Heavy or generated folders that don't count as "activity".
    private static let ignoredDirs: Set<String> = [
        ".git", "node_modules", ".venv", "venv", "env", "__pycache__", ".build", "build",
        "dist", ".next", ".cache", ".pytest_cache", ".mypy_cache", ".idea", ".vscode", ".claude"
    ]
    private static let maxFilesPerProject = 25_000

    static func scanAll() -> [Project] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey],
                                                        options: [.skipsHiddenFiles]) else { return [] }
        return entries
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .enumerated()
            .map { i, url in var p = scan(url); p.colorIndex = i; return p }   // fixed color by alphabetical order
            .sorted { $0.lastActivity > $1.lastActivity }
    }

    static func scan(_ url: URL) -> Project {
        let (last, days) = activity(in: url)
        return Project(url: url, folderName: url.lastPathComponent, stack: detectStack(url),
                       lastActivity: last, activeDays: days, git: gitState(url))
    }

    // MARK: - Stack
    static func detectStack(_ url: URL) -> String {
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? [])
        func has(_ n: String) -> Bool { names.contains(n) }
        func hasPrefix(_ p: String) -> Bool { names.contains { $0.hasPrefix(p) } }
        func hasSuffix(_ s: String) -> Bool { names.contains { $0.hasSuffix(s) } }

        if has("Package.swift") || hasSuffix(".xcodeproj") { return "Swift" }
        if hasPrefix("next.config") { return "Next.js" }
        if hasPrefix("vite.config") { return "Vite" }
        if has("package.json") { return "Node" }
        if has("pyproject.toml") || has("requirements.txt") || hasSuffix(".py") { return "Python" }
        if has("index.html") { return "HTML" }
        return L("Folder", "Carpeta")
    }

    // MARK: - Activity (latest date + 14-day map)
    static func activity(in url: URL) -> (Date, [Bool]) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        var days = Array(repeating: false, count: 14)
        var newest = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast

        let keys: [URLResourceKey] = [.contentModificationDateKey, .isDirectoryKey]
        guard let en = FileManager.default.enumerator(at: url, includingPropertiesForKeys: keys,
                                                      options: [.skipsPackageDescendants]) else { return (newest, days) }
        var count = 0
        for case let f as URL in en {
            guard let v = try? f.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isDirectory == true {
                if ignoredDirs.contains(f.lastPathComponent) { en.skipDescendants() }
                continue
            }
            if f.lastPathComponent == ".DS_Store" { continue }
            guard let d = v.contentModificationDate else { continue }
            if d > newest { newest = d }
            let ago = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: today).day ?? 99
            if (0..<14).contains(ago) { days[13 - ago] = true }
            count += 1
            if count >= maxFilesPerProject { break }
        }
        return (newest, days)
    }

    // MARK: - Git
    static func gitState(_ url: URL) -> GitState? {
        guard FileManager.default.fileExists(atPath: url.appendingPathComponent(".git").path) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        p.arguments = ["-C", url.path, "status", "--porcelain=v1", "-b"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, let text = String(data: data, encoding: .utf8) else { return nil }

        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        var branch = "?"
        var ahead = 0
        if let head = lines.first, head.hasPrefix("## ") {
            let h = head.dropFirst(3)
            if h.hasPrefix("HEAD") { branch = "detached" }
            else {
                let name = h.hasPrefix("No commits yet on ") ? h.dropFirst("No commits yet on ".count) : h
                // "main...origin/main [ahead 1]" → "main"
                branch = String(name.components(separatedBy: "...").first ?? String(name))
                    .components(separatedBy: " ").first ?? "?"
            }
            if let r = h.range(of: "ahead ") {
                ahead = Int(h[r.upperBound...].prefix { $0.isNumber }) ?? 0
            }
        }
        return GitState(branch: branch, changes: max(0, lines.count - 1), ahead: ahead)
    }
}
