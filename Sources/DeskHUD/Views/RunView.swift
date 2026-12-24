import SwiftUI

// Charts for the Training widget, built with ChartKit.



private func dateText(_ d: Date, _ format: String) -> String {
    let f = DateFormatter()
    f.locale = Config.locale
    f.timeZone = TimeZone.current
    f.dateFormat = format
    return f.string(from: d).replacingOccurrences(of: ".", with: "")
}

/// "45 min", "1 h 05"
func fmtMinutes(_ m: Double) -> String {
    let t = Int(m.rounded())
    return t >= 60 ? "\(t / 60) h \(String(format: "%02d", t % 60))" : "\(t) min"
}

/// Groups segments by sport name (run, strength, swim, other) in a fixed order.
func groupedSegments(_ items: [(kind: SportKind, minutes: Double)]) -> [ChartSegment] {
    let order = [SportKind.run.name, SportKind.strength.name, SportKind.swim.name, SportKind.other.name]
    var byName: [String: (Color, Double)] = [:]
    for it in items { byName[it.kind.name, default: (it.kind.color, 0)].1 += it.minutes }
    return order.compactMap { n in byName[n].map { ChartSegment(name: n, color: $0.0, value: $0.1) } }
}

/// Minutes per day this week, stacked by sport.
struct WeekDaysChart: View {
    let days: [DayLoad]
    private static var names: [String] {
        Config.language == .es ? ["Lunes", "Martes", "Miércoles", "Jueves", "Viernes", "Sábado", "Domingo"]
                               : ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    }

    var body: some View {
        ColumnChart(
            columns: days.map { d in
                ChartColumn(id: d.id, axisLabel: d.label, axisStrong: d.isToday, axisFaint: d.isFuture,
                            title: Self.names[d.id] + (d.isToday ? " · " + L("today", "hoy") : ""),
                            segments: groupedSegments(d.segments))
            },
            valueText: fmtMinutes,
            tickText: { $0 >= 60 && Int($0) % 60 == 0 ? "\(Int($0) / 60) h" : "\(Int($0))′" },
            minTop: 30, axisWidth: 30, tickCount: 2)
    }
}

/// Running km per week (12 weeks), with the average of completed weeks.
struct WeeksChart: View {
    let weeks: [WeekKm]

    var average: Double {
        let closed = weeks.filter { !$0.isCurrent }
        return closed.isEmpty ? 0 : closed.reduce(0) { $0 + $1.km } / Double(closed.count)
    }

    var body: some View {
        let cal = StravaStore.calendar
        ColumnChart(
            columns: weeks.enumerated().map { i, w in
                // Month label under the first week that starts in it
                let prev = i > 0 ? cal.component(.month, from: weeks[i - 1].id) : -1
                let label = cal.component(.month, from: w.id) != prev && i > 0 ? dateText(w.id, "MMM") : nil
                return ChartColumn(id: i, axisLabel: label,
                                   title: w.isCurrent ? L("This week", "Esta semana") : L("Week of", "Semana del") + " \(dateText(w.id, "d MMM"))",
                                   segments: [ChartSegment(name: SportKind.run.name, color: Neon.orange, value: w.km)])
            },
            reference: average > 0 ? (average, L("avg", "media") + " \(fmtKm(average))") : nil,
            capLabelIndex: weeks.count - 1,
            valueText: { "\(fmtKm($0)) km" },
            tickText: { "\(Int($0))" })
    }
}

/// Pace of the latest runs: higher = faster.
struct PaceChart: View {
    let paces: [RunPoint]

    var average: Double? {
        let km = paces.reduce(0) { $0 + $1.km }
        return km > 0 ? paces.reduce(0) { $0 + $1.paceSec * $1.km } / km : nil
    }

    /// Difference between the last 5 runs and the 5 before them.
    var trend: String {
        let p = paces.map(\.paceSec)
        guard p.count >= 10 else { return "" }
        let now = p.suffix(5).reduce(0, +) / 5, before = p.dropLast(5).suffix(5).reduce(0, +) / 5
        let d = Int((before - now).rounded())
        if abs(d) < 3 { return L("steady", "estable") }
        return d > 0 ? "\(d) s/km " + L("faster", "más rápido") : "\(-d) s/km " + L("slower", "más lento")
    }

    var body: some View {
        LineChart(
            points: paces.enumerated().map { i, p in
                LinePoint(id: i, value: p.paceSec, title: dateText(p.date, "EEEE d MMM"), detail: "\(fmtKm(p.km)) km")
            },
            color: Neon.pink,
            ticks: { lo, hi in
                let step = [10.0, 15, 20, 30, 60].first { (hi - lo) / $0 <= 3 } ?? 60
                return rangeTicks(lo - 2, hi + 2, step: step)
            },
            tickText: fmtPace,
            valueText: { "\(fmtPace($0)) /km" },
            reversed: true,
            reference: average.map { ($0, L("avg", "media") + " \(fmtPace($0))") },
            xLabels: paces.isEmpty ? [] : [(0, dateText(paces[0].date, "d MMM")), (paces.count - 1, dateText(paces[paces.count - 1].date, "d MMM"))],
            area: false)
    }
}

/// Cumulative running km this year.
struct YearChart: View {
    let points: [WeekKm]

    var body: some View {
        let cal = StravaStore.calendar
        let labels: [(index: Int, text: String)] = points.enumerated().compactMap { i, p in
            let m = cal.component(.month, from: p.id)
            let prev = i > 0 ? cal.component(.month, from: points[i - 1].id) : 0
            return (m != prev && [1, 4, 7, 10].contains(m)) ? (i, dateText(p.id, "MMM")) : nil
        }
        LineChart(
            points: points.enumerated().map { i, p in
                LinePoint(id: i, value: p.km, title: p.isCurrent ? L("Up to today", "Hasta hoy") : L("Up to the week of", "Hasta la semana del") + " \(dateText(p.id, "d MMM"))")
            },
            color: Neon.yellow,
            ticks: { _, hi in zeroTicks(max: hi * 1.05, count: 3) },
            tickText: { "\(Int($0))" },
            valueText: { "\(fmtKm($0)) km" },
            xLabels: labels)
    }
}

/// Split by sport over the last 4 weeks: LED bar + legend with %.
struct SportMixBar: View {
    let mix: [SportShare]

    var body: some View {
        let segs = groupedSegments(mix.map { ($0.kind, $0.minutes) })
        let total = max(segs.reduce(0) { $0 + $1.value }, 1)
        HStack(spacing: 14) {
            Text(L("▸ LAST 4 WEEKS", "▸ ÚLTIMAS 4 SEMANAS")).font(Theme.mono(9, .medium)).tracking(1.2).foregroundStyle(Theme.label).fixedSize()
            SegmentedBar(parts: segs.map { ($0.name, $0.color, $0.value) })
            ChartLegend(items: segs.map { ($0.name, $0.color, "\(Int(($0.value / total * 100).rounded())) %") })
                .fixedSize()
        }
        .help(segs.map { "\($0.name): \(fmtMinutes($0.value))" }.joined(separator: " · "))
    }
}
