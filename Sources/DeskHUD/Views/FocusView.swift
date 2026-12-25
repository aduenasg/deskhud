import SwiftUI

/// "Focus" widget: a Pomodoro timer with a ring, and what you've done today.
struct FocusView: View {
    @ObservedObject var store: FocusStore

    static let size = NSSize(width: 300, height: 236)

    private var tint: Color { store.phase == .focus ? Theme.magenta : Theme.good }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            WidgetHeader(title: L("Focus", "Enfoque"), subtitle: subtitle, icon: "timer", tint: Theme.magenta)

            HStack(spacing: 18) {
                ring
                VStack(alignment: .leading, spacing: 10) {
                    Text(phaseName.uppercased()).font(Theme.mono(10, .semibold)).tracking(1.4).foregroundStyle(tint)
                    // Blocks of this round (a long break after 4)
                    HStack(spacing: 5) {
                        ForEach(0..<FocusStore.blocksPerRound, id: \.self) { i in
                            let filled = i < store.blockInRound || (store.phase == .longBreak && store.doneToday > 0)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(filled ? Theme.magenta : Theme.track)
                                .frame(width: 14, height: 6)
                                .shadow(color: filled ? Theme.magenta.opacity(0.6) : .clear, radius: 3)
                        }
                    }
                    .help(L("Blocks in this round: a long break after \(FocusStore.blocksPerRound)", "Bloques de esta ronda: descanso largo tras \(FocusStore.blocksPerRound)"))
                    HStack(spacing: 8) {
                        control(store.running ? "pause.fill" : "play.fill", big: true,
                                help: store.running ? L("Pause", "Pausar") : L("Start", "Empezar"), action: store.toggle)
                        control("arrow.counterclockwise", help: L("Restart this block", "Reiniciar este bloque"), action: store.reset)
                        control("forward.end.fill", help: L("Skip to the next one", "Saltar al siguiente"), action: store.skip)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .widgetChrome(Self.size)
    }

    private var subtitle: String {
        if store.doneToday == 0 { return L("\(store.focusMinutes) min blocks", "Bloques de \(store.focusMinutes) min") }
        return L("Today: \(store.doneToday) blocks · \(fmtMinutes(store.minutesToday))",
                 "Hoy: \(store.doneToday) bloques · \(fmtMinutes(store.minutesToday))")
    }

    private func fmtMinutes(_ m: Int) -> String { m >= 60 ? "\(m / 60) h \(String(format: "%02d", m % 60)) min" : "\(m) min" }

    private var phaseName: String {
        switch store.phase {
        case .focus: L("Focus", "Concentración")
        case .shortBreak: L("Short break", "Descanso")
        case .longBreak: L("Long break", "Descanso largo")
        }
    }

    private var ring: some View {
        let s = Int(store.remaining.rounded(.up))
        return ZStack {
            Circle().stroke(Theme.track, lineWidth: 7)
            Circle().trim(from: 0, to: store.progress)
                .stroke(tint, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: tint.opacity(0.6), radius: 5)
                .animation(.linear(duration: 0.5), value: store.progress)
            VStack(spacing: 2) {
                Text(String(format: "%02d:%02d", s / 60, s % 60))
                    .font(Theme.mono(24, .semibold)).foregroundStyle(Theme.text).monospacedDigit()
                Text(store.running ? L("running", "en marcha") : L("paused", "en pausa"))
                    .font(Theme.mono(8.5)).tracking(1).foregroundStyle(Theme.faint)
            }
        }
        .frame(width: 128, height: 128)
        .contentShape(Circle())
        .onTapGesture { store.toggle() }
        .help(L("Click to start or pause", "Clic para empezar o pausar"))
    }

    private func control(_ icon: String, big: Bool = false, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: big ? 13 : 11, weight: .bold))
                .foregroundStyle(big ? Theme.text : Theme.label)
                .frame(width: big ? 38 : 30, height: big ? 38 : 30)
                .background(Circle().fill(big ? tint.opacity(0.18) : Theme.panel))
                .overlay(Circle().strokeBorder(big ? tint.opacity(0.6) : Theme.panelBorder, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
