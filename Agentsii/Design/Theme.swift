import SwiftUI
import UIKit

extension UIColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: alpha)
    }
}

extension Color {
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

/// Premium black + gold palette, adaptive for light mode.
enum Palette {
    static let bg = Color(light: 0xF6F4EF, dark: 0x09090B)
    static let bgRaised = Color(light: 0xEFEBE2, dark: 0x111114)
    static let card = Color(light: 0xFFFFFF, dark: 0x151518)
    static let cardHi = Color(light: 0xFBF9F5, dark: 0x1C1C21)
    static let stroke = Color(light: 0xE3DDD1, dark: 0x27272D)
    static let text = Color(light: 0x0E0C0A, dark: 0xF4F1EA)
    static let muted = Color(light: 0x5E5850, dark: 0x9C968C)
    static let faint = Color(light: 0x8F887D, dark: 0x6C675F)
    static let gold = Color(light: 0x8E6210, dark: 0xE2B25A)
    static let goldDeep = Color(light: 0x6E4A08, dark: 0xB9852C)
    static let onGold = Color(light: 0xFFFFFF, dark: 0x140F06)
    static let danger = Color(light: 0xB8261E, dark: 0xFF6B5E)
    static let success = Color(light: 0x1C7A4B, dark: 0x52D68E)
    static let userBubble = Color(light: 0x1A1712, dark: 0x24211C)
    static let onUserBubble = Color(light: 0xF8F4EA, dark: 0xF4F1EA)

    static let tints: [Color] = [
        Color(light: 0x8E6210, dark: 0xE2B25A), // gold
        Color(light: 0x1F6FB2, dark: 0x6CB4FF), // blue
        Color(light: 0x2E7D5B, dark: 0x5DD3A0), // green
        Color(light: 0xA2386B, dark: 0xF27BB5), // rose
        Color(light: 0x6246B8, dark: 0xA996FF), // violet
        Color(light: 0x8A5A2B, dark: 0xD9A066), // amber (supervisor)
    ]
    static func tint(_ i: Int?) -> Color { tints[abs(i ?? 0) % tints.count] }
}

extension Font {
    /// IBM Plex Sans Arabic, scaled with Dynamic Type.
    static func plex(_ size: CGFloat, _ weight: Font.Weight = .regular, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(plexName(weight), size: size, relativeTo: style)
    }

    static func plexName(_ weight: Font.Weight) -> String {
        switch weight {
        case .bold, .heavy, .black: return "IBMPlexSansArabic-Bold"
        case .semibold: return "IBMPlexSansArabic-SemiBold"
        case .medium: return "IBMPlexSansArabic-Medium"
        default: return "IBMPlexSansArabic-Regular"
        }
    }
}

enum Appearance {
    static func configure() {
        let title = UIFont(name: "IBMPlexSansArabic-SemiBold", size: 17) ?? .systemFont(ofSize: 17, weight: .semibold)
        let large = UIFont(name: "IBMPlexSansArabic-Bold", size: 32) ?? .systemFont(ofSize: 32, weight: .bold)
        let nav = UINavigationBar.appearance()
        nav.titleTextAttributes = [.font: title]
        nav.largeTitleTextAttributes = [.font: large]
        let barButton = UIBarButtonItem.appearance()
        let small = UIFont(name: "IBMPlexSansArabic-Medium", size: 16) ?? .systemFont(ofSize: 16)
        barButton.setTitleTextAttributes([.font: small], for: .normal)
        let tab = UITabBarItem.appearance()
        let tabFont = UIFont(name: "IBMPlexSansArabic-Medium", size: 10) ?? .systemFont(ofSize: 10)
        tab.setTitleTextAttributes([.font: tabFont], for: .normal)
        UISegmentedControl.appearance().setTitleTextAttributes([.font: UIFont(name: "IBMPlexSansArabic-Medium", size: 13) ?? .systemFont(ofSize: 13)], for: .normal)
    }
}

// MARK: - Motion

enum Motion {
    static let snappy = Animation.spring(response: 0.32, dampingFraction: 0.86)
    static let soft = Animation.spring(response: 0.45, dampingFraction: 0.9)
    static let press = Animation.spring(response: 0.22, dampingFraction: 0.7)
}

/// Responds on touch-down with a subtle scale; interruptible spring.
struct PressableStyle: ButtonStyle {
    var scale: CGFloat = 0.97
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

struct GoldButtonStyle: ButtonStyle {
    var compact = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.plex(compact ? 15 : 17, .semibold))
            .foregroundStyle(Palette.onGold)
            .padding(.vertical, compact ? 10 : 15)
            .padding(.horizontal, compact ? 16 : 22)
            .frame(maxWidth: compact ? nil : .infinity)
            .background(
                LinearGradient(colors: [Palette.gold, Palette.goldDeep], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: compact ? 14 : 18, style: .continuous)
            )
            .shadow(color: Palette.gold.opacity(0.25), radius: configuration.isPressed ? 4 : 14, y: configuration.isPressed ? 2 : 8)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

struct GhostButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.plex(15, .medium))
            .foregroundStyle(Palette.text)
            .padding(.vertical, 10).padding(.horizontal, 14)
            .background(Palette.cardHi, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 0.75))
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(Motion.press, value: configuration.isPressed)
    }
}

// MARK: - Surfaces

struct AppBackground: View {
    var body: some View {
        ZStack {
            Palette.bg
            RadialGradient(colors: [Palette.gold.opacity(0.10), .clear], center: .init(x: 0.5, y: -0.05), startRadius: 10, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}

struct CardBackground: ViewModifier {
    var radius: CGFloat = 20
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Palette.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.stroke, lineWidth: 0.75))
    }
}

struct GlassSurface: ViewModifier {
    var radius: CGFloat
    @ViewBuilder
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .rect(cornerRadius: radius))
        } else {
            content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.stroke.opacity(0.8), lineWidth: 0.75))
        }
        #else
        content.background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(Palette.stroke.opacity(0.8), lineWidth: 0.75))
        #endif
    }
}

extension View {
    func card(radius: CGFloat = 20, padding: CGFloat = 16) -> some View { modifier(CardBackground(radius: radius, padding: padding)) }
    func glass(radius: CGFloat = 24) -> some View { modifier(GlassSurface(radius: radius)) }
}

// MARK: - Small components

struct AgentAvatar: View {
    var symbol: String
    var tint: Int?
    var size: CGFloat = 40
    var body: some View {
        let color = Palette.tint(tint)
        RoundedRectangle(cornerRadius: size * 0.32, style: .continuous)
            .fill(LinearGradient(colors: [color.opacity(0.32), color.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .overlay(RoundedRectangle(cornerRadius: size * 0.32, style: .continuous).strokeBorder(color.opacity(0.45), lineWidth: 0.75))
            .overlay(Image(systemName: symbol).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(color))
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct BrandMark: View {
    var size: CGFloat = 64
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(LinearGradient(colors: [Color(light: 0x1B1813, dark: 0x1B1813), Color(light: 0x0A0A0C, dark: 0x0A0A0C)], startPoint: .top, endPoint: .bottom))
            Canvas { ctx, s in
                let w = s.width
                let nodes = [CGPoint(x: w * 0.5, y: w * 0.29), CGPoint(x: w * 0.29, y: w * 0.64), CGPoint(x: w * 0.71, y: w * 0.64)]
                var path = Path()
                path.move(to: nodes[0]); path.addLine(to: nodes[1]); path.addLine(to: nodes[2]); path.closeSubpath()
                let gold = Color(light: 0xE2B25A, dark: 0xE2B25A)
                ctx.stroke(path, with: .color(gold), lineWidth: w * 0.035)
                for n in nodes {
                    let r = w * 0.09
                    let rect = CGRect(x: n.x - r, y: n.y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(Color(light: 0x141210, dark: 0x141210)))
                    ctx.stroke(Path(ellipseIn: rect), with: .color(gold), lineWidth: w * 0.03)
                }
                let c = w * 0.07
                ctx.fill(Path(ellipseIn: CGRect(x: w * 0.5 - c, y: w * 0.54 - c, width: c * 2, height: c * 2)), with: .color(gold))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: Color(light: 0xE2B25A, dark: 0xE2B25A).opacity(0.25), radius: size * 0.25, y: size * 0.08)
        .accessibilityHidden(true)
    }
}

struct Pill: View {
    var text: String
    var symbol: String?
    var tint: Color = Palette.muted
    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).font(.system(size: 10, weight: .semibold)) }
            Text(text).font(.plex(11, .medium, relativeTo: .caption)).lineLimit(1)
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .background(tint.opacity(0.12), in: Capsule())
    }
}

struct SectionTitle: View {
    var text: String
    var trailing: AnyView?
    init(_ text: String, trailing: AnyView? = nil) { self.text = text; self.trailing = trailing }
    var body: some View {
        HStack {
            Text(text).font(.plex(13, .semibold, relativeTo: .footnote)).foregroundStyle(Palette.muted)
            Spacer()
            trailing
        }
        .padding(.horizontal, 4)
    }
}

struct ToastView: View {
    var text: String
    var body: some View {
        Text(text)
            .font(.plex(14, .medium))
            .foregroundStyle(Palette.text)
            .padding(.horizontal, 16).padding(.vertical, 10)
            .glass(radius: 18)
            .shadow(color: .black.opacity(0.2), radius: 12, y: 6)
    }
}

extension Date {
    var relativeLabel: String {
        let f = RelativeDateTimeFormatter()
        f.locale = Locale(identifier: currentLang == .ar ? "ar" : "en")
        f.unitsStyle = .short
        return f.localizedString(for: self, relativeTo: Date())
    }
}
