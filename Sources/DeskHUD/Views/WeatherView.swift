import SwiftUI

/// "Weather" widget: now, the next hours and the next days for the chosen city.
struct WeatherView: View {
    @ObservedObject var store: WeatherStore

    static let size = NSSize(width: 340, height: 376)
    private let tint = Theme.cyan
    private static let rainColor = Color(red: 0.35, green: 0.65, blue: 1.0)

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(title: L("Weather", "Tiempo"), subtitle: subtitle, icon: "cloud.sun.fill", tint: tint) {
                Button(action: store.choosePlace) {
                    Image(systemName: "location.magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("Change city", "Cambiar ciudad"))
            }

            switch store.phase {
            case .needsPlace:
                message(L("Choose your city", "Elige tu ciudad"), L("Click the pin to search for it.", "Pulsa el alfiler para buscarla."),
                        action: (L("Choose city", "Elegir ciudad"), store.choosePlace))
            case .loading:
                message(L("Loading weather…", "Cargando el tiempo…"), "")
            case .error(let m) where store.now == nil:
                message(L("Couldn't load", "No se pudo cargar"), m, action: (L("Retry", "Reintentar"), { Task { await store.refresh() } }))
            default:
                content
            }
        }
        .widgetChrome(Self.size)
    }

    private var subtitle: String {
        guard let p = store.place else { return L("No city yet", "Sin ciudad") }
        var parts = [p.name]
        if case .error = store.phase { parts.append(L("offline", "sin conexión")) }
        else if let u = store.updatedAt {
            let f = DateFormatter(); f.dateFormat = "HH:mm"
            parts.append(f.string(from: u))
        }
        return parts.joined(separator: " · ")
    }

    private func message(_ title: String, _ text: String, action: (String, () -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(Theme.mono(12, .semibold)).foregroundStyle(Theme.text)
            if !text.isEmpty { Text(text).font(Theme.mono(10)).foregroundStyle(Theme.label).fixedSize(horizontal: false, vertical: true) }
            if let action {
                Button(action: action.1) {
                    Text(action.0.uppercased()).font(Theme.mono(9.5, .semibold)).tracking(1).foregroundStyle(Theme.text)
                        .padding(.horizontal, 12).frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.15)))
                        .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(tint.opacity(0.5)))
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    // MARK: - Content

    private var content: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let n = store.now { current(n) }
            hourly
            daily
        }
    }

    private func current(_ n: WeatherNow) -> some View {
        let today = store.days.first
        return HStack(alignment: .center, spacing: 12) {
            Image(systemName: WeatherCode.symbol(n.code, day: n.isDay))
                .symbolRenderingMode(.multicolor)
                .font(.system(size: 34))
                .frame(width: 46)
                .shadow(color: Theme.cyan.opacity(0.3), radius: 6)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 2) {
                    Text("\(Int(n.temp.rounded()))").font(Theme.mono(34, .semibold)).foregroundStyle(Theme.text)
                    Text("°C").font(Theme.mono(11)).foregroundStyle(Theme.faint)
                }
                Text(WeatherCode.text(n.code)).font(Theme.mono(10, .medium)).foregroundStyle(Theme.label).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) {
                if let t = today {
                    detail("arrow.up", "\(Int(t.max.rounded()))°  ", "arrow.down", "\(Int(t.min.rounded()))°")
                }
                Text(L("feels", "sensación") + " \(Int(n.feelsLike.rounded()))°").font(Theme.mono(9)).foregroundStyle(Theme.label)
                HStack(spacing: 8) {
                    Label("\(Int(n.wind.rounded())) km/h", systemImage: "wind")
                    Label("\(Int(n.humidity.rounded()))%", systemImage: "humidity.fill")
                }
                .labelStyle(TightLabel())
                .font(Theme.mono(9)).foregroundStyle(Theme.label)
            }
        }
        .frame(height: 62)
    }

    private func detail(_ i1: String, _ t1: String, _ i2: String, _ t2: String) -> some View {
        HStack(spacing: 2) {
            Image(systemName: i1).font(.system(size: 8, weight: .bold)).foregroundStyle(Neon.orange)
            Text(t1).foregroundStyle(Theme.text)
            Image(systemName: i2).font(.system(size: 8, weight: .bold)).foregroundStyle(Self.rainColor)
            Text(t2).foregroundStyle(Theme.text)
        }
        .font(Theme.mono(10, .semibold))
    }

    /// Next hours: time, icon, temperature and chance of rain.
    private var hourly: some View {
        let f = DateFormatter(); f.dateFormat = "HH"; f.timeZone = store.timeZone
        return Panel(title: L("Next hours", "Próximas horas")) {
            HStack(spacing: 0) {
                ForEach(Array(store.hours.enumerated()), id: \.element.id) { i, h in
                    VStack(spacing: 4) {
                        Text(i == 0 ? L("now", "ya") : f.string(from: h.time) + "h").font(Theme.mono(8.5)).foregroundStyle(i == 0 ? Theme.text : Theme.faint)
                        Image(systemName: WeatherCode.symbol(h.code, day: h.isDay)).symbolRenderingMode(.multicolor)
                            .font(.system(size: 13)).frame(height: 15)
                        Text("\(Int(h.temp.rounded()))°").font(Theme.mono(10, .semibold)).foregroundStyle(Theme.text)
                        Text(h.rain >= 10 ? "\(Int(h.rain))%" : " ").font(Theme.mono(8)).foregroundStyle(Self.rainColor)
                    }
                    .frame(maxWidth: .infinity)
                    .help("\(f.string(from: h.time)):00 · \(WeatherCode.text(h.code)) · \(Int(h.temp.rounded()))° · " + L("rain", "lluvia") + " \(Int(h.rain))%")
                }
            }
        }
    }

    /// Next days, with the temperature range against the whole week's.
    private var daily: some View {
        let days = Array(store.days.prefix(5))
        let lo = days.map(\.min).min() ?? 0, hi = days.map(\.max).max() ?? 1
        let span = max(hi - lo, 1)
        let f = DateFormatter(); f.locale = Config.locale; f.dateFormat = "EEE"; f.timeZone = store.timeZone
        var cal = Calendar(identifier: .gregorian); cal.timeZone = store.timeZone
        return VStack(spacing: 5) {
            ForEach(days) { d in
                HStack(spacing: 8) {
                    Text(cal.isDateInToday(d.date) ? L("Today", "Hoy") : f.string(from: d.date).capitalized(with: Config.locale))
                        .font(Theme.mono(9.5, .medium)).foregroundStyle(Theme.label).frame(width: 34, alignment: .leading)
                    Image(systemName: WeatherCode.symbol(d.code)).symbolRenderingMode(.multicolor).font(.system(size: 12)).frame(width: 20)
                    Text(d.rain >= 10 ? "\(Int(d.rain))%" : "").font(Theme.mono(8.5)).foregroundStyle(Self.rainColor).frame(width: 30, alignment: .trailing)
                    Text("\(Int(d.min.rounded()))°").font(Theme.mono(9.5)).foregroundStyle(Theme.label).frame(width: 26, alignment: .trailing)
                    GeometryReader { g in
                        let x0 = (d.min - lo) / span * g.size.width, x1 = (d.max - lo) / span * g.size.width
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.track)
                            Capsule().fill(LinearGradient(colors: [Self.rainColor, Neon.yellow, Neon.orange], startPoint: .leading, endPoint: .trailing))
                                .frame(width: max(x1 - x0, 4)).offset(x: x0)
                        }
                    }
                    .frame(height: 4)
                    Text("\(Int(d.max.rounded()))°").font(Theme.mono(9.5, .semibold)).foregroundStyle(Theme.text).frame(width: 26, alignment: .trailing)
                }
                .frame(height: 16)
                .help(WeatherCode.text(d.code))
            }
        }
    }
}

/// Icon and text close together.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon.font(.system(size: 8)); configuration.title }
    }
}
