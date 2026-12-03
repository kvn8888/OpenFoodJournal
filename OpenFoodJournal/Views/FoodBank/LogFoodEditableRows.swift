// OpenFoodJournal — Native swipeable rows inside the scrolling Log Food sheet.
// AGPL-3.0 License

import SwiftUI

struct LogFoodEditableRows<Rows: View>: View {
    let count: Int
    @ViewBuilder var rows: () -> Rows
    @State private var contentHeight: CGFloat?

    var body: some View {
        if count > 0 {
            List {
                rows()
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .environment(\.defaultMinListRowHeight, 44)
            .scrollContentBackground(.hidden)
            .scrollDisabled(true)
            .scrollDismissesKeyboard(.never)
            // Let the sheet own vertical scrolling. Measure the actual list for
            // Dynamic Type, editable unit descriptions, and inserted/deleted rows.
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                geometry.contentSize.height.rounded(.up)
            } action: { _, height in
                if height > 0 { contentHeight = height }
            }
            .frame(height: contentHeight ?? CGFloat(count) * 44)
        }
    }
}

extension View {
    func logFoodDeleteAction(_ delete: @escaping () -> Void) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: delete) {
                Image(systemName: "trash")
                    .accessibilityLabel("Delete")
            }
            .tint(.red)
        }
    }
}
