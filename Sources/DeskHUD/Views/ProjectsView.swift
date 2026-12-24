import SwiftUI
import AppKit

/// "My apps" widget: the projects in the chosen folder (Config.projectsFolder), sorted by activity.
struct ProjectsView: View {
    @ObservedObject var store: ProjectsStore

    static let width: CGFloat = 340
    static let maxRows = 10
    private static let rowHeight: CGFloat = 42
    private static let rowSpacing: CGFloat = 2

    static func height(for count: Int) -> CGFloat {
        let rows = CGFloat(max(1, min(count, maxRows)))
        let more: CGFloat = count > maxRows ? 22 : 0
        return Theme.padding * 2 + 30 + 12 + rows * rowHeight + (rows - 1) * rowSpacing + more
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            WidgetHeader(title: L("My apps", "Mis apps"), subtitle: subtitle, icon: "square.stack.3d.up.fill", tint: Neon.purple) {
                Button(action: { NSEvent.modifierFlags.contains(.option) ? store.openRoot() : store.chooseFolder() }) {
                    Image(systemName: "folder")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.label)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Theme.panel))
                }
                .buttonStyle(.plain)
                .help(L("Change folder (\(ProjectScanner.root.path)) · ⌥-click: open in Finder",
                        "Cambiar carpeta (\(ProjectScanner.root.path)) · ⌥ clic: abrir en Finder"))
            }

            if store.projects.isEmpty {
                Text(L("No projects in \(ProjectScanner.root.lastPathComponent) yet", "Todavía no hay proyectos en \(ProjectScanner.root.lastPathComponent)"))
                    .font(.system(size: 12)).foregroundStyle(Theme.label)
                    .frame(maxWidth: .infinity, minHeight: Self.rowHeight)
            } else {
                VStack(spacing: Self.rowSpacing) {
                    ForEach(store.projects.prefix(Self.maxRows)) { p in
                        ProjectRow(project: p) { store.open(p) }
                            .frame(height: Self.rowHeight)
                    }
                    if store.projects.count > Self.maxRows {
                        Text(L("and \(store.projects.count - Self.maxRows) more", "y \(store.projects.count - Self.maxRows) más"))
                            .font(Theme.mono(9.5)).foregroundStyle(Theme.faint)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 6).frame(height: 20)
                    }
                }
            }
        }
        .widgetChrome(NSSize(width: Self.width, height: Self.height(for: store.projects.count)))
    }

    private var subtitle: String {
        let n = store.projects.count
        let a = store.activeThisWeek
        let folder = ProjectScanner.root.lastPathComponent
        return folder + " · " + L("\(n) project\(n == 1 ? "" : "s") · \(a) active", "\(n) proyecto\(n == 1 ? "" : "s") · \(a) activo\(a == 1 ? "" : "s")")
    }
}

// MARK: - Fila

struct ProjectRow: View {
    let project: Project
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                NeonBlock(text: project.monogram, color: project.color, size: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(project.displayName)
                        .font(Theme.mono(11.5, .semibold))
                        .foregroundStyle(Theme.text)
                        .lineLimit(1).truncationMode(.tail)
                    meta
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 5) {
                    Text(relative(project.lastActivity))
                        .font(Theme.number(10.5, .medium))
                        .foregroundStyle(isFresh ? Theme.text : Theme.faint)
                    ActivityStrip(days: project.activeDays, color: project.color)
                }
            }
            .padding(.horizontal, 6)
            .frame(maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.white.opacity(hover ? 0.06 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help("\(project.url.path)\n" + L("Click: open in VS Code · ⌥-click: show in Finder", "Clic: abrir en VS Code · ⌥ clic: mostrar en Finder"))
    }

    private var meta: some View {
        HStack(spacing: 6) {
            Text(project.stack)
                .foregroundStyle(Theme.label)
            if let g = project.git {
                dot
                HStack(spacing: 3) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 8.5, weight: .bold))
                    Text(g.branch).lineLimit(1)
                }
                .foregroundStyle(Theme.faint)
                if g.changes > 0 {
                    Text("●\(g.changes)").foregroundStyle(Theme.remainingColor(30))
                        .help(L("\(g.changes) uncommitted changes", "\(g.changes) cambios sin commit"))
                }
                if g.ahead > 0 {
                    Text("↑\(g.ahead)").foregroundStyle(Neon.cyan)
                        .help(L("\(g.ahead) unpushed commits", "\(g.ahead) commits sin subir"))
                }
            }
        }
        .font(Theme.mono(9.5))
        .lineLimit(1)
    }

    private var dot: some View {
        Circle().fill(.white.opacity(0.25)).frame(width: 2.5, height: 2.5)
    }

    private var isFresh: Bool { Date().timeIntervalSince(project.lastActivity) < 24 * 3600 }

    /// Short, unambiguous labels: "now", "12 min", "3 h", "yesterday", "4 days", "2 wk", "3 mo".
    private func relative(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 60 { return L("now", "ahora") }
        if s < 3600 { return "\(Int(s / 60)) min" }
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "\(Int(s / 3600)) h" }
        if cal.isDateInYesterday(d) { return L("yesterday", "ayer") }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: d), to: cal.startOfDay(for: Date())).day ?? 0
        if days < 14 { return L("\(days) days", "\(days) días") }
        if days < 60 { return L("\(days / 7) wk", "\(days / 7) sem") }
        if days < 365 { return L("\(days / 30) mo", "\(days / 30) meses") }
        return L("\(days / 365) yr", "\(days / 365) año\(days >= 730 ? "s" : "")")
    }
}

// MARK: - Graphic pieces

/// Tinted square with initials or an icon.
struct NeonBlock: View {
    var text: String = ""
    var icon: String? = nil
    let color: Color
    var size: CGFloat = 34

    init(text: String, color: Color, size: CGFloat = 34) { self.text = text; self.color = color; self.size = size }
    init(icon: String, color: Color, size: CGFloat = 34) { self.icon = icon; self.color = color; self.size = size }

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(color.opacity(0.10))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(color.opacity(0.6), lineWidth: 1))
            .overlay(
                Group {
                    if let icon { Image(systemName: icon).font(.system(size: size * 0.44, weight: .semibold)) }
                    else { Text(text).font(Theme.mono(size * 0.36, .bold)) }
                }
                .foregroundStyle(color)
            )
            .frame(width: size, height: size)
            .shadow(color: color.opacity(0.30), radius: 4)
    }
}

/// 14 LEDs: days with changes light up.
struct ActivityStrip: View {
    let days: [Bool]
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(days.enumerated()), id: \.offset) { i, on in
                RoundedRectangle(cornerRadius: 1, style: .continuous)
                    .fill(on ? color : color.opacity(0.10))
                    .frame(width: 5, height: 7)
                    .shadow(color: on ? color.opacity(0.8) : .clear, radius: 2.5)
                    .opacity(on && i < days.count - 7 ? 0.6 : 1)
            }
        }
    }
}
