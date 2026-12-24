import Foundation

/// Running km in one week (Monday to Sunday, in the Mac's time zone).
struct WeekKm: Identifiable, Equatable {
    let id: Date          // Monday 00:00
    let km: Double
    let isCurrent: Bool
}

/// Minutes of one sport over the last 4 weeks.
struct SportShare: Identifiable, Equatable {
    let kind: SportKind
    let minutes: Double
    var id: String { kind.icon }
}

/// One run, for the pace chart.
struct RunPoint: Identifiable, Equatable {
    let id: Int
    let date: Date
    let paceSec: Double   // s/km
    let km: Double
}

/// Running metrics for the Training widget, computed from Strava activities.
struct RunStats: Equatable {
    var yearKm = 0.0
    var yearRuns = 0
    var yearSeconds = 0
    var longestKm = 0.0
    var monthKm = 0.0
    var pace28: Double?            // s/km over the runs of the last 28 days
    var streakWeeks = 0            // consecutive weeks with some activity (like Strava's streak)
    var streakCapped = false       // the streak reaches the start of the downloaded history
    var weeks: [WeekKm] = []       // last 12 weeks, current one last
    var paces: [RunPoint] = []     // last 15 runs of 1 km or more, oldest to newest
    var yearCumulative: [WeekKm] = []   // cumulative running km this year, week by week
    var mix28: [SportShare] = []        // split by sport (minutes) over the last 28 days, largest first

    static let weeksShown = 12
    static let pacesShown = 15

    init() {}

    /// `acts`: all downloaded activities; `historyStart`: since when they were downloaded.
    init(_ acts: [StravaActivity], historyStart: Date, now: Date = Date(), cal: Calendar) {
        let runs = acts.filter { $0.kind == .run && $0.distance > 0 }
        let yearStart = cal.dateInterval(of: .year, for: now)!.start
        let monthStart = cal.dateInterval(of: .month, for: now)!.start
        let weekStart = cal.dateInterval(of: .weekOfYear, for: now)!.start
        let since28 = cal.date(byAdding: .day, value: -28, to: now)!

        let year = runs.filter { $0.date >= yearStart }
        yearKm = year.reduce(0) { $0 + $1.distance } / 1000
        yearRuns = year.count
        yearSeconds = year.reduce(0) { $0 + $1.moving_time }
        longestKm = (year.map(\.distance).max() ?? 0) / 1000
        monthKm = runs.filter { $0.date >= monthStart }.reduce(0) { $0 + $1.distance } / 1000

        let recent = runs.filter { $0.date >= since28 }
        let recentKm = recent.reduce(0) { $0 + $1.distance } / 1000
        if recentKm > 0.5 { pace28 = Double(recent.reduce(0) { $0 + $1.moving_time }) / recentKm }

        // Km per week
        func monday(_ d: Date) -> Date { cal.dateInterval(of: .weekOfYear, for: d)!.start }
        var byWeek: [Date: Double] = [:]
        for r in runs { byWeek[monday(r.date), default: 0] += r.distance / 1000 }
        weeks = (0..<Self.weeksShown).reversed().map { back in
            let w = cal.date(byAdding: .weekOfYear, value: -back, to: weekStart)!
            return WeekKm(id: w, km: byWeek[w] ?? 0, isCurrent: back == 0)
        }

        // Year to date, week by week
        var cum = 0.0
        var wk = monday(yearStart)
        while wk <= weekStart {
            cum += year.filter { monday($0.date) == wk }.reduce(0) { $0 + $1.distance } / 1000
            yearCumulative.append(WeekKm(id: max(wk, yearStart), km: cum, isCurrent: wk == weekStart))
            wk = cal.date(byAdding: .weekOfYear, value: 1, to: wk)!
        }

        // Split by sport (all activities, not just running)
        var mins: [SportKind: Double] = [:]
        for a in acts where a.date >= since28 { mins[a.kind, default: 0] += Double(a.moving_time) / 60 }
        mix28 = mins.map { SportShare(kind: $0.key, minutes: $0.value) }.sorted { $0.minutes > $1.minutes }

        // Streak: if this week has nothing yet, it is still alive and counts from last week.
        let active = Set(acts.map { monday($0.date) })
        var w = active.contains(weekStart) ? weekStart : cal.date(byAdding: .weekOfYear, value: -1, to: weekStart)!
        while active.contains(w) {
            streakWeeks += 1
            w = cal.date(byAdding: .weekOfYear, value: -1, to: w)!
        }
        streakCapped = streakWeeks > 0 && w < monday(historyStart)

        // Pace of the latest runs
        paces = runs.filter { $0.distance >= 1000 && $0.moving_time > 0 }
            .sorted { $0.date < $1.date }
            .suffix(Self.pacesShown)
            .map { RunPoint(id: $0.id, date: $0.date, paceSec: Double($0.moving_time) / ($0.distance / 1000), km: $0.distance / 1000) }
    }
}

func fmtPace(_ s: Double) -> String {
    let t = Int(s.rounded())
    return "\(t / 60):\(String(format: "%02d", t % 60))"
}
