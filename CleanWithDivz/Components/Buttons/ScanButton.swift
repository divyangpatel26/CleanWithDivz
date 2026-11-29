import SwiftUI

/// The large animated circular button at the heart of Smart Scan.
struct ScanButton: View {
    enum Mode: Equatable {
        case idle
        case scanning(progress: Double)
    }

    let mode: Mode
    let title: String
    /// `nil` renders the button as a non-interactive progress display.
    var action: (() -> Void)?

    @State private var breathe = false
    @State private var rotation = 0.0

    private var progress: Double? {
        if case .scanning(let value) = mode { return value }
        return nil
    }

    var body: some View {
        Group {
            if let action {
                Button(action: action) { face }
                    .buttonStyle(PressableButtonStyle())
                    .keyboardShortcut(.defaultAction)
            } else {
                face
            }
        }
        .accessibilityLabel(progress.map { "\(title), \(Int($0 * 100)) percent" } ?? title)
        .onAppear {
            withAnimation(.easeInOut(duration: 2.2).repeatForever(autoreverses: true)) { breathe = true }
            withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) { rotation = 360 }
        }
    }

    private var face: some View {
        ZStack {
            Circle()
                .fill(Theme.brandGradient)
                .frame(width: 250, height: 250)
                .opacity(breathe ? 0.10 : 0.22)
                .scaleEffect(breathe ? 1.06 : 0.94)
                .blur(radius: 8)

            Circle()
                .fill(Theme.brandGradient)
                .frame(width: 184, height: 184)
                .shadow(color: Theme.blue.opacity(0.45), radius: 26, y: 12)
                .overlay(
                    Circle()
                        .fill(LinearGradient(colors: [.white.opacity(0.38), .clear], startPoint: .top, endPoint: .center))
                        .padding(6)
                )

            if let progress {
                Circle()
                    .stroke(Color.white.opacity(0.22), lineWidth: 6)
                    .frame(width: 204, height: 204)
                Circle()
                    .trim(from: 0, to: max(0.005, progress))
                    .stroke(Color.white, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .frame(width: 204, height: 204)
                    .rotationEffect(.degrees(-90))
                    .animation(.easeOut(duration: 0.35), value: progress)
                Circle()
                    .trim(from: 0, to: 0.18)
                    .stroke(AngularGradient(colors: [.white.opacity(0), .white.opacity(0.9)], center: .center),
                            style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 222, height: 222)
                    .rotationEffect(.degrees(rotation))
            }

            VStack(spacing: 4) {
                if let progress {
                    Text("\(Int(progress * 100))%")
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                        .monospacedDigit()
                    Text(title).font(.system(size: 13, weight: .semibold)).opacity(0.85)
                } else {
                    Image(systemName: "sparkles").font(.system(size: 30, weight: .semibold))
                    Text(title).font(.system(size: 24, weight: .bold, design: .rounded))
                }
            }
            .foregroundStyle(.white)
        }
        .frame(width: 260, height: 260)
        .contentShape(Circle())
    }
}
