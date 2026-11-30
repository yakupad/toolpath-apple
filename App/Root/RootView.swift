import CNCDesign
import CoreSpotlight
import StoreKit
import SwiftData
import SwiftUI

struct RootView: View {
    @Environment(Router.self) private var router
    @Environment(\.modelContext) private var context
    @Environment(CloudSyncMonitor.self) private var cloudSync
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage(ReviewPrompt.cleanRunsKey) private var cleanRuns = 0
    @Environment(\.requestReview) private var requestReview
    @Query private var jobs: [JobFile]

    private var spotlightEntries: [SpotlightIndexer.Entry] {
        jobs.map { .init(id: $0.id, name: $0.name, score: $0.safetyScore, minutes: $0.estimatedMinutes, isAnalyzed: $0.isAnalyzed) }
    }

    var body: some View {
        @Bindable var router = router
        TabView(selection: $router.tab) {
            Tab("Workshop", systemImage: "square.grid.2x2", value: AppTab.workshop) {
                WorkshopView()
            }
            Tab("Jobs", systemImage: "doc.viewfinder", value: AppTab.jobs) {
                JobsView()
            }
            Tab("Calculate", systemImage: "gauge.with.dots.needle.67percent", value: AppTab.calculate) {
                CalculateView()
            }
            Tab("Library", systemImage: "books.vertical", value: AppTab.library) {
                LibraryView()
            }
            Tab(value: AppTab.ask, role: .search) {
                AskView()
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        // Grouped forms everywhere: macOS otherwise lays forms out in columns.
        .formStyle(.grouped)
        .fileImporter(isPresented: $router.isImporting, allowedContentTypes: JobImporter.contentTypes, allowsMultipleSelection: true) { result in
            if case let .success(urls) = result {
                router.pendingURLs.append(contentsOf: urls)
                router.consumePending(into: context)
            }
        }
        .onChange(of: router.pendingURLs) { router.consumePending(into: context) }
        .task(id: spotlightEntries) { await SpotlightIndexer.sync(spotlightEntries) }
        .onContinueUserActivity(CSSearchableItemActionType) { activity in
            if let id = SpotlightIndexer.jobID(from: activity) { router.open(job: id) }
        }
        .onAppear {
            router.consumePending(into: context)
            // Devices onboarded before the flag was mirrored to iCloud publish it now.
            if onboarded, !CloudOnboarding.isDone { CloudOnboarding.markDone() }
            if CloudOnboarding.isDone { onboarded = true }
            SyncHygiene.run(in: context)
            if IntentFlags.importRequested {
                IntentFlags.importRequested = false
                router.isImporting = true
            }
            #if DEBUG
            DebugLaunch.apply(router: router, context: context)
            #endif
        }
        .alert("Couldn't import", isPresented: Binding(get: { router.importError != nil }, set: { if !$0 { router.importError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(router.importError ?? "")
        }
        .onChange(of: cleanRuns) { _, runs in
            guard ReviewPrompt.shouldAsk(afterCleanRuns: runs) else { return }
            Task {
                // Let the outcome sheet finish closing first.
                try? await Task.sleep(for: .seconds(1.5))
                ReviewPrompt.markAsked()
                Telemetry.log(.reviewRequested)
                requestReview()
            }
        }
        .sheet(isPresented: $router.showSettings) {
            SettingsView()
        }
        .sheet(isPresented: $router.showPaywall) {
            PaywallView(source: router.paywallSource)
                .presentationSizing(.page)
        }
        .fullScreenCoverCompat(isPresented: Binding(get: { !onboarded && !DebugFlags.skipOnboarding }, set: { _ in })) {
            OnboardingView()
        }
        .onChange(of: cloudSync.lastImport) { SyncHygiene.run(in: context) }
        .onReceive(NotificationCenter.default.publisher(for: NSUbiquitousKeyValueStore.didChangeExternallyNotification).receive(on: RunLoop.main)) { _ in
            if CloudOnboarding.isDone { onboarded = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .toolpathImportRequested)) { _ in
            IntentFlags.importRequested = false
            router.isImporting = true
        }
        .dropDestination(for: URL.self) { urls, _ in
            router.pendingURLs.append(contentsOf: urls)
            return true
        }
    }
}

/// Settings + active machine button shown in every tab's toolbar.
struct ShopToolbar: ToolbarContent {
    @Environment(Router.self) private var router

    var body: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button {
                router.showSettings = true
            } label: {
                Label("Settings", systemImage: "gearshape")
            }
        }
    }
}
