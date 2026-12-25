import Foundation
import AppKit

/// World clock: the local time plus a list of other time zones the user picks.
@MainActor
final class ClockStore: ObservableObject {
    @Published var now = Date()
    /// Time-zone identifiers shown under the local time.
    @Published var zones: [String]
    private var timer: Timer?
    private static let key = "DeskHUD.clock.zones"

    /// A curated list of major cities for the picker (display name, identifier).
    static let cities: [(name: String, id: String)] = [
        ("Los Ángeles", "America/Los_Angeles"), ("Nueva York", "America/New_York"),
        ("Ciudad de México", "America/Mexico_City"), ("Bogotá", "America/Bogota"),
        ("Buenos Aires", "America/Argentina/Buenos_Aires"), ("São Paulo", "America/Sao_Paulo"),
        ("Londres", "Europe/London"), ("Madrid", "Europe/Madrid"), ("París", "Europe/Paris"),
        ("Berlín", "Europe/Berlin"), ("Roma", "Europe/Rome"), ("Lisboa", "Europe/Lisbon"),
        ("Atenas", "Europe/Athens"), ("Moscú", "Europe/Moscow"), ("Estambul", "Europe/Istanbul"),
        ("Dubái", "Asia/Dubai"), ("Bombay", "Asia/Kolkata"), ("Bangkok", "Asia/Bangkok"),
        ("Hong Kong", "Asia/Hong_Kong"), ("Shanghái", "Asia/Shanghai"), ("Tokio", "Asia/Tokyo"),
        ("Seúl", "Asia/Seoul"), ("Singapur", "Asia/Singapore"), ("Sídney", "Australia/Sydney"),
        ("Auckland", "Pacific/Auckland"), ("Honolulu", "Pacific/Honolulu"),
    ]

    init() {
        if let saved = UserDefaults.standard.stringArray(forKey: Self.key) {
            zones = saved
        } else {
            // A sensible default when nothing is saved
            zones = ["America/New_York", "Europe/London", "Asia/Tokyo"]
        }
    }

    func start() {
        now = Date()
        // Tick on the second so the clock stays in step
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.now = Date() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    static func cityName(_ id: String) -> String {
        if let c = cities.first(where: { $0.id == id })?.name { return c }
        return id.split(separator: "/").last.map { $0.replacingOccurrences(of: "_", with: " ") } ?? id
    }

    // MARK: - Add / remove

    func addZone() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Add a city", "Añadir una ciudad")
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        for c in Self.cities where !zones.contains(c.id) { popup.addItem(withTitle: c.name); popup.lastItem?.representedObject = c.id }
        if popup.numberOfItems == 0 { popup.addItem(withTitle: L("All cities added already", "Ya están todas")); popup.isEnabled = false }
        alert.accessoryView = popup
        alert.addButton(withTitle: L("Add", "Añadir"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn, let id = popup.selectedItem?.representedObject as? String else { return }
        zones.append(id)
        UserDefaults.standard.set(zones, forKey: Self.key)
    }

    func removeZone(_ id: String) {
        zones.removeAll { $0 == id }
        UserDefaults.standard.set(zones, forKey: Self.key)
    }

    /// Preview only (`--snapshot`).
    func loadSample(_ ids: [String]) { zones = ids }
}
