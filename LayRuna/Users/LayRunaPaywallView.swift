import SwiftUI
import StoreKit
import UIKit

struct LayRunaPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userSession: UserSession
    @State private var products: [Product] = []
    @State private var isLoading = false
    @State private var selectedPlan: Plan = .pro
    @State private var statusMessage: String?
    @State private var billingPeriod: BillingPeriod = .monthly

    private enum Plan {
        case free
        case pro
        case premium
    }

    private enum BillingPeriod: String {
        case monthly
        case yearly
    }

    var body: some View {
        NavigationStack {
            ZStack {
                LayRunaTheme.Gold.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: LayRunaTheme.Spacing.md) {
                        Image("LayRunaLogoFull")
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 180, maxHeight: 90)
                            .padding(.top, LayRunaTheme.Spacing.md)

                        Text("paywall.unlock_title".localized)
                            .font(LayRunaTheme.Typography.title(34))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)

                        Text("paywall.unlock_subtitle".localized)
                            .font(LayRunaTheme.Typography.body(16))
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                            .padding(.bottom, 8)

                        Text("paywall.choose_plan".localized)
                            .font(LayRunaTheme.Typography.headline(16))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)

                        VStack(alignment: .leading, spacing: 10) {
                            Text("paywall.billing".localized)
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Gold.textSecondary)
                            HStack(spacing: 12) {
                                Text("paywall.billing_monthly".localized)
                                    .font(LayRunaTheme.Typography.body(14))
                                    .fontWeight(billingPeriod == .monthly ? .semibold : .regular)
                                    .foregroundColor(billingPeriod == .monthly ? LayRunaTheme.Gold.textPrimary : LayRunaTheme.Gold.textMuted)
                                Spacer()
                                Toggle(
                                    "",
                                    isOn: Binding(
                                        get: { billingPeriod == .yearly },
                                        set: { billingPeriod = $0 ? .yearly : .monthly }
                                    )
                                )
                                .tint(LayRunaTheme.Purple.primary)
                                .labelsHidden()
                                Spacer()
                                Text("paywall.billing_yearly".localized)
                                    .font(LayRunaTheme.Typography.body(14))
                                    .fontWeight(billingPeriod == .yearly ? .semibold : .regular)
                                    .foregroundColor(billingPeriod == .yearly ? LayRunaTheme.Gold.textPrimary : LayRunaTheme.Gold.textMuted)
                            }
                        }
                        .padding(.vertical, 4)

                        PlanCardView(
                            title: "subscription.free".localized,
                            subtitle: "paywall.free_desc".localized,
                            price: "€0",
                            priceCaption: "paywall.forever_free".localized,
                            features: [
                                "paywall.plan.free.1".localized,
                                "paywall.plan.free.2".localized,
                                "paywall.plan.free.3".localized
                            ],
                            cta: "paywall.cta_free".localized,
                            isSelected: selectedPlan == .free,
                            accent: LayRunaTheme.Gold.primary,
                            action: { selectedPlan = .free; Task { await continueWithSelectedPlan() } }
                        )

                        PlanCardView(
                            title: "subscription.pro".localized,
                            subtitle: "paywall.pro_desc".localized,
                            price: proDisplayPrice,
                            priceCaption: proCaption,
                            features: [
                                "paywall.plan.pro.1".localized,
                                "paywall.plan.pro.2".localized,
                                "paywall.plan.pro.3".localized,
                                "paywall.plan.pro.4".localized,
                                "paywall.plan.pro.5".localized,
                                "paywall.plan.pro.6".localized,
                                "paywall.plan.pro.7".localized
                            ],
                            cta: "paywall.cta_pro".localized,
                            isSelected: selectedPlan == .pro,
                            accent: LayRunaTheme.Purple.primary,
                            action: { selectedPlan = .pro; Task { await continueWithSelectedPlan() } }
                        )

                        PlanCardView(
                            title: "subscription.premium".localized,
                            subtitle: "paywall.premium_desc".localized,
                            price: premiumDisplayPrice,
                            priceCaption: premiumCaption,
                            features: [
                                "paywall.plan.premium.1".localized,
                                "paywall.plan.premium.2".localized,
                                "paywall.plan.premium.3".localized,
                                "paywall.plan.premium.4".localized,
                                "paywall.plan.premium.5".localized
                            ],
                            cta: "paywall.cta_premium".localized,
                            isSelected: selectedPlan == .premium,
                            accent: LayRunaTheme.Purple.primaryLight,
                            action: { selectedPlan = .premium; Task { await continueWithSelectedPlan() } }
                        )

                        if let statusMessage {
                            Text(statusMessage)
                                .font(LayRunaTheme.Typography.caption(12))
                                .foregroundColor(LayRunaTheme.Gold.textSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal)
                        }

                        Button("paywall.redeem_code".localized) {
                            redeemOfferCode()
                        }
                        .buttonStyle(.bordered)
                        .tint(LayRunaTheme.Purple.primary)
                        .padding(.top, 4)

                        Text("paywall.auto_renew_disclosure".localized)
                            .font(LayRunaTheme.Typography.caption(12))
                            .foregroundColor(LayRunaTheme.Gold.textSecondary)
                            .multilineTextAlignment(.center)
                            .lineLimit(nil)
                            .padding(.horizontal, LayRunaTheme.Spacing.md)
                            .padding(.top, 8)
                            .padding(.bottom, 4)

                        HStack(spacing: 6) {
                            Button("button.terms".localized) {
                                UIApplication.shared.open(LayRunaConfig.termsOfServiceURL)
                            }
                            Text("•")
                            Button("button.privacy".localized) {
                                UIApplication.shared.open(LayRunaConfig.privacyPolicyURL)
                            }
                            Text("•")
                            Button("button.restore".localized) {
                                Task {
                                    isLoading = true
                                    _ = try? await userSession.subscriptionManager.restorePurchases()
                                    isLoading = false
                                }
                            }
                        }
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                        .padding(.top, 4)
                    }
                    .padding(.horizontal, LayRunaTheme.Spacing.md)
                    .padding(.bottom, 88)
                }
            }
            .overlay(alignment: .topTrailing) {
                Button(action: closePaywall) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 28))
                        .foregroundStyle(LayRunaTheme.Purple.primary.opacity(0.75))
                }
                .padding(.top, LayRunaTheme.Spacing.sm)
                .padding(.trailing, LayRunaTheme.Spacing.md)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button(action: closePaywall) {
                    Text("paywall.not_now".localized)
                        .font(LayRunaTheme.Typography.headline(18))
                        .foregroundColor(LayRunaTheme.Purple.primary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                        .background(LayRunaTheme.Gold.surface)
                }
                .buttonStyle(.plain)
                .overlay(alignment: .top) {
                    Rectangle()
                        .frame(height: 1)
                        .foregroundColor(LayRunaTheme.Gold.textMuted.opacity(0.18))
                }
            }
            .navigationTitle("paywall.LayRuna_pro".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(LayRunaTheme.Gold.surface.opacity(0.94), for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbarColorScheme(.light, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.close".localized, action: closePaywall)
                        .fontWeight(.semibold)
                        .foregroundColor(LayRunaTheme.Purple.primary)
                }
            }
        }
        .task {
            await userSession.subscriptionManager.loadProducts()
            products = userSession.subscriptionManager.products
        }
    }

    private func closePaywall() {
        userSession.subscriptionManager.showPaywall = false
        dismiss()
    }

    /// Presents Apple's Offer Code redemption sheet. Redeemed offers are delivered as
    /// verified StoreKit transactions and grant entitlement through the normal path.
    private func redeemOfferCode() {
        guard #available(iOS 16.0, *),
              let scene = UIApplication.shared.connectedScenes
                .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene
        else {
            statusMessage = "paywall.error.redeem_unavailable".localized
            return
        }
        Task {
            do {
                try await userSession.subscriptionManager.presentOfferCodeRedemption(in: scene)
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private var proProduct: Product? {
        product(forTier: "pro", period: billingPeriod)
    }

    private var premiumProduct: Product? {
        product(forTier: "premium", period: billingPeriod)
    }

    private func product(forTier tier: String, period: BillingPeriod) -> Product? {
        let wantYearly = (period == .yearly)
        return products.first { p in
            guard LayRunaConfig.storeKitProductToTier[p.id] == tier else { return false }
            let id = p.id.lowercased()
            return wantYearly ? id.contains("yearly") : id.contains("monthly")
        }
    }

    /// Always show the real StoreKit price for the user's storefront/currency, so the displayed
    /// amount matches what Apple actually charges (avoids price-mismatch App Review rejections and
    /// wrong currencies for non-EUR storefronts). Falls back to a placeholder only when the product
    /// hasn't loaded yet.
    private var proDisplayPrice: String {
        proProduct?.displayPrice ?? "€—"
    }

    private var premiumDisplayPrice: String {
        premiumProduct?.displayPrice ?? "€—"
    }

    private var proCaption: String {
        switch billingPeriod {
        case .monthly:
            return "paywall.per_month".localized
        case .yearly:
            return "paywall.per_year".localized
        }
    }

    private var premiumCaption: String {
        switch billingPeriod {
        case .monthly:
            return "paywall.per_month".localized
        case .yearly:
            return "paywall.per_year".localized
        }
    }

    private func continueWithSelectedPlan() async {
        isLoading = true
        defer { isLoading = false }
        statusMessage = nil

        switch selectedPlan {
        case .free:
            closePaywall()
        case .pro:
            guard let product = proProduct else {
                statusMessage = "paywall.error.products_unavailable".localized
                return
            }
            do {
                try await userSession.subscriptionManager.purchase(product)
                closePaywall()
            } catch {
                statusMessage = error.localizedDescription
            }
        case .premium:
            guard let product = premiumProduct else {
                statusMessage = "paywall.error.products_unavailable".localized
                return
            }
            do {
                try await userSession.subscriptionManager.purchase(product)
                closePaywall()
            } catch {
                statusMessage = error.localizedDescription
            }
        }
    }

    private func restorePurchases() async {
        isLoading = true
        defer { isLoading = false }
        do {
            let result = try await userSession.subscriptionManager.restorePurchases()
            switch result {
            case .restored:
                closePaywall()
            case .noPurchasesFound:
                statusMessage = "paywall.error.no_purchases".localized
            }
        } catch {
            statusMessage = error.localizedDescription
        }
    }
}

private struct PlanCardView: View {
    let title: String
    let subtitle: String
    let price: String
    let priceCaption: String
    let features: [String]
    let cta: String
    let isSelected: Bool
    let accent: Color
    let action: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(LayRunaTheme.Typography.title(28))
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    Text(subtitle)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Gold.textSecondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(price)
                        .font(LayRunaTheme.Typography.title(36))
                        .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    Text(priceCaption)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(LayRunaTheme.Gold.textMuted)
                }
            }

            Divider().overlay(LayRunaTheme.Gold.textMuted.opacity(0.2))

            VStack(alignment: .leading, spacing: 8) {
                ForEach(features, id: \.self) { feature in
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundColor(.mint)
                            .font(.caption)
                        Text(feature)
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Gold.textPrimary)
                    }
                }
            }

            Button(action: action) {
                HStack {
                    Text(cta)
                        .font(LayRunaTheme.Typography.body(14))
                        .fontWeight(.semibold)
                    Image(systemName: "arrow.right")
                }
                .foregroundColor(LayRunaTheme.Purple.primary)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                        .fill(LayRunaTheme.Gold.surfaceLight)
                        .overlay(
                            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.md)
                                .stroke(accent.opacity(0.35), lineWidth: 1.2)
                        )
                )
            }
            .disabled(false)
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(LayRunaTheme.Gold.surface)
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(isSelected ? accent : LayRunaTheme.Gold.textMuted.opacity(0.2), lineWidth: isSelected ? 2 : 1)
                )
                .shadow(color: Color.black.opacity(0.04), radius: 10, y: 4)
        )
    }
}

struct SubscriptionOptionView: View {
    let product: Product
    let onPurchase: () -> Void

    private var trialLabel: String? {
        guard let intro = product.subscription?.introductoryOffer,
              intro.paymentMode == .freeTrial else { return nil }
        return "paywall.free_trial_days".localized(with: ["days": "\(intro.period.value)"])
    }

    var body: some View {
        Button(action: onPurchase) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.displayName)
                        .font(.headline)

                    if product.id.contains("yearly") {
                        Text("paywall.save_popular".localized)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .fontWeight(.semibold)
                    } else if let trial = trialLabel {
                        Text(trial)
                            .font(.caption)
                            .foregroundColor(.green)
                    }
                }

                Spacer()

                Text(product.displayPrice)
                    .font(.title3.bold())
            }
            .padding()
            .background(
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color(.systemBackground))
                    .overlay(
                        RoundedRectangle(cornerRadius: 12)
                            .stroke(product.id.contains("yearly") ? Color.blue : Color(.systemGray4), lineWidth: 2)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
