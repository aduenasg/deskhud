import SwiftUI

/// "Reminders" widget: what's pending in the Reminders app, overdue and today first.
/// Click the circle to tick one off; + to add one.
struct RemindersView: View {
    @ObservedObject var store: RemindersStore

    static let size = NSSize(width: 300, height: 340)
    private static let maxRows = 7
    private let tint = Neon.yellow

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("Reminders", "Recordatorios"), subtitle: subtitle, icon: "checklist", tint: tint) {
                Button(action: store.add) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("New reminder", "Nuevo recordatorio"))
            }

            switch store.phase {
            case .needsAccess, .denied:
                VStack(alignment: .leading, spacing: 8) {
                    Text(store.phase == .denied ? L("No access to Reminders", "Sin acceso a Recordatorios") : L("See your reminders here", "Ve aquí tus recordatorios"))
                        .font(Theme.mono(12, .semibold)).foregroundStyle(Theme.text)
                    Text(store.phase == .denied
                         ? L("Allow it in System Settings › Privacy › Reminders.", "Permítelo en Ajustes › Privacidad › Recordatorios.")
                         : L("DeskHUD needs access to the Reminders app.", "DeskHUD necesita acceso a la app Recordatorios."))
                        .font(Theme.mono(10)).foregroundStyle(Theme.label).fixedSize(horizontal: false, vertical: true)
                    Button(action: store.requestAccess) {
                        Text((store.phase == .denied ? L("Open Settings", "Abrir Ajustes") : L("Allow access", "Permitir acceso")).uppercased())
                            .font(Theme.mono(9.5, .semibold)).tracking(1).foregroundStyle(Theme.text)
                            .padding(.horizontal, 12).frame(height: 26)
                            .background(RoundedRectangle(cornerRadius: 4).fill(tint.opacity(0.15)))
                            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(tint.opacity(0.5)))
                    }
                    .buttonStyle(.plain)
                    Spacer(minLength: 0)
                }
            case .ready:
                list
            }
        }
        .widgetChrome(Self.size)
    }

    private var subtitle: String {
        guard store.phase == .ready else { return L("Apple Reminders", "Recordatorios de Apple") }
        let cal = Calendar.current
        let overdue = store.items.filter { isOverdue($0) }.count
        let today = store.items.filter { $0.due.map(cal.isDateInToday) ?? false }.count
        if store.items.isEmpty { return L("All done", "Todo hecho") }
        var parts: [String] = []
        if overdue > 0 { parts.append(L("\(overdue) overdue", "\(overdue) vencidos")) }
        if today > 0 { parts.append(L("\(today) today", "\(today) para hoy")) }
        if parts.isEmpty { parts.append(L("\(store.items.count) pending", "\(store.items.count) pendientes")) }
        return parts.joined(separator: " · ")
    }

    private func isOverdue(_ r: ReminderItem) -> Bool {
        guard let d = r.due else { return false }
        return r.dueHasTime ? d < store.now : d < Calendar.current.startOfDay(for: store.now)
    }

    private var list: some View {
        let items = store.items
        let shown = items.prefix(items.count > Self.maxRows ? Self.maxRows - 1 : Self.maxRows)
        return VStack(alignment: .leading, spacing: 4) {
            if items.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 28)).foregroundStyle(Theme.good)
                        .shadow(color: Theme.good.opacity(0.5), radius: 6)
                    Text(L("Nothing pending", "Nada pendiente")).font(Theme.mono(11, .medium)).foregroundStyle(Theme.label)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            ForEach(Array(shown)) { r in row(r) }
            if items.count > shown.count {
                Button(action: store.openApp) {
                    Text(L("+\(items.count - shown.count) more in Reminders", "+\(items.count - shown.count) más en Recordatorios"))
                        .font(Theme.mono(9.5)).foregroundStyle(Theme.label).padding(.leading, 30)
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 0)
        }
    }

    private func row(_ r: ReminderItem) -> some View {
        let done = store.completing.contains(r.id)
        return HStack(spacing: 10) {
            Button { store.complete(r) } label: {
                ZStack {
                    Circle().strokeBorder(r.color, lineWidth: 1.5).frame(width: 16, height: 16)
                    if done { Circle().fill(r.color).frame(width: 10, height: 10) }
                }
                .frame(width: 22, height: 22).contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L("Mark as done", "Marcar como hecho"))

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    if r.priority >= 1 && r.priority <= 4 {
                        Text("!").font(Theme.mono(10.5, .bold)).foregroundStyle(Theme.critical)
                    }
                    Text(r.title.isEmpty ? L("(untitled)", "(sin título)") : r.title)
                        .font(Theme.mono(10.5, .semibold)).foregroundStyle(done ? Theme.faint : Theme.text)
                        .strikethrough(done, color: Theme.faint).lineLimit(1)
                }
                HStack(spacing: 6) {
                    if let d = dueText(r) {
                        Text(d).foregroundStyle(isOverdue(r) ? Theme.critical : Calendar.current.isDateInToday(r.due!) ? tint : Theme.label)
                    }
                    Text(r.listName).foregroundStyle(Theme.faint).lineLimit(1)
                }
                .font(Theme.mono(8.5))
            }
            Spacer(minLength: 0)
        }
        .frame(height: 32)
        .opacity(done ? 0.6 : 1)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { store.openApp() }
        .help(r.title + "\n" + L("Double-click: open Reminders", "Doble clic: abrir Recordatorios"))
    }

    private func dueText(_ r: ReminderItem) -> String? {
        guard let d = r.due else { return nil }
        let cal = Calendar.current
        let time: String = {
            guard r.dueHasTime else { return "" }
            let f = DateFormatter(); f.dateFormat = "HH:mm"; return " " + f.string(from: d)
        }()
        if cal.isDateInToday(d) { return L("Today", "Hoy") + time }
        if cal.isDateInTomorrow(d) { return L("Tomorrow", "Mañana") + time }
        if cal.isDateInYesterday(d) { return L("Yesterday", "Ayer") + time }
        let f = DateFormatter(); f.locale = Config.locale
        f.dateFormat = abs(d.timeIntervalSince(store.now)) < 6 * 86400 ? "EEEE" : L("MMM d", "d MMM")
        return f.string(from: d).capitalized(with: Config.locale) + time
    }
}
