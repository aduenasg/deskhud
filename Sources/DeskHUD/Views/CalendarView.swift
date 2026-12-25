import SwiftUI

/// "Calendar" widget: a month with Apple Calendar, TimeTree and Strava together,
/// and the selected day's events underneath.
struct CalendarView: View {
    @ObservedObject var store: CalendarStore

    static let width: CGFloat = 340
    static let size = NSSize(width: width, height: 494)

    // Source chips wrap onto more rows when there are many; the widget grows with them.
    static let chipSpacing: CGFloat = 5
    static let chipHeight: CGFloat = 22
    static let addWidth: CGFloat = 24

    /// Chip width from its name (monospaced type, so it can be worked out exactly).
    static func chipWidth(_ s: CalSource) -> CGFloat {
        let chars = CGFloat(min(s.name.count, 14))
        return 8 + 6 + 5 + chars * 6.0 + 5 + 11 + 8
    }

    /// Rows of chips (plus the "+" button) at the widget's width.
    static func chipRows(_ sources: [CalSource]) -> Int {
        let avail = width - 2 * Theme.padding
        var rows = 1, x: CGFloat = 0
        for w in sources.map(chipWidth) + [addWidth] {
            if x > 0 && x + w > avail { rows += 1; x = 0 }
            x += w + chipSpacing
        }
        return rows
    }

    /// Widget height for these sources.
    static func height(for sources: [CalSource]) -> CGFloat {
        size.height + CGFloat(chipRows(sources) - 1) * (chipHeight + chipSpacing)
    }
    private let tint = Theme.cyan
    private static let cell = CGSize(width: 44, height: 30)
    private static let maxRows = 4

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("Calendar", "Calendario"), subtitle: monthTitle, icon: "calendar", tint: tint) {
                HStack(spacing: 4) {
                    navButton("chevron.left", L("Previous month", "Mes anterior")) { store.shiftMonth(-1) }
                    Button(action: store.goToday) {
                        Text(L("TODAY", "HOY")).font(Theme.mono(9, .semibold)).tracking(0.8).foregroundStyle(Theme.text)
                            .padding(.horizontal, 7).frame(height: 22)
                            .background(RoundedRectangle(cornerRadius: 3).fill(Theme.panel))
                            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.panelBorder))
                    }
                    .buttonStyle(.plain)
                    .help(L("Go to today", "Ir a hoy"))
                    navButton("chevron.right", L("Next month", "Mes siguiente")) { store.shiftMonth(1) }
                }
            }

            // Sources: Apple, TimeTree, Strava and the added calendars, wrapping onto more rows
            FlowLayout(spacing: Self.chipSpacing) {
                ForEach(store.sources) { s in
                    SourceChip(source: s, store: store).frame(width: Self.chipWidth(s), height: Self.chipHeight)
                }
                Button(action: store.addLink) {
                    Image(systemName: "plus").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.label)
                        .frame(width: Self.addWidth, height: Self.chipHeight)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.label.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 2])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L("Add a calendar from its iCal / webcal link", "Añadir un calendario con su enlace iCal / webcal"))
            }

            grid
            agenda
        }
        .widgetChrome(NSSize(width: Self.width, height: Self.height(for: store.sources)))
    }

    private func navButton(_ icon: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.label)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Theme.panel))
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private var monthTitle: String {
        let f = DateFormatter(); f.locale = Config.locale; f.dateFormat = "LLLL yyyy"
        return f.string(from: store.month).capitalized(with: Config.locale)
    }

    // MARK: - Month grid

    private var weekdayLabels: [String] {
        Config.language == .es ? ["L", "M", "X", "J", "V", "S", "D"] : ["M", "T", "W", "T", "F", "S", "S"]
    }

    private var grid: some View {
        let cal = CalendarStore.calendar
        let days = store.gridDays
        let today = cal.startOfDay(for: store.now)
        return VStack(spacing: 2) {
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(weekdayLabels[i]).font(Theme.mono(8.5, .medium)).tracking(1)
                        .foregroundStyle(i >= 5 ? Theme.faint : Theme.label)
                        .frame(width: Self.cell.width)
                }
            }
            .padding(.bottom, 2)
            ForEach(0..<6, id: \.self) { row in
                HStack(spacing: 0) {
                    ForEach(0..<7, id: \.self) { col in
                        let d = days[row * 7 + col]
                        DayCell(day: cal.component(.day, from: d),
                                inMonth: cal.isDate(d, equalTo: store.month, toGranularity: .month),
                                isToday: d == today, isSelected: d == store.selected,
                                sources: sources(on: d))
                            .frame(width: Self.cell.width, height: Self.cell.height)
                            .contentShape(Rectangle())
                            .onTapGesture { store.select(d) }
                    }
                }
            }
        }
    }

    /// Sources with events that day, in a fixed order (one dot each).
    private func sources(on day: Date) -> [CalSource] {
        let present = Set(store.events(on: day).map(\.source))
        return Array(store.sources.filter(present.contains).prefix(5))
    }

    // MARK: - Selected day

    private var agenda: some View {
        let events = store.events(on: store.selected)
        let shown = events.prefix(events.count > Self.maxRows ? Self.maxRows - 1 : Self.maxRows)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("▸ " + dayTitle.uppercased()).font(Theme.mono(9.5, .medium)).tracking(1.2).foregroundStyle(Theme.label)
                Spacer()
                if !events.isEmpty {
                    Text("\(events.count)").font(Theme.mono(9)).foregroundStyle(Theme.faint)
                }
            }
            if events.isEmpty {
                Text(L("Nothing planned", "Nada previsto"))
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.faint)
                    .padding(.top, 4)
            }
            ForEach(Array(shown)) { e in
                EventRow(event: e, day: store.selected) { store.open(e) }
            }
            if events.count > shown.count {
                Text(L("+\(events.count - shown.count) more", "+\(events.count - shown.count) más"))
                    .font(Theme.mono(9.5)).foregroundStyle(Theme.label).padding(.leading, 11)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.panelBorder))
    }

    private var dayTitle: String {
        let cal = CalendarStore.calendar
        let f = DateFormatter(); f.locale = Config.locale; f.dateFormat = L("EEEE, MMM d", "EEEE d 'de' MMM")
        let base = f.string(from: store.selected)
        if cal.isDateInToday(store.selected) { return L("Today", "Hoy") + " · " + base }
        if cal.isDateInTomorrow(store.selected) { return L("Tomorrow", "Mañana") + " · " + base }
        return base
    }
}

// MARK: - Pieces

private struct DayCell: View {
    let day: Int
    let inMonth: Bool
    let isToday: Bool
    let isSelected: Bool
    let sources: [CalSource]

    var body: some View {
        VStack(spacing: 3) {
            Text("\(day)")
                .font(Theme.mono(11, isToday ? .bold : .regular))
                .foregroundStyle(isToday ? Theme.cyan : inMonth ? Theme.text : Theme.faint.opacity(0.7))
            HStack(spacing: 2.5) {
                ForEach(sources) { s in
                    Circle().fill(s.color.opacity(inMonth ? 1 : 0.5)).frame(width: 4, height: 4)
                }
            }
            .frame(height: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(isSelected ? Theme.cyan.opacity(0.14) : .clear)
                .padding(1.5)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(isToday ? Theme.cyan.opacity(0.7) : .clear, lineWidth: 1)
                .padding(1.5)
                .shadow(color: isToday ? Theme.cyan.opacity(0.5) : .clear, radius: 3)
        )
    }
}

private struct EventRow: View {
    let event: CalEvent
    let day: Date
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                RoundedRectangle(cornerRadius: 1.5).fill(event.color).frame(width: 3, height: 24)
                    .shadow(color: event.color.opacity(0.6), radius: 3)
                Text(time).font(Theme.mono(event.allDay ? 8.5 : 9.5, .medium)).foregroundStyle(Theme.label)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: 56, alignment: .leading)
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.title.isEmpty ? L("(untitled)", "(sin título)") : event.title)
                        .font(Theme.mono(10.5, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    if let d = event.detail, !d.isEmpty {
                        Text(d).font(Theme.mono(8.5)).foregroundStyle(Theme.faint).lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: event.source.icon).font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(event.source.color.opacity(0.9))
            }
            .padding(.horizontal, 4)
            .frame(height: 28)
            .background(RoundedRectangle(cornerRadius: 4).fill(hover ? Theme.cyan.opacity(0.06) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }

    private var time: String {
        if event.allDay { return L("all day", "todo el día") }
        let cal = CalendarStore.calendar
        // Started on an earlier day: it carries over
        if !cal.isDate(event.start, inSameDayAs: day) { return "↳" }
        let f = DateFormatter(); f.dateFormat = "HH:mm"
        return f.string(from: event.start)
    }

    private var help: String {
        let open: String = switch event.source.kind {
        case .apple: L("Click: open Calendar", "Clic: abrir Calendario")
        case .timetree: L("Click: open TimeTree", "Clic: abrir TimeTree")
        case .strava: L("Click: open in Strava", "Clic: abrir en Strava")
        case .link: ""
        }
        return "\(event.title)\n\(event.source.name)\(event.detail.map { " · \($0)" } ?? "")" + (open.isEmpty ? "" : "\n\(open)")
    }
}

/// Source toggle: click to show/hide it; if it isn't connected yet, click to connect.
private struct SourceChip: View {
    let source: CalSource
    @ObservedObject var store: CalendarStore

    var body: some View {
        let st = store.status[source.id] ?? .loading
        let on = store.isVisible(source) && st == .ready
        Button { store.tap(source) } label: {
            HStack(spacing: 5) {
                Circle().fill(source.color.opacity(on ? 1 : 0.35)).frame(width: 6, height: 6)
                    .shadow(color: on ? source.color.opacity(0.7) : .clear, radius: 3)
                Text(source.name.uppercased()).tracking(0.6).lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .foregroundStyle(on ? Theme.text : Theme.faint)
                    .strikethrough(st == .ready && !store.isVisible(source), color: Theme.faint)
                switch st {
                case .needsSetup: Image(systemName: "plus.circle").foregroundStyle(Theme.label)
                case .denied: Image(systemName: "lock.fill").foregroundStyle(Theme.warning)
                case .error: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Theme.warning)
                case .loading: ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 10, height: 10)
                case .ready: EmptyView()
                }
            }
            .font(Theme.mono(9, .medium))
            .padding(.horizontal, 8).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(RoundedRectangle(cornerRadius: 3).fill(source.color.opacity(on ? 0.10 : 0.03)))
            .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(source.color.opacity(on ? 0.45 : 0.15), lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help(st))
        .contextMenu {
            if let link = store.links.first(where: { $0.id == source.id }) {
                Button(L("Edit “\(link.name)”…", "Editar «\(link.name)»…")) { store.editLink(link) }
                Button(store.isVisible(source) ? L("Hide", "Ocultar") : L("Show", "Mostrar")) { store.toggle(source) }
                Divider()
                Button(L("Remove “\(link.name)”", "Quitar «\(link.name)»")) { store.removeLink(link) }
            } else if st == .ready {
                Button(store.isVisible(source) ? L("Hide \(source.name)", "Ocultar \(source.name)") : L("Show \(source.name)", "Mostrar \(source.name)")) { store.toggle(source) }
            }
        }
    }

    private func help(_ st: SourceStatus) -> String {
        switch st {
        case .needsSetup: L("Click to connect \(source.name)", "Clic para conectar \(source.name)")
        case .denied: L("No access to Calendar. Click to open System Settings › Privacy › Calendars",
                        "Sin acceso a Calendario. Clic para abrir Ajustes › Privacidad › Calendarios")
        case .error(let m): m + "\n" + L("Click to try again", "Clic para volver a intentarlo")
        case .loading: L("Loading…", "Cargando…")
        case .ready:
            (store.isVisible(source) ? L("Click to hide", "Clic para ocultar") : L("Click to show", "Clic para mostrar"))
                + (source.kind == .link ? "\n" + L("Right-click: edit or remove", "Clic derecho: editar o quitar") : "")
        }
    }
}

/// Lays its children out left to right, wrapping onto a new row when one doesn't fit.
struct FlowLayout: Layout {
    var spacing: CGFloat = 5

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews)
        let h = rows.map(\.height).reduce(0, +) + spacing * CGFloat(max(rows.count - 1, 0))
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(s))
                x += s.width + spacing
            }
            y += row.height + spacing
        }
    }

    private func arrange(width: CGFloat, _ subviews: Subviews) -> [(items: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(items: [Int], width: CGFloat, height: CGFloat)] = []
        var cur: (items: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if !cur.items.isEmpty && cur.width + spacing + s.width > width {
                rows.append(cur); cur = ([], 0, 0)
            }
            cur.width += (cur.items.isEmpty ? 0 : spacing) + s.width
            cur.height = max(cur.height, s.height)
            cur.items.append(i)
        }
        if !cur.items.isEmpty { rows.append(cur) }
        return rows
    }
}
