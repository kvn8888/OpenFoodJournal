// OpenFoodJournal — shared transcript text/shape and native piece-level menus.
import SwiftUI

enum AssistantBubbleStyle {
    static let radius: CGFloat = 20
}

struct AssistantBubbleText: View {
    let text: String
    let isUser: Bool

    var body: some View {
        if isUser {
            Text(text).font(.body).textSelection(.enabled)
        } else {
            Text(ChatBubble.markdown(text)).font(.body).textSelection(.enabled)
        }
    }
}

extension View {
    func assistantBubbleInsets() -> some View {
        padding(.horizontal, 14).padding(.vertical, 10)
    }

    func assistantGlassBubble(isUser: Bool) -> some View {
        assistantBubbleInsets()
            .glassEffect(isUser ? .regular.tint(.blue.opacity(0.35)) : .regular,
                         in: .rect(cornerRadius: AssistantBubbleStyle.radius))
    }
}

/// One native long-press preview for each visible piece, never a full-width
/// alignment row or a whole group of photos + text.
struct ChatBubbleMenu: ViewModifier {
    let cornerRadius: CGFloat
    var style: RoundedCornerStyle = .circular
    let menu: (() -> AnyView)?

    @ViewBuilder func body(content: Content) -> some View {
        if let menu {
            content
                .contentShape(.contextMenuPreview, RoundedRectangle(cornerRadius: cornerRadius, style: style))
                .contextMenu { menu() }
        } else {
            content
        }
    }
}
