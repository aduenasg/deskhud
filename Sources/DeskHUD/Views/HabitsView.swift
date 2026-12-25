import SwiftUI

/// "Habits" widget: tick off daily habits. Shows the last 10 days and the current streak.
struct HabitsView: View {
    @ObservedObject var store: HabitsStore

    static let width: CGFloat = 300
    private static let base: CGFloat = 108
    private static let rowH: CGFloat = 40
    private let tint = Neon.green
    private static let days = 10

    static func height(for count: Int) -> CGFloat { base + CGFloat(max(count, 1)) * rowH }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("Habits", "Hábitos"), subtitle: subtitle, icon: "checkmark.circle", tint: tint) {
                Button(action: store.add) {
                    Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26).background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("New habit", "Nuevo hábito"))
            }

            if store.habits.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Build a daily habit", "Crea un hábito diario")).font(Theme.mono(12, .semibold)).foregroundStyle(Theme.text)
                    Text(L("Add one and tick it off each day. Click + to start.", "Añade uno y márcalo cada día. Pulsa + para empezar."))
                        .font(Theme.mono(10)).foregroundStyle(Theme.label).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 6) {
                    ForEach(store.habits) { row($0) }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetChrome(NSSize(width: Self.width, height: Self.height(for: store.habits.count)))
    }

    private var subtitle: String {
        guard !store.habits.isEmpty else { return L("Daily tracker", "Seguimiento diario") }
        let done = store.doneTodayCount, total = store.habits.count
        return done == total ? L("All done today 🎉", "¡Todo hecho hoy! 🎉") : L("Today: \(done)/\(total)", "Hoy: \(done)/\(total)")
    }

    private func row(_ h: Habit) -> some View {
        let color = HabitsStore.color(h.color)
        let doneToday = store.isDone(h)
        let streak = store.streak(h)
        return HStack(spacing: 10) {
            Button { store.toggleToday(h) } label: {
                ZStack {
                    Circle().strokeBorder(color, lineWidth: 1.5).frame(width: 20, height: 20)
                    if doneToday {
                        Circle().fill(color).frame(width: 20, height: 20)
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.black.opacity(0.8))
                    }
                }
                .frame(width: 26, height: 26).contentShape(Circle())
                .shadow(color: doneToday ? color.opacity(0.6) : .clear, radius: 3)
            }
            .buttonStyle(.plain)
            .help(doneToday ? L("Undo today", "Deshacer hoy") : L("Mark done today", "Marcar hecho hoy"))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Text(h.name).font(Theme.mono(11, .semibold)).foregroundStyle(Theme.text).lineLimit(1)
                    if streak >= 2 {
                        HStack(spacing: 1) {
                            Image(systemName: "flame.fill").font(.system(size: 7))
                            Text("\(streak)").font(Theme.mono(8.5, .semibold))
                        }
                        .foregroundStyle(Neon.orange)
                    }
                }
                leds(h, color)
            }
            Spacer(minLength: 0)
        }
        .frame(height: Self.rowH)
        .contentShape(Rectangle())
        .help(L("Right-click to edit or remove", "Clic derecho para editar o quitar"))
        .contextMenu {
            Button(L("Edit…", "Editar…")) { store.edit(h) }
            Button(L("Remove", "Quitar")) { store.remove(h) }
        }
    }

    /// One LED per day for the last N days (newest on the right).
    private func leds(_ h: Habit, _ color: Color) -> some View {
        let cal = Calendar.current
        return HStack(spacing: 3) {
            ForEach(0..<Self.days, id: \.self) { i in
                let day = cal.date(byAdding: .day, value: -(Self.days - 1 - i), to: Date())!
                let on = store.isDone(h, on: day)
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(on ? color : Theme.track)
                    .frame(width: 10, height: 6)
                    .shadow(color: on ? color.opacity(0.5) : .clear, radius: 2)
            }
        }
    }
}
