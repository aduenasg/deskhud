import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let metrics = MetricsStore()
    private let projects = ProjectsStore()
    private let strava = StravaStore()
    private let claude = ClaudeLimitsStore()
    private let weather = WeatherStore()
    private let reminders = RemindersStore()
    private let focus = FocusStore()
    private let clock = ClockStore()
    private let countdown = CountdownStore()
    private let notes = NotesStore()
    private let currency = CurrencyStore()
    private let habits = HabitsStore()
    private lazy var calendar = CalendarStore(strava: strava)

    /// The panel on screen for each enabled widget.
    private var panels: [Config.Widget: DesktopPanel] = [:]
    /// Widgets whose store and bindings are already set up (so we don't do it twice).
    private var started: Set<Config.Widget> = []
    private var statusItem: NSStatusItem?
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        setupStatusItem()
        for w in Config.Widget.allCases where Config.widgets.contains(w) { show(w) }
        // Even with nothing shown, the app stays alive: the menu-bar icon lets you add widgets.
    }

    // MARK: - Menu bar chooser

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "square.grid.2x2.fill", accessibilityDescription: "DeskHUD")
        item.button?.toolTip = "DeskHUD"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    /// Rebuilt each time it opens, so the checkmarks match what's on screen.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = NSMenuItem(title: L("Widgets on your desktop", "Widgets en tu escritorio"), action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        menu.addItem(.separator())
        for w in Config.Widget.allCases {
            let it = NSMenuItem(title: w.title, action: #selector(toggleWidget(_:)), keyEquivalent: "")
            it.target = self
            it.representedObject = w.rawValue
            it.state = panels[w] != nil ? .on : .off
            menu.addItem(it)
        }
        menu.addItem(.separator())
        let quit = NSMenuItem(title: L("Quit DeskHUD", "Salir de DeskHUD"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    @objc private func toggleWidget(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let w = Config.Widget(rawValue: raw) else { return }
        setEnabled(w, panels[w] == nil)
    }

    /// Shows or hides a widget and remembers the choice (same setting the installer uses).
    func setEnabled(_ w: Config.Widget, _ on: Bool) {
        var set = Config.widgets
        if on { set.insert(w) } else { set.remove(w) }
        Config.setWidgets(set)
        if on { show(w) } else { hide(w) }
    }

    private func show(_ w: Config.Widget) {
        guard panels[w] == nil else { return }
        let panel = makePanel(w)
        panel.onRemove = { [weak self] in self?.setEnabled(w, false) }
        panel.orderFrontRegardless()
        panels[w] = panel
    }

    private func hide(_ w: Config.Widget) {
        panels[w]?.dismiss()
        panels[w] = nil
    }

    // MARK: - Building each widget's panel

    private func makePanel(_ w: Config.Widget) -> DesktopPanel {
        let firstTime = started.insert(w).inserted
        switch w {
        case .system:
            // The id "DeskHUD" keeps the already saved position.
            let panel = DesktopPanel(id: "DeskHUD", size: WidgetView.size, corner: .topRight, content: WidgetView(store: metrics))
            if firstTime { metrics.start() }
            return panel

        case .projects:
            let panel = DesktopPanel(id: "DeskHUD.projects",
                                     size: NSSize(width: ProjectsView.width, height: ProjectsView.height(for: projects.projects.count)),
                                     corner: .topLeft, content: ProjectsView(store: projects))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                return [
                    ClosureMenuItem(L("Change folder…", "Cambiar carpeta…")) { self.projects.chooseFolder() },
                    ClosureMenuItem(L("Open \(ProjectScanner.root.lastPathComponent) in Finder", "Abrir \(ProjectScanner.root.lastPathComponent) en Finder")) { self.projects.openRoot() },
                ]
            }
            if firstTime {
                projects.$projects
                    .dropFirst()   // the empty list before the first scan: the real height comes with the scan
                    .receive(on: RunLoop.main)
                    .sink { [weak self] list in self?.panels[.projects]?.setContentHeight(ProjectsView.height(for: list.count)) }
                    .store(in: &bag)
                projects.start()
            }
            return panel

        case .training:
            let panel = DesktopPanel(id: "DeskHUD.training", size: TrainingView.size, corner: .topLeft, content: TrainingView(store: strava))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                if self.strava.phase == .needsSetup {
                    return [ClosureMenuItem(L("Connect to Strava…", "Conectar con Strava…")) { self.strava.connect() }]
                }
                return [
                    ClosureMenuItem(L("Refresh training", "Actualizar entrenos")) { Task { await self.strava.refresh() } },
                    ClosureMenuItem(L("Disconnect Strava", "Desconectar Strava")) { self.strava.disconnect() },
                ]
            }
            if firstTime { strava.start() }
            return panel

        case .claude:
            let panel = DesktopPanel(id: "DeskHUD.claude", size: ClaudeView.size, corner: .topRight, content: ClaudeView(store: claude))
            panel.extraMenuItems = { [weak self] in
                [ClosureMenuItem(L("Open Claude Code in a folder…", "Abrir Claude Code en una carpeta…")) { self?.claude.openClaudeInFolder() },
                 ClosureMenuItem(L("Refresh Claude", "Actualizar Claude")) { self?.claude.refresh() }]
            }
            if firstTime { claude.start() }
            return panel

        case .calendar:
            let panel = DesktopPanel(id: "DeskHUD.calendar",
                                     size: NSSize(width: CalendarView.width, height: CalendarView.height(for: calendar.sources)),
                                     corner: .topLeft, content: CalendarView(store: calendar))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                var items: [NSMenuItem] = [
                    ClosureMenuItem(L("Refresh calendar", "Actualizar calendario")) { self.calendar.refreshAll() },
                    ClosureMenuItem(L("Open Calendar", "Abrir Calendario")) {
                        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Calendar.app"))
                    },
                ]
                items.append(.separator())
                items.append(ClosureMenuItem(L("Add a calendar…", "Añadir un calendario…")) { self.calendar.addLink() })
                let apple = self.calendar.appleCalendars
                if !apple.isEmpty {
                    let item = NSMenuItem(title: L("Apple calendars", "Calendarios de Apple"), action: nil, keyEquivalent: "")
                    let sub = NSMenu()
                    var account: String?
                    for c in apple {
                        if c.account != account {
                            if account != nil { sub.addItem(.separator()) }
                            let header = NSMenuItem(title: c.account, action: nil, keyEquivalent: "")
                            header.isEnabled = false
                            sub.addItem(header)
                            account = c.account
                        }
                        let it = ClosureMenuItem(c.title) { self.calendar.toggleAppleCalendar(c.id) }
                        it.state = c.shown ? .on : .off
                        sub.addItem(it)
                    }
                    item.submenu = sub
                    items.append(item)
                }
                if !self.calendar.links.isEmpty {
                    let item = NSMenuItem(title: L("My calendars", "Mis calendarios"), action: nil, keyEquivalent: "")
                    let sub = NSMenu()
                    for l in self.calendar.links {
                        let row = NSMenuItem(title: l.name, action: nil, keyEquivalent: "")
                        let actions = NSMenu()
                        actions.addItem(ClosureMenuItem(L("Edit…", "Editar…")) { self.calendar.editLink(l) })
                        actions.addItem(ClosureMenuItem(L("Remove", "Quitar")) { self.calendar.removeLink(l) })
                        row.submenu = actions
                        sub.addItem(row)
                    }
                    item.submenu = sub
                    items.append(item)
                }
                items.append(.separator())
                if let e = self.calendar.timeTreeEmail {
                    items.append(ClosureMenuItem(L("Disconnect TimeTree (\(e))", "Desconectar TimeTree (\(e))")) { self.calendar.disconnectTimeTree() })
                } else {
                    items.append(ClosureMenuItem(L("Connect TimeTree…", "Conectar TimeTree…")) { self.calendar.connectTimeTree() })
                }
                if self.strava.phase == .needsSetup {
                    items.append(ClosureMenuItem(L("Connect to Strava…", "Conectar con Strava…")) { self.strava.connect() })
                }
                return items
            }
            if firstTime {
                calendar.$links
                    .receive(on: RunLoop.main)
                    .sink { [weak self] _ in
                        guard let self else { return }
                        self.panels[.calendar]?.setContentHeight(CalendarView.height(for: self.calendar.sources))
                    }
                    .store(in: &bag)
                strava.start()
                calendar.start()
            }
            return panel

        case .weather:
            let panel = DesktopPanel(id: "DeskHUD.weather", size: WeatherView.size, corner: .topRight, content: WeatherView(store: weather))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                return [
                    ClosureMenuItem(L("Change city…", "Cambiar ciudad…")) { self.weather.choosePlace() },
                    ClosureMenuItem(L("Refresh weather", "Actualizar el tiempo")) { Task { await self.weather.refresh() } },
                ]
            }
            if firstTime { weather.start() }
            return panel

        case .reminders:
            let panel = DesktopPanel(id: "DeskHUD.reminders", size: RemindersView.size, corner: .topRight, content: RemindersView(store: reminders))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                return [
                    ClosureMenuItem(L("New reminder…", "Nuevo recordatorio…")) { self.reminders.add() },
                    ClosureMenuItem(L("Open Reminders", "Abrir Recordatorios")) { self.reminders.openApp() },
                ]
            }
            if firstTime { reminders.start() }
            return panel

        case .focus:
            let panel = DesktopPanel(id: "DeskHUD.focus", size: FocusView.size, corner: .topLeft, content: FocusView(store: focus))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                let item = NSMenuItem(title: L("Block length", "Duración del bloque"), action: nil, keyEquivalent: "")
                let sub = NSMenu()
                for m in [15, 25, 45, 50] {
                    let it = ClosureMenuItem("\(m) min") { self.focus.setFocusMinutes(m) }
                    it.state = self.focus.focusMinutes == m ? .on : .off
                    sub.addItem(it)
                }
                item.submenu = sub
                return [item]
            }
            return panel

        case .clock:
            let panel = DesktopPanel(id: "DeskHUD.clock",
                                     size: NSSize(width: ClockView.width, height: ClockView.height(for: clock.zones.count)),
                                     corner: .topRight, content: ClockView(store: clock))
            panel.extraMenuItems = { [weak self] in
                [ClosureMenuItem(L("Add a city…", "Añadir una ciudad…")) { self?.clock.addZone() }]
            }
            if firstTime {
                clock.$zones
                    .receive(on: RunLoop.main)
                    .sink { [weak self] z in self?.panels[.clock]?.setContentHeight(ClockView.height(for: z.count)) }
                    .store(in: &bag)
                clock.start()
            }
            return panel

        case .countdown:
            let panel = DesktopPanel(id: "DeskHUD.countdown",
                                     size: NSSize(width: CountdownView.width, height: CountdownView.height(for: countdown.events.count)),
                                     corner: .topRight, content: CountdownView(store: countdown))
            panel.extraMenuItems = { [weak self] in
                [ClosureMenuItem(L("New countdown…", "Nueva cuenta atrás…")) { self?.countdown.add() }]
            }
            if firstTime {
                countdown.$events
                    .receive(on: RunLoop.main)
                    .sink { [weak self] e in self?.panels[.countdown]?.setContentHeight(CountdownView.height(for: e.count)) }
                    .store(in: &bag)
                countdown.start()
            }
            return panel

        case .notes:
            return DesktopPanel(id: "DeskHUD.notes", size: NotesView.size, corner: .topLeft, content: NotesView(store: notes))

        case .currency:
            let panel = DesktopPanel(id: "DeskHUD.currency",
                                     size: NSSize(width: CurrencyView.width, height: CurrencyView.height(for: currency.targets.count)),
                                     corner: .topRight, content: CurrencyView(store: currency))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                return [
                    ClosureMenuItem(L("Change base currency…", "Cambiar moneda base…")) { self.currency.changeBase() },
                    ClosureMenuItem(L("Add a currency…", "Añadir una moneda…")) { self.currency.addCurrency() },
                    ClosureMenuItem(L("Refresh rates", "Actualizar cambios")) { Task { await self.currency.refresh() } },
                ]
            }
            if firstTime {
                currency.$targets
                    .receive(on: RunLoop.main)
                    .sink { [weak self] t in
                        guard let self else { return }
                        self.panels[.currency]?.setContentHeight(CurrencyView.height(for: t.filter { $0 != self.currency.base }.count))
                    }
                    .store(in: &bag)
                currency.start()
            }
            return panel

        case .habits:
            let panel = DesktopPanel(id: "DeskHUD.habits",
                                     size: NSSize(width: HabitsView.width, height: HabitsView.height(for: habits.habits.count)),
                                     corner: .topLeft, content: HabitsView(store: habits))
            panel.extraMenuItems = { [weak self] in
                [ClosureMenuItem(L("New habit…", "Nuevo hábito…")) { self?.habits.add() }]
            }
            if firstTime {
                habits.$habits
                    .receive(on: RunLoop.main)
                    .sink { [weak self] h in self?.panels[.habits]?.setContentHeight(HabitsView.height(for: h.count)) }
                    .store(in: &bag)
                habits.start()
            }
            return panel
        }
    }
}
