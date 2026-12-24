import Foundation
import AppKit

final class ProjectsStore: ObservableObject {
    @Published var projects: [Project] = []
    @Published var lastScan = Date()
    private var timer: Timer?
    private let queue = DispatchQueue(label: "deskhud.projects", qos: .utility)
    private var scanning = false
    private var rescanPending = false

    func start() {
        refresh()
        let t = Timer(timeInterval: 60, repeats: true) { [weak self] _ in self?.refresh() }
        t.tolerance = 10
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func refresh() {
        guard !scanning else { rescanPending = true; return }
        scanning = true
        queue.async { [weak self] in
            let result = ProjectScanner.scanAll()
            DispatchQueue.main.async {
                guard let self else { return }
                if result != self.projects { self.projects = result }
                self.lastScan = Date()
                self.scanning = false
                if self.rescanPending { self.rescanPending = false; self.refresh() }
            }
        }
    }

    var activeThisWeek: Int {
        projects.filter { $0.activeDays.suffix(7).contains(true) }.count
    }

    // MARK: - Actions
    private static let vscode = URL(fileURLWithPath: "/Applications/Visual Studio Code.app")

    /// Click: opens in VS Code (if installed). ⌥-click: shows it in Finder.
    func open(_ p: Project) {
        if NSEvent.modifierFlags.contains(.option) || !FileManager.default.fileExists(atPath: Self.vscode.path) {
            NSWorkspace.shared.activateFileViewerSelecting([p.url])
        } else {
            NSWorkspace.shared.open([p.url], withApplicationAt: Self.vscode, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    func openRoot() { NSWorkspace.shared.open(ProjectScanner.root) }

    /// Lets you pick any folder (⌘⇧G in the dialog to type a path). Each subfolder is a project.
    func chooseFolder() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.directoryURL = ProjectScanner.root
        panel.message = L("Choose the folder where you keep your projects (each subfolder is a project)",
                          "Elige la carpeta donde guardas tus proyectos (cada subcarpeta es un proyecto)")
        panel.prompt = L("Use this folder", "Usar esta carpeta")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        UserDefaults.standard.set(url.path, forKey: "DeskHUD.projects.folder")
        projects = []
        refresh()
    }
}
