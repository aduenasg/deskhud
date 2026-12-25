import Foundation
import AppKit
import SwiftUI
import EventKit
import Combine

/// One pending reminder, ready to show.
struct ReminderItem: Identifiable, Equatable {
    let id: String
    let title: String
    let due: Date?
    let dueHasTime: Bool
    let listName: String
    let color: Color
    let priority: Int        // 1 high … 9 low, 0 none
}

/// Pending reminders from the Reminders app (EventKit): overdue and today first.
@MainActor
final class RemindersStore: ObservableObject {
    enum Phase: Equatable { case needsAccess, denied, ready }

    @Published var phase: Phase = .needsAccess
    @Published var items: [ReminderItem] = []
    /// Just ticked: shown crossed out for a moment before they go.
    @Published var completing: Set<String> = []
    @Published var now = Date()

    private let store = EKEventStore()
    private var bag = Set<AnyCancellable>()
    private var timer: Timer?

    func start() {
        phase = Self.access
        NotificationCenter.default.publisher(for: .EKEventStoreChanged)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }
            .store(in: &bag)
        refresh()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date(); self?.refresh() }
        }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private static var access: Phase {
        let st = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14.0, *) {
            switch st {
            case .fullAccess: return .ready
            case .notDetermined: return .needsAccess
            default: return .denied
            }
        }
        switch st {
        case .authorized: return .ready
        case .notDetermined: return .needsAccess
        default: return .denied
        }
    }

    func requestAccess() {
        if phase == .denied {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")!)
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        let done: @Sendable (Bool, Error?) -> Void = { [weak self] _, _ in
            Task { @MainActor in
                guard let self else { return }
                self.store.reset()
                self.phase = Self.access
                self.refresh()
            }
        }
        if #available(macOS 14.0, *) {
            store.requestFullAccessToReminders(completion: done)
        } else {
            store.requestAccess(to: .reminder, completion: done)
        }
    }

    func refresh() {
        phase = Self.access
        guard phase == .ready else { items = []; return }
        let pred = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: pred) { reminders in
            // Turn them into plain values here (EKReminder can't cross to the main thread)
            let list: [ReminderItem] = (reminders ?? []).map { r in
                let comps = r.dueDateComponents
                let due = comps.flatMap { Calendar.current.date(from: $0) }
                return ReminderItem(id: r.calendarItemIdentifier, title: r.title ?? "",
                                    due: due, dueHasTime: comps?.hour != nil,
                                    listName: r.calendar?.title ?? "",
                                    color: r.calendar.map { Color(nsColor: $0.color) } ?? Theme.cyan,
                                    priority: r.priority)
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                let sorted = Self.sort(list)
                if sorted != self.items { self.items = sorted }
            }
        }
    }

    /// Dated ones first (overdue → later), then by priority, then the rest by name.
    nonisolated static func sort(_ list: [ReminderItem]) -> [ReminderItem] {
        list.sorted { a, b in
            switch (a.due, b.due) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default:
                let pa = a.priority == 0 ? 10 : a.priority, pb = b.priority == 0 ? 10 : b.priority
                return pa != pb ? pa < pb : a.title.localizedCaseInsensitiveCompare(b.title) == .orderedAscending
            }
        }
    }

    // MARK: - Actions

    /// Ticks it off: crossed out for a moment, then saved as done.
    func complete(_ item: ReminderItem) {
        guard !completing.contains(item.id) else { return }
        withAnimation(.easeOut(duration: 0.2)) { _ = completing.insert(item.id) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self else { return }
            if let r = self.store.calendarItem(withIdentifier: item.id) as? EKReminder {
                r.isCompleted = true
                try? self.store.save(r, commit: true)
            }
            withAnimation(.easeInOut(duration: 0.25)) {
                self.items.removeAll { $0.id == item.id }
                self.completing.remove(item.id)
            }
        }
    }

    func add() {
        guard phase == .ready else { requestAccess(); return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("New reminder", "Nuevo recordatorio")
        let field = NSTextField(frame: NSRect(x: 0, y: 30, width: 280, height: 24))
        field.placeholderString = L("What do you need to remember?", "¿Qué tienes que recordar?")
        let when = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 280, height: 26), pullsDown: false)
        when.addItems(withTitles: [L("No date", "Sin fecha"), L("Today", "Hoy"), L("Tomorrow", "Mañana")])
        let box = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 56))
        box.addSubview(field); box.addSubview(when)
        alert.accessoryView = box
        alert.addButton(withTitle: L("Add", "Añadir"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let title = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !title.isEmpty, let list = store.defaultCalendarForNewReminders() else { return }
        let r = EKReminder(eventStore: store)
        r.title = title
        r.calendar = list
        if when.indexOfSelectedItem > 0 {
            let day = Calendar.current.date(byAdding: .day, value: when.indexOfSelectedItem - 1, to: Date())!
            r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: day)
        }
        do { try store.save(r, commit: true) } catch {
            let a = NSAlert(); a.messageText = L("Couldn't save it", "No se pudo guardar"); a.informativeText = error.localizedDescription; a.runModal()
        }
        refresh()
    }

    func openApp() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Reminders.app"))
    }

    /// Preview only (`--snapshot`).
    func loadSample(_ list: [ReminderItem]) { phase = .ready; items = Self.sort(list) }
}
