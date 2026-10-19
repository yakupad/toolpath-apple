import CoreData
import Foundation
import Observation
import SwiftData

/// Follows the CloudKit mirroring events behind the SwiftData store, so the
/// UI can show real sync problems and clean up after imports.
@MainActor
@Observable
final class CloudSyncMonitor {
    /// End of the last successful import from another device.
    private(set) var lastImport: Date?
    /// Message of the last failed setup, import or export; cleared by the next success.
    private(set) var lastError: String?

    @ObservationIgnored private var observer: (any NSObjectProtocol)?

    init() {
        observer = NotificationCenter.default.addObserver(
            forName: NSPersistentCloudKitContainer.eventChangedNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let event = note.userInfo?[NSPersistentCloudKitContainer.eventNotificationUserInfoKey]
                    as? NSPersistentCloudKitContainer.Event,
                  let end = event.endDate else { return }
            let isImport = event.type == .import
            let succeeded = event.succeeded
            let message = event.error?.localizedDescription
            MainActor.assumeIsolated {
                self?.record(isImport: isImport, succeeded: succeeded, end: end, message: message)
            }
        }
    }

    private func record(isImport: Bool, succeeded: Bool, end: Date, message: String?) {
        if succeeded {
            lastError = nil
            if isImport { lastImport = end }
        } else {
            lastError = message
        }
    }
}

/// Synced data has no unique constraints, so two devices can each create what
/// should exist once (seeded defaults, the active machine). This merges those
/// after imports. It only touches data that is duplicated by construction.
@MainActor
enum SyncHygiene {
    static func run(in context: ModelContext) {
        let machines = (try? context.fetch(FetchDescriptor<Machine>())) ?? []
        // One active machine: keep the oldest, so every device picks the same one.
        let active = machines.filter(\.isActive).sorted { ($0.createdAt, $0.id.uuidString) < ($1.createdAt, $1.id.uuidString) }
        for machine in active.dropFirst() { machine.isActive = false }

        // Default maintenance tasks seeded on more than one device: keep the
        // copy with the most recent service.
        let tasks = (try? context.fetch(FetchDescriptor<MaintenanceTask>())) ?? []
        let groups = Dictionary(grouping: tasks) { "\($0.machineID?.uuidString ?? "")|\($0.name)" }
        for group in groups.values where group.count > 1 {
            let keep = group.max { ($0.lastDoneAtHours, $0.lastDoneDate) < ($1.lastDoneAtHours, $1.lastDoneDate) }
            for task in group where task !== keep { context.delete(task) }
        }
        if context.hasChanges { try? context.save() }
    }
}

/// The onboarding flag is mirrored to the iCloud key-value store, so a second
/// device does not run onboarding (and seed a machine and tools) again.
enum CloudOnboarding {
    private static let key = "onboarded"

    static var isDone: Bool { NSUbiquitousKeyValueStore.default.bool(forKey: key) }

    static func markDone() {
        NSUbiquitousKeyValueStore.default.set(true, forKey: key)
        NSUbiquitousKeyValueStore.default.synchronize()
    }
}
