import Foundation
import Security

// TimeTree has no public API or calendar feed. This talks to the same (unofficial) endpoints
// the timetreeapp.com web app uses, so it may stop working if TimeTree changes them.
// The password lives in the Keychain; the session cookie in Application Support (0600).

struct TimeTreeCalendar: Equatable {
    let id: String
    let name: String
    let color: Int?
}

/// A TimeTree event as it comes from the API (recurrences not expanded yet).
struct TimeTreeEvent: Equatable {
    let id: String
    let calendarId: String
    let title: String
    let start: Date
    let end: Date
    let allDay: Bool
    let recurrences: [String]
    let labelId: String?
}

enum TimeTreeError: LocalizedError {
    case wrongPassword, rateLimited, notConnected, http(Int)
    var errorDescription: String? {
        switch self {
        case .wrongPassword: L("Wrong TimeTree email or password", "Email o contraseña de TimeTree incorrectos")
        case .rateLimited: L("TimeTree: too many attempts, try again later", "TimeTree: demasiados intentos, prueba más tarde")
        case .notConnected: L("TimeTree is not connected", "TimeTree no está conectado")
        case .http(let c): L("TimeTree replied", "TimeTree respondió") + " \(c)"
        }
    }
}

final class TimeTreeClient {
    private static let base = "https://timetreeapp.com/api/v1"
    private static let agent = "web/2.1.0/en"
    private static let keychainService = "DeskHUD.timetree"

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.httpShouldSetCookies = false
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    private struct Saved: Codable { var email: String; var sessionId: String? }
    private static var fileURL: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("DeskHUD/timetree.json")
    }
    private var saved: Saved?

    init() {
        if let d = try? Data(contentsOf: Self.fileURL) { saved = try? JSONDecoder().decode(Saved.self, from: d) }
    }

    var isConnected: Bool { saved != nil }
    var email: String? { saved?.email }

    // MARK: - Account

    func connect(email: String, password: String) async throws {
        let sid = try await signIn(email: email, password: password)
        Self.savePassword(password, account: email)
        saved = Saved(email: email, sessionId: sid)
        persist()
    }

    func disconnect() {
        if let e = saved?.email { Self.deletePassword(account: e) }
        saved = nil
        try? FileManager.default.removeItem(at: Self.fileURL)
    }

    private func persist() {
        guard let saved, let d = try? JSONEncoder().encode(saved) else { return }
        let url = Self.fileURL
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: url.path, contents: d, attributes: [.posixPermissions: 0o600])
    }

    private func signIn(email: String, password: String) async throws -> String {
        var req = URLRequest(url: URL(string: "\(Self.base)/auth/email/signin")!)
        req.httpMethod = "PUT"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.agent, forHTTPHeaderField: "X-Timetreea")
        let uuid = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        req.httpBody = try JSONSerialization.data(withJSONObject: ["uid": email, "password": password, "uuid": uuid])
        let (data, resp) = try await session.data(for: req)
        let http = resp as? HTTPURLResponse
        guard http?.statusCode == 200 else {
            let code = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])
                .flatMap { $0["error"] as? [String: Any] }?["code"] as? Int
            if code == -702 { throw TimeTreeError.wrongPassword }
            if code == -495 { throw TimeTreeError.rateLimited }
            throw TimeTreeError.http(http?.statusCode ?? 0)
        }
        let headers = (http?.allHeaderFields as? [String: String]) ?? [:]
        let cookies = HTTPCookie.cookies(withResponseHeaderFields: headers, for: req.url!)
        guard let sid = cookies.first(where: { $0.name == "_session_id" })?.value else { throw TimeTreeError.http(200) }
        return sid
    }

    /// GET with the session; on 401 signs in again once with the saved password.
    private func get(_ path: String, retry: Bool = true) async throws -> [String: Any] {
        guard var s = saved else { throw TimeTreeError.notConnected }
        if s.sessionId == nil {
            guard let pw = Self.password(account: s.email) else { throw TimeTreeError.notConnected }
            s.sessionId = try await signIn(email: s.email, password: pw)
            saved = s; persist()
        }
        var req = URLRequest(url: URL(string: "\(Self.base)/\(path)")!)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(Self.agent, forHTTPHeaderField: "X-Timetreea")
        req.setValue("_session_id=\(s.sessionId!)", forHTTPHeaderField: "Cookie")
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 && retry {
            saved?.sessionId = nil
            return try await get(path, retry: false)
        }
        guard code == 200 else { throw TimeTreeError.http(code) }
        return (try JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    // MARK: - Data

    func calendars() async throws -> [TimeTreeCalendar] {
        let json = try await get("calendars?since=0")
        let list = json["calendars"] as? [[String: Any]] ?? []
        return list.compactMap { c in
            guard let id = Self.string(c["id"]) else { return nil }
            if let d = c["deactivated_at"], !(d is NSNull) { return nil }
            if let d = c["deleted_at"], !(d is NSNull) { return nil }
            return TimeTreeCalendar(id: id, name: c["name"] as? String ?? "TimeTree", color: Self.colorInt(c["color"]))
        }
    }

    /// Label id → color (RGB int).
    func labels(calendarId: String) async throws -> [String: Int] {
        let json = try await get("calendar/\(calendarId)/labels")
        var out: [String: Int] = [:]
        for l in json["calendar_labels"] as? [[String: Any]] ?? [] {
            if let id = Self.string(l["id"]), let c = Self.colorInt(l["color"]) { out[Self.labelKey(id)] = c }
        }
        return out
    }

    func events(calendarId: String) async throws -> [TimeTreeEvent] {
        var all: [String: TimeTreeEvent] = [:]
        var path = "calendar/\(calendarId)/events/sync"
        for _ in 0..<50 {
            let json = try await get(path)
            for e in json["events"] as? [[String: Any]] ?? [] {
                guard let id = Self.string(e["uuid"]) ?? Self.string(e["id"]) else { continue }
                if let d = e["deleted_at"], !(d is NSNull) { all[id] = nil; continue }
                if (e["category"] as? Int) == 2 { continue }   // memo, no date
                guard let s = Self.date(e["start_at"]) else { continue }
                let end = Self.date(e["end_at"]) ?? s
                let label = Self.string(e["label_id"])
                    ?? Self.string(((e["relationships"] as? [String: Any])?["label"] as? [String: Any])
                        .flatMap { $0["data"] as? [String: Any] }?["id"])
                all[id] = TimeTreeEvent(id: id, calendarId: calendarId, title: (e["title"] as? String) ?? "",
                                        start: s, end: max(end, s), allDay: (e["all_day"] as? Bool) ?? false,
                                        recurrences: e["recurrences"] as? [String] ?? [],
                                        labelId: label.map(Self.labelKey))
            }
            guard (json["chunk"] as? Bool) == true, let since = json["since"] else { break }
            path = "calendar/\(calendarId)/events/sync?since=\(since)"
        }
        return Array(all.values)
    }

    // MARK: - Parsing helpers

    private static func string(_ v: Any?) -> String? {
        if let s = v as? String { return s }
        if let n = v as? NSNumber { return n.stringValue }
        return nil
    }

    /// Label ids can come as "calendarId,number": keep the part after the last comma.
    private static func labelKey(_ id: String) -> String { id.split(separator: ",").last.map(String.init) ?? id }

    private static func colorInt(_ v: Any?) -> Int? {
        if let n = v as? NSNumber { return n.intValue }
        if let s = v as? String {
            var h = s; if h.hasPrefix("#") { h.removeFirst() }
            return Int(h, radix: 16)
        }
        return nil
    }

    /// Epoch in milliseconds (or seconds, just in case).
    private static func date(_ v: Any?) -> Date? {
        guard let n = (v as? NSNumber)?.doubleValue else { return nil }
        return Date(timeIntervalSince1970: n > 100_000_000_000 ? n / 1000 : n)
    }

    // MARK: - Keychain

    private static func savePassword(_ pw: String, account: String) {
        deletePassword(account: account)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: keychainService,
                                kSecAttrAccount as String: account,
                                kSecValueData as String: Data(pw.utf8)]
        SecItemAdd(q as CFDictionary, nil)
    }

    private static func password(account: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: keychainService,
                                kSecAttrAccount as String: account,
                                kSecReturnData as String: true]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func deletePassword(account: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: keychainService,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - Recurrences (RRULE / EXDATE, the common cases)

enum Recurrence {
    /// Start dates of every occurrence of an event that fall in `range`.
    /// Supports FREQ=DAILY/WEEKLY/MONTHLY/YEARLY with INTERVAL, COUNT, UNTIL and BYDAY (weekly),
    /// plus EXDATE. Anything unknown → just the first occurrence.
    static func occurrences(start: Date, duration: TimeInterval, rules: [String], in range: DateInterval, cal: Calendar) -> [Date] {
        guard let rrule = rules.first(where: { $0.uppercased().hasPrefix("RRULE:") }) else {
            return DateInterval(start: start, duration: max(duration, 1)).intersects(range) ? [start] : []
        }
        var parts: [String: String] = [:]
        for p in rrule.dropFirst(6).split(separator: ";") {
            let kv = p.split(separator: "=", maxSplits: 1)
            if kv.count == 2 { parts[kv[0].uppercased()] = String(kv[1]) }
        }
        let exdays: Set<DateComponents> = Set(rules.filter { $0.uppercased().hasPrefix("EXDATE") }.flatMap { line -> [DateComponents] in
            let values = line.split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
            return values.split(separator: ",").compactMap { parseICSDate(String($0), cal: cal) }
                .map { cal.dateComponents([.year, .month, .day], from: $0) }
        })
        let interval = max(Int(parts["INTERVAL"] ?? "1") ?? 1, 1)
        let count = parts["COUNT"].flatMap(Int.init)
        let until = parts["UNTIL"].flatMap { parseICSDate($0, cal: cal) }
        let unit: Calendar.Component
        switch parts["FREQ"]?.uppercased() {
        case "DAILY": unit = .day
        case "WEEKLY": unit = .weekOfYear
        case "MONTHLY": unit = .month
        case "YEARLY": unit = .year
        default: return DateInterval(start: start, duration: max(duration, 1)).intersects(range) ? [start] : []
        }
        // Weekly BYDAY: several weekdays per week
        let weekdayMap = ["SU": 1, "MO": 2, "TU": 3, "WE": 4, "TH": 5, "FR": 6, "SA": 7]
        let byday: [Int] = unit == .weekOfYear
            ? (parts["BYDAY"] ?? "").split(separator: ",").compactMap { weekdayMap[String($0.suffix(2)).uppercased()] }
            : []

        var out: [Date] = []
        var n = 0
        let time = cal.dateComponents([.hour, .minute, .second], from: start)
        for step in 0..<2000 {
            guard let base = cal.date(byAdding: unit, value: step * interval, to: start) else { break }
            var candidates = [base]
            if !byday.isEmpty {
                let weekStart = cal.dateInterval(of: .weekOfYear, for: base)!.start
                candidates = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: weekStart) }
                    .filter { byday.contains(cal.component(.weekday, from: $0)) }
                    .compactMap { cal.date(bySettingHour: time.hour ?? 0, minute: time.minute ?? 0, second: time.second ?? 0, of: $0) }
                    .filter { $0 >= start }
            }
            for d in candidates {
                if let until, d > until { return out }
                if let count, n >= count { return out }
                n += 1
                if d > range.end { return out }
                if exdays.contains(cal.dateComponents([.year, .month, .day], from: d)) { continue }
                if d.addingTimeInterval(max(duration, 1)) > range.start { out.append(d) }
            }
        }
        return out
    }

    /// "20240101", "20240101T090000" or "20240101T090000Z".
    static func parseICSDate(_ s: String, cal: Calendar) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        let v = s.trimmingCharacters(in: .whitespaces)
        if v.hasSuffix("Z") { f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'" }
        else if v.contains("T") { f.timeZone = cal.timeZone; f.dateFormat = "yyyyMMdd'T'HHmmss" }
        else { f.timeZone = cal.timeZone; f.dateFormat = "yyyyMMdd" }
        return f.date(from: v)
    }
}
