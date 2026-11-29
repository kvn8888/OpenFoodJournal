// OpenFoodJournal — Modular Hub Settings: shared building blocks
// AGPL-3.0 License
//
// Native SwiftUI equivalents of the approved prototype's page scaffold,
// hairline-bordered 28 pt modules, 56 pt rows, uppercase headers, chips,
// pills and filled fields. Controls stay native (Toggle, Picker, DatePicker,
// Link) so VoiceOver, Dynamic Type and keyboard behavior come for free.

import SwiftUI

// MARK: - Page

/// Scroll page on the hub canvas. The root uses the native collapsing large
/// title; every other page uses an inline title like the prototype.
struct SettingsHubPage<Content: View>: View {
    let title: String
    var largeTitle = false
    @ViewBuilder var content: Content
    @Environment(\.settingsHubEmbeddedPage) private var isEmbedded

    var body: some View {
        if isEmbedded {
            // iPad split detail column: same modules, own heading, and the
            // index keeps the navigation bar title.
            scroll {
                Text(title)
                    .font(.largeTitle.bold())
                    .accessibilityAddTraits(.isHeader)
                    .padding(.top, 8)
                    .accessibilityIdentifier("settings.split.title")
            }
        } else {
            scroll { EmptyView() }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(largeTitle ? .large : .inline)
        }
    }

    private func scroll<Heading: View>(@ViewBuilder heading: () -> Heading) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: SettingsHubMetrics.moduleSpacing) {
                heading()
                content
            }
            .padding(.horizontal, SettingsHubMetrics.pageGutter)
            .padding(.top, largeTitle ? 2 : 12)
            .padding(.bottom, 44)
            // Readable form width on a wide iPad canvas; no effect on iPhone.
            .frame(maxWidth: OFJSelectionMetrics.readableWidth, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(SettingsHubColor.canvas.ignoresSafeArea())
        .foregroundStyle(SettingsHubColor.primaryText)
    }
}

// MARK: - Module

/// One capsule: optional uppercase header, rows separated by inset hairlines,
/// optional footer.
struct SettingsHubModule<Content: View>: View {
    var header: String?
    var footer: Text?
    /// Rows lead with a 22 pt icon, so separators start after it.
    var iconRows = true
    @ViewBuilder var content: Content

    @Environment(\.colorSchemeContrast) private var contrast

    init(_ header: String? = nil, footer: Text? = nil, iconRows: Bool = true, @ViewBuilder content: () -> Content) {
        self.header = header
        self.footer = footer
        self.iconRows = iconRows
        self.content = content()
    }

    init(_ header: String? = nil, footer: String, iconRows: Bool = true, @ViewBuilder content: () -> Content) {
        self.init(header, footer: Text(footer), iconRows: iconRows, content: content)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let header {
                Text(header.uppercased())
                    .font(.footnote.weight(.semibold))
                    .tracking(0.78)
                    .foregroundStyle(SettingsHubColor.secondaryText)
                    .padding(.leading, SettingsHubMetrics.headerLeading)
                    .padding(.bottom, 8)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityLabel(header)
            }
            Group(subviews: content) { rows in
                VStack(spacing: 0) {
                    ForEach(rows) { row in
                        if row.id != rows.first?.id {
                            SettingsHubColor.separator
                                .frame(height: 1)
                                .padding(.leading, iconRows ? SettingsHubMetrics.iconSeparatorInset : SettingsHubMetrics.rowHorizontalPadding)
                        }
                        row
                    }
                }
            }
            .background(SettingsHubColor.module)
            .clipShape(.rect(cornerRadius: SettingsHubMetrics.moduleRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: SettingsHubMetrics.moduleRadius, style: .continuous)
                    .strokeBorder(contrast == .increased ? SettingsHubColor.tertiaryText : SettingsHubColor.hairline, lineWidth: 1)
            }
            if let footer {
                footer
                    .font(.footnote)
                    .foregroundStyle(contrast == .increased ? SettingsHubColor.primaryText : SettingsHubColor.secondaryText)
                    .padding(.horizontal, SettingsHubMetrics.headerLeading)
                    .padding(.top, 9)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - Icon

struct SettingsHubIconView: View {
    let icon: SettingsHubIcon
    @ScaledMetric(relativeTo: .body) private var size = SettingsHubMetrics.iconSize
    var scale: CGFloat = 1

    init(_ icon: SettingsHubIcon, scale: CGFloat = 1) {
        self.icon = icon
        self.scale = scale
    }

    var body: some View {
        Image(icon.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size * scale, height: size * scale)
            .accessibilityHidden(true)
    }
}

struct SettingsHubChevron: View {
    var external = false
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 15

    var body: some View {
        Image(external ? SettingsHubIcon.external.assetName : SettingsHubIcon.chevron.assetName)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .foregroundStyle(SettingsHubColor.tertiaryText)
            .accessibilityHidden(true)
    }
}

// MARK: - Rows

enum SettingsHubTone {
    case standard, accent, danger
}

/// Icon, title and optional subtitle — the leading part of every row.
struct SettingsHubRowLabel: View {
    var icon: SettingsHubIcon?
    var title: String
    var subtitle: String?
    var tone: SettingsHubTone = .standard

    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        HStack(spacing: SettingsHubMetrics.rowSpacing) {
            if let icon {
                SettingsHubIconView(icon)
                    .foregroundStyle(toneStyle)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(toneStyle)
                    .fixedSize(horizontal: false, vertical: true)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(.footnote)
                        .foregroundStyle(contrast == .increased ? SettingsHubColor.primaryText : SettingsHubColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, SettingsHubMetrics.rowVerticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var toneStyle: AnyShapeStyle {
        switch tone {
        case .standard: AnyShapeStyle(SettingsHubColor.primaryText)
        case .accent: AnyShapeStyle(.tint)
        case .danger: AnyShapeStyle(SettingsHubColor.danger)
        }
    }
}

/// Row chrome: 56 pt minimum height, 18 pt side padding.
private struct SettingsHubRowFrame: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
            .frame(maxWidth: .infinity, minHeight: SettingsHubMetrics.rowMinHeight, alignment: .leading)
            .contentShape(Rectangle())
    }
}

private struct SettingsHubIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

extension View {
    func settingsHubRowFrame() -> some View { modifier(SettingsHubRowFrame()) }

    /// Applies a UI-test identifier only when one is provided.
    func settingsHubIdentifier(_ identifier: String?) -> some View {
        modifier(SettingsHubIdentifier(identifier: identifier))
    }
}

/// Pressed rows darken slightly, as in the prototype.
struct SettingsHubRowButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? SettingsHubColor.pressed : .clear)
            .opacity(isEnabled ? 1 : 0.42)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Trailing value text (secondary, single line).
struct SettingsHubValue: View {
    let text: String

    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(SettingsHubColor.secondaryText)
            .lineLimit(1)
            .truncationMode(.tail)
    }
}

/// A row that pushes another page.
struct SettingsHubNavigationRow<Trailing: View>: View {
    var icon: SettingsHubIcon?
    var title: String
    var subtitle: String?
    var route: SettingsHubRoute
    var identifier: String?
    @ViewBuilder var trailing: Trailing

    @Environment(\.settingsHubSplitSelection) private var split

    var body: some View {
        SettingsHubRouteLink(route: route) {
            HStack(spacing: 10) {
                SettingsHubRowLabel(icon: icon, title: title, subtitle: subtitle)
                trailing
                SettingsHubChevron()
            }
            .settingsHubRowFrame()
            .background {
                if split?.route == route {
                    Color.accentColor.opacity(0.12)
                }
            }
        }
        .buttonStyle(SettingsHubRowButtonStyle())
        .settingsHubIdentifier(identifier)
    }
}

extension SettingsHubNavigationRow where Trailing == EmptyView {
    init(icon: SettingsHubIcon?, title: String, subtitle: String? = nil, route: SettingsHubRoute, identifier: String? = nil) {
        self.init(icon: icon, title: title, subtitle: subtitle, route: route, identifier: identifier) { EmptyView() }
    }
}

extension SettingsHubNavigationRow where Trailing == SettingsHubValue {
    init(icon: SettingsHubIcon?, title: String, subtitle: String? = nil, value: String, route: SettingsHubRoute, identifier: String? = nil) {
        self.init(icon: icon, title: title, subtitle: subtitle, route: route, identifier: identifier) { SettingsHubValue(value) }
    }
}

/// A row that opens a web page outside the app.
struct SettingsHubLinkRow: View {
    var icon: SettingsHubIcon?
    var title: String
    var value: String?
    var destination: URL

    var body: some View {
        Link(destination: destination) {
            HStack(spacing: 10) {
                SettingsHubRowLabel(icon: icon, title: title)
                if let value { SettingsHubValue(value) }
                SettingsHubChevron(external: true)
            }
            .settingsHubRowFrame()
        }
        .buttonStyle(SettingsHubRowButtonStyle())
        .accessibilityHint("Opens outside the app")
    }
}

/// A tappable action (accent or destructive).
struct SettingsHubActionRow: View {
    var icon: SettingsHubIcon?
    var title: String
    var subtitle: String?
    var tone: SettingsHubTone = .accent
    var identifier: String?
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            SettingsHubRowLabel(icon: icon, title: title, subtitle: subtitle, tone: tone)
                .settingsHubRowFrame()
        }
        .buttonStyle(SettingsHubRowButtonStyle())
        .settingsHubIdentifier(identifier)
    }
}

/// Native switch with the hub row label.
struct SettingsHubToggleRow: View {
    var icon: SettingsHubIcon?
    var title: String
    var subtitle: String?
    @Binding var isOn: Bool
    var identifier: String?

    var body: some View {
        Toggle(isOn: $isOn) {
            SettingsHubRowLabel(icon: icon, title: title, subtitle: subtitle)
        }
        .settingsHubRowFrame()
        .settingsHubIdentifier(identifier)
    }
}

/// Read-only label and value.
struct SettingsHubValueRow<Value: View>: View {
    var icon: SettingsHubIcon?
    var title: String
    var subtitle: String?
    @ViewBuilder var value: Value

    var body: some View {
        HStack(spacing: 10) {
            SettingsHubRowLabel(icon: icon, title: title, subtitle: subtitle)
            value
        }
        .settingsHubRowFrame()
        .accessibilityElement(children: .combine)
    }
}

extension SettingsHubValueRow where Value == SettingsHubValue {
    init(icon: SettingsHubIcon? = nil, title: String, subtitle: String? = nil, value: String) {
        self.init(icon: icon, title: title, subtitle: subtitle) { SettingsHubValue(value) }
    }
}

/// Native menu picker with a hub row label; the menu shows the current
/// value with up/down chevrons like the prototype's select.
struct SettingsHubPickerRow<Selection: Hashable, Options: View>: View {
    var icon: SettingsHubIcon?
    var title: String
    @Binding var selection: Selection
    var identifier: String?
    @ViewBuilder var options: Options

    var body: some View {
        HStack(spacing: 8) {
            SettingsHubRowLabel(icon: icon, title: title)
                .accessibilityHidden(true)
            Picker(title, selection: $selection) { options }
                .pickerStyle(.menu)
                .labelsHidden()
                .tint(SettingsHubColor.secondaryText)
                .fixedSize()
                .settingsHubIdentifier(identifier)
        }
        .settingsHubRowFrame()
    }
}

/// Label above a filled text field (the prototype's "stack" row).
struct SettingsHubFieldRow: View {
    var title: String
    @Binding var text: String
    var placeholder: String?
    var monospaced = true
    var keyboard: UIKeyboardType = .default
    var identifier: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(.footnote)
                .foregroundStyle(SettingsHubColor.secondaryText)
                .accessibilityHidden(true)
            TextField(title, text: $text, prompt: placeholder.map { Text($0) })
                .font(monospaced ? .system(.subheadline, design: .monospaced) : .callout)
                .keyboardType(keyboard)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .settingsHubFieldStyle()
                .settingsHubIdentifier(identifier)
        }
        .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
        .padding(.top, 12)
        .padding(.bottom, 14)
    }
}

extension View {
    func settingsHubFieldStyle() -> some View {
        padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(minHeight: 44)
            .background(SettingsHubColor.fill, in: .rect(cornerRadius: SettingsHubMetrics.fieldRadius, style: .continuous))
    }
}

/// Free-form content inside a module with standard "stack" padding.
struct SettingsHubStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
            .padding(.top, 12)
            .padding(.bottom, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Informational or warning note with a leading icon.
struct SettingsHubNoteRow: View {
    var icon: SettingsHubIcon = .info
    var text: String
    var warning = false

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            SettingsHubIconView(icon, scale: 18 / 22)
                .padding(.top, 1)
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(.subheadline)
        .foregroundStyle(warning ? SettingsHubColor.warning : SettingsHubColor.secondaryText)
        .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
        .padding(.vertical, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Small parts

struct SettingsHubChip: View {
    let readiness: SettingsHubReadiness
    var compact = false

    var body: some View {
        let color = readiness == .ready ? SettingsHubColor.ready : SettingsHubColor.warning
        Text(readiness.title)
            .font((compact ? Font.caption2 : .caption).weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, compact ? 8 : 9)
            .padding(.vertical, compact ? 4 : 5)
            .foregroundStyle(color)
            .background(color.opacity(0.16), in: Capsule())
    }
}

struct SettingsHubStatusDot: View {
    enum Style { case on, warning, off }
    var style: Style

    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 8, height: 8)
            .accessibilityHidden(true)
    }

    private var color: Color {
        switch style {
        case .on: SettingsHubColor.ready
        case .warning: SettingsHubColor.warning
        case .off: SettingsHubColor.tertiaryText
        }
    }
}

/// Pill-shaped button: primary is inverse (text-colored background).
struct SettingsHubPillButtonStyle: ButtonStyle {
    enum Kind { case primary, standard, danger }
    var kind: Kind = .standard
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 16)
            .frame(minHeight: 40)
            .foregroundStyle(foreground)
            .background(background, in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.easeOut(duration: 0.14), value: configuration.isPressed)
    }

    private var foreground: Color {
        switch kind {
        case .primary: SettingsHubColor.inverseForeground
        case .standard: SettingsHubColor.primaryText
        case .danger: SettingsHubColor.danger
        }
    }

    private var background: Color {
        kind == .primary ? SettingsHubColor.inverseBackground : SettingsHubColor.fill
    }
}

/// A Test button and its status, used by Azure, Tavily, Parallel and Exa.
struct SettingsHubTestRow: View {
    var title: String
    var inProgress: Bool
    var status: String?
    var note: String?
    var buttonIdentifier: String?
    var statusIdentifier: String?
    var action: () -> Void

    var body: some View {
        SettingsHubStack {
            HStack(spacing: 10) {
                Button(action: action) {
                    HStack(spacing: 6) {
                        SettingsHubIconView(.diagnostics, scale: 18 / 22)
                        Text(inProgress ? "Testing" : title)
                    }
                }
                .buttonStyle(SettingsHubPillButtonStyle())
                .disabled(inProgress)
                .settingsHubIdentifier(buttonIdentifier)
                if inProgress {
                    ProgressView().controlSize(.small)
                }
                if let status {
                    Text(status)
                        .font(.footnote)
                        .foregroundStyle(status == "Connected" ? SettingsHubColor.ready : SettingsHubColor.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                        .settingsHubIdentifier(statusIdentifier)
                }
            }
            if let note {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(SettingsHubColor.secondaryText)
            }
        }
    }
}

// MARK: - iPad split (Design B)

/// In a wide iPad window the Settings index stays beside the selected form.
/// Root rows then select a page in place instead of pushing it; deeper rows
/// still push full width. Absent (nil) everywhere else.
@Observable
final class SettingsHubSplitSelection {
    var route: SettingsHubRoute

    init(route: SettingsHubRoute) {
        self.route = route
    }
}

private struct SettingsHubSplitSelectionKey: EnvironmentKey {
    static let defaultValue: SettingsHubSplitSelection? = nil
}

private struct SettingsHubEmbeddedPageKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var settingsHubSplitSelection: SettingsHubSplitSelection? {
        get { self[SettingsHubSplitSelectionKey.self] }
        set { self[SettingsHubSplitSelectionKey.self] = newValue }
    }

    /// The page is the detail column of the split: it draws its own title
    /// instead of claiming the navigation bar from the index.
    var settingsHubEmbeddedPage: Bool {
        get { self[SettingsHubEmbeddedPageKey.self] }
        set { self[SettingsHubEmbeddedPageKey.self] = newValue }
    }
}

/// A `NavigationLink(value:)` that selects in place inside the iPad split.
struct SettingsHubRouteLink<Label: View>: View {
    @Environment(\.settingsHubSplitSelection) private var split
    let route: SettingsHubRoute
    @ViewBuilder var label: Label

    var body: some View {
        if let split {
            Button {
                withAnimation(OFJMotion.standardSpring) { split.route = route }
            } label: {
                label
            }
            .accessibilityAddTraits(split.route == route ? .isSelected : [])
        } else {
            NavigationLink(value: route) { label }
        }
    }
}
