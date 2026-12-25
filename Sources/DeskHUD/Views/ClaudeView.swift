import SwiftUI

/// "Claude" widget: how much of the plan is left in the 5-hour session and the week.
struct ClaudeView: View {
    @ObservedObject var store: ClaudeLimitsStore

    static let size = NSSize(width: 300, height: 196)
    private let tint = Theme.magenta

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(title: "Claude", subtitle: L("Your plan limits", "Límites de tu plan"), icon: "sparkles", tint: tint) {
                if let saved = store.limits?.savedAt {
                    Text(fmtAgo(saved, from: store.now))
                        .font(Theme.mono(9)).foregroundStyle(isStale ? Theme.warning : Theme.faint)
                        .help(isStale ? L("Open Claude Code to refresh", "Abre Claude Code para actualizar") : L("Last reading from Claude Code", "Última lectura de Claude Code"))
                }
                Button(action: store.openClaudeInFolder) {
                    Image(systemName: "terminal")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(tint)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("Open Claude Code in a folder…", "Abrir Claude Code en una carpeta…"))
            }

            if let l = store.limits, l.session != nil || l.week != nil {
                if let s = l.session { row(L("Session (5 h)", "Sesión (5 h)"), s) }
                if let w = l.week { row(L("Week", "Semana"), w) }
            } else {
                Text(L("Open Claude Code: as soon as it replies, you'll see what's left of your plan here.", "Abre Claude Code: en cuanto responda, aquí verás lo que te queda del plan."))
                    .font(Theme.mono(10.5)).foregroundStyle(Theme.label)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        }
        .widgetChrome(Self.size)
    }

    private var isStale: Bool {
        guard let s = store.limits?.savedAt else { return true }
        return store.now.timeIntervalSince(s) > 30 * 60
    }

    private func row(_ title: String, _ limit: PlanLimit) -> some View {
        let left = limit.remaining(at: store.now)
        let color = Theme.remainingColor(left)
        let renewed = (limit.resetsAt.map { $0 <= store.now }) ?? false
        let status: (icon: String, text: String) =
            left < 20 ? ("xmark.octagon.fill", L("almost used up", "casi agotado")) : left < 50 ? ("exclamationmark.triangle.fill", L("running low", "queda poco")) : ("checkmark.circle.fill", L("plenty left", "de sobra"))
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("▸ " + title.uppercased()).font(Theme.mono(9.5, .medium)).tracking(1.2).foregroundStyle(Theme.label)
                Spacer()
                Text("\(Int(left.rounded()))").font(Theme.mono(18, .semibold)).foregroundStyle(Theme.text)
                Text(L("% LEFT", "% LIBRE")).font(Theme.mono(8.5)).tracking(0.8).foregroundStyle(Theme.faint)
            }
            Meter(fraction: left / 100, color: color)
            HStack(spacing: 5) {
                Image(systemName: status.icon).foregroundStyle(color)
                Text(status.text)
                Spacer()
                if renewed { Text(L("reset", "renovado")) }
                else if let r = limit.resetsAt { Text(L("resets", "se renueva") + " \(fmtUntil(r, from: store.now))") }
            }
            .font(Theme.mono(9)).foregroundStyle(Theme.label)
        }
    }
}
