import SwiftUI

/// CPU chart of the last 60 s: glowing line, grid at 50 %, end dot with its value
/// and a crosshair tooltip on hover.
struct Sparkline: View {
    let values: [Double]   // 0...1, oldest to newest (one per second)

    var body: some View {
        let color = levelColor(values.last ?? 0)
        LineChart(
            points: values.enumerated().map { i, v in
                let ago = values.count - 1 - i
                return LinePoint(id: i, value: v, title: ago == 0 ? L("now", "ahora") : L("\(ago) s ago", "hace \(ago) s"))
            },
            color: color,
            ticks: { _, _ in [0, 1] },
            tickText: { "\(Int($0 * 100))%" },
            valueText: { "\(Int(($0 * 100).rounded())) %" },
            showAxis: false,
            gridAt: [0, 0.5, 1])
    }
}
