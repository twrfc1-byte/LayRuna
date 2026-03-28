import SwiftUI
import StoreKit

struct LayRunaPaywallView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var userSession: UserSession
    @State private var products: [Product] = []
    @State private var isLoading = false
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    // Hero Section
                    VStack(spacing: 16) {
                        Image(systemName: "brain.head.profile.fill")
                            .font(LayRunaTheme.Typography.display(32))
                            .foregroundStyle(.blue.gradient)
                        
                        Text("paywall.unlock_title".localized)
                            .font(.title.bold())
                            .multilineTextAlignment(.center)
                        
                        Text("paywall.unlock_subtitle".localized)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.top, 40)
                    
                    // Features
                    VStack(spacing: 16) {
                        FeatureRow(
                            icon: "infinity",
                            title: "paywall.unlimited_decks".localized,
                            description: "paywall.unlimited_decks_desc".localized
                        )
                        
                        FeatureRow(
                            icon: "person.3.fill",
                            title: "paywall.all_ai_tutors".localized,
                            description: "paywall.all_tutors_desc".localized
                        )
                        
                        FeatureRow(
                            icon: "brain.filled.head.profile",
                            title: "paywall.advanced_ai".localized,
                            description: "paywall.advanced_ai_desc".localized
                        )
                        
                        FeatureRow(
                            icon: "chart.line.uptrend.xyaxis",
                            title: "paywall.progress_analytics".localized,
                            description: "paywall.analytics_desc".localized
                        )
                        
                        FeatureRow(
                            icon: "iphone.and.arrow.forward",
                            title: "paywall.offline_mode".localized,
                            description: "paywall.offline_desc".localized
                        )
                    }
                    .padding(.horizontal)
                    
                    // Subscription Options
                    VStack(spacing: 12) {
                        ForEach(products, id: \.id) { product in
                            SubscriptionOptionView(product: product) {
                                Task {
                                    isLoading = true
                                    try await userSession.subscriptionManager.purchase(product)
                                    isLoading = false
                                    dismiss()
                                }
                            }
                        }
                    }
                    .disabled(isLoading)
                    
                    // Footer
                    VStack(spacing: 8) {
                        Text("paywall.cancel_anytime".localized)
                            .font(.caption)
                            .foregroundColor(.secondary)
                        
                        HStack {
                            Button("button.terms".localized) { /* Open terms */ }
                            Text("•")
                            Button("button.privacy".localized) { /* Open privacy */ }
                            Text("•")
                            Button("button.restore".localized) { /* Restore purchases */ }
                        }
                        .font(.caption)
                        .foregroundColor(.secondary)
                    }
                    
                    Spacer(minLength: 100)
                }
                .padding(.horizontal)
            }
            .navigationTitle("paywall.LayRuna_pro".localized)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("common.close".localized) { dismiss() }
                }
            }
        }
        .task {
            await userSession.subscriptionManager.loadProducts()
            products = userSession.subscriptionManager.products
        }
    }
}

struct FeatureRow: View {
    let icon: String
    let title: String
    let description: String
    
    var body: some View {
        HStack(spacing: 16) {
            Image(systemName: icon)
                .font(.title2)
                .foregroundStyle(.blue)
                .frame(width: 30, alignment: .center)
            
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.headline)
                Text(description)
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            
            Spacer()
        }
    }
}

struct SubscriptionOptionView: View {
    let product: Product
    let onPurchase: () -> Void
    
    var body: some View {
        Button(action: onPurchase) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.displayName)
                        .font(.headline)
                    
                    if product.id.contains("annual") {
                        Text("paywall.save_popular".localized)
                            .font(.caption)
                            .foregroundColor(.orange)
                            .fontWeight(.semibold)
                    } else {
                        Text("paywall.free_trial".localized)
                            .font(.caption)
                            .foregroundColor(.secondary)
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
                            .stroke(product.id.contains("annual") ? Color.blue : Color(.systemGray4), lineWidth: 2)
                    )
            )
        }
        .buttonStyle(PlainButtonStyle())
    }
}
