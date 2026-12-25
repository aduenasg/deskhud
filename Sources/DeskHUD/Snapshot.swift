import AppKit
import SwiftUI

/// Design tool: `DeskHUD --snapshot out.png [wallpaper.png]`
/// Renders the widgets over a wallpaper without opening windows.
/// `SNAPSHOT_SCENE=extra` renders only the newer widgets on black.
/// `SNAPSHOT_SCENE=all` renders every widget over the wallpaper (the README hero).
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

    @MainActor private static func sampleProjectsStore() -> ProjectsStore {
        let store = ProjectsStore()
        store.projects = sampleProjects()
        return store
    }

    @MainActor private static func sampleMetrics() -> MetricsStore {
        let metrics = MetricsStore()
        metrics.cpu = 0.34; metrics.cpuHistory = (0..<60).map { 0.2 + 0.25 * abs(sin(Double($0) / 7)) }
        metrics.memHistory = (0..<60).map { 0.66 + 0.03 * sin(Double($0) / 9) }
        metrics.downHistory = (0..<60).map { 40_000 + 900_000 * pow(abs(sin(Double($0) / 5)), 3) }
        metrics.upHistory = (0..<60).map { 8_000 + 120_000 * pow(abs(cos(Double($0) / 6)), 4) }
        metrics.netDown = metrics.downHistory.last!; metrics.netUp = metrics.upHistory.last!
        metrics.battery = BatteryInfo(percent: 76, charging: true, onAC: true)
        metrics.memory = MemoryInfo.current(); metrics.disk = DiskInfo.current()
        return metrics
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

    @MainActor private static func sampleStrava() -> StravaStore {
        let strava = StravaStore()
        if ProcessInfo.processInfo.environment["SNAPSHOT_SETUP"] == nil { fillSample(strava) }
        return strava
    }

    @MainActor private static func sampleClaude() -> ClaudeLimitsStore {
        let claude = ClaudeLimitsStore()
        claude.limits = ClaudeLimits(session: PlanLimit(usedPercent: 64, resetsAt: Date().addingTimeInterval(95 * 60)),
                                     week: PlanLimit(usedPercent: 31, resetsAt: Date().addingTimeInterval(3.2 * 86400)),
                                     savedAt: Date().addingTimeInterval(-120))
        return claude
    }

    @MainActor private static func sampleCalendar(_ strava: StravaStore) -> CalendarStore {
        let calendar = CalendarStore(strava: strava)
        let cal = CalendarStore.calendar
        let today = cal.startOfDay(for: Date())
        func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { cal.date(byAdding: .minute, value: h * 60 + m, to: cal.date(byAdding: .day, value: day, to: today)!)! }
        func ev(_ src: CalSource, _ title: String, _ day: Int, _ h: Int, _ m: Int = 0, mins: Int = 60, allDay: Bool = false, color: Color? = nil, detail: String? = nil) -> CalEvent {
            CalEvent(id: "\(src)\(title)\(day)", source: src, title: title, start: at(day, allDay ? 0 : h, allDay ? 0 : m),
                     end: at(day, allDay ? 0 : h, (allDay ? 0 : m) + mins), allDay: allDay, color: color ?? src.color, detail: detail)
        }
        let holidays = LinkCalendar(name: L("Holidays", "Festivos"), url: "https://example.com/h.ics", color: "yellow")
        let work = LinkCalendar(name: L("Work", "Trabajo"), url: "https://example.com/w.ics", color: "pink")
        calendar.loadSample(links: [holidays, work], [
            ev(.apple, L("Family dinner", "Cena familiar"), 0, 21, detail: L("Home", "Casa")),
            ev(.timetree, L("Christmas", "Navidad"), 0, 0, allDay: true, color: Neon.pink, detail: L("Family", "Familia")),
            ev(.strava, L("Easy run", "Rodaje suave"), 0, 9, 30, mins: 44, color: Neon.orange, detail: "8,2 km · 44 min"),
            ev(.apple, L("Dentist", "Dentista"), 2, 10, detail: L("Personal", "Personal")),
            ev(.timetree, L("Grandma's birthday", "Cumple abuela"), 3, 0, allDay: true, color: Neon.purple),
            ev(.strava, L("Intervals 6×800", "Series 6×800"), -2, 19, mins: 52, detail: "10,4 km · 52 min"),
            ev(.strava, L("Strength", "Fuerza"), -1, 18, mins: 50, color: Neon.blue, detail: "50 min"),
            ev(.apple, L("Team meeting", "Reunión equipo"), -3, 11, detail: L("Work", "Trabajo")),
            ev(.timetree, L("Padel", "Pádel"), 5, 19, color: Neon.green),
            ev(.apple, L("New Year's Eve", "Nochevieja"), 6, 0, allDay: true),
            ev(holidays.source, L("Christmas Day", "Navidad"), 0, 0, allDay: true, color: holidays.source.color),
            ev(holidays.source, L("New Year's Day", "Año Nuevo"), 7, 0, allDay: true, color: holidays.source.color),
            ev(work.source, L("Sprint review", "Revisión del sprint"), 4, 12, color: work.source.color, detail: L("Work", "Trabajo")),
        ])
        return calendar
    }

    @MainActor private static func sampleWeather() -> WeatherStore {
        let weather = WeatherStore()
        weather.place = WeatherPlace(name: "Madrid", detail: "Madrid, España", latitude: 40.4, longitude: -3.7)
        weather.phase = .ready
        weather.updatedAt = Date()
        weather.now = WeatherNow(temp: 11.6, feelsLike: 9.2, code: 2, isDay: true, wind: 14, humidity: 62)
        let cal = Calendar.current
        let h0 = cal.dateInterval(of: .hour, for: Date())!.start
        let temps: [Double] = [11.6, 12.4, 13.1, 12.8, 11.5, 10.2, 9.1, 8.4]
        let codes = [2, 2, 3, 61, 61, 3, 1, 0]
        let rains: [Double] = [0, 5, 20, 65, 55, 20, 5, 0]
        weather.hours = (0..<8).map { WeatherHour(time: h0.addingTimeInterval(Double($0) * 3600), temp: temps[$0], code: codes[$0], rain: rains[$0], isDay: $0 < 5) }
        let d0 = cal.startOfDay(for: Date())
        let dd: [(Int, Double, Double, Double)] = [(2, 6, 14, 10), (61, 7, 12, 70), (3, 5, 11, 30), (0, 3, 13, 0), (71, -1, 6, 60)]
        weather.days = dd.enumerated().map { i, d in WeatherDay(date: cal.date(byAdding: .day, value: i, to: d0)!, code: d.0, min: d.1, max: d.2, rain: d.3) }
        return weather
    }

    @MainActor private static func sampleReminders() -> RemindersStore {
        let reminders = RemindersStore()
        let cal = Calendar.current
        let d0 = cal.startOfDay(for: Date())
        func rem(_ t: String, _ days: Int?, _ hour: Int? = nil, _ list: String, _ c: Color, _ p: Int = 0) -> ReminderItem {
            let due = days.map { cal.date(byAdding: .day, value: $0, to: d0)!.addingTimeInterval(Double(hour ?? 0) * 3600) }
            return ReminderItem(id: t, title: t, due: due, dueHasTime: hour != nil, listName: list, color: c, priority: p)
        }
        reminders.loadSample([
            rem(L("Pay electricity bill", "Pagar la luz"), -1, nil, L("Home", "Casa"), Neon.orange, 1),
            rem(L("Call the dentist", "Llamar al dentista"), 0, 10, L("Personal", "Personal"), Neon.blue),
            rem(L("Buy bread and milk", "Comprar pan y leche"), 0, 19, L("Shopping", "Compra"), Neon.green),
            rem(L("Send the report", "Enviar el informe"), 1, 9, L("Work", "Trabajo"), Neon.pink),
            rem(L("Book padel court", "Reservar pista de pádel"), 3, nil, L("Personal", "Personal"), Neon.blue),
            rem(L("Renew ID card", "Renovar el DNI"), nil, nil, L("Personal", "Personal"), Neon.blue),
        ])
        return reminders
    }

    @MainActor private static func sampleFocus() -> FocusStore {
        let focus = FocusStore()
        focus.loadSample(remaining: 14 * 60 + 32, done: 2, minutes: 50)
        return focus
    }

    @MainActor private static func sampleClock() -> ClockStore {
        let clock = ClockStore()
        clock.loadSample(["America/New_York", "Europe/London", "Asia/Tokyo", "Australia/Sydney"])
        return clock
    }

    @MainActor private static func sampleNotes() -> NotesStore {
        let notes = NotesStore()
        notes.loadSample(L("Shopping:\n- bread, eggs, coffee\n\nCall the plumber on Monday", "Compra:\n- pan, huevos, café\n\nLlamar al fontanero el lunes"))
        return notes
    }

    @MainActor private static func sampleCurrency() -> CurrencyStore {
        let currency = CurrencyStore()
        currency.loadSample(base: "EUR", rates: ["USD": 1.082, "GBP": 0.847, "JPY": 171.4], date: "2026-12-24")
        return currency
    }

    @MainActor private static func sampleHabits() -> HabitsStore {
        let habits = HabitsStore()
        let cal = Calendar.current
        func hdone(_ offsets: [Int]) -> Set<String> {
            Set(offsets.map { HabitsStore.key(for: cal.date(byAdding: .day, value: -$0, to: Date())!) })
        }
        habits.loadSample([
            Habit(name: L("Read", "Leer"), color: "cyan", done: hdone([0, 1, 2, 3, 5])),
            Habit(name: L("Exercise", "Ejercicio"), color: "orange", done: hdone([1, 2, 4, 6])),
            Habit(name: L("Water 2L", "Beber 2L agua"), color: "green", done: hdone([0, 1, 2, 3, 4, 5, 6, 7])),
        ])
        return habits
    }

    @MainActor private static func sampleCountdown() -> CountdownStore {
        let countdown = CountdownStore()
        let cal = Calendar.current
        let d0 = cal.startOfDay(for: Date())
        countdown.loadSample([
            CountdownEvent(title: L("Trip to Japan", "Viaje a Japón"), date: cal.date(byAdding: .day, value: 12, to: d0)!, color: "pink"),
            CountdownEvent(title: L("Mom's birthday", "Cumple de mamá"), date: cal.date(byAdding: .day, value: 1, to: d0)!, color: "cyan"),
            CountdownEvent(title: L("Project deadline", "Entrega del proyecto"), date: cal.date(byAdding: .day, value: 40, to: d0)!, color: "yellow"),
        ])
        return countdown
    }

    /// The newer widgets with made-up data: `SNAPSHOT_SCENE=extra DeskHUD --snapshot out.png`.
    @MainActor
    private static func extraScene() -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 16) {
                WeatherView(store: sampleWeather())
                RemindersView(store: sampleReminders())
                FocusView(store: sampleFocus())
            }
            HStack(alignment: .top, spacing: 16) {
                ClockView(store: sampleClock())
                CountdownView(store: sampleCountdown())
                NotesView(store: sampleNotes())
            }
            HStack(alignment: .top, spacing: 16) {
                CurrencyView(store: sampleCurrency())
                HabitsView(store: sampleHabits())
            }
        }
        .padding(28)
        .frame(width: 1060, height: 1280, alignment: .topLeading)
        .background(Color.black)
    }

    /// Every widget over the wallpaper — the README hero: `SNAPSHOT_SCENE=all`.
    @MainActor
    private static func allScene(wallpaper: String?) -> some View {
        let strava = sampleStrava()
        let bg: NSImage? = wallpaper.flatMap { NSImage(contentsOfFile: $0) }
        // Notes is left out: its live text editor can't be drawn by ImageRenderer.
        return ZStack(alignment: .topLeading) {
            if let bg { Image(nsImage: bg).resizable().aspectRatio(contentMode: .fill) } else { Color.black }
            HStack(alignment: .top, spacing: 20) {
                VStack(alignment: .leading, spacing: 20) {
                    WidgetView(store: sampleMetrics())
                    TrainingView(store: strava)
                }
                VStack(alignment: .leading, spacing: 20) {
                    ProjectsView(store: sampleProjectsStore())
                    CalendarView(store: sampleCalendar(strava))
                }
                VStack(alignment: .leading, spacing: 20) {
                    WeatherView(store: sampleWeather())
                    HabitsView(store: sampleHabits())
                }
                VStack(alignment: .leading, spacing: 20) {
                    ClaudeView(store: sampleClaude())
                    RemindersView(store: sampleReminders())
                    FocusView(store: sampleFocus())
                }
                VStack(alignment: .leading, spacing: 20) {
                    ClockView(store: sampleClock())
                    CountdownView(store: sampleCountdown())
                    CurrencyView(store: sampleCurrency())
                }
            }
            .padding(40)
        }
        .frame(width: 2100, height: 980, alignment: .topLeading)
        .clipped()
    }

    @MainActor
    static func run(output: String, wallpaper: String?) {
        isActive = true
        let scene = ProcessInfo.processInfo.environment["SNAPSHOT_SCENE"]

        if scene == "extra" {
            render(extraScene(), to: output)
            return
        }
        if scene == "all" {
            render(allScene(wallpaper: wallpaper), to: output)
            return
        }

        let metrics = sampleMetrics()
        let store = sampleProjectsStore()
        let strava = sampleStrava()
        let claude = sampleClaude()
        let calendar = sampleCalendar(strava)

        let bg: NSImage? = wallpaper.flatMap { NSImage(contentsOfFile: $0) }
        let view = ZStack(alignment: .topLeading) {
            if let bg { Image(nsImage: bg).resizable().aspectRatio(contentMode: .fill) } else { Color.black }
            HStack(alignment: .top, spacing: 16) {
                ProjectsView(store: store)
                TrainingView(store: strava)
                Spacer()
                WidgetView(store: metrics)
            }
            .padding(28)
            VStack { Spacer(); HStack(alignment: .bottom, spacing: 16) { Spacer(); CalendarView(store: calendar); ClaudeView(store: claude) } }.padding(28)
        }
        .frame(width: 1800, height: 1000)
        .clipped()
        render(view, to: output)
    }

    @MainActor
    private static func render<V: View>(_ view: V, to output: String) {
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage else { print("render failed"); return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
        print("snapshot → \(output)")
    }
}
