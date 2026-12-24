import AppKit
import SwiftUI

/// `DeskHUD --test-resize [folder]`: simulates drags on all four corners of a test panel and,
/// if a folder is given, saves the Claude widget at several scales to check the content fits.
@MainActor
enum ResizeSelfTest {
    static func run(output: String?) {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let id = "DeskHUD.selftest"
        defer { ["origin", "scale", "locked", "opacity"].forEach { UserDefaults.standard.removeObject(forKey: "\(id).\($0)") } }
        let base = NSSize(width: 300, height: 200)
        let panel = DesktopPanel(id: id, size: base, corner: .topLeft,
                                 content: Color.blue.frame(width: base.width, height: base.height))
        panel.orderFrontRegardless()
        var ok = true

        func mouse(_ type: NSEvent.EventType, _ p: NSPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }

        // 1. Exact math and placement: every corner, outwards and inwards
        for g in DesktopPanel.Grip.allCases {
            for d in [120.0, -60.0] {
                panel.applyScale(1)
                panel.setFrameOrigin(NSPoint(x: 400, y: 300))
                let b0 = panel.frame
                let sx: CGFloat = g.isLeft ? -1 : 1, sy: CGFloat = g.isTop ? 1 : -1
                let sc = DesktopPanel.dragScale(grip: g, base: base, startScale: 1, dx: sx * d, dy: sy * d * base.height / base.width)
                panel.applyScale(sc, from: g)
                let a = panel.frame
                let fixed = (g.isLeft ? abs(a.maxX - b0.maxX) : abs(a.minX - b0.minX)) < 1
                    && (g.isTop ? abs(a.minY - b0.minY) : abs(a.maxY - b0.maxY)) < 1
                let expected = (300 + d).rounded()
                let size = abs(a.width - expected) <= 1
                let ratio = abs(a.width / a.height - 1.5) < 0.02
                ok = ok && fixed && size && ratio
                print("\(g) \(d > 0 ? "outwards" : "inwards") \(Int(abs(d))) pt: 300×200 → \(Int(a.width))×\(Int(a.height)) · expected width \(Int(expected)): \(size ? "yes" : "NO") · opposite corner fixed: \(fixed ? "yes" : "NO") · aspect ratio: \(ratio ? "yes" : "NO")")
            }
        }

        // 2. Flow with real AppKit events: a click on each corner → resize mode
        for g in DesktopPanel.Grip.allCases {
            panel.applyScale(1)
            panel.setFrameOrigin(NSPoint(x: 400, y: 300))
            let w = panel.frame.width, h = panel.frame.height
            let start = NSPoint(x: g.isLeft ? 6 : w - 6, y: g.isTop ? h - 6 : 6)
            let end = NSPoint(x: start.x + (g.isLeft ? -90 : 90), y: start.y + (g.isTop ? 60 : -60))
            app.postEvent(mouse(.leftMouseDragged, end), atStart: false)
            app.postEvent(mouse(.leftMouseUp, end), atStart: false)
            panel.sendEvent(mouse(.leftMouseDown, start))
            let grew = panel.frame.width > w
            ok = ok && grew
            print("Mouse drag from \(g): \(grew ? "grows" : "NO CHANGE")")
        }

        panel.applyScale(1)
        let before = panel.frame
        app.postEvent(mouse(.leftMouseUp, NSPoint(x: 160, y: 110)), atStart: false)
        panel.sendEvent(mouse(.leftMouseDown, NSPoint(x: 150, y: 100)))
        let center = panel.frame.size == before.size
        ok = ok && center
        print("Click in the middle: \(center ? "size unchanged" : "SIZE CHANGED")")
        panel.close()

        // The content fills the scaled panel exactly
        if let output {
            let claude = ClaudeLimitsStore()
            claude.limits = ClaudeLimits(session: PlanLimit(usedPercent: 64, resetsAt: Date().addingTimeInterval(95 * 60)),
                                         week: PlanLimit(usedPercent: 31, resetsAt: Date().addingTimeInterval(3.2 * 86400)),
                                         savedAt: Date().addingTimeInterval(-120))
            Snapshot.isActive = true
            for sc in [0.7, 1.0, 1.6] {
                let size = NSSize(width: ClaudeView.size.width * sc, height: ClaudeView.size.height * sc)
                let v = ScaledWidget(scale: PanelScale(sc), content: ClaudeView(store: claude))
                    .frame(width: size.width, height: size.height)
                    .background(Color.red)   // if red shows, the content doesn't fill the panel
                let r = ImageRenderer(content: v); r.scale = 2
                guard let cg = r.cgImage else { continue }
                // Check the pixel just inside each edge (mid-side): it must not be red
                let rep = NSBitmapImageRep(cgImage: cg)
                let W = rep.pixelsWide, H = rep.pixelsHigh
                // Mid-side edges + top-left corner (cyan reticle mark)
                let probes = [(W / 2, 3), (W / 2, H - 4), (3, H / 2), (W - 4, H / 2), (Int(14 * sc), Int(14 * sc))]
                let red = probes.contains { p in
                    guard let c = rep.colorAt(x: p.0, y: p.1)?.usingColorSpace(.sRGB) else { return false }
                    return c.redComponent > 0.8 && c.greenComponent < 0.2 && c.blueComponent < 0.2
                }
                ok = ok && !red
                let file = "\(output)/claude-\(Int(sc * 100)).png"
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: file))
                print("Claude at \(Int(sc * 100)) %: \(W / 2)×\(H / 2) pt · content fills the panel: \(red ? "NO" : "yes") → \(file)")
            }
        }
        print(ok ? "ALL OK" : "FAILURES")
    }
}
