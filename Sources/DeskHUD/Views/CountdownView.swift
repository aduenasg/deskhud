import SwiftUI

/// "Countdown" widget: days left to the dates you add. Click + to add one.
struct CountdownView: View {
    @ObservedObject var store: CountdownStore

    static let width: CGFloat = 300
    private static let emptyHeight: CGFloat = 150
    private static let rowHeight: CGFloat = 52
    private let tint = Neon.pink

    static func height(for count: Int) -> CGFloat {
        count == 0 ? emptyHeight : 92 + CGFloat(min(count, 5)) * rowHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("Countdown", "Cuenta atrás"), subtitle: subtitle, icon: "hourglass", tint: tint) {
                Button(action: store.add) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("New countdown", "Nueva cuenta atrás"))
            }

            if store.events.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Count down to a date", "Cuenta los días hasta una fecha"))
                        .font(Theme.mono(12, .semibold)).foregroundStyle(Theme.text)
                    Text(L("A trip, a birthday, a deadline… click + to add one.", "Un viaje, un cumpleaños, una entrega… pulsa + para añadir."))
                        .font(Theme.mono(10)).foregroundStyle(Theme.label).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(store.sorted.prefix(5)) { row($0) }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetChrome(NSSize(width: Self.width, height: Self.height(for: store.events.count)))
    }

    private var subtitle: String {
        guard let next = store.sorted.first(where: { store.days(to: $0.date) >= 0 }) else {
            return store.events.isEmpty ? L("Nothing yet", "Nada aún") : L("All past", "Todo pasado")
        }
        let d = store.days(to: next.date)
        let left = d == 0 ? L("today", "hoy") : d == 1 ? L("tomorrow", "mañana") : L("in \(d) days", "en \(d) días")
        return L("Next: \(next.title) \(left)", "Próximo: \(next.title) \(left)")
    }

    private func row(_ e: CountdownEvent) -> some View {
        let d = store.days(to: e.date)
        let color = CountdownStore.color(e.color)
        let (big, small): (String, String) =
            d == 0 ? (L("TODAY", "HOY"), "") :
            d > 0 ? ("\(d)", d == 1 ? L("day", "día") : L("days", "días")) :
                    ("\(-d)", -d == 1 ? L("day ago", "día") : L("days ago", "días"))
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 3, height: 38)
                .shadow(color: color.opacity(0.6), radius: 3)
            VStack(alignment: .leading, spacing: 2) {
                Text(e.title).font(Theme.mono(12, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                Text(dateString(e.date) + (d < 0 ? " · " + L("passed", "pasado") : "")).font(Theme.mono(9)).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 4)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(big).font(Theme.mono(d == 0 ? 15 : 22, .semibold)).foregroundStyle(d == 0 ? color : Theme.text).monospacedDigit()
                if !small.isEmpty { Text(small).font(Theme.mono(9)).foregroundStyle(Theme.faint) }
            }
        }
        .frame(height: 44)
        .padding(.horizontal, 10)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Theme.panelBorder))
        .contentShape(Rectangle())
        .onTapGesture { store.edit(e) }
        .help(L("Click to edit", "Clic para editar"))
    }

    private func dateString(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Config.locale; f.dateFormat = L("EEE, MMM d, yyyy", "EEE d MMM yyyy")
        return f.string(from: d).capitalized(with: Config.locale)
    }
}
