// OpenFoodJournal — shared primary text-only pill
// AGPL-3.0 License
import SwiftUI

/// Solid accent capsule with a plain text label — no icon, emoji, or glyph.
struct OFJPrimaryPillButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.ofjAccentTheme) private var accentTheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: OFJLayout.primaryPillHeight)
            .background {
                Capsule()
                    .fill(accentTheme.accentColor)
                    .overlay { Capsule().fill(.black.opacity(configuration.isPressed ? 0.12 : 0)) }
                    .shadow(color: accentTheme.accentColor.opacity(0.22), radius: 9, y: 6)
            }
            .contentShape(Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(isEnabled ? 1 : 0.6)
            .animation(.timingCurve(0.23, 1, 0.32, 1, duration: 0.14), value: configuration.isPressed)
    }
}
