import SwiftUI
import FloewCore

/// Sleek miniature macOS menu bar spotlight used inside `FirstLaunchView`.
///
/// Highlights Floew's menu bar icon and shows an anchored mini popover callout
/// with a top caret directly beneath it, visually teaching where Floew lives.
struct MenuBarIllustration: View {
    var language: AppLanguage = .english
    private static let accentBlue = Color(red: 0.145, green: 0.455, blue: 0.955)

    var body: some View {
        // Miniature macOS menu bar strip with caret callout anchored directly
        // to the center of Floew's highlighted status icon.
        HStack(spacing: 10) {
            HStack(spacing: 10) {
                Text("Floew")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(.primary.opacity(0.92))
                Text("File")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(0.75))
                Text("Edit")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(0.75))
                Text("Window")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(0.75))
            }

            Spacer()

            HStack(spacing: 9) {
                // Highlighted Floew menu bar icon (where the popover anchors)
                ZStack {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Self.accentBlue.opacity(0.26))
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .stroke(Self.accentBlue.opacity(0.75), lineWidth: 1)
                        )
                        .frame(width: 28, height: 20)

                    Image("MenuBarIcon")
                        .renderingMode(.template)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 18, height: 13)
                        .foregroundStyle(.primary)
                }
                .overlay(alignment: .top) {
                    VStack(spacing: 0) {
                        MiniPopoverCaret()
                            .fill(Color.primary.opacity(0.1))
                            .overlay(
                                MiniPopoverCaret()
                                    .stroke(Color.primary.opacity(0.15), lineWidth: 0.75)
                            )
                            .frame(width: 14, height: 7)
                            .offset(y: 0.5)

                        HStack(spacing: 6) {
                            Circle()
                                .fill(Self.accentBlue)
                                .frame(width: 6, height: 6)
                            Text(language.t("Click here anytime", id: "Klik di sini kapan saja"))
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.primary.opacity(0.92))
                        }
                        .fixedSize()
                        .padding(.horizontal, 11)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(0.085))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .stroke(Color.primary.opacity(0.13), lineWidth: 0.75)
                        )
                    }
                    .offset(y: 27)
                }

                Image(systemName: "wifi")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary.opacity(0.8))
                Image(systemName: "battery.100")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary.opacity(0.8))
                Text("9:41")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary.opacity(0.85))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 30)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.075))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(Color.primary.opacity(0.11), lineWidth: 0.75)
        )
        .padding(.bottom, 36)
    }
}

private struct MiniPopoverCaret: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        p.addQuadCurve(
            to: CGPoint(x: rect.midX, y: rect.minY),
            control: CGPoint(x: rect.midX - 2, y: rect.maxY)
        )
        p.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY),
            control: CGPoint(x: rect.midX + 2, y: rect.maxY)
        )
        p.closeSubpath()
        return p
    }
}

#Preview {
    MenuBarIllustration()
        .padding(24)
        .frame(width: 500)
}
