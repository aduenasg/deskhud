import Foundation
import AppKit

struct DayLoad: Identifiable, Equatable {
    let id: Int              // 0 = Monday
    let label: String
    let isToday: Bool
    let isFuture: Bool
    var segments: [(kind: SportKind, minutes: Double)]
    var minutes: Double { segments.reduce(0) { $0 + $1.minutes } }
    static func == (a: DayLoad, b: DayLoad) -> Bool { a.id == b.id && a.minutes == b.minutes && a.isToday == b.isToday }
}

struct WeekSummary: Equatable {
    var distanceKm: Double = 0
    var movingSeconds: Int = 0
    var elevation: Double = 0
    var count = 0
}

@MainActor
final class StravaStore: ObservableObject {
    enum Phase: Equatable { case needsSetup, connecting, loading, ready, error(String) }

    @Published var phase: Phase = .needsSetup
    @Published var athleteName: String?
    @Published var thisWeek = WeekSummary()
    @Published var lastWeek = WeekSummary()
    @Published var days: [DayLoad] = []
    @Published var recent: [StravaActivity] = []
    @Published var year: YearTotals?
    @Published var run = RunStats()
    @Published var updatedAt: Date?
    /// Every activity downloaded (up to a year back), for the Calendar widget.
    @Published private(set) var activities: [StravaActivity] = []

    private var creds: StravaCredentials?
    private var timer: Timer?
    /// Activities from the last ~53 weeks (and the whole year), for the totals and the running charts.
    private var history: [StravaActivity] = []
    private var historyStart: Date?
    private var historyFetchedAt: Date?

    /// Weeks are counted in the Mac's time zone.
    static let timeZone = TimeZone.current

    /// Calendar with weeks starting on Monday, in the Mac's time zone.
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.firstWeekday = 2
        c.minimumDaysInFirstWeek = 4
        c.locale = Locale(identifier: "en_US_POSIX")
        return c
    }

    private var started = false

    /// Safe to call from several widgets: only the first call starts it.
    func start() {
        guard !started else { return }
        started = true
        creds = StravaCredentials.load()
        days = Self.emptyWeek()
        if creds?.refreshToken != nil {
            athleteName = creds?.athleteName
            Task { await refresh() }
        } else {
            phase = .needsSetup
        }
        let t = Timer(timeInterval: 15 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    // MARK: - Connection

    func connect() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Connect to Strava", "Conectar con Strava")
        alert.informativeText = L("""
        1. Open strava.com/settings/api and create an application.
        2. Set "Authorization Callback Domain" to: localhost
        3. Paste the Client ID and Client Secret here.
        """, """
        1. Abre strava.com/settings/api y crea una aplicación.
        2. En «Authorization Callback Domain» escribe: localhost
        3. Copia aquí el Client ID y el Client Secret.
        """)
        let id = NSTextField(frame: NSRect(x: 0, y: 30, width: 280, height: 24))
        id.placeholderString = "Client ID"
        id.stringValue = creds?.clientId ?? ""
        let secret = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        secret.placeholderString = "Client Secret"
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 54))
        box.addSubview(id); box.addSubview(secret)
        alert.accessoryView = box
        alert.addButton(withTitle: L("Connect", "Conectar"))
        alert.addButton(withTitle: L("Open strava.com/settings/api", "Abrir strava.com/settings/api"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        alert.window.initialFirstResponder = id

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let cid = id.stringValue.trimmingCharacters(in: .whitespaces)
            let sec = secret.stringValue.trimmingCharacters(in: .whitespaces)
            guard !cid.isEmpty, !sec.isEmpty else { return }
            phase = .connecting
            Task {
                do {
                    creds = try await StravaAuth.authorize(clientId: cid, clientSecret: sec)
                    athleteName = creds?.athleteName
                    await refresh()
                } catch {
                    phase = .error(error.localizedDescription)
                }
            }
        case .alertSecondButtonReturn:
            NSWorkspace.shared.open(URL(string: "https://www.strava.com/settings/api")!)
        default: break
        }
    }

    func disconnect() {
        StravaCredentials.delete()
        creds = nil
        athleteName = nil
        recent = []; activities = []; year = nil; run = RunStats(); history = []; historyStart = nil; historyFetchedAt = nil; thisWeek = .init(); lastWeek = .init(); days = Self.emptyWeek()
        phase = .needsSetup
    }

    // MARK: - Data

    func refresh() async {
        guard var c = creds, c.refreshToken != nil else { phase = .needsSetup; return }
        if updatedAt == nil { phase = .loading }
        do {
            let token = try await StravaAuth.validToken(&c)
            creds = c
            let cal = Self.calendar
            let weekStart = cal.dateInterval(of: .weekOfYear, for: Date())!.start
            let lastWeekStart = cal.date(byAdding: .day, value: -7, to: weekStart)!

            async let twoWeeks: [StravaActivity] = get("athlete/activities?per_page=100&after=\(Int(lastWeekStart.timeIntervalSince1970))", token)
            async let latest: [StravaActivity] = get("athlete/activities?per_page=3", token)
            let acts = try await twoWeeks
            recent = try await latest

            // Long history: downloaded at most once an hour (2-3 requests);
            // in between, each refresh merges in the recent activities.
            if historyFetchedAt.map({ Date().timeIntervalSince($0) > 3600 }) ?? true {
                let from = Self.historyStart(cal)
                if let h = try? await activities(since: from, token) {
                    history = h; historyStart = from; historyFetchedAt = Date()
                }
            }
            if let hs = historyStart {
                let ids = Set(acts.map(\.id))
                history = history.filter { $0.date < lastWeekStart && !ids.contains($0.id) } + acts
                let jan1 = cal.dateInterval(of: .year, for: Date())!.start
                year = YearTotals(history.filter { $0.date >= jan1 })
                run = RunStats(history, historyStart: hs, cal: cal)
            }

            let merged = historyStart != nil ? history : acts
            let sorted = merged.sorted { $0.date < $1.date }
            if sorted != activities { activities = sorted }

            let current = acts.filter { $0.date >= weekStart }
            let previous = acts.filter { $0.date >= lastWeekStart && $0.date < weekStart }
            thisWeek = Self.summary(current)
            lastWeek = Self.summary(previous)
            days = Self.week(current, start: weekStart)
            updatedAt = Date()
            phase = .ready
        } catch {
            phase = .error(error.localizedDescription)
        }
    }

    /// Whichever is earlier: January 1 or the Monday 52 weeks ago.
    static func historyStart(_ cal: Calendar, now: Date = Date()) -> Date {
        let jan1 = cal.dateInterval(of: .year, for: now)!.start
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)!.start
        return min(jan1, cal.date(byAdding: .weekOfYear, value: -52, to: weekStart)!)
    }

    private func activities(since from: Date, _ token: String) async throws -> [StravaActivity] {
        var all: [StravaActivity] = []
        for page in 1...10 {
            let batch: [StravaActivity] = try await get("athlete/activities?per_page=200&page=\(page)&after=\(Int(from.timeIntervalSince1970))", token)
            all += batch
            if batch.count < 200 { break }
        }
        return all
    }

    private func get<T: Decodable>(_ path: String, _ token: String) async throws -> T {
        var req = URLRequest(url: URL(string: "https://www.strava.com/api/v3/\(path)")!)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw StravaError.http(code, String(data: data, encoding: .utf8)?.prefix(200).description ?? "") }
        return try JSONDecoder().decode(T.self, from: data)
    }

    // MARK: - Calculations

    static func summary(_ acts: [StravaActivity]) -> WeekSummary {
        WeekSummary(distanceKm: acts.reduce(0) { $0 + $1.distance } / 1000,
                    movingSeconds: acts.reduce(0) { $0 + $1.moving_time },
                    elevation: acts.reduce(0) { $0 + $1.total_elevation_gain },
                    count: acts.count)
    }

    static var dayLabels: [String] { Config.language == .es ? ["L", "M", "X", "J", "V", "S", "D"] : ["M", "T", "W", "T", "F", "S", "S"] }

    static func emptyWeek() -> [DayLoad] {
        let cal = calendar
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let todayIdx = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: Date())).day ?? 0
        return (0..<7).map { DayLoad(id: $0, label: dayLabels[$0], isToday: $0 == todayIdx, isFuture: $0 > todayIdx, segments: []) }
    }

    static func week(_ acts: [StravaActivity], start: Date) -> [DayLoad] {
        var w = emptyWeek()
        let cal = calendar
        for a in acts {
            let i = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: a.date)).day ?? -1
            guard (0..<7).contains(i) else { continue }
            w[i].segments.append((a.kind, Double(a.moving_time) / 60))
        }
        return w
    }
}
