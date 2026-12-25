import AppKit
import SwiftUI

/// Borderless panel pinned to the desktop: above the wallpaper, below the windows.
final class DesktopPanel: NSPanel {
    enum Corner { case topLeft, topRight }

    /// Saved top-left corner (the corner that stays put when a widget grows or shrinks).
    private let topLeftKey: String
    /// Old saved position (bottom-left corner), read once to keep existing positions.
    private let legacyOriginKey: String
    /// Restored from the old key: the first height change must keep this bottom edge, not the top.
    private var legacyBottom: CGFloat?
    private let lockedKey: String
    private let opacityKey: String
    private let corner: Corner
    /// This widget's token (e.g. "system", "calendar"): used to remove just this widget.
    private let widgetToken: String
    /// Panels already created (so they aren't placed on top of each other).
    private static var placed: [DesktopPanel] = []
    /// Each widget's own items in the context menu.
    var extraMenuItems: () -> [NSMenuItem] = { [] }
    /// Called when "Remove this widget" is chosen, so the app can update its state and the menu bar.
    var onRemove: (() -> Void)?

    /// The widget's design size (at scale 1) and the current scale, changed from the corners.
    private(set) var baseSize: NSSize
    let scale: PanelScale
    private let scaleKey: String
    private weak var resizeOverlay: ResizeOverlay?
    static let minScale: CGFloat = 0.7, maxScale: CGFloat = 2.2

    private var locked: Bool {
        get { UserDefaults.standard.bool(forKey: lockedKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: lockedKey); isMovableByWindowBackground = !newValue
            resizeOverlay?.needsDisplay = true
        }
    }

    /// `id` keeps each widget's saved position, opacity and scale apart.
    init<V: View>(id: String, size: NSSize, corner: Corner, content: V) {
        topLeftKey = "\(id).topLeft"; legacyOriginKey = "\(id).origin"; lockedKey = "\(id).locked"; opacityKey = "\(id).opacity"; scaleKey = "\(id).scale"
        widgetToken = id == "DeskHUD" ? "system" : String(id.dropFirst("DeskHUD.".count))
        self.corner = corner
        baseSize = size
        let saved = CGFloat(UserDefaults.standard.double(forKey: scaleKey))
        scale = PanelScale(saved > 0 ? min(max(saved, Self.minScale), Self.maxScale) : 1)
        let size = NSSize(width: size.width * scale.value, height: size.height * scale.value)
        super.init(contentRect: NSRect(origin: .zero, size: size),
                   styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)

        // Above the wallpaper, the desktop icons and macOS's own widgets (icon level + 2),
        // but below any regular window.
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        hidesOnDeactivate = false
        isMovableByWindowBackground = !locked
        acceptsMouseMovedEvents = true

        // Container: the widget (SwiftUI) and, on top, the layer with the corner marks
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        let host = FirstClickHostingView(rootView: ScaledWidget(scale: scale, content: content))
        host.frame = container.bounds
        host.autoresizingMask = [.width, .height]
        host.sizingOptions = []   // the panel (scale) decides the size, not the content
        container.addSubview(host)
        let overlay = ResizeOverlay(frame: container.bounds)
        overlay.autoresizingMask = [.width, .height]
        overlay.panel = self
        container.addSubview(overlay)
        resizeOverlay = overlay
        contentView = container

        let savedOpacity = UserDefaults.standard.double(forKey: opacityKey)
        alphaValue = savedOpacity > 0 ? savedOpacity : 1.0

        restoreOrigin(size: size)
        Self.placed.append(self)

        NotificationCenter.default.addObserver(self, selector: #selector(didMove),
                                               name: NSWindow.didMoveNotification, object: self)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Puts the widget back where it was. The top-left corner is saved, not the bottom-left one:
    /// widgets that grow after starting (My apps fills in once the folder is scanned) start short,
    /// and anchoring them by the bottom made them slide down a little on every launch.
    private func restoreOrigin(size: NSSize) {
        let d = UserDefaults.standard
        if let s = d.string(forKey: topLeftKey) {
            let p = NSPointFromString(s)
            // Still on some screen? (checked just inside the corner: the top edge itself isn't "inside")
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(NSPoint(x: p.x + 1, y: p.y - 1)) }) {
                setFrameTopLeftPoint(p); return
            }
        } else if let s = d.string(forKey: legacyOriginKey) {
            // Position saved by an older version (bottom-left corner, at the widget's full height)
            let p = NSPointFromString(s)
            if NSScreen.screens.contains(where: { $0.visibleFrame.contains(p) }) {
                setFrameOrigin(p)
                legacyBottom = p.y
                saveTopLeft()
                return
            }
        }
        setFrameOrigin(Self.freeOrigin(size: size, corner: corner))
        saveTopLeft()
    }

    private func saveTopLeft() {
        UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: frame.minX, y: frame.maxY)), forKey: topLeftKey)
    }

    /// Rectangles (AppKit coordinates) taken by macOS's own widgets and by other DeskHUD panels.
    private static func occupiedRects() -> [NSRect] {
        guard let screenH = NSScreen.screens.first?.frame.height,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] else { return [] }
        let ncPIDs = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui")
                         .map { Int($0.processIdentifier) })
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        var rects: [NSRect] = []
        for w in list {
            guard let pid = w[kCGWindowOwnerPID as String] as? Int, ncPIDs.contains(pid), pid != me,
                  let layer = w[kCGWindowLayer as String] as? Int, layer < 0,
                  let b = w[kCGWindowBounds as String] as? [String: CGFloat],
                  let x = b["X"], let y = b["Y"], let width = b["Width"], let h = b["Height"],
                  width < 2000 else { continue }
            rects.append(NSRect(x: x, y: screenH - y - h, width: width, height: h))
        }
        // Our panels: reserve the whole column height, since they can grow
        for p in placed {
            rects.append(NSRect(x: p.frame.minX, y: 0, width: p.frame.width, height: p.frame.maxY))
        }
        return rects
    }

    /// First free spot, starting at the requested corner and moving sideways.
    private static func freeOrigin(size: NSSize, corner: Corner) -> NSPoint {
        guard let vf = NSScreen.main?.visibleFrame else { return .zero }
        let margin: CGFloat = 24
        let busy = occupiedRects().map { $0.insetBy(dx: -8, dy: -8) }
        let step: CGFloat = 16
        var y = vf.maxY - size.height - margin
        while y >= vf.minY {
            var x = corner == .topRight ? vf.maxX - size.width - margin : vf.minX + margin
            while x >= vf.minX && x + size.width <= vf.maxX {
                let r = NSRect(x: x, y: y, width: size.width, height: size.height)
                if !busy.contains(where: { $0.intersects(r) }) { return r.origin }
                x += corner == .topRight ? -step : step
            }
            y -= 40
        }
        let y0 = vf.maxY - size.height - margin
        // No free spot: default corner (it sits above macOS widgets, so it stays visible)
        let fx = corner == .topRight ? vf.maxX - size.width - margin : vf.minX + margin
        return NSPoint(x: fx, y: y0)
    }

    /// Changes the design height, keeping the top edge fixed.
    func setContentHeight(_ h: CGFloat) {
        baseSize.height = h
        if let bottom = legacyBottom {
            // First change after an old saved position: that position was the bottom edge
            // at the full height, so keep the bottom this once and the top lands where it was.
            legacyBottom = nil
            let newH = (h * scale.value).rounded()
            setFrame(NSRect(x: frame.minX, y: bottom, width: frame.width, height: newH), display: true)
            invalidateShadow()
            saveTopLeft()
            return
        }
        applyScale(scale.value)
    }

    /// Corner being dragged (the opposite one stays fixed).
    enum Grip: CaseIterable { case topLeft, topRight, bottomLeft, bottomRight
        var isLeft: Bool { self == .topLeft || self == .bottomLeft }
        var isTop: Bool { self == .topLeft || self == .topRight }
    }

    /// Applies a scale. By default the top-left corner stays fixed;
    /// when dragging a corner, the opposite one does.
    func applyScale(_ s: CGFloat, save: Bool = false, fitScreen: Bool = false, from grip: Grip = .bottomRight) {
        var s = min(max(s, Self.minScale), Self.maxScale)
        let fixedX = grip.isLeft ? frame.maxX : frame.minX
        let fixedY = grip.isTop ? frame.minY : frame.maxY
        // Don't grow past the screen edge on the growing side
        if fitScreen, s > scale.value, let vf = (screen ?? NSScreen.main)?.visibleFrame {
            let maxW = grip.isLeft ? fixedX - vf.minX : vf.maxX - fixedX
            let maxH = grip.isTop ? vf.maxY - fixedY : fixedY - vf.minY
            let limit = min(maxW / baseSize.width, maxH / baseSize.height)
            s = max(min(s, limit), scale.value)   // grow up to the edge, never shrink because of it
        }
        scale.value = s
        let w = (baseSize.width * s).rounded(), h = (baseSize.height * s).rounded()
        if abs(frame.width - w) > 0.5 || abs(frame.height - h) > 0.5 {
            let x = grip.isLeft ? fixedX - w : fixedX
            let y = grip.isTop ? fixedY : fixedY - h
            setFrame(NSRect(x: x, y: y, width: w, height: h), display: true)
            invalidateShadow()
        }
        if save { UserDefaults.standard.set(Double(s), forKey: scaleKey) }
    }

    var isLocked: Bool { locked }

    /// Size of each corner's drag area (in points).
    static let gripSize: CGFloat = 26

    /// Corner under a point (window coordinates, origin at the bottom left).
    func grip(at p: NSPoint) -> Grip? {
        let g = Self.gripSize, w = frame.width, h = frame.height
        let left = p.x <= g, right = p.x >= w - g, bottom = p.y <= g, top = p.y >= h - g
        switch (left, right, top, bottom) {
        case (true, _, true, _): return .topLeft
        case (_, true, true, _): return .topRight
        case (true, _, _, true): return .bottomLeft
        case (_, true, _, true): return .bottomRight
        default: return nil
        }
    }

    /// A click on a corner is handled here, before macOS uses it to move the window.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown, !locked, let g = grip(at: event.locationInWindow) {
            trackResize(from: event, grip: g)
            return
        }
        super.sendEvent(event)
    }

    /// Scale after moving the mouse (dx, dy on screen, y up) from a corner:
    /// away from the corner = bigger; the axis that moved most, proportionally, wins.
    nonisolated static func dragScale(grip: Grip, base: NSSize, startScale: CGFloat, dx: CGFloat, dy: CGFloat) -> CGFloat {
        let ox = dx * (grip.isLeft ? -1 : 1)
        let oy = dy * (grip.isTop ? 1 : -1)
        let sx = (base.width * startScale + ox) / base.width
        let sy = (base.height * startScale + oy) / base.height
        return abs(ox) / base.width > abs(oy) / base.height ? sx : sy
    }

    private func trackResize(from down: NSEvent, grip: Grip) {
        let startScale = scale.value
        let start = convertPoint(toScreen: down.locationInWindow)
        let base = baseSize
        resizeOverlay?.activeGrip = grip
        while let e = nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if e.type == .leftMouseUp { break }   // on release, keep the last size from the drag
            let p = convertPoint(toScreen: e.locationInWindow)
            applyScale(Self.dragScale(grip: grip, base: base, startScale: startScale, dx: p.x - start.x, dy: p.y - start.y),
                       fitScreen: true, from: grip)
        }
        applyScale(scale.value, save: true, from: grip)
        resizeOverlay?.activeGrip = nil
        saveTopLeft()
    }

    @objc private func didMove() {
        legacyBottom = nil   // moved by hand: the old position no longer matters
        saveTopLeft()
    }

    // MARK: - Context menu (right click)
    override func rightMouseDown(with event: NSEvent) {
        let menu = NSMenu()
        let extras = extraMenuItems()
        extras.forEach(menu.addItem)
        if !extras.isEmpty { menu.addItem(.separator()) }
        let lock = NSMenuItem(title: L("Lock position and size", "Bloquear posición y tamaño"), action: #selector(toggleLock), keyEquivalent: "")
        lock.state = locked ? .on : .off
        lock.target = self
        menu.addItem(lock)

        let sizeItem = NSMenuItem(title: L("Size", "Tamaño"), action: nil, keyEquivalent: "")
        let sizes = NSMenu()
        for v in [0.85, 1.0, 1.25, 1.5, 2.0] {
            let it = NSMenuItem(title: v == 1 ? "100 % (original)" : "\(Int(v * 100)) %", action: #selector(setScale(_:)), keyEquivalent: "")
            it.representedObject = v
            it.target = self
            it.state = abs(scale.value - v) < 0.01 ? .on : .off
            sizes.addItem(it)
        }
        sizes.addItem(.separator())
        let hint = NSMenuItem(title: L("Or drag any corner of the widget", "O arrastra cualquier esquina del widget"), action: nil, keyEquivalent: "")
        hint.isEnabled = false
        sizes.addItem(hint)
        sizeItem.submenu = sizes
        menu.addItem(sizeItem)

        let opacityItem = NSMenuItem(title: L("Opacity", "Opacidad"), action: nil, keyEquivalent: "")
        let sub = NSMenu()
        for v in [1.0, 0.85, 0.7, 0.5] {
            let it = NSMenuItem(title: "\(Int(v * 100)) %", action: #selector(setOpacity(_:)), keyEquivalent: "")
            it.representedObject = v
            it.target = self
            it.state = abs(alphaValue - v) < 0.01 ? .on : .off
            sub.addItem(it)
        }
        opacityItem.submenu = sub
        menu.addItem(opacityItem)

        menu.addItem(.separator())
        let remove = NSMenuItem(title: L("Remove this widget", "Quitar este widget"), action: #selector(removeThisWidget), keyEquivalent: "")
        remove.target = self
        menu.addItem(remove)
        let quit = NSMenuItem(title: L("Quit DeskHUD (all widgets)", "Salir de DeskHUD (todos los widgets)"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        if let view = contentView {
            NSMenu.popUpContextMenu(menu, with: event, for: view)
        }
    }

    @objc private func toggleLock() { locked.toggle() }

    /// Removes just this widget: it won't come back on the next launch (add it again from the installer).
    @objc private func removeThisWidget() {
        let alert = NSAlert()
        alert.messageText = L("Remove this widget?", "¿Quitar este widget?")
        alert.informativeText = L("It won't show anymore. You can add it back by running the installer again. Your other widgets stay.",
                                  "Dejará de mostrarse. Puedes volver a añadirlo ejecutando el instalador otra vez. Los demás widgets se quedan.")
        alert.addButton(withTitle: L("Remove", "Quitar"))
        alert.addButton(withTitle: L("Cancel", "Cancelar"))
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        if let onRemove {
            onRemove()   // the app updates its state, the menu bar and takes the panel down
        } else {
            // Fallback (e.g. no app wiring): update settings and hide ourselves
            let all = Config.Widget.allCases.map(\.rawValue)
            var current = UserDefaults.standard.stringArray(forKey: "DeskHUD.widgets") ?? all
            current.removeAll { $0 == widgetToken }
            UserDefaults.standard.set(current, forKey: "DeskHUD.widgets")
            dismiss()
        }
    }

    /// Takes the panel off the desktop and stops it holding a spot for layout.
    func dismiss() {
        Self.placed.removeAll { $0 === self }
        orderOut(nil)
    }

    @objc private func setScale(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? Double else { return }
        applyScale(CGFloat(v), save: true, fitScreen: true)
    }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? Double else { return }
        alphaValue = v
        UserDefaults.standard.set(v, forKey: opacityKey)
    }
}

/// A panel's current scale (1 = design size).
final class PanelScale: ObservableObject {
    @Published var value: CGFloat
    init(_ v: CGFloat) { value = v }
}

/// Lays the widget out at its design size and scales it as a whole (text and charts stay sharp:
/// SwiftUI redraws them at the new scale). The blur goes behind, at real size.
struct ScaledWidget<Content: View>: View {
    @ObservedObject var scale: PanelScale
    let content: Content

    var body: some View {
        let s = scale.value
        // The content goes in an overlay so its design size doesn't change the panel's
        // (if the panel is smaller, SwiftUI doesn't center it) and it stays pinned to the top left.
        VisualEffect()
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius * s, style: .continuous))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .topLeading) {
                content
                    .environment(\.blurProvidedByPanel, true)
                    .fixedSize()
                    .scaleEffect(s, anchor: .topLeading)
                    .frame(width: 0, height: 0, alignment: .topLeading)
            }
    }
}

/// Transparent layer above the widget: on hover, marks appear in all four corners
/// and the cursor turns into a resize cursor over them. It takes no clicks (the panel handles the drag).
final class ResizeOverlay: NSView {
    weak var panel: DesktopPanel?
    private var inside = false { didSet { if inside != oldValue { animateMarks() } } }
    private var hoverGrip: DesktopPanel.Grip? { didSet { if hoverGrip != oldValue { needsDisplay = true } } }
    var activeGrip: DesktopPanel.Grip? { didSet { needsDisplay = true } }
    private var marks: CGFloat = 0   // 0 = ocultas, 1 = visibles
    private var fadeTimer: Timer?

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override var isFlipped: Bool { false }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero,
                                       options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect, .cursorUpdate],
                                       owner: self))
    }

    override func mouseEntered(with event: NSEvent) { inside = true; update(event) }
    override func mouseMoved(with event: NSEvent) { update(event) }
    override func cursorUpdate(with event: NSEvent) { update(event) }
    override func mouseExited(with event: NSEvent) {
        inside = false; hoverGrip = nil
        if activeGrip == nil { NSCursor.arrow.set() }
    }

    private func update(_ event: NSEvent) {
        guard let panel, !panel.isLocked else { hoverGrip = nil; return }
        hoverGrip = panel.grip(at: event.locationInWindow)
        if let g = hoverGrip { Self.cursor(for: g).set() } else if activeGrip == nil { NSCursor.arrow.set() }
    }

    static func cursor(for g: DesktopPanel.Grip) -> NSCursor {
        if #available(macOS 15.0, *) {
            let pos: NSCursor.FrameResizePosition = switch g {
            case .topLeft: .topLeft
            case .topRight: .topRight
            case .bottomLeft: .bottomLeft
            case .bottomRight: .bottomRight
            }
            return NSCursor.frameResize(position: pos, directions: .all)
        }
        return NSCursor.crosshair
    }

    /// Fade in/out in about 0.15 s.
    private func animateMarks() {
        fadeTimer?.invalidate()
        let target: CGFloat = inside ? 1 : 0
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self else { t.invalidate(); return }
                self.marks += (target > self.marks ? 1 : -1) * 0.12
                self.marks = min(max(self.marks, 0), 1)
                self.needsDisplay = true
                if self.marks == target { t.invalidate() }
            }
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let panel, !panel.isLocked else { return }
        let base = max(marks, activeGrip != nil ? 1 : 0)
        guard base > 0 else { return }
        let inset: CGFloat = 5, len: CGFloat = 12
        for g in DesktopPanel.Grip.allCases {
            let hot = g == hoverGrip || g == activeGrip
            let x = g.isLeft ? bounds.minX + inset : bounds.maxX - inset
            let y = g.isTop ? bounds.maxY - inset : bounds.minY + inset
            let sx: CGFloat = g.isLeft ? 1 : -1, sy: CGFloat = g.isTop ? -1 : 1
            // Inward L bracket + a diagonal stroke (reads as "resize")
            let p = NSBezierPath()
            p.move(to: NSPoint(x: x, y: y + sy * len)); p.line(to: NSPoint(x: x, y: y)); p.line(to: NSPoint(x: x + sx * len, y: y))
            p.move(to: NSPoint(x: x + sx * 4, y: y + sy * 9)); p.line(to: NSPoint(x: x + sx * 9, y: y + sy * 4))
            p.lineWidth = hot ? 2.2 : 1.6
            p.lineCapStyle = .round
            NSColor(red: 0.25, green: 0.90, blue: 1.0, alpha: (hot ? 1.0 : 0.7) * base).setStroke()
            if hot {
                let glow = NSShadow()
                glow.shadowColor = NSColor(red: 0.25, green: 0.90, blue: 1.0, alpha: 0.9)
                glow.shadowBlurRadius = 5
                NSGraphicsContext.saveGraphicsState(); glow.set(); p.stroke(); NSGraphicsContext.restoreGraphicsState()
            } else {
                p.stroke()
            }
        }
    }
}

/// Lets the first click work even when the widget isn't active.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// NSMenuItem that runs a closure.
final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void
    init(_ title: String, _ handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { handler() }
}
