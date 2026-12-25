import Foundation
import SwiftUI

/// Where an event comes from: the built-in sources (Apple, TimeTree, Strava) and every
/// calendar the user adds from a link. Each one can be shown or hidden from the widget.
struct CalSource: Hashable, Identifiable {
    enum Kind: Hashable { case apple, timetree, strava, link }

    let id: String
    let kind: Kind
    let name: String
    let color: Color

    var icon: String {
        switch kind {
        case .apple: "applelogo"
        case .timetree: "leaf.fill"
        case .strava: "figure.run"
        case .link: "link"
        }
    }

    static let apple = CalSource(id: "apple", kind: .apple, name: "Apple", color: Neon.blue)
    static let timetree = CalSource(id: "timetree", kind: .timetree, name: "TimeTree", color: Neon.green)
    static let strava = CalSource(id: "strava", kind: .strava, name: "Strava", color: Neon.orange)
    static let builtIn: [CalSource] = [apple, timetree, strava]
}

/// A calendar added by the user from an iCal / webcal link.
struct LinkCalendar: Codable, Equatable, Identifiable {
    var id: String = "link:" + UUID().uuidString
    var name: String
    var url: String
    var color: String   // key in LinkCalendar.palette

    var source: CalSource {
        CalSource(id: id, kind: .link, name: name, color: Self.color(color))
    }

    static func color(_ key: String) -> Color { palette.first { $0.key == key }?.color ?? Neon.purple }

    /// Colors to choose from (the same palette as the other widgets).
    static var palette: [(key: String, name: String, color: Color)] { [
        ("purple", L("Purple", "Morado"), Neon.purple),
        ("pink", L("Pink", "Rosa"), Neon.pink),
        ("yellow", L("Yellow", "Amarillo"), Neon.yellow),
        ("cyan", L("Teal", "Turquesa"), Neon.cyan),
        ("blue", L("Blue", "Azul"), Neon.blue),
        ("green", L("Green", "Verde"), Neon.green),
        ("orange", L("Orange", "Naranja"), Neon.orange),
    ] }

    private static let key = "DeskHUD.calendar.links"

    static func load() -> [LinkCalendar] {
        guard let d = UserDefaults.standard.data(forKey: key) else { return [] }
        return (try? JSONDecoder().decode([LinkCalendar].self, from: d)) ?? []
    }

    static func save(_ list: [LinkCalendar]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: key)
    }
}

/// One event, whatever its source, already placed in time.
struct CalEvent: Identifiable, Equatable {
    let id: String
    let source: CalSource
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    /// The event's own color (Apple calendar, TimeTree label); falls back to the source's.
    let color: Color
    /// Small extra line: calendar name, distance…
    var detail: String?
    /// Opened on click.
    var url: URL?
}

/// Status of a source shown in its chip.
enum SourceStatus: Equatable {
    case ready, needsSetup, denied, loading, error(String)
}

extension Color {
    init(rgb v: Int) {
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
