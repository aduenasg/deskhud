import Foundation
import SwiftUI
import AppKit

/// A habit to do every day. `done` holds the days (yyyy-MM-dd) it was ticked.
struct Habit: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var name: String
    var color: String
    var done: Set<String> = []
}

/// Habits widget: tick off your daily habits, see the streak and the last days.
@MainActor
final class HabitsStore: ObservableObject {
    @Published var habits: [Habit]
    @Published var today = HabitsStore.key(for: Date())
    private var timer: Timer?
    private static let storeKey = "DeskHUD.habits"

    static let palette: [(key: String, color: NSColor)] = [
        ("green", NSColor(Neon.green)), ("cyan", NSColor(Neon.cyan)), ("orange", NSColor(Neon.orange)),
        ("pink", NSColor(Neon.pink)), ("purple", NSColor(Neon.purple)), ("yellow", NSColor(Neon.yellow)),
    ]
    static func color(_ key: String) -> Color { Color(palette.first { $0.key == key }?.color ?? NSColor(Neon.green)) }

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.storeKey),
           let list = try? JSONDecoder().decode([Habit].self, from: d) {
            habits = list
        } else {
            habits = []
        }
    }

    func start() {
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.today = Self.key(for: Date()) }
        }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    static func key(for d: Date) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }

    func isDone(_ h: Habit, on day: Date = Date()) -> Bool { h.done.contains(Self.key(for: day)) }

    func toggleToday(_ h: Habit) {
        guard let i = habits.firstIndex(where: { $0.id == h.id }) else { return }
        if habits[i].done.contains(today) { habits[i].done.remove(today) } else { habits[i].done.insert(today) }
        save()
    }

    /// Consecutive days up to today (today counts only if done).
    func streak(_ h: Habit) -> Int {
        var n = 0
        var day = Date()
        if !h.done.contains(Self.key(for: day)) {
            day = Calendar.current.date(byAdding: .day, value: -1, to: day)!   // yesterday still keeps a streak alive
        }
        while h.done.contains(Self.key(for: day)) {
            n += 1
            day = Calendar.current.date(byAdding: .day, value: -1, to: day)!
        }
        return n
    }

    /// Done today out of all habits.
    var doneTodayCount: Int { habits.filter { $0.done.contains(today) }.count }

    // MARK: - Add / edit / remove

    func add() { edit(nil) }

    func edit(_ habit: Habit?) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = habit == nil ? L("New habit", "Nuevo hábito") : L("Edit habit", "Editar hábito")
        let w: CGFloat = 280
        let name = NSTextField(frame: NSRect(x: 0, y: 32, width: w, height: 24))
        name.placeholderString = L("Name (e.g. Read, Water, Exercise)", "Nombre (p. ej. Leer, Agua, Ejercicio)")
        name.stringValue = habit?.name ?? ""
        let color = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: w, height: 26), pullsDown: false)
        let used = Set(habits.map(\.color))
        let defKey = habit?.color ?? Self.palette.first { !used.contains($0.key) }?.key ?? "green"
        for p in Self.palette {
            color.addItem(withTitle: p.key)
            color.lastItem?.representedObject = p.key
            color.lastItem?.attributedTitle = NSAttributedString(string: "●  " + p.key.capitalized, attributes: [.foregroundColor: p.color])
            if p.key == defKey { color.select(color.lastItem) }
        }
        let box = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 58))
        [name, color].forEach(box.addSubview)
        alert.accessoryView = box
        alert.addButton(withTitle: habit == nil ? L("Add", "Añadir") : L("Save", "Guardar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        if habit != nil { alert.addButton(withTitle: L("Remove", "Quitar")) }
        alert.window.initialFirstResponder = name

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            var title = name.stringValue.trimmingCharacters(in: .whitespaces)
            if title.isEmpty { title = L("Habit", "Hábito") }
            let key = color.selectedItem?.representedObject as? String ?? defKey
            if var e = habit, let i = habits.firstIndex(where: { $0.id == e.id }) {
                e.name = title; e.color = key; habits[i] = e
            } else {
                habits.append(Habit(name: title, color: key))
            }
            save()
        case .alertThirdButtonReturn:
            if let habit { remove(habit) }
        default: break
        }
    }

    func remove(_ habit: Habit) {
        habits.removeAll { $0.id == habit.id }
        save()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(habits), forKey: Self.storeKey) }

    /// Preview only (`--snapshot`).
    func loadSample(_ list: [Habit]) { habits = list }
}
