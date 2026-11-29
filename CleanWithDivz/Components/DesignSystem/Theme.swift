import SwiftUI

/// Design tokens: palette (blue / purple / cyan / white / neutral grey), radii, spacing and type.
enum Theme {
    static let blue = Color(red: 0.231, green: 0.447, blue: 0.965)
    static let purple = Color(red: 0.557, green: 0.361, blue: 0.949)
    static let cyan = Color(red: 0.118, green: 0.741, blue: 0.918)
    static let indigo = Color(red: 0.384, green: 0.396, blue: 0.945)
    static let teal = Color(red: 0.149, green: 0.776, blue: 0.773)
    static let success = Color(red: 0.204, green: 0.749, blue: 0.494)
    static let warning = Color(red: 0.965, green: 0.620, blue: 0.188)
    static let danger = Color(red: 0.918, green: 0.329, blue: 0.392)
    static let neutral = Color(nsColor: .systemGray)

    static let brandColors = [cyan, blue, purple]
    static let brandGradient = gradient(brandColors)
    static let dangerColors = [Color(red: 0.98, green: 0.45, blue: 0.45), danger]

    static func gradient(_ colors: [Color]) -> LinearGradient {
        LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static let corner: CGFloat = 16
    static let smallCorner: CGFloat = 10
    static let pagePadding: CGFloat = 28
}

enum Spacing {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
}

extension Font {
    static let heroTitle = Font.system(size: 30, weight: .bold, design: .rounded)
    static let pageTitle = Font.system(size: 22, weight: .bold, design: .rounded)
    static let sectionTitle = Font.system(size: 15, weight: .semibold, design: .rounded)
    static let metric = Font.system(size: 26, weight: .bold, design: .rounded)
    static let metricSmall = Font.system(size: 17, weight: .semibold, design: .rounded)
}

struct CardModifier: ViewModifier {
    var padding: CGFloat
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .fill(scheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.88))
            )
            .overlay(
                RoundedRectangle(cornerRadius: Theme.corner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.09 : 0.06), lineWidth: 1)
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.25 : 0.05), radius: 12, y: 4)
    }
}

extension View {
    func card(padding: CGFloat = Spacing.l) -> some View { modifier(CardModifier(padding: padding)) }
}

/// Subtle tinted backdrop that gives each feature its own colour identity.
struct FeatureBackground: View {
    var tint: Color
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(colors: [tint.opacity(scheme == .dark ? 0.20 : 0.11), .clear],
                           center: .topTrailing, startRadius: 10, endRadius: 760)
            RadialGradient(colors: [Theme.purple.opacity(scheme == .dark ? 0.10 : 0.05), .clear],
                           center: .bottomLeading, startRadius: 10, endRadius: 620)
        }
        .ignoresSafeArea()
    }
}

struct GradientIcon: View {
    let symbol: String
    var colors: [Color] = Theme.brandColors
    var size: CGFloat = 28

    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.48, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                    .fill(Theme.gradient(colors))
            )
            .shadow(color: (colors.last ?? Theme.blue).opacity(0.28), radius: 3, y: 1)
    }
}

/// Page header shared by every feature.
struct FeatureHeader<Trailing: View>: View {
    let item: SidebarItem
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            GradientIcon(symbol: item.symbol, colors: item.colors, size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.pageTitle)
                Text(subtitle).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, Theme.pagePadding)
        .padding(.top, 20)
        .padding(.bottom, 14)
    }
}

extension FeatureHeader where Trailing == EmptyView {
    init(item: SidebarItem, title: String, subtitle: String) {
        self.init(item: item, title: title, subtitle: subtitle) { EmptyView() }
    }
}
