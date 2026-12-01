// OpenFoodJournal — Assistant composer text view (Preview/Debug)
// AGPL-3.0 License
//
// The motion composer's message field is a native UITextView so its system
// edit menu can offer "Save as Prompt" for the exact selected range. SwiftUI's
// TextField exposes neither the edit menu nor UTF-16 selection ranges. The
// view keeps standard UIKit editing: emoji and marked text, multiline caret
// movement, clipboard, undo, Writing Tools, and hardware keyboards.

import SwiftUI
import UIKit

/// Inserts saved prompts at the live caret so the insertion joins the text
/// view's own undo stack instead of replacing the draft wholesale.
@MainActor
final class AssistantComposerTextController {
    fileprivate weak var textView: UITextView?
    fileprivate var onTextChange: ((String) -> Void)?

    /// Returns false when no text view is on screen; callers then fall back
    /// to `AssistantPromptInsertion` on the draft string.
    @discardableResult
    func insert(_ prompt: String) -> Bool {
        guard let textView else { return false }
        let draft = textView.text ?? ""
        let length = (draft as NSString).length
        let selection = textView.selectedRange
        let anchor = min(max(0, NSMaxRange(selection)), length)
        let prefix = (draft as NSString).substring(to: anchor)
        let inserted = AssistantPromptInsertion.separatorBefore(prompt, after: prefix) + prompt
        guard let position = textView.position(from: textView.beginningOfDocument, offset: anchor),
              let range = textView.textRange(from: position, to: position)
        else { return false }
        textView.replace(range, withText: inserted)
        onTextChange?(textView.text ?? "")
        textView.scrollRangeToVisible(textView.selectedRange)
        return true
    }
}

struct AssistantComposerTextView: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool
    var placeholder: String
    var tint: UIColor
    /// nil for the regular draft; changes at every temporary session boundary.
    var conversationIdentity: UUID? = nil
    var maximumLines = 5
    var controller: AssistantComposerTextController?
    /// Nil hides the Save as Prompt action (for example while streaming).
    var onSavePrompt: ((String) -> Void)?

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView(usingTextLayoutManager: true)
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.font = .preferredFont(forTextStyle: .body)
        view.adjustsFontForContentSizeCategory = true
        view.textColor = .label
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        view.alwaysBounceVertical = false
        view.keyboardDismissMode = .none
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.text = text
        view.accessibilityIdentifier = "assistant.input"
        view.accessibilityLabel = "Message"
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        if context.coordinator.parent.conversationIdentity != conversationIdentity {
            // An IME may still hold marked text from the previous mode.
            // Finish/resign and replace before publishing the new binding;
            // the old binding's session guard rejects any stale callbacks.
            view.unmarkText()
            view.resignFirstResponder()
            view.text = text
            // UIKit's undo stack belongs to the previous mode, not the
            // restored normal draft. Never let Undo recover temporary text.
            view.undoManager?.removeAllActions()
            view.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        }
        context.coordinator.parent = self
        // Never overwrite text while the keyboard is composing marked text
        // (Japanese, Chinese, Korean input), or the composition is lost.
        if view.markedTextRange == nil, view.text != text {
            view.text = text
            let end = (text as NSString).length
            view.selectedRange = NSRange(location: end, length: 0)
        }
        if view.tintColor != tint { view.tintColor = tint }
        controller?.textView = view
        controller?.onTextChange = { [weak coordinator = context.coordinator] value in
            coordinator?.publish(value)
        }
        context.coordinator.refreshAccessibilityActions(on: view)
        context.coordinator.updateScrolling(view, maximumLines: maximumLines)

        context.coordinator.applyFocusRequest(to: view)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let proposed = proposal.width ?? 280
        let width = proposed.isFinite && proposed > 0 ? proposed : 280
        let fitting = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        let lineHeight = uiView.font?.lineHeight ?? 22
        let cap = Self.maximumHeight(lineHeight: lineHeight, lines: maximumLines)
        return CGSize(width: width, height: ceil(min(max(fitting.height, lineHeight), cap)))
    }

    static func maximumHeight(lineHeight: CGFloat, lines: Int) -> CGFloat {
        ceil(lineHeight * CGFloat(max(1, lines)))
    }

    /// The text to save for the menu's ranges, or nil when nothing savable
    /// is selected. Multiple ranges (bidirectional selections) use their
    /// union, matching UIKit's single-range fallback.
    static func promptText(in text: String, ranges: [NSRange]) -> String? {
        let nonEmpty = ranges.filter { $0.length > 0 }
        guard let first = nonEmpty.first else { return nil }
        let union = nonEmpty.dropFirst().reduce(first) { NSUnionRange($0, $1) }
        guard let range = Range(union, in: text) else { return nil }
        let selected = String(text[range])
        return AssistantSavedPrompt.isSavable(selected) ? selected : nil
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: AssistantComposerTextView

        // UIKit can resign the field before SwiftUI has rendered the outside
        // tap. An unrelated render must not turn that dismissal into a request
        // to focus the field again.
        private var lastFocus: Bool?

        func applyFocusRequest(to view: UITextView) {
            let requested = parent.isFocused
            guard lastFocus != requested else { return }
            lastFocus = requested
            guard view.isFirstResponder != requested else { return }
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, view.window != nil,
                      self.lastFocus == requested, self.parent.isFocused == requested,
                      view.isFirstResponder != requested else { return }
                if requested { view.becomeFirstResponder() } else { view.resignFirstResponder() }
            }
        }

        init(parent: AssistantComposerTextView) {
            self.parent = parent
        }

        func publish(_ value: String) {
            if parent.text != value { parent.text = value }
        }

        func textViewDidChange(_ textView: UITextView) {
            publish(textView.text ?? "")
            updateScrolling(textView, maximumLines: parent.maximumLines)
        }

        func textViewDidChangeSelection(_ textView: UITextView) {
            refreshAccessibilityActions(on: textView)
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            lastFocus = true
            if !parent.isFocused { parent.isFocused = true }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            lastFocus = false
            if parent.isFocused { parent.isFocused = false }
        }

        func textView(
            _ textView: UITextView,
            editMenuForTextInRanges ranges: [NSValue],
            suggestedActions: [UIMenuElement]
        ) -> UIMenu? {
            guard let save = parent.onSavePrompt,
                  let selected = AssistantComposerTextView.promptText(
                      in: textView.text ?? "",
                      ranges: ranges.map(\.rangeValue)
                  )
            else { return nil }
            let action = UIAction(
                title: "Save as Prompt",
                image: UIImage(systemName: "text.badge.plus")
            ) { _ in save(selected) }
            action.accessibilityIdentifier = "assistant.input.save-prompt"
            // Leading position keeps the action on the first page of the
            // horizontal menu instead of behind its overflow arrow.
            return UIMenu(children: [action] + suggestedActions)
        }

        /// Scrolling turns on only past the line cap so short drafts grow
        /// the composer instead of scrolling inside it.
        func updateScrolling(_ textView: UITextView, maximumLines: Int) {
            let width = textView.bounds.width
            guard width > 0 else { return }
            let lineHeight = textView.font?.lineHeight ?? 22
            let fitting = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
            let shouldScroll = fitting > AssistantComposerTextView.maximumHeight(lineHeight: lineHeight, lines: maximumLines) + 0.5
            if textView.isScrollEnabled != shouldScroll {
                textView.isScrollEnabled = shouldScroll
                if shouldScroll { textView.scrollRangeToVisible(textView.selectedRange) }
            }
        }

        /// VoiceOver and Switch Control reach Save as Prompt through custom
        /// actions, since the edit menu needs a touch selection gesture.
        func refreshAccessibilityActions(on textView: UITextView) {
            guard let save = parent.onSavePrompt else {
                textView.accessibilityCustomActions = nil
                return
            }
            let text = textView.text ?? ""
            var actions: [UIAccessibilityCustomAction] = []
            if let selected = AssistantComposerTextView.promptText(in: text, ranges: [textView.selectedRange]) {
                actions.append(UIAccessibilityCustomAction(name: "Save Selection as Prompt") { _ in
                    save(selected)
                    return true
                })
            }
            if AssistantSavedPrompt.isSavable(text) {
                actions.append(UIAccessibilityCustomAction(name: "Save Message as Prompt") { _ in
                    save(text)
                    return true
                })
            }
            textView.accessibilityCustomActions = actions.isEmpty ? nil : actions
        }
    }
}
