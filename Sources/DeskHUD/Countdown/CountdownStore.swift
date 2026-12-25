import Foundation
import SwiftUI
import AppKit

/// An event the user is counting down to (or up from).
struct CountdownEvent: Codable, Equatable, Identifiable {
    var id = UUID().uuidString
    var title: String
    var date: Date       // the day it happens (start of day)
    var color: String    // key in CountdownStore.palette
}

/// Countdown widget: days left to the dates you add (trips, birthdays, deadlines…).
@MainActor
final class CountdownStore: ObservableObject {
    @Published var events: [CountdownEvent]
    @Published var today = Calendar.current.startOfDay(for: Date())
    private var timer: Timer?
    private static let key = "DeskHUD.countdown.events"

    static let palette: [(key: String, color: NSColor)] = [
        ("pink", NSColor(Neon.pink)), ("cyan", NSColor(Neon.cyan)), ("yellow", NSColor(Neon.yellow)),
        ("green", NSColor(Neon.green)), ("orange", NSColor(Neon.orange)), ("purple", NSColor(Neon.purple)),
    ]
    static func color(_ key: String) -> Color {
        Color(palette.first { $0.key == key }?.color ?? NSColor(Neon.pink))
    }

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.key),
           let list = try? JSONDecoder().decode([CountdownEvent].self, from: d) {
            events = list
        } else {
            events = []
        }
    }

    func start() {
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.today = Calendar.current.startOfDay(for: Date()) }
        }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// Soonest upcoming first; past events last.
    var sorted: [CountdownEvent] {
        events.sorted { a, b in
            let da = days(to: a.date), db = days(to: b.date)
            let fa = da < 0, fb = db < 0
            if fa != fb { return !fa }               // upcoming (incl. today) before past
            return fa ? da > db : da < db            // upcoming ascending, past most-recent first
        }
    }

    func days(to date: Date) -> Int {
        Calendar.current.dateComponents([.day], from: today, to: Calendar.current.startOfDay(for: date)).day ?? 0
    }

    // MARK: - Add / edit / remove

    func add() { edit(nil) }

    func edit(_ event: CountdownEvent?) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = event == nil ? L("New countdown", "Nueva cuenta atrás") : L("Edit countdown", "Editar cuenta atrás")
        let w: CGFloat = 280
        let name = NSTextField(frame: NSRect(x: 0, y: 62, width: w, height: 24))
        name.placeholderString = L("Name (e.g. Trip, Birthday)", "Nombre (p. ej. Viaje, Cumpleaños)")
        name.stringValue = event?.title ?? ""
        let picker = NSDatePicker(frame: NSRect(x: 0, y: 30, width: w, height: 24))
        picker.datePickerStyle = .textFieldAndStepper
        picker.datePickerElements = .yearMonthDay
        picker.dateValue = event?.date ?? Calendar.current.date(byAdding: .day, value: 7, to: Date())!
        picker.locale = Config.locale
        let color = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: w, height: 26), pullsDown: false)
        let used = Set(events.map(\.color))
        let defKey = event?.color ?? Self.palette.first { !used.contains($0.key) }?.key ?? "pink"
        for p in Self.palette {
            color.addItem(withTitle: "●")
            color.lastItem?.representedObject = p.key
            color.lastItem?.attributedTitle = NSAttributedString(string: "●  " + p.key.capitalized, attributes: [.foregroundColor: p.color])
            if p.key == defKey { color.select(color.lastItem) }
        }
        let box = NSView(frame: NSRect(x: 0, y: 0, width: w, height: 90))
        [name, picker, color].forEach(box.addSubview)
        alert.accessoryView = box
        alert.addButton(withTitle: event == nil ? L("Add", "Añadir") : L("Save", "Guardar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        if event != nil { alert.addButton(withTitle: L("Remove", "Quitar")) }
        alert.window.initialFirstResponder = name

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            var title = name.stringValue.trimmingCharacters(in: .whitespaces)
            if title.isEmpty { title = L("Event", "Evento") }
            let key = color.selectedItem?.representedObject as? String ?? defKey
            let day = Calendar.current.startOfDay(for: picker.dateValue)
            if var e = event, let i = events.firstIndex(where: { $0.id == e.id }) {
                e.title = title; e.date = day; e.color = key; events[i] = e
            } else {
                events.append(CountdownEvent(title: title, date: day, color: key))
            }
            save()
        case .alertThirdButtonReturn:
            if let event { remove(event) }
        default: break
        }
    }

    func remove(_ event: CountdownEvent) {
        events.removeAll { $0.id == event.id }
        save()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(events), forKey: Self.key) }

    /// Preview only (`--snapshot`).
    func loadSample(_ list: [CountdownEvent]) { events = list }
}
