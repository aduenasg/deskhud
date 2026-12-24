import SwiftUI

/// "Training" widget: the week, volume, pace and year from Strava, as charts.
struct TrainingView: View {
    @ObservedObject var store: StravaStore

    static let size = NSSize(width: 640, height: 420)
    private let tint = Neon.orange

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(title: L("Training", "Entrenos"), subtitle: subtitle, icon: "figure.run", tint: tint) {
                if store.updatedAt != nil, store.run.streakWeeks > 0 {
                    Chip(icon: "flame.fill", text: "\(store.run.streakWeeks)\(store.run.streakCapped ? "+" : "") " + L("week streak", "semanas seguidas"), tint: Neon.yellow)
                }
            }

            switch store.phase {
            case .needsSetup: setup
            case .connecting: message(L("Waiting for Strava…", "Esperando a Strava…"), L("Authorize access in your browser.", "Autoriza el acceso en el navegador."))
            case .loading: message(L("Loading training…", "Cargando entrenos…"), "")
            case .error(let msg) where store.updatedAt == nil:
                message(L("Couldn't load", "No se pudo cargar"), msg, retry: { Task { await store.refresh() } })
            default: content
            }
        }
        .widgetChrome(Self.size)
    }

    private var r: RunStats { store.run }

    private var subtitle: String {
        let cal = StravaStore.calendar
        let start = cal.dateInterval(of: .weekOfYear, for: Date())!.start
        let end = cal.date(byAdding: .day, value: 6, to: start)!
        let f = DateFormatter(); f.locale = Config.locale; f.timeZone = StravaStore.timeZone; f.dateFormat = "d MMM"
        var parts = [L("Week of \(f.string(from: start)) – \(f.string(from: end))", "Semana del \(cal.component(.day, from: start)) al \(f.string(from: end))")]
        if case .error = store.phase { parts.append(L("offline", "sin conexión")) }
        else if let u = store.updatedAt {
            let h = DateFormatter(); h.dateFormat = "HH:mm"
            parts.append(L("updated", "actualizado") + " \(h.string(from: u))")
        }
        return parts.joined(separator: " · ")
    }

    // MARK: - Contenido

    private var content: some View {
        let weeks = WeeksChart(weeks: r.weeks)
        let pace = PaceChart(paces: r.paces)
        return VStack(spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Panel(title: L("This week", "Esta semana"), trailing: deltaText) {
                    HStack(spacing: 18) {
                        Stat(value: fmtKm(store.thisWeek.distanceKm), unit: "km", label: L("distance", "distancia"))
                        Stat(value: fmtDuration(store.thisWeek.movingSeconds), label: L("moving time", "en movimiento"))
                        Stat(value: "\(Int(store.thisWeek.elevation.rounded()))", unit: "m", label: L("elevation", "desnivel"))
                    }
                    WeekDaysChart(days: store.days)
                    let present = groupedSegments(store.days.flatMap(\.segments))
                    if present.count >= 2 {
                        ChartLegend(items: present.map { ($0.name, $0.color, nil) })
                    }
                }
                Panel(title: L("Running km per week", "Km de carrera por semana"), trailing: Text(L("avg", "media") + " \(fmtKm(weeks.average)) km")) { weeks }
            }
            .frame(height: 178)
            HStack(spacing: 10) {
                Panel(title: L("Pace · last \(r.paces.count) runs", "Ritmo · últimas \(r.paces.count) carreras"), trailing: Text(pace.trend)) { pace }
                Panel(title: L("Running in", "Carrera en") + " \(String(StravaStore.calendar.component(.year, from: Date())))",
                      trailing: Text("\(fmtKm(r.yearKm)) km").foregroundColor(Theme.text)) { YearChart(points: r.yearCumulative) }
            }
            SportMixBar(mix: r.mix28)
                .padding(.horizontal, 12).frame(height: 32)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Theme.panel))
        }
    }

    private var deltaText: Text? {
        let a = store.thisWeek.distanceKm, b = store.lastWeek.distanceKm
        guard b > 0.1 else { return nil }
        let pct = Int(((a - b) / b * 100).rounded())
        return Text("\(pct >= 0 ? "+" : "−")\(abs(pct)) % " + L("vs. last week", "vs. semana pasada"))
            .foregroundColor(pct >= 0 ? Theme.remainingColor(100) : Theme.label)
    }

    // MARK: - Estados

    private var setup: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Connect your Strava account to see your training here.", "Conecta tu cuenta de Strava para ver aquí tus entrenos."))
                .font(Theme.mono(11.5)).foregroundStyle(Theme.text)
            VStack(alignment: .leading, spacing: 8) {
                step(1, L("Create an app at strava.com/settings/api", "Crea una app en strava.com/settings/api"))
                step(2, L("Set \"Authorization Callback Domain\" to: localhost", "En «Authorization Callback Domain» pon: localhost"))
                step(3, L("Paste the Client ID and Client Secret, then authorize", "Pega aquí el Client ID y el Client Secret y autoriza"))
            }
            Button(action: store.connect) {
                Text(L("▸ CONNECT TO STRAVA", "▸ CONECTAR CON STRAVA"))
                    .font(Theme.mono(11, .bold)).tracking(1.2).foregroundStyle(Theme.text)
                    .padding(.horizontal, 16).frame(height: 30)
                    .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(tint.opacity(0.18)))
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(tint, lineWidth: 1))
                    .shadow(color: tint.opacity(0.45), radius: 6)
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func step(_ n: Int, _ t: String) -> some View {
        HStack(spacing: 10) {
            Text("\(n)").font(Theme.number(10.5)).foregroundStyle(Theme.label)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Theme.panel))
            Text(t).font(Theme.mono(10.5)).foregroundStyle(Theme.label)
        }
    }

    private func message(_ title: String, _ text: String, retry: (() -> Void)? = nil) -> some View {
        VStack(spacing: 8) {
            Spacer()
            Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.text)
            if !text.isEmpty {
                Text(text).font(.system(size: 11)).foregroundStyle(Theme.label).multilineTextAlignment(.center)
            }
            if let retry {
                Button(L("Retry", "Reintentar"), action: retry).buttonStyle(.plain)
                    .font(.system(size: 11.5, weight: .semibold)).foregroundStyle(tint)
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Formato

func fmtKm(_ km: Double) -> String {
    let f = NumberFormatter()
    f.locale = Config.locale
    f.roundingMode = .halfUp
    f.minimumFractionDigits = km < 100 ? 1 : 0
    f.maximumFractionDigits = km < 100 ? 1 : 0
    return f.string(from: NSNumber(value: km)) ?? "\(km)"
}

func fmtDuration(_ s: Int) -> String {
    let h = s / 3600, m = (s % 3600) / 60
    return h > 0 ? "\(h) h \(String(format: "%02d", m))" : "\(m) min"
}
