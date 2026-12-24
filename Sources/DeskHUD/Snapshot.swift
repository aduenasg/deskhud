import AppKit
import SwiftUI

/// Design tool: `DeskHUD --snapshot out.png [wallpaper.png]`
/// Renders the widgets over a wallpaper without opening windows.
enum Snapshot {
    static var isActive = false

    /// Made-up projects for the preview (no real folder is read).
    private static func sampleProjects() -> [Project] {
        let names: [(String, String, Double, [Int], GitState?)] = [
            ("deskhud", "Swift", 0.1, [0, 1, 2, 4, 5], GitState(branch: "main", changes: 3, ahead: 1)),
            ("weather-cli", "Node", 3, [0, 2, 3, 6], GitState(branch: "main", changes: 0, ahead: 0)),
            ("portfolio", "Vite", 26, [1, 3], GitState(branch: "main", changes: 2, ahead: 0)),
            ("habit-tracker", "Python", 50, [4], nil),
            ("recipes-api", "Node", 24 * 9, [], GitState(branch: "dev", changes: 7, ahead: 2)),
            ("notes", L("Folder", "Carpeta"), 24 * 40, [], nil),
        ]
        return names.enumerated().map { i, n in
            var days = Array(repeating: false, count: 14)
            for d in n.3 { days[13 - d] = true }
            var p = Project(url: URL(fileURLWithPath: "/tmp/\(n.0)"), folderName: n.0, stack: n.1,
                            lastActivity: Date().addingTimeInterval(-n.2 * 3600), activeDays: days, git: n.4)
            p.colorIndex = i
            return p
        }
    }

    /// Made-up data just to see the design (never used by the real widgets).
    @MainActor
    private static func fillSample(_ s: StravaStore) {
        func act(_ id: Int, _ name: String, _ sport: String, _ km: Double, _ min: Int, _ daysAgo: Int, _ elev: Double = 40) -> StravaActivity {
            let d = Calendar.current.date(byAdding: .day, value: -daysAgo, to: Date())!
            return StravaActivity(id: id, name: name, sport_type: sport, type: sport, distance: km * 1000,
                                  moving_time: min * 60, total_elevation_gain: elev,
                                  start_date: ISO8601DateFormatter().string(from: d),
                                  average_speed: km * 1000 / Double(min * 60))
        }
        s.athleteName = "Atleta"
        s.phase = .ready
        s.updatedAt = Date()
        s.recent = [act(1, "Rodaje suave", "Run", 8.2, 44, 0), act(2, "Fuerza tren inferior", "WeightTraining", 0, 50, 1),
                    act(3, "Series 6×800", "Run", 10.4, 52, 2, 60)]
        s.thisWeek = WeekSummary(distanceKm: 46.8, movingSeconds: 5 * 3600 + 20 * 60, elevation: 640, count: 5)
        s.lastWeek = WeekSummary(distanceKm: 41.2, movingSeconds: 4 * 3600, elevation: 500, count: 4)
        var w = StravaStore.emptyWeek()
        let today = w.firstIndex { $0.isToday } ?? 3
        let plan: [[(SportKind, Double)]] = [[(.run, 52)], [(.strength, 50)], [(.ride, 95)], [(.run, 44)], [], [(.run, 100)], [(.swim, 40)]]
        for i in 0...today { w[i].segments = plan[i].map { (kind: $0.0, minutes: $0.1) } }
        s.days = w
        s.year = YearTotals(runKm: 1186, rideKm: 642, swimKm: 0)
        // Made-up runs over the last 14 weeks for the running charts
        var runs: [StravaActivity] = []
        for d in stride(from: 98, through: 0, by: -1) where d % 7 == 1 || d % 7 == 3 || d % 7 == 5 {
            let km = 4 + Double((d * 37) % 7) + (d % 7 == 5 ? 4 : 0)
            let pace = 6.9 - Double(98 - d) / 98 * 0.5 + Double((d * 13) % 5) / 20   // min/km
            runs.append(act(1000 + d, "Rodaje", "Run", km, Int(km * pace), d))
        }
        s.run = RunStats(runs, historyStart: Calendar.current.date(byAdding: .day, value: -364, to: Date())!, cal: StravaStore.calendar)
        s.run.yearKm = 1186; s.run.yearRuns = 140; s.run.yearSeconds = 128 * 3600; s.run.streakWeeks = 45
    }

    @MainActor
    static func run(output: String, wallpaper: String?) {
        isActive = true
        let store = ProjectsStore()
        store.projects = sampleProjects()
        let metrics = MetricsStore()
        metrics.cpu = 0.34; metrics.cpuHistory = (0..<60).map { 0.2 + 0.25 * abs(sin(Double($0) / 7)) }
        metrics.memHistory = (0..<60).map { 0.66 + 0.03 * sin(Double($0) / 9) }
        metrics.downHistory = (0..<60).map { 40_000 + 900_000 * pow(abs(sin(Double($0) / 5)), 3) }
        metrics.upHistory = (0..<60).map { 8_000 + 120_000 * pow(abs(cos(Double($0) / 6)), 4) }
        metrics.netDown = metrics.downHistory.last!; metrics.netUp = metrics.upHistory.last!
        metrics.battery = BatteryInfo(percent: 76, charging: true, onAC: true)
        metrics.memory = MemoryInfo.current(); metrics.disk = DiskInfo.current()

        let strava = StravaStore()
        if ProcessInfo.processInfo.environment["SNAPSHOT_SETUP"] == nil { fillSample(strava) }

        // Made-up Claude limits
        let claude = ClaudeLimitsStore()
        claude.limits = ClaudeLimits(session: PlanLimit(usedPercent: 64, resetsAt: Date().addingTimeInterval(95 * 60)),
                                     week: PlanLimit(usedPercent: 31, resetsAt: Date().addingTimeInterval(3.2 * 86400)),
                                     savedAt: Date().addingTimeInterval(-120))

        let bg: NSImage? = wallpaper.flatMap { NSImage(contentsOfFile: $0) }
        let scene = ZStack(alignment: .topLeading) {
            if let bg { Image(nsImage: bg).resizable().aspectRatio(contentMode: .fill) } else { Color.black }
            HStack(alignment: .top, spacing: 16) {
                ProjectsView(store: store)
                TrainingView(store: strava)
                Spacer()
                WidgetView(store: metrics)
            }
            .padding(28)
            VStack { Spacer(); HStack { Spacer(); ClaudeView(store: claude) } }.padding(28)
        }
        .frame(width: 1800, height: 1000)
        .clipped()

        let r = ImageRenderer(content: scene)
        r.scale = 2
        guard let cg = r.cgImage else { print("render failed"); return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
        print("snapshot → \(output)")
    }
}
