import SwiftUI

// Instruments for the System widget, retro-futuristic cockpit style.
// Everything is drawn in Canvas (cheap: it redraws once a second, when data arrives).

private let arcStart = 135.0      // degrees: the dial runs from 135° to 405° (270° sweep, open at the bottom)
private let arcSweep = 270.0

private func pt(_ c: CGPoint, _ r: CGFloat, _ deg: Double) -> CGPoint {
    let a = deg * .pi / 180
    return CGPoint(x: c.x + r * CGFloat(cos(a)), y: c.y + r * CGFloat(sin(a)))
}

// MARK: - Dial

/// 270° dial with 36 lighting segments, a scale with ticks every 10 %, a needle,
/// an inner trace of the last minute and the number in the center.
struct HUDDial: View {
    let title: String
    let value: Double          // 0...1
    let caption: String
    var history: [Double] = [] // 0...1, for the small inner trace
    var size: CGFloat = 76

    private let segments = 36

    var body: some View {
        let color = levelColor(value)
        VStack(spacing: 3) {
            ZStack {
                Canvas { ctx, s in draw(&ctx, s, color) }
                VStack(spacing: -1) {
                    Text("\(Int((value * 100).rounded()))")
                        .font(Theme.mono(17, .bold)).foregroundStyle(Theme.text)
                        .shadow(color: color.opacity(0.55), radius: 5)
                    Text("%").font(Theme.mono(7.5, .medium)).foregroundStyle(Theme.faint)
                }
                .offset(y: 2)
            }
            .frame(width: size, height: size)
            Text(title.uppercased()).font(Theme.mono(9, .bold)).tracking(1.6).foregroundStyle(Theme.text)
            Text(caption).font(Theme.mono(8)).foregroundStyle(Theme.faint).lineLimit(1).fixedSize()
        }
        .help("\(title): \(Int((value * 100).rounded())) % · \(caption)")
    }

    private func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ color: Color) {
        let c = CGPoint(x: s.width / 2, y: s.height / 2)
        let rOut = min(s.width, s.height) / 2 - 1
        let v = max(0, min(value, 1))

        // Outer scale: ticks every 10 % (0, 50 and 100 longer)
        for i in 0...10 {
            let deg = arcStart + arcSweep * Double(i) / 10
            let long = i % 5 == 0
            var p = Path()
            p.move(to: pt(c, rOut, deg)); p.addLine(to: pt(c, rOut - (long ? 4 : 2), deg))
            ctx.stroke(p, with: .color(Theme.cyan.opacity(long ? 0.55 : 0.28)), lineWidth: 1)
        }

        // Segments: lit up to the value, glowing; unlit ones almost invisible
        let r1 = rOut - 6, r2 = rOut - 13
        let lit = Int((v * Double(segments)).rounded())
        let per = arcSweep / Double(segments)
        var on = Path(), off = Path()
        for i in 0..<segments {
            let a0 = arcStart + per * Double(i) + 0.9, a1 = a0 + per - 1.8
            var seg = Path()
            seg.addArc(center: c, radius: r1, startAngle: .degrees(a0), endAngle: .degrees(a1), clockwise: false)
            seg.addArc(center: c, radius: r2, startAngle: .degrees(a1), endAngle: .degrees(a0), clockwise: true)
            seg.closeSubpath()
            if i < lit { on.addPath(seg) } else { off.addPath(seg) }
        }
        ctx.fill(off, with: .color(color.opacity(0.10)))
        var glow = ctx
        glow.addFilter(.shadow(color: color.opacity(0.9), radius: 4))
        glow.fill(on, with: .color(color))

        // Needle: a thin stroke from the inner ring to past the segments
        let needle = arcStart + arcSweep * v
        var n = Path()
        n.move(to: pt(c, r2 - 3, needle)); n.addLine(to: pt(c, rOut + 0.5, needle))
        ctx.stroke(n, with: .color(Theme.text), style: StrokeStyle(lineWidth: 1.5, lineCap: .round))

        // Anillo interior punteado
        var inner = Path()
        inner.addArc(center: c, radius: r2 - 5, startAngle: .degrees(arcStart), endAngle: .degrees(arcStart + arcSweep), clockwise: false)
        ctx.stroke(inner, with: .color(Theme.cyan.opacity(0.22)), style: StrokeStyle(lineWidth: 1, dash: [1, 3]))

        // Small trace of the last minute in the open mouth of the dial
        if history.count > 2 {
            let w = rOut * 0.9, h: CGFloat = 8
            let box = CGRect(x: c.x - w / 2, y: c.y + rOut * 0.60, width: w, height: h)
            var tr = Path()
            for (i, x) in history.enumerated() {
                let p = CGPoint(x: box.minX + box.width * CGFloat(i) / CGFloat(history.count - 1),
                                y: box.maxY - box.height * CGFloat(max(0, min(x, 1))))
                i == 0 ? tr.move(to: p) : tr.addLine(to: p)
            }
            ctx.stroke(tr, with: .color(color.opacity(0.7)), lineWidth: 1)
        }
    }
}

// MARK: - CPU oscilloscope

/// Oscilloscope screen: major/minor grid, phosphor columns (one per second), glowing trace,
/// sweep at the last point, peak marker and a crosshair readout on hover.
struct CPUScope: View {
    let values: [Double]   // 0...1, one per second, the last one is now
    var capacity = 60
    @State private var hover: Int?

    var body: some View {
        let color = levelColor(values.last ?? 0)
        let peak = values.max() ?? 0
        let avg = values.isEmpty ? 0 : values.reduce(0, +) / Double(values.count)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text("▸ CPU").font(Theme.mono(9, .medium)).tracking(1.2).foregroundStyle(Theme.label).fixedSize()
                Spacer()
                readout(L("AVG", "MEDIA"), avg)
                readout(L("PEAK", "PICO"), peak)
            }
            GeometryReader { geo in
                Canvas { ctx, s in draw(&ctx, s, color) }
                    .overlay(alignment: .topLeading) {
                        if let h = hover, values.indices.contains(h) {
                            let x = xFor(h, width: geo.size.width)
                            let ago = values.count - 1 - h
                            Text("\(Int((values[h] * 100).rounded())) % · \(ago == 0 ? L("now", "ahora") : L("\(ago) s ago", "hace \(ago) s"))")
                                .font(Theme.mono(9, .semibold)).foregroundStyle(Theme.text)
                                .padding(.horizontal, 5).padding(.vertical, 2)
                                .background(RoundedRectangle(cornerRadius: 3).fill(ChartInk.surface.opacity(0.95)))
                                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(Theme.cyan.opacity(0.45), lineWidth: 1))
                                .fixedSize()
                                .offset(x: min(max(x - 40, 0), geo.size.width - 92), y: 2)
                        }
                    }
                    .contentShape(Rectangle())
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p):
                            let step = geo.size.width / CGFloat(capacity - 1)
                            let slot = Int((p.x / step).rounded())
                            let i = slot - (capacity - values.count)
                            hover = values.indices.contains(i) ? i : nil
                        case .ended: hover = nil
                        }
                    }
            }
        }
    }

    private func readout(_ label: String, _ v: Double) -> some View {
        HStack(spacing: 4) {
            Text(label).font(Theme.mono(8)).tracking(0.8).foregroundStyle(Theme.faint)
            Text("\(Int((v * 100).rounded()))%").font(Theme.mono(9.5, .semibold)).foregroundStyle(Theme.text)
        }
        .fixedSize()
    }

    private func xFor(_ i: Int, width: CGFloat) -> CGFloat {
        let slot = i + (capacity - values.count)
        return width * CGFloat(slot) / CGFloat(capacity - 1)
    }

    private func draw(_ ctx: inout GraphicsContext, _ s: CGSize, _ color: Color) {
        let r = CGRect(origin: .zero, size: s)
        // Screen backdrop
        ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(Color.black.opacity(0.28)))
        // Minor grid (every 5 s / 12.5 %) and major (every 15 s / 50 %)
        var minor = Path(), major = Path()
        for i in 0...12 {
            let x = r.width * CGFloat(i) / 12
            if i % 3 == 0 { major.addLines([CGPoint(x: x, y: 0), CGPoint(x: x, y: r.height)]) } else { minor.addLines([CGPoint(x: x, y: 0), CGPoint(x: x, y: r.height)]) }
        }
        for i in 0...8 {
            let y = r.height * CGFloat(i) / 8
            if i % 4 == 0 { major.addLines([CGPoint(x: 0, y: y), CGPoint(x: r.width, y: y)]) } else { minor.addLines([CGPoint(x: 0, y: y), CGPoint(x: r.width, y: y)]) }
        }
        ctx.stroke(minor, with: .color(Theme.cyan.opacity(0.05)), lineWidth: 0.5)
        ctx.stroke(major, with: .color(Theme.cyan.opacity(0.13)), lineWidth: 0.7)
        // Scale labels on the left edge
        for (i, t) in ["100", "50", "0"].enumerated() {
            let y = r.height * CGFloat(i) / 2
            ctx.draw(Text(t).font(Theme.mono(7)).foregroundColor(Theme.faint),
                     at: CGPoint(x: 3, y: min(max(y, 6), r.height - 6)), anchor: .leading)
        }
        guard values.count > 1 else { return }

        let pts = values.indices.map { i in
            CGPoint(x: xFor(i, width: r.width), y: r.height - 2 - (r.height - 4) * CGFloat(max(0, min(values[i], 1))))
        }

        // Phosphor columns: one per second, fading toward the base
        let colW = max(1.5, r.width / CGFloat(capacity) - 1.6)
        for (i, p) in pts.enumerated() {
            let bar = CGRect(x: p.x - colW / 2, y: p.y, width: colW, height: r.height - p.y)
            let a = hover == nil || hover == i ? 1.0 : 0.45
            ctx.fill(Path(bar), with: .linearGradient(
                Gradient(colors: [color.opacity(0.34 * a), color.opacity(0.02)]),
                startPoint: CGPoint(x: 0, y: p.y), endPoint: CGPoint(x: 0, y: r.height)))
        }

        // Glowing trace
        let curve = monotonePath(pts)
        ctx.stroke(curve, with: .color(color.opacity(0.25)), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        ctx.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))

        // Peak: small triangle above the highest point
        if let pi = values.indices.max(by: { values[$0] < values[$1] }), values[pi] > 0.02 {
            let p = pts[pi]
            var tri = Path()
            tri.move(to: CGPoint(x: p.x, y: p.y - 3)); tri.addLine(to: CGPoint(x: p.x - 3, y: p.y - 8)); tri.addLine(to: CGPoint(x: p.x + 3, y: p.y - 8)); tri.closeSubpath()
            ctx.fill(tri, with: .color(Theme.text.opacity(0.8)))
        }

        // Sweep: vertical line at "now" with a halo fading backwards
        let last = pts[pts.count - 1]
        ctx.fill(Path(CGRect(x: last.x - 18, y: 0, width: 18, height: r.height)),
                 with: .linearGradient(Gradient(colors: [color.opacity(0), color.opacity(0.16)]),
                                       startPoint: CGPoint(x: last.x - 18, y: 0), endPoint: CGPoint(x: last.x, y: 0)))
        ctx.stroke(Path { $0.move(to: CGPoint(x: last.x, y: 0)); $0.addLine(to: CGPoint(x: last.x, y: r.height)) },
                   with: .color(color.opacity(0.6)), lineWidth: 1)
        var dot = ctx
        dot.addFilter(.shadow(color: color, radius: 4))
        dot.fill(Path(ellipseIn: CGRect(x: last.x - 3, y: last.y - 3, width: 6, height: 6)), with: .color(color))

        // Crosshair on hover
        if let h = hover, pts.indices.contains(h) {
            let p = pts[h]
            ctx.stroke(Path { $0.move(to: CGPoint(x: p.x, y: 0)); $0.addLine(to: CGPoint(x: p.x, y: r.height)) },
                       with: .color(Theme.text.opacity(0.55)), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 4, y: p.y - 4, width: 8, height: 8)), with: .color(ChartInk.surface))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 3, y: p.y - 3, width: 6, height: 6)), with: .color(color))
        }

        ctx.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 4), with: .color(Theme.cyan.opacity(0.16)), lineWidth: 1)
    }
}

// MARK: - Network wave

/// Network as a mirrored wave: download up (cyan), upload down (violet), on a shared scale
/// set by the last minute's peak, with the current readings on the sides.
struct NetWave: View {
    let down: [Double]
    let up: [Double]
    let downNow: Double
    let upNow: Double
    var capacity = 60

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 0) {
                legend("arrow.down", Neon.cyan, L("DOWN", "BAJADA"), "\(formatBytes(downNow))/s")
                Spacer(minLength: 4)
                legend("arrow.up", Neon.purple, L("UP", "SUBIDA"), "\(formatBytes(upNow))/s")
            }
            Canvas { ctx, s in draw(&ctx, s) }
                .help(L("Peak in the last minute", "Pico del último minuto") + ": ↓ \(formatBytes(down.max() ?? 0))/s · ↑ \(formatBytes(up.max() ?? 0))/s")
        }
    }

    private func legend(_ icon: String, _ color: Color, _ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 7.5, weight: .bold)).foregroundStyle(color)
                Text(label).font(Theme.mono(7.5)).tracking(0.8).foregroundStyle(Theme.faint)
            }
            Text(value).font(Theme.mono(9.5, .semibold)).foregroundStyle(Theme.text).lineLimit(1).fixedSize()
        }
    }

    private func draw(_ ctx: inout GraphicsContext, _ s: CGSize) {
        let r = CGRect(origin: .zero, size: s)
        ctx.fill(Path(roundedRect: r, cornerRadius: 4), with: .color(Color.black.opacity(0.28)))
        let mid = r.midY
        ctx.stroke(Path { $0.move(to: CGPoint(x: 0, y: mid)); $0.addLine(to: CGPoint(x: r.width, y: mid)) },
                   with: .color(Theme.cyan.opacity(0.22)), lineWidth: 0.7)
        // Square-root scale: peaks don't flatten normal traffic
        let peak = max((down + up).max() ?? 0, 1)
        func h(_ v: Double) -> CGFloat { (mid - 2) * CGFloat((max(v, 0) / peak).squareRoot()) }
        let colW = max(1.2, r.width / CGFloat(capacity) - 1.2)
        func draw(_ arr: [Double], _ color: Color, upward: Bool) {
            var p = Path()
            for (i, v) in arr.enumerated() {
                let slot = i + (capacity - arr.count)
                let x = r.width * (CGFloat(slot) + 0.5) / CGFloat(capacity)
                let hh = max(0.6, h(v))
                p.addRect(CGRect(x: x - colW / 2, y: upward ? mid - hh : mid, width: colW, height: hh))
            }
            var g = ctx
            g.addFilter(.shadow(color: color.opacity(0.7), radius: 2.5))
            g.fill(p, with: .color(color.opacity(0.85)))
        }
        draw(down, Neon.cyan, upward: true)
        draw(up, Neon.purple, upward: false)
        ctx.stroke(Path(roundedRect: r.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 4), with: .color(Theme.cyan.opacity(0.16)), lineWidth: 1)
    }
}

// MARK: - Battery

/// A 10-cell battery that lights up, with its state beside it.
struct BatteryCells: View {
    let info: BatteryInfo

    var body: some View {
        let color: Color = info.percent <= 20 && !info.onAC ? Theme.critical : info.percent <= 40 && !info.onAC ? Theme.warning : Theme.good
        let lit = Int((Double(info.percent) / 10).rounded(.up))
        HStack(spacing: 7) {
            HStack(spacing: 2) {
                ForEach(0..<10, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 1)
                        .fill(i < lit ? color : color.opacity(0.12))
                        .frame(width: 5, height: 11)
                        .shadow(color: i < lit ? color.opacity(0.7) : .clear, radius: 2)
                }
                RoundedRectangle(cornerRadius: 1).fill(Theme.faint).frame(width: 2, height: 5)
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(info.charging ? L("CHARGING", "CARGANDO") : info.onAC ? L("PLUGGED IN", "ENCHUFADO") : L("BATTERY", "BATERÍA"))
                    .font(Theme.mono(7.5)).tracking(0.8).foregroundStyle(Theme.faint)
                HStack(spacing: 3) {
                    if info.charging { Image(systemName: "bolt.fill").font(.system(size: 8)).foregroundStyle(color) }
                    Text("\(info.percent) %").font(Theme.mono(10, .semibold)).foregroundStyle(Theme.text)
                }
            }
        }
    }
}
