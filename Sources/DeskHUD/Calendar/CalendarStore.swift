import Foundation
import AppKit
import SwiftUI
import EventKit
import Combine

/// Calendar widget data: Apple Calendar (EventKit), TimeTree, Strava activities and any calendar
/// the user adds from an iCal / webcal link, merged by day.
@MainActor
final class CalendarStore: ObservableObject {
    /// First day of the month shown in the grid.
    @Published var month: Date
    /// Selected day (start of day). Its events are listed under the grid.
    @Published var selected: Date
    /// Events by start of day, for the 6 weeks of the grid.
    @Published private(set) var byDay: [Date: [CalEvent]] = [:]
    /// Status by source id.
    @Published private(set) var status: [String: SourceStatus] = [:]
    /// Hidden source ids.
    @Published private(set) var hidden: Set<String>
    /// Calendars added from a link, in the order they were added.
    @Published private(set) var links: [LinkCalendar]
    @Published var now = Date()

    private let eventStore = EKEventStore()
    private let timetree = TimeTreeClient()
    private let strava: StravaStore
    private var ttCalendars: [TimeTreeCalendar] = []
    private var ttEvents: [TimeTreeEvent] = []
    private var ttLabels: [String: [String: Int]] = [:]
    private var ttFetchedAt: Date?
    private var linkEvents: [String: [IcsEvent]] = [:]
    private var linksFetchedAt: Date?
    /// Apple calendars the user turned off (calendar identifiers).
    private var hiddenAppleCalendars: Set<String>
    private var timer: Timer?
    private var bag = Set<AnyCancellable>()
    private static let hiddenKey = "DeskHUD.calendar.hidden"
    private static let hiddenAppleKey = "DeskHUD.calendar.apple.hidden"

    /// Weeks start on Monday, in the Mac's time zone.
    nonisolated static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.firstWeekday = 2
        c.locale = Config.locale
        return c
    }

    init(strava: StravaStore) {
        self.strava = strava
        let cal = Self.calendar
        let today = cal.startOfDay(for: Date())
        selected = today
        month = cal.dateInterval(of: .month, for: today)!.start
        hidden = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? [])
        hiddenAppleCalendars = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenAppleKey) ?? [])
        links = LinkCalendar.load()
    }

    /// Every source, in chip order: Apple, TimeTree, Strava, then the added calendars.
    var sources: [CalSource] { CalSource.builtIn + links.map(\.source) }

    func start() {
        status[CalSource.apple.id] = appleStatus
        status[CalSource.timetree.id] = timetree.isConnected ? .loading : .needsSetup
        for l in links { status[l.id] = .loading }
        // Apple: reload whenever Calendar changes
        NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &bag)
        // Strava: the store shared with the Training widget
        strava.$activities
            .combineLatest(strava.$phase)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.rebuild() }
            .store(in: &bag)
        rebuild()
        Task { await refreshTimeTree() }
        Task { await refreshLinks() }

        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                let cal = Self.calendar
                let dayChanged = !cal.isDate(self.now, inSameDayAs: Date())
                self.now = Date()
                if dayChanged { self.rebuild() }
                // TimeTree and links every 15 min
                if self.ttFetchedAt.map({ Date().timeIntervalSince($0) > 15 * 60 }) ?? true {
                    await self.refreshTimeTree()
                }
                if !self.links.isEmpty, self.linksFetchedAt.map({ Date().timeIntervalSince($0) > 15 * 60 }) ?? true {
                    await self.refreshLinks()
                }
            }
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refreshAll() {
        rebuild()
        Task { await refreshTimeTree(); await refreshLinks(); await strava.refresh() }
    }

    // MARK: - Navigation

    func shiftMonth(_ delta: Int) {
        let cal = Self.calendar
        month = cal.date(byAdding: .month, value: delta, to: month)!
        rebuild()
    }

    func goToday() {
        let cal = Self.calendar
        selected = cal.startOfDay(for: Date())
        month = cal.dateInterval(of: .month, for: selected)!.start
        rebuild()
    }

    func select(_ day: Date) {
        selected = day
        let cal = Self.calendar
        if !cal.isDate(day, equalTo: month, toGranularity: .month) {
            month = cal.dateInterval(of: .month, for: day)!.start
            rebuild()
        }
    }

    /// The 42 days (6 weeks) of the month grid.
    var gridDays: [Date] {
        let cal = Self.calendar
        let first = cal.dateInterval(of: .weekOfYear, for: month)!.start
        return (0..<42).map { cal.date(byAdding: .day, value: $0, to: first)! }
    }

    func events(on day: Date) -> [CalEvent] { byDay[day] ?? [] }

    // MARK: - Sources on/off and connection

    func isVisible(_ s: CalSource) -> Bool { !hidden.contains(s.id) }

    /// Chip click: connect the source if it isn't yet (or retry it), otherwise show/hide it.
    func tap(_ s: CalSource) {
        switch (s.kind, status[s.id]) {
        case (.apple, .needsSetup?): requestAppleAccess()
        case (.apple, .denied?): openPrivacySettings()
        case (.timetree, .needsSetup?), (.timetree, .error?): connectTimeTree()
        case (.strava, .needsSetup?): strava.connect()
        case (.strava, .error?): Task { await strava.refresh() }
        case (.link, .error?): if let l = links.first(where: { $0.id == s.id }) { editLink(l) }
        default: toggle(s)
        }
    }

    func toggle(_ s: CalSource) {
        if hidden.contains(s.id) { hidden.remove(s.id) } else { hidden.insert(s.id) }
        UserDefaults.standard.set(Array(hidden), forKey: Self.hiddenKey)
        rebuild()
    }

    // Apple

    private var appleStatus: SourceStatus {
        let st = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) {
            switch st {
            case .fullAccess: return .ready
            case .notDetermined: return .needsSetup
            default: return .denied
            }
        }
        switch st {
        case .authorized: return .ready
        case .notDetermined: return .needsSetup
        default: return .denied
        }
    }

    func requestAppleAccess() {
        NSApp.activate(ignoringOtherApps: true)
        let done: @Sendable (Bool, Error?) -> Void = { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.status[CalSource.apple.id] = self.appleStatus
                self.eventStore.reset()
                self.rebuild()
            }
        }
        if #available(macOS 14.0, *) {
            eventStore.requestFullAccessToEvents(completion: done)
        } else {
            eventStore.requestAccess(to: .event, completion: done)
        }
    }

    private func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }

    /// Apple calendars (grouped by account) and whether each one is shown, for the menu.
    var appleCalendars: [(id: String, title: String, account: String, shown: Bool)] {
        guard appleStatus == .ready else { return [] }
        return eventStore.calendars(for: .event)
            .sorted { ($0.source.title, $0.title) < ($1.source.title, $1.title) }
            .map { ($0.calendarIdentifier, $0.title, $0.source.title, !hiddenAppleCalendars.contains($0.calendarIdentifier)) }
    }

    func toggleAppleCalendar(_ id: String) {
        if hiddenAppleCalendars.contains(id) { hiddenAppleCalendars.remove(id) } else { hiddenAppleCalendars.insert(id) }
        UserDefaults.standard.set(Array(hiddenAppleCalendars), forKey: Self.hiddenAppleKey)
        rebuild()
    }

    // TimeTree

    var timeTreeEmail: String? { timetree.email }

    func connectTimeTree() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Connect TimeTree", "Conectar TimeTree")
        alert.informativeText = L("""
        TimeTree has no official way to share calendars, so DeskHUD signs in like timetreeapp.com does. \
        The password is kept in your Keychain and only sent to TimeTree. It may stop working if TimeTree changes its website.
        """, """
        TimeTree no tiene una forma oficial de compartir calendarios, así que DeskHUD inicia sesión como lo hace timetreeapp.com. \
        La contraseña se guarda en tu Llavero y solo se envía a TimeTree. Puede dejar de funcionar si TimeTree cambia su web.
        """)
        let email = NSTextField(frame: NSRect(x: 0, y: 30, width: 280, height: 24))
        email.placeholderString = "Email"
        email.stringValue = timetree.email ?? ""
        let pw = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 280, height: 24))
        pw.placeholderString = L("Password", "Contraseña")
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 54))
        box.addSubview(email); box.addSubview(pw)
        alert.accessoryView = box
        alert.addButton(withTitle: L("Connect", "Conectar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        alert.window.initialFirstResponder = email
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let e = email.stringValue.trimmingCharacters(in: .whitespaces), p = pw.stringValue
        guard !e.isEmpty, !p.isEmpty else { return }
        status[CalSource.timetree.id] = .loading
        Task {
            do {
                try await timetree.connect(email: e, password: p)
                ttFetchedAt = nil
                await refreshTimeTree()
            } catch {
                status[CalSource.timetree.id] = .error(error.localizedDescription)
            }
        }
    }

    func disconnectTimeTree() {
        timetree.disconnect()
        ttCalendars = []; ttEvents = []; ttLabels = [:]; ttFetchedAt = nil
        status[CalSource.timetree.id] = .needsSetup
        rebuild()
    }

    func refreshTimeTree() async {
        let id = CalSource.timetree.id
        guard timetree.isConnected else { status[id] = .needsSetup; return }
        if ttFetchedAt == nil { status[id] = .loading }
        do {
            let cals = try await timetree.calendars()
            var events: [TimeTreeEvent] = []
            var labels: [String: [String: Int]] = [:]
            for c in cals {
                events += try await timetree.events(calendarId: c.id)
                labels[c.id] = (try? await timetree.labels(calendarId: c.id)) ?? [:]
            }
            ttCalendars = cals; ttEvents = events; ttLabels = labels
            ttFetchedAt = Date()
            status[id] = .ready
        } catch {
            ttFetchedAt = Date()   // don't hammer it: retry at the next 15-minute mark
            status[id] = .error(error.localizedDescription)
        }
        rebuild()
    }

    // MARK: - Calendars from a link (any app that gives an iCal / webcal link)

    func addLink() { editLink(nil) }

    /// Dialog to add a calendar (link == nil) or change one.
    func editLink(_ link: LinkCalendar?) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = link == nil ? L("Add a calendar", "Añadir un calendario") : L("Edit calendar", "Editar calendario")
        alert.informativeText = L("""
        Paste the calendar's iCal link (webcal://… or https://….ics). Google Calendar, Outlook, iCloud, \
        sports clubs, schools… usually offer it as "Subscribe", "Share" or "Export to iCal".
        """, """
        Pega el enlace iCal del calendario (webcal://… o https://….ics). Google Calendar, Outlook, iCloud, \
        clubes, colegios… suelen darlo como «Suscribirse», «Compartir» o «Exportar a iCal».
        """)
        let w: CGFloat = 320
        let name = NSTextField(frame: NSRect(x: 0, y: 64, width: w, height: 24))
        name.placeholderString = L("Name (e.g. Work, Gym, School)", "Nombre (p. ej. Trabajo, Gimnasio, Cole)")
        name.stringValue = link?.name ?? ""
        let url = NSTextField(frame: NSRect(x: 0, y: 32, width: w, height: 24))
        url.placeholderString = L("webcal://… or https://….ics", "webcal://… o https://….ics")
        url.stringValue = link?.url ?? ""
        let color = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: w, height: 26), pullsDown: false)
        let used = Set(links.map(\.color))
        let defaultKey = link?.color ?? LinkCalendar.palette.first { !used.contains($0.key) }?.key ?? "purple"
        for p in LinkCalendar.palette {
            color.addItem(withTitle: "● " + p.name)
            color.lastItem?.representedObject = p.key
            color.lastItem?.attributedTitle = NSAttributedString(string: "●  " + p.name, attributes: [
                .foregroundColor: NSColor(p.color), .font: NSFont.systemFont(ofSize: 13),
            ])
            if p.key == defaultKey { color.select(color.lastItem) }
        }
        let box = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 90))
        [name, url, color].forEach(box.addSubview)
        alert.accessoryView = box
        alert.addButton(withTitle: link == nil ? L("Add", "Añadir") : L("Save", "Guardar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        if link != nil { alert.addButton(withTitle: L("Remove", "Quitar")) }
        alert.window.initialFirstResponder = name

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let u = url.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard IcsFeed.httpURL(u) != nil else {
                let bad = NSAlert()
                bad.messageText = L("That doesn't look like a calendar link", "Eso no parece un enlace de calendario")
                bad.informativeText = L("It must start with webcal://, https:// or http://", "Tiene que empezar por webcal://, https:// o http://")
                bad.runModal()
                return
            }
            var n = name.stringValue.trimmingCharacters(in: .whitespaces)
            if n.isEmpty { n = L("Calendar", "Calendario") + " \(links.count + 1)" }
            let key = color.selectedItem?.representedObject as? String ?? defaultKey
            var l = link ?? LinkCalendar(name: n, url: u, color: key)
            l.name = n; l.url = u; l.color = key
            if let i = links.firstIndex(where: { $0.id == l.id }) { links[i] = l } else { links.append(l) }
            LinkCalendar.save(links)
            status[l.id] = .loading
            rebuild()
            Task { await refreshLink(l) }
        case .alertThirdButtonReturn:
            if let link { removeLink(link) }
        default: break
        }
    }

    func removeLink(_ link: LinkCalendar) {
        links.removeAll { $0.id == link.id }
        LinkCalendar.save(links)
        linkEvents[link.id] = nil
        status[link.id] = nil
        hidden.remove(link.id)
        UserDefaults.standard.set(Array(hidden), forKey: Self.hiddenKey)
        rebuild()
    }

    func refreshLinks() async {
        for l in links { await refreshLink(l, rebuildAfter: false) }
        linksFetchedAt = Date()
        rebuild()
    }

    private func refreshLink(_ l: LinkCalendar, rebuildAfter: Bool = true) async {
        do {
            let events = try await IcsFeed.fetch(l.url)
            guard links.contains(where: { $0.id == l.id }) else { return }   // removed meanwhile
            linkEvents[l.id] = events
            status[l.id] = .ready
        } catch {
            guard links.contains(where: { $0.id == l.id }) else { return }
            status[l.id] = .error(L("Couldn't read the link", "No se pudo leer el enlace") + " (\(error.localizedDescription))")
        }
        if rebuildAfter { rebuild() }
    }

    // MARK: - Merge

    func rebuild() {
        status[CalSource.apple.id] = appleStatus
        status[CalSource.strava.id] = switch strava.phase {
        case .needsSetup: .needsSetup
        case .connecting, .loading: .loading
        case .error(let m): strava.activities.isEmpty ? .error(m) : .ready
        case .ready: .ready
        }

        let cal = Self.calendar
        let days = gridDays
        let range = DateInterval(start: days.first!, end: cal.date(byAdding: .day, value: 1, to: days.last!)!)
        var all: [CalEvent] = []
        if isVisible(.apple), status[CalSource.apple.id] == .ready { all += appleEvents(range) }
        if isVisible(.timetree) { all += timeTreeEvents(range, cal: cal) }
        if isVisible(.strava) { all += stravaEvents(range) }
        for l in links where isVisible(l.source) { all += linkEvents(l, range, cal: cal) }

        var out: [Date: [CalEvent]] = [:]
        for e in all {
            // An event appears on every day it covers (all-day end is inclusive here)
            var d = cal.startOfDay(for: max(e.start, range.start))
            let last = e.allDay ? cal.startOfDay(for: e.end)
                                : cal.startOfDay(for: e.end > e.start ? e.end.addingTimeInterval(-1) : e.start)
            while d <= last && d < range.end {
                out[d, default: []].append(e)
                d = cal.date(byAdding: .day, value: 1, to: d)!
            }
        }
        for k in out.keys {
            out[k]!.sort { ($0.allDay ? 0 : 1, $0.start, $0.title) < ($1.allDay ? 0 : 1, $1.start, $1.title) }
        }
        if out != byDay { byDay = out }
    }

    private func appleEvents(_ range: DateInterval) -> [CalEvent] {
        let calendars = eventStore.calendars(for: .event).filter { !hiddenAppleCalendars.contains($0.calendarIdentifier) }
        guard !calendars.isEmpty else { return [] }
        let pred = eventStore.predicateForEvents(withStart: range.start, end: range.end, calendars: calendars)
        let cal = Self.calendar
        return eventStore.events(matching: pred).map { e in
            // EventKit's all-day end is the last day at 23:59:59: keep it on that day
            CalEvent(id: "apple:\(e.eventIdentifier ?? UUID().uuidString):\(e.startDate.timeIntervalSince1970)",
                     source: .apple, title: e.title ?? "",
                     start: e.startDate, end: e.isAllDay ? cal.startOfDay(for: e.endDate.addingTimeInterval(-1)) : e.endDate,
                     allDay: e.isAllDay,
                     color: e.calendar.map { Color(nsColor: $0.color) } ?? CalSource.apple.color,
                     detail: e.calendar?.title,
                     url: URL(string: "ical://"))
        }
    }

    private func timeTreeEvents(_ range: DateInterval, cal: Calendar) -> [CalEvent] {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        let names = Dictionary(ttCalendars.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var out: [CalEvent] = []
        for e in ttEvents {
            // All-day events come as UTC midnights: turn them into local days
            var start = e.start, end = e.end
            if e.allDay {
                start = cal.date(from: utc.dateComponents([.year, .month, .day], from: e.start)) ?? e.start
                end = cal.date(from: utc.dateComponents([.year, .month, .day], from: e.end)) ?? start
            }
            let duration = end.timeIntervalSince(start)
            let c = names[e.calendarId]
            let rgb = e.labelId.flatMap { ttLabels[e.calendarId]?[$0] } ?? c?.color
            let color = rgb.map { Color(rgb: $0) } ?? CalSource.timetree.color
            for s in Recurrence.occurrences(start: start, duration: max(duration, e.allDay ? 86400 : 1), rules: e.recurrences, in: range, cal: cal) {
                out.append(CalEvent(id: "tt:\(e.id):\(s.timeIntervalSince1970)", source: .timetree, title: e.title,
                                    start: s, end: s.addingTimeInterval(duration), allDay: e.allDay, color: color,
                                    detail: c?.name, url: URL(string: "https://timetreeapp.com/calendars")))
            }
        }
        return out
    }

    private func stravaEvents(_ range: DateInterval) -> [CalEvent] {
        strava.activities.filter { range.contains($0.date) }.map { a in
            var detail = a.distance > 0 ? "\(fmtKm(a.distance / 1000)) km · " : ""
            detail += fmtDuration(a.moving_time)
            return CalEvent(id: "strava:\(a.id)", source: .strava, title: a.name,
                            start: a.date, end: a.date.addingTimeInterval(TimeInterval(a.moving_time)), allDay: false,
                            color: a.kind.color == ChartInk.secondary ? CalSource.strava.color : a.kind.color,
                            detail: detail, url: URL(string: "https://www.strava.com/activities/\(a.id)"))
        }
    }

    private func linkEvents(_ l: LinkCalendar, _ range: DateInterval, cal: Calendar) -> [CalEvent] {
        let source = l.source
        var out: [CalEvent] = []
        for e in linkEvents[l.id] ?? [] {
            let duration = e.end.timeIntervalSince(e.start)
            for s in Recurrence.occurrences(start: e.start, duration: max(duration, e.allDay ? 86400 : 1), rules: e.rules, in: range, cal: cal) {
                out.append(CalEvent(id: "\(l.id):\(e.uid):\(s.timeIntervalSince1970)", source: source, title: e.title,
                                    start: s, end: s.addingTimeInterval(duration), allDay: e.allDay, color: source.color,
                                    detail: e.location ?? l.name, url: nil))
            }
        }
        return out
    }

    /// Preview only (`--snapshot`): made-up events and calendars, nothing is read or saved.
    func loadSample(links sample: [LinkCalendar] = [], _ events: [CalEvent]) {
        let cal = Self.calendar
        links = sample
        status = Dictionary(uniqueKeysWithValues: (CalSource.builtIn + sample.map(\.source)).map { ($0.id, SourceStatus.ready) })
        byDay = Dictionary(grouping: events) { cal.startOfDay(for: $0.start) }
            .mapValues { $0.sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) } }
    }

    func open(_ e: CalEvent) {
        guard let url = e.url else { return }
        if e.source.kind == .apple {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
        } else {
            NSWorkspace.shared.open(url)
        }
    }
}
