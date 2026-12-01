// Account/store status only. Refreshing doesn't trigger a transfer.
import CloudKit
import Combine
import SwiftUI

struct SettingsHubICloudModule: View {
    @Environment(\.iCloudSyncStore) private var store
    @Environment(\.scenePhase) private var scenePhase
    @State private var check = ICloudAccountCheck()
    @State private var refreshToken = UUID()

    private struct RequestKey: Hashable {
        let store: ICloudSyncStore
        let active: Bool
        let token: UUID
    }

    private var status: ICloudAccountAvailability {
        if store == .localOnly { return .disabled }
        return check.availability == .disabled ? .checking : check.availability
    }

    var body: some View {
        SettingsHubModule {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: 12) {
                    Text(status.explanation)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                    if case .privateCloud = store {
                        LabeledContent("Transfer status", value: "Unavailable")
                            .accessibilityIdentifier("settings.hub.icloud.transfer")
                        Button {
                            check.invalidate(.checking)
                            refreshToken = UUID()
                        } label: {
                            Text("Check account again")
                                .frame(minHeight: 44)
                        }
                        .disabled(status == .checking)
                        .accessibilityIdentifier("settings.hub.icloud.refresh")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, SettingsHubMetrics.rowVerticalPadding)
            } label: {
                LabeledContent {
                    Text(status.title)
                        .foregroundStyle(.secondary)
                } label: {
                    Label("iCloud", systemImage: "icloud")
                        .foregroundStyle(.primary)
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: SettingsHubMetrics.rowMinHeight, alignment: .leading)
                .contentShape(.rect)
                .accessibilityLabel(Text("iCloud, \(status.title)"))
            }
            .accessibilityIdentifier("settings.hub.icloud.account")
            .padding(.horizontal, SettingsHubMetrics.rowHorizontalPadding)
        }
        .task(id: RequestKey(store: store, active: scenePhase == .active, token: refreshToken)) {
            guard scenePhase == .active else {
                check.invalidate(store == .localOnly ? .disabled : .unknown)
                return
            }
            await refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: RunLoop.main)) { _ in
            check.invalidate(store == .localOnly ? .disabled : .checking)
            refreshToken = UUID()
        }
    }

    @MainActor
    private func refresh() async {
        guard let id = check.begin(store: store),
              case .privateCloud(let identifier) = store else { return }

        // Account checks can be delayed by iCloud/network activity. Time out
        // the visible observation and ignore later/stale callbacks.
        let timeout = Task { @MainActor in
            do { try await Task.sleep(for: .seconds(12)) } catch { return }
            check.finish(id, with: .unknown)
        }
        defer { timeout.cancel() }

        let availability: ICloudAccountAvailability
        do {
            let accountStatus = try await CKContainer(identifier: identifier).accountStatus()
            availability = ICloudAccountAvailability(accountStatus: accountStatus)
        } catch {
            availability = .unknown
        }
        guard !Task.isCancelled else { return }
        check.finish(id, with: availability)
    }
}
