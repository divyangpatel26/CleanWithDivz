import SwiftUI

/// Gradient capsule used for the primary action of each screen.
struct PrimaryButtonStyle: ButtonStyle {
    var colors: [Color] = [Theme.blue, Theme.purple]
    var large = false

    func makeBody(configuration: Configuration) -> some View {
        PrimaryButtonBody(configuration: configuration, colors: colors, large: large)
    }

    private struct PrimaryButtonBody: View {
        let configuration: ButtonStyleConfiguration
        let colors: [Color]
        let large: Bool
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: large ? 15 : 13, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.horizontal, large ? 26 : 18)
                .padding(.vertical, large ? 12 : 8)
                .background(Capsule().fill(Theme.gradient(colors)))
                .shadow(color: (colors.last ?? Theme.blue).opacity(isEnabled ? 0.35 : 0), radius: 8, y: 3)
                .opacity(isEnabled ? 1 : 0.45)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
                .contentShape(Capsule())
        }
    }
}

/// Quiet capsule for secondary actions.
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        SecondaryButtonBody(configuration: configuration)
    }

    private struct SecondaryButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .font(.system(size: 13, weight: .medium))
                .padding(.horizontal, 14)
                .padding(.vertical, 7)
                .background(Capsule().fill(Color.primary.opacity(configuration.isPressed ? 0.14 : 0.07)))
                .opacity(isEnabled ? 1 : 0.45)
                .contentShape(Capsule())
        }
    }
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.3, dampingFraction: 0.6), value: configuration.isPressed)
    }
}
