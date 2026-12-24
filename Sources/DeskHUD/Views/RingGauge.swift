import SwiftUI

func levelColor(_ v: Double) -> Color {
    if v > 0.9 { return Theme.remainingColor(0) }
    if v > 0.7 { return Theme.remainingColor(30) }
    return Theme.remainingColor(100)
}

struct RingGauge: View {
    let title: String
    let value: Double        // 0...1
    let center: String
    let caption: String

    var body: some View {
        VStack(spacing: 5) {
            ZStack {
                Circle().stroke(levelColor(value).opacity(0.16), lineWidth: 5)
                Circle()
                    .trim(from: 0, to: max(0.001, min(value, 1)))
                    .stroke(levelColor(value), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: levelColor(value).opacity(0.5), radius: 3)
                Text(center).font(Theme.mono(11.5, .semibold)).foregroundStyle(Theme.text)
            }
            .frame(width: 52, height: 52)
            Text(title.uppercased()).font(Theme.mono(9.5, .semibold)).tracking(1.2).foregroundStyle(Theme.text)
            Text(caption).font(Theme.mono(8.5)).foregroundStyle(Theme.faint).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}
