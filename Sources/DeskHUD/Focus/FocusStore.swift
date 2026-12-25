import Foundation
import AppKit
import UserNotifications

/// Pomodoro timer: focus blocks with short breaks, and a long break every 4 blocks.
/// Counts today's finished blocks and focus minutes.
@MainActor
final class FocusStore: ObservableObject {
    enum Phase: String { case focus, shortBreak, longBreak }

    @Published private(set) var phase: Phase = .focus
    @Published private(set) var running = false
    @Published private(set) var remaining: TimeInterval
    /// Blocks finished today, and focus minutes today.
    @Published private(set) var doneToday = 0
    @Published private(set) var minutesToday = 0
    @Published private(set) var focusMinutes: Int

    static let blocksPerRound = 4
    private var endsAt: Date?
    private var timer: Timer?
    private let d = UserDefaults.standard

    init() {
        let m = UserDefaults.standard.integer(forKey: "DeskHUD.focus.minutes")
        focusMinutes = m > 0 ? m : 25
        remaining = TimeInterval((m > 0 ? m : 25) * 60)
        loadToday()
    }

    var breakMinutes: Int { focusMinutes >= 45 ? 10 : 5 }
    var longBreakMinutes: Int { focusMinutes >= 45 ? 20 : 15 }

    var total: TimeInterval {
        TimeInterval(60 * (phase == .focus ? focusMinutes : phase == .shortBreak ? breakMinutes : longBreakMinutes))
    }
    var progress: Double { 1 - remaining / max(total, 1) }
    /// Position in the current round of 4 (0…3).
    var blockInRound: Int { doneToday % Self.blocksPerRound }

    // MARK: - Controls

    func toggle() { running ? pause() : start() }

    func start() {
        guard !running else { return }
        requestNotifications()
        endsAt = Date().addingTimeInterval(remaining)
        running = true
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        t.tolerance = 0.1
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func pause() {
        guard running else { return }
        tick()
        running = false
        timer?.invalidate(); timer = nil
        endsAt = nil
    }

    /// Back to the start of the current phase.
    func reset() {
        pause()
        remaining = total
    }

    /// Jump to the next phase (the current block doesn't count).
    func skip() {
        pause()
        advance(counted: false)
    }

    func setFocusMinutes(_ m: Int) {
        focusMinutes = m
        d.set(m, forKey: "DeskHUD.focus.minutes")
        if !running && phase == .focus { remaining = total }
    }

    private func tick() {
        guard running, let end = endsAt else { return }
        remaining = max(0, end.timeIntervalSinceNow)
        if remaining <= 0 { finish() }
    }

    private func finish() {
        running = false
        timer?.invalidate(); timer = nil
        endsAt = nil
        let wasFocus = phase == .focus
        advance(counted: true)
        NSSound(named: "Glass")?.play()
        notify(wasFocus
               ? (L("Focus block done", "Bloque de enfoque terminado"), L("Time for a \(phase == .longBreak ? longBreakMinutes : breakMinutes)-minute break.", "Toca un descanso de \(phase == .longBreak ? longBreakMinutes : breakMinutes) minutos."))
               : (L("Break over", "Fin del descanso"), L("Ready for another \(focusMinutes) minutes?", "¿Listo para otros \(focusMinutes) minutos?")))
    }

    private func advance(counted: Bool) {
        if phase == .focus {
            if counted {
                loadToday()
                doneToday += 1
                minutesToday += focusMinutes
                saveToday()
            }
            phase = counted && doneToday % Self.blocksPerRound == 0 ? .longBreak : .shortBreak
        } else {
            phase = .focus
        }
        remaining = total
    }

    // MARK: - Today's count (resets at midnight)

    private var todayKey: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    private func loadToday() {
        if d.string(forKey: "DeskHUD.focus.day") == todayKey {
            doneToday = d.integer(forKey: "DeskHUD.focus.done")
            minutesToday = d.integer(forKey: "DeskHUD.focus.minutesToday")
        } else {
            doneToday = 0; minutesToday = 0
        }
    }

    private func saveToday() {
        d.set(todayKey, forKey: "DeskHUD.focus.day")
        d.set(doneToday, forKey: "DeskHUD.focus.done")
        d.set(minutesToday, forKey: "DeskHUD.focus.minutesToday")
    }

    // MARK: - Notifications

    private var notificationsAsked = false

    private func requestNotifications() {
        guard !notificationsAsked, Bundle.main.bundleIdentifier != nil else { return }
        notificationsAsked = true
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    private func notify(_ msg: (String, String)) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let c = UNMutableNotificationContent()
        c.title = msg.0; c.body = msg.1
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }

    /// Preview only (`--snapshot`).
    func loadSample(remaining r: TimeInterval, done: Int, minutes: Int) {
        remaining = r; doneToday = done; minutesToday = minutes; running = true
    }
}
