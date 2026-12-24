import SwiftUI
import AppKit

/// Glass background. In snapshot mode it becomes a tint (ImageRenderer can't draw NSViews).
struct VisualEffect: View {
    var body: some View {
        if Snapshot.isActive { Color(white: 0.12).opacity(0.75) } else { VisualEffectNS() }
    }
}

struct VisualEffectNS: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

func formatBytes(_ b: Double, decimals: Int = 1) -> String {
    let units = ["B", "KB", "MB", "GB", "TB"]
    var v = b, i = 0
    while v >= 1000 && i < units.count - 1 { v /= 1000; i += 1 }
    return String(format: "%.\(i == 0 ? 0 : decimals)f %@", v, units[i])
}

func formatGiB(_ b: Double) -> String { String(format: "%.1f GB", b / 1_073_741_824) }

struct WidgetView: View {
    @ObservedObject var store: MetricsStore

    /// Landscape layout: instruments in one row.
    static let size = NSSize(width: 640, height: 184)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            WidgetHeader(title: L("System", "Sistema"), subtitle: L("CPU, memory, disk and network", "CPU, memoria, disco y red"), icon: "cpu", tint: Neon.cyan) {
                HStack(spacing: 6) {
                    Circle().fill(Theme.good).frame(width: 5, height: 5).shadow(color: Theme.good, radius: 3)
                    Text(L("LIVE", "EN VIVO")).font(Theme.mono(8)).tracking(1).foregroundStyle(Theme.faint)
                    Text(Date.now, style: .time).font(Theme.mono(11, .medium)).foregroundStyle(Theme.cyan)
                        .shadow(color: Theme.cyan.opacity(0.5), radius: 4)
                }
            }

            HStack(alignment: .top, spacing: 12) {
                HStack(alignment: .top, spacing: 4) {
                    HUDDial(title: "CPU", value: store.cpu,
                            caption: "\(ProcessInfo.processInfo.activeProcessorCount) " + L("cores", "núcleos"))
                    HUDDial(title: L("Memory", "Memoria"), value: store.memory.fraction,
                            caption: "\(formatGiB(Double(store.memory.used))) / \(formatGiB(Double(store.memory.total)))",
                            history: store.memHistory)
                    HUDDial(title: L("Disk", "Disco"), value: store.disk.usedFraction,
                            caption: "\(formatBytes(Double(store.disk.free), decimals: 0)) " + L("free", "libres"))
                }
                .frame(width: 240)

                CPUScope(values: store.cpuHistory)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                VStack(alignment: .leading, spacing: 8) {
                    NetWave(down: store.downHistory, up: store.upHistory, downNow: store.netDown, upNow: store.netUp)
                    if let b = store.battery { BatteryCells(info: b) }
                }
                .frame(width: 136)
            }
            .frame(maxHeight: .infinity)
        }
        .widgetChrome(Self.size)
    }
}
