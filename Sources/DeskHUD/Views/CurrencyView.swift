import SwiftUI

/// "Currency" widget: live exchange rates from one base currency (Frankfurter, no account).
struct CurrencyView: View {
    @ObservedObject var store: CurrencyStore

    static let width: CGFloat = 300
    private static let base: CGFloat = 108
    private static let rowH: CGFloat = 34
    private let tint = Neon.green

    static func height(for count: Int) -> CGFloat { base + CGFloat(max(count, 1)) * rowH }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("Currency", "Divisas"), subtitle: subtitle, icon: "dollarsign.arrow.circlepath", tint: tint) {
                Button(action: store.addCurrency) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("Add a currency", "Añadir una moneda"))
            }

            // Base: "1 EUR"
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("1").font(Theme.mono(20, .semibold)).foregroundStyle(Theme.text)
                Text(store.base).font(Theme.mono(13, .semibold)).foregroundStyle(tint)
                Text(CurrencyStore.name(store.base)).font(Theme.mono(9)).foregroundStyle(Theme.faint).lineLimit(1)
                Spacer()
                Button(action: store.changeBase) {
                    Text(L("change", "cambiar")).font(Theme.mono(8.5)).foregroundStyle(Theme.label)
                        .padding(.horizontal, 7).frame(height: 20)
                        .background(RoundedRectangle(cornerRadius: 3).fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("Change the base currency", "Cambiar la moneda base"))
            }

            if case .error(let m) = store.phase, store.rates.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Couldn't load rates", "No se pudieron cargar los cambios")).font(Theme.mono(11, .semibold)).foregroundStyle(Theme.text)
                    Text(m).font(Theme.mono(9)).foregroundStyle(Theme.label).lineLimit(2)
                    Button { Task { await store.refresh() } } label: {
                        Text(L("Retry", "Reintentar").uppercased()).font(Theme.mono(9, .semibold)).tracking(1).foregroundStyle(Theme.text)
                            .padding(.horizontal, 10).frame(height: 24)
                            .background(RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.15)))
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 0) {
                    ForEach(store.targets.filter { $0 != store.base }, id: \.self) { row($0) }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetChrome(NSSize(width: Self.width, height: Self.height(for: store.targets.filter { $0 != store.base }.count)))
    }

    private var subtitle: String {
        if case .loading = store.phase, store.rates.isEmpty { return L("Loading…", "Cargando…") }
        var parts = [L("Rates from \(store.base)", "Cambios desde \(store.base)")]
        if let d = store.rateDate { parts.append(d) }
        return parts.joined(separator: " · ")
    }

    private func row(_ code: String) -> some View {
        let rate = store.rates[code]
        return HStack(spacing: 8) {
            Text(CurrencyStore.symbols[code] ?? "•").font(Theme.mono(11, .semibold)).foregroundStyle(tint)
                .frame(width: 20, alignment: .center)
            VStack(alignment: .leading, spacing: 1) {
                Text(code).font(Theme.mono(11, .semibold)).foregroundStyle(Theme.text)
                Text(CurrencyStore.name(code)).font(Theme.mono(8)).foregroundStyle(Theme.faint).lineLimit(1)
            }
            Spacer(minLength: 4)
            Text(rate.map { fmt($0) } ?? "…").font(Theme.mono(14, .semibold)).foregroundStyle(Theme.text).monospacedDigit()
        }
        .frame(height: Self.rowH)
        .contentShape(Rectangle())
        .help(rate.map { "1 \(store.base) = \(fmt($0)) \(code)" } ?? "" + "\n" + L("Right-click to remove", "Clic derecho para quitar"))
        .contextMenu { Button(L("Remove", "Quitar")) { store.removeCurrency(code) } }
    }

    private func fmt(_ v: Double) -> String {
        let decimals = v >= 100 ? 1 : v >= 1 ? 3 : 4
        return String(format: "%.\(decimals)f", v)
    }
}
