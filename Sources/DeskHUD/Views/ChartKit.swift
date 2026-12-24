import SwiftUI

// Hand-drawn charts (Canvas) to control every detail: LED-style bars with 2 px gaps,
// 2 px monotone lines with a phosphor glow, thin solid grid, a dashed average line with its name,
// labels only where they matter, and a crosshair tooltip that follows the mouse.

enum ChartInk {
    static let grid = Theme.cyan.opacity(0.09)              // rejilla fina, continua
    static let baseline = Theme.cyan.opacity(0.24)
    static let primary = Theme.text
    static let secondary = Theme.label
    static let faint = Theme.faint
    static let surface = Color(red: 0.035, green: 0.040, blue: 0.085)  // gaps and marker rings
    static let axis = Theme.mono(8.5)
}

// MARK: - Escalas

/// A "nice" step (1, 2, 2.5, 5 × 10ⁿ) for about `count` divisions.
func niceStep(_ range: Double, _ count: Int) -> Double {
    let raw = max(range, 1e-9) / Double(max(count, 1))
    let mag = pow(10, floor(log10(raw)))
    let n = raw / mag
    let f: Double = n <= 1 ? 1 : n <= 2 ? 2 : n <= 2.5 ? 2.5 : n <= 5 ? 5 : 10
    return f * mag
}

/// Rounded ticks from 0 to the maximum.
func zeroTicks(max: Double, count: Int = 3) -> [Double] {
    let top = Swift.max(max, 1e-9)
    let s = niceStep(top, count)
    var t = [0.0]
    while t.last! < top - 1e-9 { t.append(t.last! + s) }
    return t
}

/// Ticks around a range with a given step.
func rangeTicks(_ lo: Double, _ hi: Double, step: Double) -> [Double] {
    var t = floor(lo / step) * step
    var out = [t]
    while t < hi - 1e-9 { t += step; out.append(t) }
    if out.count == 1 { out.append(t + step) }
    return out
}

// MARK: - Tooltip

struct TooltipRow {
    var color: Color? = nil
    let value: String
    var label: String = ""
}

struct ChartTooltip: View {
    let title: String
    let rows: [TooltipRow]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title.uppercased()).font(Theme.mono(8.5, .medium)).tracking(0.8).foregroundStyle(ChartInk.secondary)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(spacing: 6) {
                    if let c = r.color { Capsule().fill(c).frame(width: 10, height: 2) }
                    Text(r.value).font(Theme.mono(11, .semibold)).foregroundStyle(ChartInk.primary)
                    if !r.label.isEmpty { Text(r.label).font(Theme.mono(9.5)).foregroundStyle(ChartInk.secondary) }
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 4, style: .continuous).fill(ChartInk.surface.opacity(0.97)))
        .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(Theme.cyan.opacity(0.40), lineWidth: 1))
        .shadow(color: Theme.cyan.opacity(0.25), radius: 6)
        .fixedSize()
        .allowsHitTesting(false)
    }
}

/// Places the tooltip above point x without overflowing the sides.
private struct TooltipPlacement: ViewModifier {
    let x: CGFloat
    let width: CGFloat
    @State private var size: CGSize = .zero

    func body(content: Content) -> some View {
        content
            .background(GeometryReader { g in Color.clear.onAppear { size = g.size }.onChange(of: g.size) { size = $0 } })
            .offset(x: min(max(x - size.width / 2, 0), max(width - size.width, 0)), y: -size.height - 4)
    }
}

// MARK: - Columnas

struct ChartSegment {
    let name: String
    let color: Color
    let value: Double
}

struct ChartColumn: Identifiable {
    let id: Int
    var axisLabel: String? = nil
    var axisStrong = false
    var axisFaint = false
    let title: String
    let segments: [ChartSegment]
    var total: Double { segments.reduce(0) { $0 + $1.value } }
}

struct ColumnChart: View {
    let columns: [ChartColumn]
    var reference: (value: Double, label: String)? = nil
    var capLabelIndex: Int? = nil
    var valueText: (Double) -> String
    var tickText: (Double) -> String
    var minTop: Double = 0
    var axisWidth: CGFloat = 28
    var tickCount = 3

    @State private var hover: Int?

    private struct Layout {
        let plot: CGRect
        let slot: CGFloat
        let barW: CGFloat
        let ticks: [Double]
        var top: Double { ticks.last ?? 1 }
        func y(_ v: Double) -> CGFloat { plot.maxY - CGFloat(v / max(top, 1e-9)) * plot.height }
        func cx(_ i: Int) -> CGFloat { plot.minX + slot * (CGFloat(i) + 0.5) }
        func index(at x: CGFloat, count: Int) -> Int? {
            guard x >= plot.minX, x <= plot.maxX, count > 0 else { return nil }
            return min(count - 1, Int((x - plot.minX) / slot))
        }
    }

    private func layout(_ size: CGSize) -> Layout {
        let maxV = max(columns.map(\.total).max() ?? 0, reference?.value ?? 0, minTop)
        let plot = CGRect(x: 0, y: 12, width: max(size.width - axisWidth, 1), height: max(size.height - 12 - 15, 1))
        let slot = plot.width / CGFloat(max(columns.count, 1))
        return Layout(plot: plot, slot: slot, barW: min(24, max(4, slot * 0.58)), ticks: zeroTicks(max: maxV * 1.06, count: tickCount))
    }

    var body: some View {
        GeometryReader { geo in
            let L = layout(geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in draw(&ctx, L) }
                Color.clear.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let p) = phase { hover = L.index(at: p.x, count: columns.count) } else { hover = nil }
                    }
                if let h = hover, columns.indices.contains(h) {
                    let c = columns[h]
                    ChartTooltip(title: c.title, rows: tooltipRows(c))
                        .modifier(TooltipPlacement(x: L.cx(h), width: geo.size.width))
                        .offset(y: L.y(c.total))
                }
            }
        }
    }

    private func tooltipRows(_ c: ChartColumn) -> [TooltipRow] {
        let segs = c.segments.filter { $0.value > 0 }
        if segs.isEmpty { return [TooltipRow(value: L("No activity", "Sin actividad"))] }
        var rows = segs.map { TooltipRow(color: $0.color, value: valueText($0.value), label: $0.name) }
        if segs.count > 1 { rows.append(TooltipRow(value: valueText(c.total), label: L("total", "en total"))) }
        return rows
    }

    private func draw(_ ctx: inout GraphicsContext, _ L: Layout) {
        drawScreen(&ctx, L.plot, columns: max(columns.count, 1))
        // Grid and axis
        for t in L.ticks {
            let y = L.y(t)
            var line = Path(); line.move(to: CGPoint(x: L.plot.minX, y: y)); line.addLine(to: CGPoint(x: L.plot.maxX, y: y))
            ctx.stroke(line, with: .color(t == 0 ? ChartInk.baseline : ChartInk.grid), lineWidth: 1)
            if t > 0 {
                ctx.draw(Text(tickText(t)).font(ChartInk.axis).foregroundColor(ChartInk.secondary),
                         at: CGPoint(x: L.plot.maxX + 5, y: y), anchor: .leading)
            }
        }

        // Stacked columns: 2 px gap between segments
        for (i, c) in columns.enumerated() {
            let dim = hover != nil && hover != i
            let segs = c.segments.filter { $0.value > 0 }
            var base = L.plot.maxY
            for (k, s) in segs.enumerated() {
                let h = CGFloat(s.value / max(L.top, 1e-9)) * L.plot.height
                let isTop = k == segs.count - 1
                let gap: CGFloat = isTop ? 0 : 2
                let rect = CGRect(x: L.cx(i) - L.barW / 2, y: base - h, width: L.barW, height: max(h - gap, 1))
                let a = dim ? 0.35 : 1.0
                // Gradient fill (stronger at the top) and a glow in the segment color
                var g = ctx
                if !dim { g.addFilter(.shadow(color: s.color.opacity(0.55), radius: 3)) }
                g.fill(Path(rect), with: .linearGradient(Gradient(colors: [s.color.opacity(a), s.color.opacity(0.55 * a)]),
                                                         startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
                ledCut(&ctx, rect)
                if isTop {   // tapa brillante
                    ctx.fill(Path(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 1.5)), with: .color(Color.white.opacity(0.75 * a)))
                }
                base -= h
            }
            if let label = c.axisLabel {
                let color = c.axisStrong ? ChartInk.primary : (c.axisFaint ? ChartInk.faint : ChartInk.secondary)
                ctx.draw(Text(label).font(Theme.mono(8.5, c.axisStrong ? .bold : .regular)).foregroundColor(color),
                         at: CGPoint(x: L.cx(i), y: L.plot.maxY + 4), anchor: .top)
            }
        }

        // Average: 1.5 px dashed line, with its name and value
        if let r = reference, r.value > 0 {
            let y = L.y(r.value)
            var line = Path(); line.move(to: CGPoint(x: L.plot.minX, y: y)); line.addLine(to: CGPoint(x: L.plot.maxX, y: y))
            ctx.stroke(line, with: .color(ChartInk.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            drawLabel(&ctx, Text(r.label).font(Theme.mono(8.5, .medium)).foregroundColor(ChartInk.secondary),
                      at: CGPoint(x: L.plot.minX, y: y - 2), anchor: .bottomLeading, in: L.plot)
        }

        // Direct label on a single column (the current one)
        if let i = capLabelIndex, columns.indices.contains(i), columns[i].total > 0, hover == nil {
            drawLabel(&ctx, Text(valueText(columns[i].total)).font(Theme.mono(9, .semibold)).foregroundColor(ChartInk.primary),
                      at: CGPoint(x: L.cx(i), y: L.y(columns[i].total) - 2), anchor: .bottom, in: L.plot)
        }
    }
}

/// A label on a surface-colored backing, placed by its anchor and kept inside `bounds`.
func drawLabel(_ ctx: inout GraphicsContext, _ text: Text, at p: CGPoint, anchor: UnitPoint, in bounds: CGRect) {
    let t = ctx.resolve(text)
    let sz = t.measure(in: CGSize(width: 300, height: 30))
    let w = sz.width + 6, h = sz.height + 2
    var x = p.x - anchor.x * w, y = p.y - anchor.y * h
    x = min(max(x, bounds.minX), bounds.maxX - w)
    y = min(max(y, bounds.minY - 10), bounds.maxY - h)
    let box = CGRect(x: x, y: y, width: w, height: h)
    ctx.fill(Path(roundedRect: box, cornerRadius: 3), with: .color(ChartInk.surface.opacity(0.92)))
    ctx.draw(t, at: CGPoint(x: box.midX, y: box.midY), anchor: .center)
}

/// Instrument screen backdrop: translucent black, minor vertical grid and a thin border.
func drawScreen(_ ctx: inout GraphicsContext, _ plot: CGRect, columns: Int = 12) {
    let r = plot.insetBy(dx: -4, dy: -4)
    ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(Color.black.opacity(0.26)))
    var v = Path()
    for i in 0...columns {
        let x = plot.minX + plot.width * CGFloat(i) / CGFloat(columns)
        v.move(to: CGPoint(x: x, y: plot.minY)); v.addLine(to: CGPoint(x: x, y: plot.maxY))
    }
    ctx.stroke(v, with: .color(Theme.cyan.opacity(0.05)), lineWidth: 0.5)
    ctx.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 4), with: .color(Theme.cyan.opacity(0.14)), lineWidth: 1)
}

/// Cuts a fill into "LEDs": 1 px background-colored stripes every `pitch` px.
func ledCut(_ ctx: inout GraphicsContext, _ r: CGRect, pitch: CGFloat = 3.5) {
    var y = r.maxY - pitch
    var cuts = Path()
    while y > r.minY { cuts.addRect(CGRect(x: r.minX, y: y, width: r.width, height: 1)); y -= pitch }
    ctx.fill(cuts, with: .color(ChartInk.surface.opacity(0.85)))
}

/// Rectangle with rounded top corners and a square base.
func topRounded(_ r: CGRect, _ radius: CGFloat) -> Path {
    let rad = min(radius, r.width / 2, r.height)
    var p = Path()
    p.move(to: CGPoint(x: r.minX, y: r.maxY))
    p.addLine(to: CGPoint(x: r.minX, y: r.minY + rad))
    p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + rad, y: r.minY), radius: rad)
    p.addLine(to: CGPoint(x: r.maxX - rad, y: r.minY))
    p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + rad), radius: rad)
    p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
    p.closeSubpath()
    return p
}

// MARK: - Line

struct LinePoint: Identifiable {
    let id: Int
    let value: Double
    let title: String
    var detail: String? = nil
}

struct LineChart: View {
    let points: [LinePoint]
    let color: Color
    /// Takes the data range and returns the axis ticks (the first and last set the domain).
    var ticks: (Double, Double) -> [Double]
    var tickText: (Double) -> String
    var valueText: (Double) -> String
    var reversed = false                    // higher up = lower value (pace)
    var reference: (value: Double, label: String)? = nil
    var xLabels: [(index: Int, text: String)] = []
    var showAxis = true
    var area = true
    var gridAt: [Double]? = nil             // if given, only these grid lines
    var axisWidth: CGFloat = 30

    @State private var hover: Int?

    private struct Layout {
        let plot: CGRect
        let ticks: [Double]
        let reversed: Bool
        let count: Int
        var lo: Double { ticks.first ?? 0 }
        var hi: Double { ticks.last ?? 1 }
        func x(_ i: Int) -> CGFloat { count <= 1 ? plot.midX : plot.minX + plot.width * CGFloat(i) / CGFloat(count - 1) }
        func y(_ v: Double) -> CGFloat {
            let f = CGFloat((v - lo) / max(hi - lo, 1e-9))
            return reversed ? plot.minY + f * plot.height : plot.maxY - f * plot.height
        }
        func index(at px: CGFloat) -> Int? {
            guard count > 0, px >= plot.minX - 6, px <= plot.maxX + 6 else { return nil }
            if count == 1 { return 0 }
            return min(count - 1, max(0, Int(((px - plot.minX) / plot.width * CGFloat(count - 1)).rounded())))
        }
    }

    private func layout(_ size: CGSize) -> Layout {
        let vals = points.map(\.value) + (reference.map { [$0.value] } ?? [])
        let t = ticks(vals.min() ?? 0, vals.max() ?? 1)
        let right = showAxis ? axisWidth : 6
        let bottom: CGFloat = xLabels.isEmpty ? 6 : 15
        let plot = CGRect(x: 4, y: 8, width: max(size.width - 4 - right, 1), height: max(size.height - 8 - bottom, 1))
        return Layout(plot: plot, ticks: t, reversed: reversed, count: points.count)
    }

    var body: some View {
        GeometryReader { geo in
            let L = layout(geo.size)
            ZStack(alignment: .topLeading) {
                Canvas { ctx, _ in draw(&ctx, L) }
                Color.clear.contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let p) = phase { hover = L.index(at: p.x) } else { hover = nil }
                    }
                if let h = hover, points.indices.contains(h) {
                    let p = points[h]
                    ChartTooltip(title: p.title, rows: [TooltipRow(color: color, value: valueText(p.value), label: p.detail ?? "")])
                        .modifier(TooltipPlacement(x: L.x(h), width: geo.size.width))
                        .offset(y: min(L.y(p.value), L.plot.maxY) - 6)
                }
            }
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ L: Layout) {
        drawScreen(&ctx, L.plot, columns: 12)
        // Rejilla
        for t in gridAt ?? L.ticks {
            let y = L.y(t)
            var line = Path(); line.move(to: CGPoint(x: L.plot.minX, y: y)); line.addLine(to: CGPoint(x: L.plot.maxX, y: y))
            let isBase = (!L.reversed && t == L.lo) || (L.reversed && t == L.hi)
            ctx.stroke(line, with: .color(isBase ? ChartInk.baseline : ChartInk.grid), lineWidth: 1)
            if showAxis {
                ctx.draw(Text(tickText(t)).font(ChartInk.axis).foregroundColor(ChartInk.secondary),
                         at: CGPoint(x: L.plot.maxX + 5, y: y), anchor: .leading)
            }
        }
        for xl in xLabels where points.indices.contains(xl.index) {
            let anchor: UnitPoint = xl.index == 0 ? .topLeading : (xl.index == points.count - 1 ? .topTrailing : .top)
            ctx.draw(Text(xl.text).font(Theme.mono(8.5)).foregroundColor(ChartInk.secondary),
                     at: CGPoint(x: L.x(xl.index), y: L.plot.maxY + 4), anchor: anchor)
        }
        guard !points.isEmpty else { return }

        let pts = points.enumerated().map { CGPoint(x: L.x($0.offset), y: L.y($0.element.value)) }
        let curve = monotonePath(pts)

        // Soft area wash down to the baseline
        if area, pts.count > 1 {
            let baseY = L.reversed ? L.plot.maxY : L.y(L.lo)
            var a = curve
            a.addLine(to: CGPoint(x: pts.last!.x, y: baseY))
            a.addLine(to: CGPoint(x: pts.first!.x, y: baseY))
            a.closeSubpath()
            ctx.fill(a, with: .linearGradient(Gradient(colors: [color.opacity(0.22), color.opacity(0.0)]),
                                              startPoint: CGPoint(x: 0, y: L.plot.minY), endPoint: CGPoint(x: 0, y: baseY)))
        }
        // Phosphor columns: one thin column per point, from the curve to the baseline
        if pts.count > 1 {
            let baseY = L.reversed ? L.plot.maxY : L.y(L.lo)
            var cols = Path()
            for p in pts { cols.addRect(CGRect(x: p.x - 0.5, y: min(p.y, baseY), width: 1, height: abs(baseY - p.y))) }
            ctx.fill(cols, with: .linearGradient(Gradient(colors: [color.opacity(0.35), color.opacity(0.02)]),
                                                 startPoint: CGPoint(x: 0, y: L.plot.minY), endPoint: CGPoint(x: 0, y: baseY)))
            // Sweep: a vertical halo fading backwards from the last point
            let lx = pts.last!.x
            ctx.fill(Path(CGRect(x: lx - 16, y: L.plot.minY, width: 16, height: L.plot.height)),
                     with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(0.14)]),
                                           startPoint: CGPoint(x: lx - 16, y: 0), endPoint: CGPoint(x: lx, y: 0)))
        }

        // Media
        if let r = reference {
            let y = L.y(r.value)
            var line = Path(); line.move(to: CGPoint(x: L.plot.minX, y: y)); line.addLine(to: CGPoint(x: L.plot.maxX, y: y))
            ctx.stroke(line, with: .color(ChartInk.secondary), style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
        }

        // Phosphor glow: a wide faint stroke under the 2 px line
        ctx.stroke(curve, with: .color(color.opacity(0.22)), style: StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round))
        ctx.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))

        // Average label, on the side of the line where it can be read; in the emptier corner
        if let r = reference {
            let y = L.y(r.value)
            let leftHalf = pts.prefix(max(1, pts.count / 3)).map(\.y)
            let lineAbove = (leftHalf.reduce(0, +) / CGFloat(leftHalf.count)) < y
            drawLabel(&ctx, Text(r.label).font(Theme.mono(8.5, .medium)).foregroundColor(ChartInk.secondary),
                      at: CGPoint(x: L.plot.minX, y: lineAbove ? y + 3 : y - 3), anchor: lineAbove ? .topLeading : .bottomLeading, in: L.plot)
        }

        // Hover crosshair
        if let h = hover, pts.indices.contains(h) {
            var v = Path(); v.move(to: CGPoint(x: pts[h].x, y: L.plot.minY)); v.addLine(to: CGPoint(x: pts[h].x, y: L.plot.maxY))
            ctx.stroke(v, with: .color(ChartInk.secondary.opacity(0.6)), lineWidth: 1)
            dot(&ctx, pts[h])
        } else {
            // End dot with ring and its value
            let last = pts.last!
            dot(&ctx, last)
            let up = last.y > L.plot.midY
            drawLabel(&ctx, Text(valueText(points.last!.value)).font(Theme.mono(9, .semibold)).foregroundColor(ChartInk.primary),
                      at: CGPoint(x: last.x - 8, y: up ? last.y - 8 : last.y + 8), anchor: up ? .bottomTrailing : .topTrailing,
                      in: L.plot.insetBy(dx: 0, dy: -8))
        }
    }

    private func dot(_ ctx: inout GraphicsContext, _ p: CGPoint) {
        ctx.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(ChartInk.surface))
        var g = ctx
        g.addFilter(.shadow(color: color, radius: 4))
        g.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(color))
        ctx.stroke(Path(ellipseIn: CGRect(x: p.x - 8.5, y: p.y - 8.5, width: 17, height: 17)), with: .color(color.opacity(0.35)), lineWidth: 1)
    }
}

/// Monotone curve (Fritsch–Carlson): smooth, without inventing peaks or dips.
func monotonePath(_ pts: [CGPoint]) -> Path {
    var p = Path()
    guard let first = pts.first else { return p }
    p.move(to: first)
    let n = pts.count
    guard n > 2 else { pts.dropFirst().forEach { p.addLine(to: $0) }; return p }
    var d = [CGFloat](repeating: 0, count: n - 1)
    var m = [CGFloat](repeating: 0, count: n)
    for i in 0..<n - 1 {
        let dx = pts[i + 1].x - pts[i].x
        d[i] = dx == 0 ? 0 : (pts[i + 1].y - pts[i].y) / dx
    }
    m[0] = d[0]; m[n - 1] = d[n - 2]
    for i in 1..<n - 1 { m[i] = d[i - 1] * d[i] <= 0 ? 0 : (d[i - 1] + d[i]) / 2 }
    for i in 0..<n - 1 {
        if d[i] == 0 { m[i] = 0; m[i + 1] = 0; continue }
        let a = m[i] / d[i], b = m[i + 1] / d[i], s = a * a + b * b
        if s > 9 { let t = 3 / sqrt(s); m[i] = t * a * d[i]; m[i + 1] = t * b * d[i] }
    }
    for i in 0..<n - 1 {
        let dx = (pts[i + 1].x - pts[i].x) / 3
        p.addCurve(to: pts[i + 1],
                   control1: CGPoint(x: pts[i].x + dx, y: pts[i].y + m[i] * dx),
                   control2: CGPoint(x: pts[i + 1].x - dx, y: pts[i + 1].y - m[i + 1] * dx))
    }
    return p
}

// MARK: - Cell bars (splits and meters)

/// Parts of a whole as a row of LED cells: each sport lights up its share, with a glow.
struct SegmentedBar: View {
    let parts: [(name: String, color: Color, value: Double)]
    var height: CGFloat = 10
    var cell: CGFloat = 4

    var body: some View {
        Canvas { ctx, s in
            let total = max(parts.reduce(0) { $0 + $1.value }, 1e-9)
            let n = max(Int((s.width + 1.5) / (cell + 1.5)), 1)
            // Cells per part, rounded to add up to n (largest remainder)
            let raw = parts.map { Double(n) * $0.value / total }
            var counts = raw.map { Int($0) }
            let order = raw.indices.sorted { raw[$0] - Double(counts[$0]) > raw[$1] - Double(counts[$1]) }
            for i in order.prefix(n - counts.reduce(0, +)) { counts[i] += 1 }
            var k = 0
            for (pi, p) in parts.enumerated() {
                var path = Path()
                for _ in 0..<counts[pi] {
                    path.addRoundedRect(in: CGRect(x: CGFloat(k) * (cell + 1.5), y: 0, width: cell, height: s.height), cornerSize: CGSize(width: 1, height: 1))
                    k += 1
                }
                var g = ctx
                g.addFilter(.shadow(color: p.color.opacity(0.6), radius: 2.5))
                g.fill(path, with: .color(p.color))
            }
        }
        .frame(height: height)
    }
}

/// Cell meter: cells light up to the fraction in the status color; the rest stay dim.
struct Meter: View {
    let fraction: Double
    let color: Color
    var height: CGFloat = 10
    var cell: CGFloat = 5

    var body: some View {
        Canvas { ctx, s in
            let n = max(Int((s.width + 2) / (cell + 2)), 1)
            let lit = Int((Double(n) * min(max(fraction, 0), 1)).rounded())
            var on = Path(), off = Path()
            for i in 0..<n {
                let r = CGRect(x: CGFloat(i) * (cell + 2), y: 0, width: cell, height: s.height)
                if i < lit { on.addRoundedRect(in: r, cornerSize: CGSize(width: 1, height: 1)) }
                else { off.addRoundedRect(in: r, cornerSize: CGSize(width: 1, height: 1)) }
            }
            ctx.fill(off, with: .color(color.opacity(0.13)))
            var g = ctx
            g.addFilter(.shadow(color: color.opacity(0.8), radius: 3))
            g.fill(on, with: .color(color))
        }
        .frame(height: height)
    }
}

/// Legend: color swatch + name (text always in text ink, never in the series color).
struct ChartLegend: View {
    let items: [(name: String, color: Color, value: String?)]

    var body: some View {
        HStack(spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, it in
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 1).fill(it.color).frame(width: 8, height: 8)
                        .shadow(color: it.color.opacity(0.7), radius: 2)
                    Text(it.name).foregroundStyle(ChartInk.secondary)
                    if let v = it.value { Text(v).foregroundStyle(ChartInk.primary).monospacedDigit() }
                }
            }
        }
        .font(Theme.mono(9.5, .medium))
        .lineLimit(1)
    }
}
