import CloudKit
import CNCDesign
import SwiftUI

/// Shows whether iCloud sync is actually working for this user. Sync itself
/// is automatic (SwiftData + the private CloudKit database); without an
/// iCloud account the data simply stays on this device.
struct ICloudStatusRow: View {
    enum Status { case checking, on, signedOut, unavailable }
    @Environment(CloudSyncMonitor.self) private var cloudSync
    @State private var status: Status = .checking

    var body: some View {
        LabeledContent("iCloud sync") {
            switch status {
            case .checking: ProgressView().controlSize(.small)
            case .on:
                if let error = cloudSync.lastError {
                    VStack(alignment: .trailing, spacing: 2) {
                        Label("Sync paused", systemImage: "exclamationmark.icloud").foregroundStyle(TP.Palette.caution)
                        Text(error).font(.caption).foregroundStyle(TP.Palette.textSecondary)
                    }
                } else {
                    Label("On", systemImage: "checkmark.icloud").foregroundStyle(TP.Palette.success)
                }
            case .signedOut: Text("Sign in to iCloud in Settings")
            case .unavailable: Text("Unavailable")
            }
        }
        .task { await refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .CKAccountChanged).receive(on: RunLoop.main)) { _ in
            Task { await refresh() }
        }
    }

    private func refresh() async {
        // Unsigned debug builds have no iCloud entitlement; CKContainer traps.
        if DebugFlags.localStore { status = .unavailable; return }
        let container = CKContainer(identifier: "iCloud.com.yakupad.toolpath")
        do {
            switch try await container.accountStatus() {
            case .available: status = .on
            case .noAccount: status = .signedOut
            default: status = .unavailable
            }
        } catch {
            status = .unavailable
        }
    }
}
