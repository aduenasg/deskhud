import SwiftUI

/// Shared retro-futuristic style: an 80s HUD screen — night blue, scanlines, reticle corners,
/// terminal type and a magenta→cyan edge. Data colors follow the validated palette;
/// the "neon" lives in the frame, not in the numbers.
enum Theme {
    static let radius: CGFloat = 10
    static let padding: CGFloat = 16

    // Inks (cool phosphor)
    static let text = Color(red: 0.90, green: 0.95, blue: 1.00)
    static let label = Color(red: 0.62, green: 0.70, blue: 0.80)
    static let faint = Color(red: 0.40, green: 0.46, blue: 0.56)
    static let track = Color(red: 0.55, green: 0.75, blue: 1.00).opacity(0.10)

    // Marco
    static let cyan = Color(red: 0.25, green: 0.90, blue: 1.00)
    static let magenta = Color(red: 1.00, green: 0.25, blue: 0.75)
    static let hairline = cyan.opacity(0.16)
    static let panel = Color(red: 0.35, green: 0.55, blue: 1.00).opacity(0.05)
    static let panelBorder = cyan.opacity(0.10)
    static let night = [Color(red: 0.020, green: 0.024, blue: 0.060), Color(red: 0.050, green: 0.035, blue: 0.095)]

    /// Terminal type for titles, numbers and axes.
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }
    static func number(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font { mono(size, weight) }
    static let axisFont = mono(8.5)

    // Status palette (fixed): good, warning, critical.
    static let good = Color(red: 0.039, green: 0.675, blue: 0.137)
    static let warning = Color(red: 0.984, green: 0.702, blue: 0.082)
    static let critical = Color(red: 0.863, green: 0.235, blue: 0.239)

    /// Status from what is left (0…100).
    static func remainingColor(_ pct: Double) -> Color {
        if pct < 20 { return critical }
        if pct < 50 { return warning }
        return good
    }
}

// MARK: - Widget card

/// Very faint horizontal scanlines.
private struct Scanlines: View {
    var body: some View {
        Canvas { ctx, size in
            var y: CGFloat = 0
            while y < size.height {
                ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(.white.opacity(0.022)))
                y += 3
            }
        }
        .allowsHitTesting(false)
    }
}

/// Reticle brackets in all four corners.
private struct HUDCorners: View {
    var length: CGFloat = 10
    var body: some View {
        Canvas { ctx, s in
            let i: CGFloat = 5, l = length
            var p = Path()
            p.move(to: CGPoint(x: i, y: i + l)); p.addLine(to: CGPoint(x: i, y: i)); p.addLine(to: CGPoint(x: i + l, y: i))
            p.move(to: CGPoint(x: s.width - i - l, y: i)); p.addLine(to: CGPoint(x: s.width - i, y: i)); p.addLine(to: CGPoint(x: s.width - i, y: i + l))
            p.move(to: CGPoint(x: i, y: s.height - i - l)); p.addLine(to: CGPoint(x: i, y: s.height - i)); p.addLine(to: CGPoint(x: i + l, y: s.height - i))
            p.move(to: CGPoint(x: s.width - i - l, y: s.height - i)); p.addLine(to: CGPoint(x: s.width - i, y: s.height - i)); p.addLine(to: CGPoint(x: s.width - i, y: s.height - i - l))
            ctx.stroke(p, with: .color(Theme.cyan.opacity(0.55)), lineWidth: 1.2)
        }
        .allowsHitTesting(false)
    }
}

/// Inside a scalable panel, the panel provides the blur (NSVisualEffectView) at real size.
struct BlurProvidedKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var blurProvidedByPanel: Bool {
        get { self[BlurProvidedKey.self] }
        set { self[BlurProvidedKey.self] = newValue }
    }
}

private struct WidgetChrome: ViewModifier {
    let size: NSSize
    @Environment(\.blurProvidedByPanel) private var blurProvided
    func body(content: Content) -> some View {
        content
            .padding(Theme.padding)
            .frame(width: size.width, height: size.height, alignment: .top)
            .background(
                ZStack {
                    if !blurProvided { VisualEffect() }
                    LinearGradient(colors: Theme.night, startPoint: .top, endPoint: .bottom).opacity(0.86)
                    // Horizon: a low glow, like a synthwave sunset
                    RadialGradient(colors: [Theme.magenta.opacity(0.10), .clear], center: .bottom, startRadius: 0, endRadius: size.width * 0.6)
                    Scanlines()
                }
            )
            .overlay(alignment: .top) {
                LinearGradient(colors: [Theme.magenta.opacity(0), Theme.magenta, Theme.cyan, Theme.cyan.opacity(0)],
                               startPoint: .leading, endPoint: .trailing)
                    .frame(height: 1.5).opacity(0.8)
                    .shadow(color: Theme.cyan.opacity(0.6), radius: 4)
            }
            .overlay(HUDCorners())
            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).strokeBorder(Theme.hairline, lineWidth: 1))
            .environment(\.colorScheme, .dark)
    }
}

extension View {
    func widgetChrome(_ size: NSSize) -> some View { modifier(WidgetChrome(size: size)) }
}

// MARK: - Piezas

/// Icon in an outlined square, like a cockpit indicator.
struct IconTile: View {
    let icon: String
    let tint: Color
    var size: CGFloat = 26

    var body: some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(tint.opacity(0.10))
            .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous).strokeBorder(tint.opacity(0.55), lineWidth: 1))
            .overlay(Image(systemName: icon).font(.system(size: size * 0.48, weight: .semibold)).foregroundStyle(tint))
            .frame(width: size, height: size)
            .shadow(color: tint.opacity(0.35), radius: 5)
    }
}

/// Header: indicator, terminal-style UPPERCASE title, subtitle and something on the right.
struct WidgetHeader<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    let icon: String
    let tint: Color
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(spacing: 10) {
            IconTile(icon: icon, tint: tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title.uppercased()).font(Theme.mono(12, .bold)).tracking(2.4).foregroundStyle(Theme.text)
                if let subtitle {
                    Text(subtitle).font(Theme.mono(9.5)).foregroundStyle(Theme.label).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing()
        }
        .frame(height: 30)
    }
}

extension WidgetHeader where Trailing == EmptyView {
    init(title: String, subtitle: String? = nil, icon: String, tint: Color) {
        self.init(title: title, subtitle: subtitle, icon: icon, tint: tint) { EmptyView() }
    }
}

/// Inner block: thin frame and a terminal-style title prefixed with "▸".
struct Panel<Content: View>: View {
    var title: String? = nil
    var trailing: Text? = nil
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if title != nil || trailing != nil {
                HStack(spacing: 6) {
                    if let title {
                        Text("▸ " + title.uppercased()).tracking(1.2).foregroundStyle(Theme.label)
                    }
                    Spacer(minLength: 4)
                    if let trailing { trailing.foregroundStyle(Theme.label) }
                }
                .font(Theme.mono(9, .medium))
                .lineLimit(1)
            }
            content()
        }
        .padding(11)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Theme.panel))
        .overlay(RoundedRectangle(cornerRadius: 5, style: .continuous).strokeBorder(Theme.panelBorder, lineWidth: 1))
    }
}

/// Outlined rectangular tag (streaks, notices…).
struct Chip: View {
    var icon: String? = nil
    let text: String
    var tint: Color = Theme.label

    var body: some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).foregroundStyle(tint) }
            Text(text.uppercased()).tracking(0.8).foregroundStyle(Theme.text)
        }
        .font(Theme.mono(9.5, .medium))
        .padding(.horizontal, 8).frame(height: 22)
        .background(RoundedRectangle(cornerRadius: 3).fill(tint.opacity(0.08)))
        .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(tint.opacity(0.45), lineWidth: 1))
    }
}

/// A number with its unit and a label below.
struct Stat: View {
    let value: String
    var unit: String = ""
    let label: String
    var size: CGFloat = 16

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value).font(Theme.mono(size, .semibold)).foregroundStyle(Theme.text)
                if !unit.isEmpty { Text(unit).font(Theme.mono(9.5)).foregroundStyle(Theme.label) }
            }
            Text(label.uppercased()).font(Theme.mono(8)).tracking(1).foregroundStyle(Theme.faint)
        }
    }
}
