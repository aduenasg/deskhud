import Foundation
import AppKit

// Exchange rates from Frankfurter (frankfurter.app): free, no account or key.
// Data is the European Central Bank's reference rates (updated on weekdays).

@MainActor
final class CurrencyStore: ObservableObject {
    enum Phase: Equatable { case loading, ready, error(String) }

    @Published var phase: Phase = .loading
    @Published var base: String
    @Published var targets: [String]
    @Published var rates: [String: Double] = [:]
    @Published var rateDate: String?
    @Published var updatedAt: Date?
    private var timer: Timer?
    private static let baseKey = "DeskHUD.currency.base"
    private static let targetsKey = "DeskHUD.currency.targets"

    /// Currencies Frankfurter supports, with a readable name.
    static let known: [(code: String, name: String)] = [
        ("EUR", L("Euro", "Euro")), ("USD", L("US Dollar", "Dólar EE. UU.")), ("GBP", L("Pound", "Libra")),
        ("JPY", L("Yen", "Yen")), ("CHF", L("Swiss Franc", "Franco suizo")), ("CAD", L("Canadian Dollar", "Dólar canadiense")),
        ("AUD", L("Australian Dollar", "Dólar australiano")), ("CNY", L("Yuan", "Yuan")), ("MXN", L("Mexican Peso", "Peso mexicano")),
        ("BRL", L("Real", "Real")), ("INR", L("Rupee", "Rupia")), ("KRW", L("Won", "Won")),
        ("SEK", L("Swedish Krona", "Corona sueca")), ("NOK", L("Norwegian Krone", "Corona noruega")), ("DKK", L("Danish Krone", "Corona danesa")),
        ("PLN", L("Zloty", "Esloti")), ("TRY", L("Lira", "Lira")), ("ZAR", L("Rand", "Rand")),
        ("HKD", L("Hong Kong Dollar", "Dólar de Hong Kong")), ("SGD", L("Singapore Dollar", "Dólar de Singapur")),
        ("NZD", L("NZ Dollar", "Dólar neozelandés")), ("THB", L("Baht", "Baht")),
    ]

    static func name(_ code: String) -> String { known.first { $0.code == code }?.name ?? code }

    static let symbols = ["EUR": "€", "USD": "$", "GBP": "£", "JPY": "¥", "CNY": "¥", "INR": "₹", "KRW": "₩", "BRL": "R$", "MXN": "$", "CHF": "Fr"]

    init() {
        base = UserDefaults.standard.string(forKey: Self.baseKey) ?? "EUR"
        targets = UserDefaults.standard.stringArray(forKey: Self.targetsKey) ?? ["USD", "GBP", "JPY"]
    }

    func start() {
        Task { await refresh() }
        let t = Timer(timeInterval: 60 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
        t.tolerance = 120
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() async {
        let wanted = targets.filter { $0 != base }
        guard !wanted.isEmpty else { rates = [:]; phase = .ready; return }
        if updatedAt == nil { phase = .loading }
        var c = URLComponents(string: "https://api.frankfurter.app/latest")!
        c.queryItems = [.init(name: "from", value: base), .init(name: "to", value: wanted.joined(separator: ","))]
        do {
            let (data, resp) = try await URLSession.shared.data(from: c.url!)
            guard (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = (try JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let r = json["rates"] as? [String: Any] else { throw URLError(.badServerResponse) }
            var out: [String: Double] = [:]
            for (k, v) in r { if let d = (v as? NSNumber)?.doubleValue { out[k] = d } }
            rates = out
            rateDate = json["date"] as? String
            updatedAt = Date()
            phase = .ready
        } catch {
            phase = .error(error.localizedDescription)
        }
    }

    // MARK: - Settings

    func changeBase() {
        pickCurrency(title: L("Base currency", "Moneda base"), exclude: []) { [weak self] code in
            guard let self else { return }
            self.base = code
            self.targets.removeAll { $0 == code }
            UserDefaults.standard.set(code, forKey: Self.baseKey)
            UserDefaults.standard.set(self.targets, forKey: Self.targetsKey)
            self.updatedAt = nil
            Task { await self.refresh() }
        }
    }

    func addCurrency() {
        pickCurrency(title: L("Add a currency", "Añadir una moneda"), exclude: targets + [base]) { [weak self] code in
            guard let self else { return }
            self.targets.append(code)
            UserDefaults.standard.set(self.targets, forKey: Self.targetsKey)
            self.updatedAt = nil
            Task { await self.refresh() }
        }
    }

    func removeCurrency(_ code: String) {
        targets.removeAll { $0 == code }
        UserDefaults.standard.set(targets, forKey: Self.targetsKey)
        rates[code] = nil
    }

    private func pickCurrency(title: String, exclude: [String], _ done: @escaping (String) -> Void) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        let popup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 260, height: 26), pullsDown: false)
        for c in Self.known where !exclude.contains(c.code) {
            popup.addItem(withTitle: "\(c.code) · \(c.name)"); popup.lastItem?.representedObject = c.code
        }
        if popup.numberOfItems == 0 { popup.addItem(withTitle: L("Nothing left to add", "No queda nada que añadir")); popup.isEnabled = false }
        alert.accessoryView = popup
        alert.addButton(withTitle: L("OK", "Aceptar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn, let code = popup.selectedItem?.representedObject as? String else { return }
        done(code)
    }

    /// Preview only (`--snapshot`).
    func loadSample(base: String, rates: [String: Double], date: String) {
        self.base = base; self.targets = Array(rates.keys).sorted(); self.rates = rates
        self.rateDate = date; self.updatedAt = Date(); self.phase = .ready
    }
}
