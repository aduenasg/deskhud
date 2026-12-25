import Foundation
import AppKit

// Weather from Open-Meteo (open-meteo.com): free, no account or API key.
// Only the chosen city's coordinates are sent.

struct WeatherPlace: Codable, Equatable {
    var name: String
    var detail: String       // region, country
    var latitude: Double
    var longitude: Double
}

struct WeatherNow: Equatable {
    var temp: Double
    var feelsLike: Double
    var code: Int
    var isDay: Bool
    var wind: Double         // km/h
    var humidity: Double     // %
}

struct WeatherHour: Equatable, Identifiable {
    var id: Date { time }
    let time: Date
    let temp: Double
    let code: Int
    let rain: Double         // probability, %
    let isDay: Bool
}

struct WeatherDay: Equatable, Identifiable {
    var id: Date { date }
    let date: Date
    let code: Int
    let min: Double
    let max: Double
    let rain: Double         // max probability, %
}

/// WMO weather code → SF Symbol and words.
enum WeatherCode {
    static func symbol(_ code: Int, day: Bool = true) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61, 63, 66: "cloud.rain.fill"
        case 65, 67, 82: "cloud.heavyrain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80, 81: day ? "cloud.sun.rain.fill" : "cloud.moon.rain.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    static func text(_ code: Int) -> String {
        switch code {
        case 0: L("Clear", "Despejado")
        case 1: L("Mostly clear", "Casi despejado")
        case 2: L("Partly cloudy", "Parcialmente nublado")
        case 3: L("Overcast", "Nublado")
        case 45, 48: L("Fog", "Niebla")
        case 51...57: L("Drizzle", "Llovizna")
        case 61, 63, 66: L("Rain", "Lluvia")
        case 65, 67: L("Heavy rain", "Lluvia fuerte")
        case 71...77: L("Snow", "Nieve")
        case 80, 81: L("Showers", "Chubascos")
        case 82: L("Heavy showers", "Chubascos fuertes")
        case 85, 86: L("Snow showers", "Chubascos de nieve")
        case 95...99: L("Thunderstorm", "Tormenta")
        default: "—"
        }
    }
}

@MainActor
final class WeatherStore: ObservableObject {
    enum Phase: Equatable { case needsPlace, loading, ready, error(String) }

    @Published var phase: Phase = .needsPlace
    @Published var place: WeatherPlace?
    @Published var now: WeatherNow?
    @Published var hours: [WeatherHour] = []
    @Published var days: [WeatherDay] = []
    @Published var updatedAt: Date?
    /// The place's time zone (Open-Meteo answers in local time).
    @Published var timeZone: TimeZone = .current
    private var timer: Timer?
    private static let placeKey = "DeskHUD.weather.place"

    func start() {
        if let d = UserDefaults.standard.data(forKey: Self.placeKey) {
            place = try? JSONDecoder().decode(WeatherPlace.self, from: d)
        }
        Task { await refresh() }
        let t = Timer(timeInterval: 20 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() async {
        guard let p = place else { phase = .needsPlace; return }
        if updatedAt == nil { phase = .loading }
        do {
            try await load(p)
            updatedAt = Date()
            phase = .ready
        } catch {
            phase = .error(error.localizedDescription)
        }
    }

    // MARK: - Choosing the city

    func choosePlace() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Weather: which city?", "Tiempo: ¿qué ciudad?")
        alert.informativeText = L("Type a city or town.", "Escribe una ciudad o pueblo.")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.placeholderString = L("e.g. Madrid", "p. ej. Madrid")
        field.stringValue = place?.name ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: L("Search", "Buscar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let q = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        Task {
            do {
                let found = try await search(q)
                guard !found.isEmpty else {
                    let a = NSAlert()
                    a.messageText = L("No place called “\(q)” was found", "No se encontró ningún lugar llamado «\(q)»")
                    a.runModal(); return
                }
                let chosen = found.count == 1 ? found[0] : pick(found)
                guard let chosen else { return }
                place = chosen
                UserDefaults.standard.set(try? JSONEncoder().encode(chosen), forKey: Self.placeKey)
                updatedAt = nil
                await refresh()
            } catch {
                let a = NSAlert()
                a.messageText = L("Couldn't search", "No se pudo buscar")
                a.informativeText = error.localizedDescription
                a.runModal()
            }
        }
    }

    /// Several places with that name: let the user pick one.
    private func pick(_ places: [WeatherPlace]) -> WeatherPlace? {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L("Which one?", "¿Cuál de ellos?")
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 300, height: 26), pullsDown: false)
        for p in places { popup.addItem(withTitle: "\(p.name) · \(p.detail)") }
        alert.accessoryView = popup
        alert.addButton(withTitle: L("Use this one", "Usar este"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        return places[popup.indexOfSelectedItem]
    }

    private func search(_ q: String) async throws -> [WeatherPlace] {
        var c = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")!
        c.queryItems = [.init(name: "name", value: q), .init(name: "count", value: "8"),
                        .init(name: "language", value: Config.language.rawValue), .init(name: "format", value: "json")]
        let (data, _) = try await URLSession.shared.data(from: c.url!)
        let json = (try JSONSerialization.jsonObject(with: data)) as? [String: Any]
        return (json?["results"] as? [[String: Any]] ?? []).compactMap { r in
            guard let name = r["name"] as? String, let lat = r["latitude"] as? Double, let lon = r["longitude"] as? Double else { return nil }
            let detail = [r["admin1"] as? String, r["country"] as? String].compactMap { $0 }.joined(separator: ", ")
            return WeatherPlace(name: name, detail: detail, latitude: lat, longitude: lon)
        }
    }

    // MARK: - Forecast

    private func load(_ p: WeatherPlace) async throws {
        var c = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        c.queryItems = [
            .init(name: "latitude", value: String(p.latitude)), .init(name: "longitude", value: String(p.longitude)),
            .init(name: "current", value: "temperature_2m,apparent_temperature,weather_code,is_day,wind_speed_10m,relative_humidity_2m"),
            .init(name: "hourly", value: "temperature_2m,weather_code,precipitation_probability,is_day"),
            .init(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min,precipitation_probability_max"),
            .init(name: "timezone", value: "auto"), .init(name: "forecast_days", value: "6"),
        ]
        let (data, resp) = try await URLSession.shared.data(from: c.url!)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = (try JSONSerialization.jsonObject(with: data)) as? [String: Any] else { throw URLError(.badServerResponse) }

        let tz = TimeZone(secondsFromGMT: json["utc_offset_seconds"] as? Int ?? 0) ?? .current
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX"); fmt.timeZone = tz
        func dates(_ v: Any?, _ f: String) -> [Date] {
            fmt.dateFormat = f
            return (v as? [String] ?? []).compactMap { fmt.date(from: $0) }
        }
        func nums(_ v: Any?) -> [Double] { (v as? [Any] ?? []).map { ($0 as? NSNumber)?.doubleValue ?? 0 } }

        if let cur = json["current"] as? [String: Any] {
            now = WeatherNow(temp: (cur["temperature_2m"] as? NSNumber)?.doubleValue ?? 0,
                             feelsLike: (cur["apparent_temperature"] as? NSNumber)?.doubleValue ?? 0,
                             code: (cur["weather_code"] as? NSNumber)?.intValue ?? 0,
                             isDay: (cur["is_day"] as? NSNumber)?.intValue != 0,
                             wind: (cur["wind_speed_10m"] as? NSNumber)?.doubleValue ?? 0,
                             humidity: (cur["relative_humidity_2m"] as? NSNumber)?.doubleValue ?? 0)
        }
        if let h = json["hourly"] as? [String: Any] {
            let t = dates(h["time"], "yyyy-MM-dd'T'HH:mm"), temp = nums(h["temperature_2m"]), code = nums(h["weather_code"])
            let rain = nums(h["precipitation_probability"]), day = nums(h["is_day"])
            let n = [t.count, temp.count, code.count, rain.count, day.count].min() ?? 0
            let from = Date().addingTimeInterval(-3600)
            hours = (0..<n).map { WeatherHour(time: t[$0], temp: temp[$0], code: Int(code[$0]), rain: rain[$0], isDay: day[$0] != 0) }
                .filter { $0.time > from }.prefix(8).map { $0 }
        }
        if let d = json["daily"] as? [String: Any] {
            let t = dates(d["time"], "yyyy-MM-dd"), code = nums(d["weather_code"])
            let hi = nums(d["temperature_2m_max"]), lo = nums(d["temperature_2m_min"]), rain = nums(d["precipitation_probability_max"])
            let n = [t.count, code.count, hi.count, lo.count, rain.count].min() ?? 0
            days = (0..<n).map { WeatherDay(date: t[$0], code: Int(code[$0]), min: lo[$0], max: hi[$0], rain: rain[$0]) }
        }
        timeZone = tz
    }
}
