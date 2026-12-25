import Foundation

/// An event read from an iCalendar (.ics) feed, recurrences not expanded yet.
struct IcsEvent: Equatable {
    let uid: String
    let title: String
    let start: Date
    /// For all-day events: the last day (inclusive), at local midnight.
    let end: Date
    let allDay: Bool
    let location: String?
    /// RRULE / EXDATE lines, as Recurrence.occurrences expects them.
    let rules: [String]
}

/// Downloads and reads an iCal / webcal link (VEVENTs only).
enum IcsFeed {
    static func fetch(_ link: String) async throws -> [IcsEvent] {
        guard let url = httpURL(link) else { throw URLError(.badURL) }
        var req = URLRequest(url: url)
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw URLError(.badServerResponse) }
        guard let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              text.contains("BEGIN:VCALENDAR") else { throw URLError(.cannotParseResponse) }
        return parse(text, cal: CalendarStore.calendar)
    }

    /// webcal:// → https://; nil if it isn't a web link.
    static func httpURL(_ link: String) -> URL? {
        var s = link.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.lowercased().hasPrefix("webcal://") { s = "https://" + s.dropFirst("webcal://".count) }
        guard let url = URL(string: s), let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              url.host != nil else { return nil }
        return url
    }

    static func parse(_ text: String, cal: Calendar) -> [IcsEvent] {
        // Unfold lines (a line starting with a space or tab continues the previous one)
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false) {
            if let f = raw.first, f == " " || f == "\t", !lines.isEmpty { lines[lines.count - 1] += raw.dropFirst() }
            else { lines.append(String(raw)) }
        }

        struct Raw { var props: [(name: String, params: [String: String], value: String)] = [] }
        var raws: [Raw] = []
        var current: Raw?
        var depth = 0   // nested blocks inside a VEVENT (VALARM)
        for line in lines {
            if line == "BEGIN:VEVENT" { current = Raw(); depth = 0; continue }
            if line == "END:VEVENT" { if let c = current { raws.append(c) }; current = nil; continue }
            guard current != nil else { continue }
            if line.hasPrefix("BEGIN:") { depth += 1; continue }
            if line.hasPrefix("END:") { depth -= 1; continue }
            guard depth == 0, let colon = line.firstIndex(of: ":") else { continue }
            let head = line[..<colon], value = String(line[line.index(after: colon)...])
            var parts = head.split(separator: ";").map(String.init)
            guard !parts.isEmpty else { continue }
            let name = parts.removeFirst().uppercased()
            var params: [String: String] = [:]
            for p in parts {
                let kv = p.split(separator: "=", maxSplits: 1)
                if kv.count == 2 { params[kv[0].uppercased()] = kv[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
            }
            current!.props.append((name, params, value))
        }

        // Moved/edited occurrences (RECURRENCE-ID) are separate events: hide the original date
        var overridden: [String: [String]] = [:]
        var events: [IcsEvent] = []
        for r in raws {
            func prop(_ n: String) -> (params: [String: String], value: String)? {
                r.props.first { $0.name == n }.map { ($0.params, $0.value) }
            }
            guard let ds = prop("DTSTART"), let start = date(ds.value, ds.params, cal: cal) else { continue }
            if let st = prop("STATUS")?.value, st.uppercased() == "CANCELLED" { continue }
            let allDay = ds.params["VALUE"]?.uppercased() == "DATE" || (ds.value.count == 8 && !ds.value.contains("T"))
            var end: Date
            if let de = prop("DTEND"), let e = date(de.value, de.params, cal: cal) {
                end = e
            } else if let du = prop("DURATION")?.value {
                end = start.addingTimeInterval(duration(du))
            } else {
                end = allDay ? cal.date(byAdding: .day, value: 1, to: start)! : start
            }
            // iCal's all-day end is exclusive: keep the last day
            if allDay { end = max(start, cal.date(byAdding: .day, value: -1, to: end)!) }
            let uid = prop("UID")?.value ?? UUID().uuidString
            if let rid = prop("RECURRENCE-ID") {
                overridden[uid, default: []].append("EXDATE:" + rid.value)
            }
            let rules = r.props.filter { $0.name == "RRULE" || $0.name == "EXDATE" }.map { "\($0.name):\($0.value)" }
            events.append(IcsEvent(uid: uid + (prop("RECURRENCE-ID").map { "@" + $0.value } ?? ""),
                                   title: unescape(prop("SUMMARY")?.value ?? ""), start: start, end: max(end, start),
                                   allDay: allDay, location: prop("LOCATION").map { unescape($0.value) }.flatMap { $0.isEmpty ? nil : $0 },
                                   rules: rules))
        }
        return events.map { e in
            guard let extra = overridden[e.uid], e.rules.contains(where: { $0.hasPrefix("RRULE") }) else { return e }
            return IcsEvent(uid: e.uid, title: e.title, start: e.start, end: e.end, allDay: e.allDay, location: e.location, rules: e.rules + extra)
        }
    }

    /// DTSTART/DTEND value with its TZID or VALUE=DATE.
    private static func date(_ v: String, _ params: [String: String], cal: Calendar) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        let s = v.trimmingCharacters(in: .whitespaces)
        if s.hasSuffix("Z") {
            f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        } else if s.contains("T") {
            f.timeZone = params["TZID"].flatMap(TimeZone.init(identifier:)) ?? cal.timeZone
            f.dateFormat = "yyyyMMdd'T'HHmmss"
        } else {
            f.timeZone = cal.timeZone; f.dateFormat = "yyyyMMdd"
        }
        return f.date(from: s)
    }

    /// "PT1H30M", "P1D"…
    private static func duration(_ s: String) -> TimeInterval {
        var total: TimeInterval = 0, num = "", inTime = false
        for ch in s.uppercased() {
            switch ch {
            case "P", "+", "-": continue
            case "T": inTime = true
            case "0"..."9": num.append(ch)
            default:
                let n = Double(num) ?? 0; num = ""
                switch ch {
                case "W": total += n * 7 * 86400
                case "D": total += n * 86400
                case "H": total += n * 3600
                case "M": total += inTime ? n * 60 : n * 30 * 86400
                case "S": total += n
                default: break
                }
            }
        }
        return total
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\N", with: " ")
            .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
            .replacingOccurrences(of: "\\\\", with: "\\")
    }
}
