import Foundation

/// Settings chosen by the installer (`install.sh`), stored in `defaults com.deskhud.widget`.
enum Config {
    enum Widget: String, CaseIterable {
        case system, projects, training, claude, calendar, weather, reminders, focus, clock, countdown, notes, currency, habits

        /// Localized name, for the menu-bar chooser.
        var title: String {
            switch self {
            case .system: L("System", "Sistema")
            case .projects: L("My apps", "Mis apps")
            case .training: L("Training", "Entrenos")
            case .claude: "Claude"
            case .calendar: L("Calendar", "Calendario")
            case .weather: L("Weather", "Tiempo")
            case .reminders: L("Reminders", "Recordatorios")
            case .focus: L("Focus", "Enfoque")
            case .clock: L("Clock", "Reloj")
            case .countdown: L("Countdown", "Cuenta atrás")
            case .notes: L("Notes", "Notas")
            case .currency: L("Currency", "Divisas")
            case .habits: L("Habits", "Hábitos")
            }
        }
    }

    /// Enabled widgets. With nothing saved: all of them.
    static var widgets: Set<Widget> {
        guard let list = UserDefaults.standard.stringArray(forKey: "DeskHUD.widgets") else { return Set(Widget.allCases) }
        return Set(list.compactMap(Widget.init(rawValue:)))
    }

    /// Saves which widgets are enabled (used by the menu-bar chooser).
    static func setWidgets(_ set: Set<Widget>) {
        UserDefaults.standard.set(Widget.allCases.filter(set.contains).map(\.rawValue), forKey: "DeskHUD.widgets")
    }

    /// Projects folder for the "My apps" widget: the one chosen in the installer, or ~/Documents.
    static var projectsFolder: URL {
        if let p = UserDefaults.standard.string(forKey: "DeskHUD.projects.folder"), !p.isEmpty {
            return URL(fileURLWithPath: (p as NSString).expandingTildeInPath, isDirectory: true)
        }
        return URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Documents", isDirectory: true)
    }

    // MARK: - Language

    enum Language: String { case en, es }

    /// Widget language: the one chosen in the installer, or the system's (Spanish if it starts with "es").
    static let language: Language = {
        if let v = UserDefaults.standard.string(forKey: "DeskHUD.language"), let l = Language(rawValue: v) { return l }
        return (Locale.preferredLanguages.first ?? "en").hasPrefix("es") ? .es : .en
    }()

    static var locale: Locale { Locale(identifier: language == .es ? "es_ES" : "en_US") }
}

/// Text in the widget language: `L("English", "Español")`.
func L(_ en: String, _ es: String) -> String { Config.language == .es ? es : en }
