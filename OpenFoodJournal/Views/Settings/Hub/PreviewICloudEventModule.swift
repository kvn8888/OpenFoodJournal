#if PREVIEW
import Foundation
import SwiftUI

struct PreviewICloudEventModule: View {
    @Environment(\.previewICloudEventProbe) private var probe

    var body: some View {
        if let probe {
            SettingsHubModule("Preview diagnostics") {
                DisclosureGroup("iCloud events") {
                    VStack(alignment: .leading, spacing: 12) {
                        LabeledContent("Account", value: probe.account.title)
                        if probe.account == .available {
                            switch probe.attribution {
                            case .swiftData:
                                LabeledContent("Match by", value: "SwiftData store ID")
                            case .senderAtStoreURL:
                                LabeledContent("Match by", value: "Sender’s store at journal URL")
                            }
                            let evidence = probe.evidence
                            LabeledContent("Setup notifications", value: evidence.setups.formatted())
                            LabeledContent("Import notifications", value: evidence.imports.formatted())
                            LabeledContent("Export notifications", value: evidence.exports.formatted())
                            LabeledContent("Other store", value: evidence.differentStore.formatted())
                            LabeledContent("Unattributed", value: evidence.unattributed.formatted())
                            LabeledContent("Failed completions", value: evidence.failures.formatted())
                            completion("Latest successful import", time: evidence.lastImport)
                            completion("Latest successful export", time: evidence.lastExport)
                            Text("Counts include start and finish notifications. Times refer to completed operations observed in this session.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 8)
                }
                .padding(SettingsHubMetrics.rowHorizontalPadding)
            }
        }
    }

    private func completion(_ label: LocalizedStringKey, time: Date?) -> some View {
        LabeledContent(label) {
            if let time {
                Text(time, format: .dateTime.month().day().hour().minute().second())
            } else {
                Text("None observed")
            }
        }
    }
}
#endif
