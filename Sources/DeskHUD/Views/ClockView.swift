import SwiftUI

/// "Clock" widget: the local time, big, and the time in other cities.
struct ClockView: View {
    @ObservedObject var store: ClockStore

    static let width: CGFloat = 300
    static let base = NSSize(width: width, height: 150)
    private let tint = Theme.cyan

    /// Taller when there are more cities.
    static func height(for zones: Int) -> CGFloat { base.height + CGFloat(zones) * 30 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("Clock", "Reloj"), subtitle: localName, icon: "clock.fill", tint: tint) {
                Button(action: store.addZone) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("Add a city", "Añadir una ciudad"))
            }

            // Local time, big
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(timeString(TimeZone.current, seconds: true))
                    .font(Theme.mono(34, .semibold)).foregroundStyle(Theme.text).monospacedDigit()
                Spacer()
                Text(dateString).font(Theme.mono(10)).foregroundStyle(Theme.label)
            }

            if !store.zones.isEmpty {
                VStack(spacing: 0) {
                    ForEach(store.zones, id: \.self) { z in zoneRow(z) }
                }
            }
            Spacer(minLength: 0)
        }
        .widgetChrome(NSSize(width: Self.width, height: Self.height(for: store.zones.count)))
    }

    private var localName: String {
        ClockStore.cityName(TimeZone.current.identifier) + " · " + L("your time", "tu hora")
    }

    private func zoneRow(_ id: String) -> some View {
        let tz = TimeZone(identifier: id) ?? .current
        return HStack(spacing: 8) {
            Circle().fill(isNight(tz) ? Neon.purple : Neon.yellow).frame(width: 6, height: 6)
                .shadow(color: (isNight(tz) ? Neon.purple : Neon.yellow).opacity(0.6), radius: 3)
            Text(ClockStore.cityName(id)).font(Theme.mono(10.5, .medium)).foregroundStyle(Theme.text).lineLimit(1)
            Text(offsetString(tz)).font(Theme.mono(8.5)).foregroundStyle(Theme.faint)
            Spacer(minLength: 4)
            Text(dayHint(tz)).font(Theme.mono(8.5)).foregroundStyle(Theme.faint)
            Text(timeString(tz, seconds: false)).font(Theme.mono(13, .semibold)).foregroundStyle(Theme.text).monospacedDigit()
        }
        .frame(height: 30)
        .contentShape(Rectangle())
        .help(L("Right-click to remove", "Clic derecho para quitar"))
        .contextMenu { Button(L("Remove", "Quitar")) { store.removeZone(id) } }
    }

    // MARK: - Formatting

    private func timeString(_ tz: TimeZone, seconds: Bool) -> String {
        let f = DateFormatter(); f.timeZone = tz; f.locale = Config.locale
        f.dateFormat = seconds ? "HH:mm:ss" : "HH:mm"
        return f.string(from: store.now)
    }

    private var dateString: String {
        let f = DateFormatter(); f.locale = Config.locale; f.dateFormat = "EEE d MMM"
        return f.string(from: store.now).capitalized(with: Config.locale)
    }

    /// Hours ahead/behind local time, e.g. "+9 h", "−6 h".
    private func offsetString(_ tz: TimeZone) -> String {
        let secs = tz.secondsFromGMT(for: store.now) - TimeZone.current.secondsFromGMT(for: store.now)
        if secs == 0 { return L("same", "igual") }
        let h = Double(secs) / 3600
        let n = h == h.rounded() ? String(format: "%+.0f", h) : String(format: "%+.1f", h)
        return "\(n) h"
    }

    private func isNight(_ tz: TimeZone) -> Bool {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = tz
        let h = cal.component(.hour, from: store.now)
        return h < 7 || h >= 21
    }

    /// Marks when the city is on a different calendar day.
    private func dayHint(_ tz: TimeZone) -> String {
        var local = Calendar(identifier: .gregorian); local.timeZone = .current
        var there = Calendar(identifier: .gregorian); there.timeZone = tz
        let a = local.component(.day, from: store.now), b = there.component(.day, from: store.now)
        if a == b { return "" }
        let ahead = tz.secondsFromGMT(for: store.now) > TimeZone.current.secondsFromGMT(for: store.now)
        return ahead ? L("tomorrow", "mañana") : L("yesterday", "ayer")
    }
}
