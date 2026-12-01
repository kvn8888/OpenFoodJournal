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
        SettingsHubModule(
            "iCloud sync",
            footer: "A configured private iCloud store syncs records automatically when account access is available on devices using the same Apple Account. iCloud manages the timing. Export backup creates a separate restorable file. Turso mirroring and Apple Health export are separate."
        ) {
            SettingsHubValueRow(icon: .cloud, title: status.title, subtitle: status.explanation) {
                EmptyView()
            }
            .accessibilityIdentifier("settings.hub.icloud.account")
            SettingsHubNoteRow(icon: .info, text: status.transferStatus)
                .accessibilityIdentifier("settings.hub.icloud.transfer")
            if case .privateCloud = store {
                SettingsHubActionRow(icon: .reset, title: "Check iCloud status", identifier: "settings.hub.icloud.refresh") {
                    refreshToken = UUID()
                    check.invalidate(.checking)
                }
                .disabled(status == .checking)
            }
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
