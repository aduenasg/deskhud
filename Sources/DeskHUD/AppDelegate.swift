import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var metricsPanel: DesktopPanel?
    private var projectsPanel: DesktopPanel?
    private let metrics = MetricsStore()
    private let projects = ProjectsStore()
    private var trainingPanel: DesktopPanel?
    private let strava = StravaStore()
    private var claudePanel: DesktopPanel?
    private let claude = ClaudeLimitsStore()
    private var bag = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        let enabled = Config.widgets

        // System: CPU, memory, disk and network. The id "DeskHUD" keeps the already saved position.
        if enabled.contains(.system) {
            let panel = DesktopPanel(id: "DeskHUD", size: WidgetView.size,
                                     corner: .topRight, content: WidgetView(store: metrics))
            panel.orderFrontRegardless()
            metricsPanel = panel
            metrics.start()
        }

        // My apps: projects in the chosen folder
        if enabled.contains(.projects) {
            let panel = DesktopPanel(id: "DeskHUD.projects",
                                     size: NSSize(width: ProjectsView.width, height: ProjectsView.height(for: 0)),
                                     corner: .topLeft, content: ProjectsView(store: projects))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                return [
                    ClosureMenuItem(L("Change folder…", "Cambiar carpeta…")) { self.projects.chooseFolder() },
                    ClosureMenuItem(L("Open \(ProjectScanner.root.lastPathComponent) in Finder", "Abrir \(ProjectScanner.root.lastPathComponent) en Finder")) { self.projects.openRoot() },
                ]
            }
            panel.orderFrontRegardless()
            projectsPanel = panel
            projects.$projects
                .receive(on: RunLoop.main)
                .sink { [weak self] list in self?.projectsPanel?.setContentHeight(ProjectsView.height(for: list.count)) }
                .store(in: &bag)
            projects.start()
        }

        // Strava training: week, volume, pace and year, as charts
        if enabled.contains(.training) {
            let panel = DesktopPanel(id: "DeskHUD.training", size: TrainingView.size,
                                     corner: .topLeft, content: TrainingView(store: strava))
            panel.extraMenuItems = { [weak self] in
                guard let self else { return [] }
                if self.strava.phase == .needsSetup {
                    return [ClosureMenuItem(L("Connect to Strava…", "Conectar con Strava…")) { self.strava.connect() }]
                }
                return [
                    ClosureMenuItem(L("Refresh training", "Actualizar entrenos")) { Task { await self.strava.refresh() } },
                    ClosureMenuItem(L("Disconnect Strava", "Desconectar Strava")) { self.strava.disconnect() },
                ]
            }
            panel.orderFrontRegardless()
            trainingPanel = panel
            strava.start()
        }

        // Claude: what is left of the plan (5-hour session and week)
        if enabled.contains(.claude) {
            let panel = DesktopPanel(id: "DeskHUD.claude", size: ClaudeView.size,
                                     corner: .topRight, content: ClaudeView(store: claude))
            panel.extraMenuItems = { [weak self] in
                [ClosureMenuItem(L("Refresh Claude", "Actualizar Claude")) { self?.claude.refresh() }]
            }
            panel.orderFrontRegardless()
            claudePanel = panel
            claude.start()
        }

        // No widget chosen: nothing to do
        if metricsPanel == nil && projectsPanel == nil && trainingPanel == nil && claudePanel == nil {
            NSApp.terminate(nil)
        }
    }
}
