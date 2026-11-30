import CNCDesign
import StoreKit
import SwiftUI

struct PaywallView: View {
    /// Where the paywall was opened from, for telemetry.
    var source = "unknown"
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selectedID = "toolpath_pro_yearly"
    @State private var purchasing = false

    private let benefits: [(String, LocalizedStringKey)] = [
        ("sparkles", "150 cloud assistant questions a month — even without Apple Intelligence"),
        ("square.stack.3d.up", "Unlimited machines and cut recipes"),
        ("doc.richtext", "PDF safety reports to print or share"),
        ("wrench.and.screwdriver", "Maintenance reminders from spindle hours"),
        ("heart", "Support an independent workshop app"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HeroToolpath()
                        .frame(height: 110)
                        .clipShape(.rect(cornerRadius: 24))
                    Text("Run your shop like a pro").font(.largeTitle.bold())
                    Text("Toolpath Pro includes, during every subscription period:")
                        .font(.headline)
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(benefits, id: \.0) { icon, text in
                            Label { Text(text) } icon: {
                                Image(systemName: icon).foregroundStyle(TP.Palette.accent)
                            }
                        }
                    }
                    .font(.body)

                    if store.products.isEmpty {
                        ProgressView().frame(maxWidth: .infinity)
                    }
                    ForEach(store.products, id: \.id) { product in
                        PlanRow(product: product, trial: store.freeTrial(for: product), isSelected: selectedID == product.id) {
                            selectedID = product.id
                        }
                    }

                    if let pack = store.creditPack {
                        Button {
                            Task { await store.purchase(pack) }
                        } label: {
                            HStack {
                                Label("Just need answers? Add 100 cloud questions", systemImage: "sparkles")
                                    .font(.subheadline)
                                Spacer()
                                Text(pack.displayPrice).font(.tpValue(15))
                            }
                            .padding(14)
                            .background(TP.Palette.card, in: .rect(cornerRadius: 14))
                        }
                        .buttonStyle(.plain)
                    }

                    Text("Payment is charged to your Apple Account when you confirm or, with a free trial, when the trial ends. Subscriptions renew automatically unless cancelled at least 24 hours before the end of the trial or current period; renewal is charged within 24 hours before that. Manage or cancel any time in your Apple Account settings.")
                        .font(.caption2)
                        .foregroundStyle(TP.Palette.textTertiary)
                    Text("G-code checks, pre-flight, feeds and speeds, calculators, alarms, iCloud sync and 5 cloud questions a month stay free.")
                        .font(.footnote)
                        .foregroundStyle(TP.Palette.textSecondary)

                    if store.isPro {
                        Label("You're Pro — thank you!", systemImage: "checkmark.seal.fill")
                            .font(.headline)
                            .foregroundStyle(TP.Palette.success)
                    }
                    if let error = store.lastError {
                        Text(error).font(.footnote).foregroundStyle(TP.Palette.danger)
                    }
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(TP.Metric.gutter)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    if let product = selectedProduct {
                        Text(billingSummary(for: product))
                            .font(.footnote)
                            .foregroundStyle(TP.Palette.textSecondary)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        guard let product = selectedProduct else { return }
                        purchasing = true
                        Task {
                            await store.purchase(product)
                            purchasing = false
                            if store.isPro {
                                Telemetry.log(.paywallConverted, ["source": source, "product": product.id])
                                dismiss()
                            }
                        }
                    } label: {
                        if purchasing { ProgressView() } else { Text(ctaTitle) }
                    }
                    .buttonStyle(.tpPrimary)
                    .disabled(store.isPro || store.products.isEmpty || purchasing)
                    HStack(spacing: 20) {
                        Button("Restore") { Task { await store.restore() } }
                        Link("Terms of Use (EULA)", destination: URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!)
                        Link("Privacy Policy", destination: URL(string: "https://yakupad.github.io/toolpath-apple/privacy/")!)
                    }
                    .font(.footnote)
                }
                .frame(maxWidth: 560)
                .padding(TP.Metric.gutter)
                .frame(maxWidth: .infinity)
                .background(.bar)
            }
            .onAppear { Telemetry.log(.paywallShown, ["source": source]) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", systemImage: "xmark") { dismiss() }
                }
            }
        }
    }

    private var selectedProduct: Product? {
        store.products.first { $0.id == selectedID }
    }

    private var ctaTitle: LocalizedStringKey {
        guard let product = selectedProduct else { return "Continue" }
        if store.freeTrial(for: product) != nil { return "Start free trial" }
        return "Continue"
    }

    /// App Review 3.1.2(c): right above the purchase button, say how long
    /// the free trial lasts, what is charged after it and when.
    private func billingSummary(for product: Product) -> LocalizedStringKey {
        let yearly = product.subscription?.subscriptionPeriod.unit == .year
        let price = product.displayPrice
        guard let trial = store.freeTrial(for: product) else {
            return yearly
                ? "\(price) / year, charged when you confirm. Renews automatically until cancelled."
                : "\(price) / month, charged when you confirm. Renews automatically until cancelled."
        }
        let length = trial.period.localizedLength
        let chargeDate = (trial.period.date(after: .now) ?? .now).formatted(date: .long, time: .omitted)
        return yearly
            ? "Free for \(length), then \(price) / year, charged automatically on \(chargeDate) unless you cancel at least 24 hours before the trial ends."
            : "Free for \(length), then \(price) / month, charged automatically on \(chargeDate) unless you cancel at least 24 hours before the trial ends."
    }
}

struct PlanRow: View {
    let product: Product
    let trial: Product.SubscriptionOffer?
    let isSelected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(TP.Palette.textSecondary)
                }
                Spacer()
                Text(price).font(.tpValue(18))
            }
            .padding(16)
            .frame(minHeight: 64)
            .background(isSelected ? TP.Palette.accent.opacity(0.12) : TP.Palette.card, in: .rect(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(isSelected ? TP.Palette.accent : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var isYearly: Bool { product.subscription?.subscriptionPeriod.unit == .year }

    // App Review 3.1.2(c): the subscription's name, length and price per
    // period are all spelled out in the row.
    private var title: LocalizedStringKey {
        isYearly ? "Toolpath Pro Yearly" : "Toolpath Pro Monthly"
    }

    private var price: LocalizedStringKey {
        isYearly ? "\(product.displayPrice) / year" : "\(product.displayPrice) / month"
    }

    private var detail: LocalizedStringKey {
        let trialLength = trial?.period.localizedLength
        guard isYearly else {
            if let trialLength { return "First \(trialLength) free, then \(product.displayPrice) / month, renews automatically" }
            return "1-month subscription, renews automatically"
        }
        let monthly = (product.price / 12).formatted(product.priceFormatStyle)
        if let trialLength {
            return "First \(trialLength) free, then \(product.displayPrice) / year (\(monthly) a month), renews automatically"
        }
        return "1-year subscription, renews automatically (\(monthly) a month)"
    }
}

extension Product.SubscriptionPeriod {
    private var components: DateComponents {
        switch unit {
        case .day: DateComponents(day: value)
        case .week: DateComponents(day: value * 7)
        case .month: DateComponents(month: value)
        case .year: DateComponents(year: value)
        @unknown default: DateComponents(day: value)
        }
    }

    /// "7 days", "1 month" in the user's language.
    var localizedLength: String {
        let formatter = DateComponentsFormatter()
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.day, .month, .year]
        return formatter.string(from: components) ?? "\(value)"
    }

    /// When a period starting at `start` ends.
    func date(after start: Date) -> Date? {
        Calendar.current.date(byAdding: components, to: start)
    }
}
