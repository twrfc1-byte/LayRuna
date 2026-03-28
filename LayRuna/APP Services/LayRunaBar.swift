// LayRunaTabBar.swift
// LayRuna - Premium Bottom Navigation
// Glassmorphism tab bar with glow effects
// ✅ UPDATED: Now uses LocalizationService for dynamic UI translation
// 📡 Navigation notifications defined in NotificationExtensions.swift

import SwiftUI

// MARK: - Tab Items

enum LayRunaTab: Int, CaseIterable {
    case home = 0
    case classroom = 1
    case decks = 2
    case cafe = 4
    case study = 3
    case profile = 5

    /// Primary bottom navigation order.
    static let primaryTabs: [LayRunaTab] = [.home, .classroom, .decks, .cafe, .study]
    
    var icon: String {
        switch self {
        case .home: return "house.fill"
        case .decks: return "rectangle.stack.fill"
        case .study: return "graduationcap.fill"
        case .classroom: return "books.vertical.fill"
        case .cafe: return "cup.and.saucer.fill"
        case .profile: return "person.fill"
        }
    }
    
    var iconOutline: String {
        switch self {
        case .home: return "house"
        case .decks: return "rectangle.stack"
        case .study: return "graduationcap"
        case .classroom: return "books.vertical"
        case .cafe: return "cup.and.saucer"
        case .profile: return "person"
        }
    }
    
    // ✅ CHANGED: Now uses localization keys
    var label: String {
        switch self {
        case .home: return "tabs.home".localized
        case .decks: return "tabs.decks".localized
        case .study: return "tabs.study".localized
        case .classroom: return "tabs.classroom".localized
        case .cafe: return "tabs.cafe".localized
        case .profile: return "tabs.profile".localized
        }
    }
}

// MARK: - Tab Bar View

struct LayRunaTabBar: View {
    @Binding var selectedTab: LayRunaTab
    var theme: LayRunaTheme.ThemeMode = .purple
    
    // ✅ ADDED: Observe localization changes to refresh UI
    @ObservedObject private var localization = LocalizationService.shared
    
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(LayRunaTab.primaryTabs, id: \.self) { tab in
                    TabBarItem(
                        tab: tab,
                        isSelected: selectedTab == tab,
                        theme: theme
                    ) {
                        withAnimation(.easeInOut(duration: 0.2)) {
                            selectedTab = tab
                        }
                    }
                }
            }
            .padding(.horizontal, LayRunaTheme.Spacing.sm)
        }
        .padding(.top, LayRunaTheme.Spacing.sm)
        .padding(.bottom, LayRunaTheme.Spacing.lg + 10)
        .background(
            Rectangle()
                .fill(.ultraThinMaterial)
                .overlay(
                    Rectangle()
                        .fill(
                            LinearGradient(
                                colors: [
                                    theme == .purple ? LayRunaTheme.Purple.backgroundDeep.opacity(0.9) : LayRunaTheme.Gold.backgroundDeep.opacity(0.9),
                                    theme == .purple ? LayRunaTheme.Purple.backgroundDeep.opacity(0.95) : LayRunaTheme.Gold.backgroundDeep.opacity(0.95)
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                )
                .overlay(
                    Rectangle()
                        .fill(Color.white.opacity(0.05))
                        .frame(height: 1),
                    alignment: .top
                )
                .ignoresSafeArea()
        )
        // ✅ ADDED: Force refresh when language changes
        .id(localization.currentLanguage)
    }
}

// MARK: - Tab Bar Item

struct TabBarItem: View {
    let tab: LayRunaTab
    let isSelected: Bool
    var theme: LayRunaTheme.ThemeMode = .purple
    let action: () -> Void
    
    private var primaryColor: Color {
        theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary
    }
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: LayRunaTheme.Spacing.xs) {
                if isSelected {
                    Capsule()
                        .fill(primaryColor)
                        .frame(width: 24, height: 3)
                        .shadow(color: primaryColor.opacity(0.8), radius: 4, x: 0, y: 2)
                        .offset(y: -4)
                } else {
                    Color.clear
                        .frame(height: 3)
                        .offset(y: -4)
                }
                
                Image(systemName: isSelected ? tab.icon : tab.iconOutline)
                    .font(LayRunaTheme.Typography.title(22))
                    .foregroundColor(isSelected ? primaryColor : (theme == .purple ? LayRunaTheme.Purple.textMuted : LayRunaTheme.Gold.textMuted))
                    .shadow(
                        color: isSelected ? primaryColor.opacity(0.5) : .clear,
                        radius: 8,
                        x: 0,
                        y: 0
                    )
                
                Text(tab.label)
                    .font(LayRunaTheme.Typography.mono(10))
                    .fontWeight(isSelected ? .bold : .medium)
                    .foregroundColor(isSelected ? primaryColor : (theme == .purple ? LayRunaTheme.Purple.textMuted : LayRunaTheme.Gold.textMuted))
            }
            .frame(width: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Main Tab View Container

struct LayRunaMainTabView: View {
    @State private var selectedTab: LayRunaTab = .home
    @EnvironmentObject var userSession: UserSession
    
    // ✅ ADDED: Observe localization for UI refresh
    @ObservedObject private var localization = LocalizationService.shared
    @ObservedObject private var networkMonitor = NetworkMonitor.shared
    
    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch selectedTab {
                case .home:
                    HomeDashboardView()
                case .decks:
                    LayerDeckListView()
                case .study:
                    StudyHubView()
                case .classroom:
                    ClassroomHubView()
                case .cafe:
                    LayRunaCafeView(deck: nil) {
                        withAnimation {
                            selectedTab = .home
                        }
                    }
                case .profile:
                    ProfileView()
                        .environmentObject(userSession)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            
            // Offline banner at top
            if networkMonitor.isOffline {
                VStack {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash")
                            .font(LayRunaTheme.Typography.body(14))
                        Text("common.no_connection".localized)
                            .font(LayRunaTheme.Typography.body(14))
                    }
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity)
                    .background(Color.orange.opacity(0.9))
                    .accessibilityLabel("common.no_connection".localized)
                    .accessibilityHint("common.offline_hint".localized)
                    Spacer()
                }
                .allowsHitTesting(false)
            }
            
            if selectedTab != .cafe {
                LayRunaTabBar(selectedTab: $selectedTab, theme: currentTheme)
            }
        }
        .ignoresSafeArea(.keyboard)
        // Listen for tab switch notifications from child views
        .onReceive(NotificationCenter.default.publisher(for: .switchToDecksTab)) { _ in
            print("📲 Received switchToDecksTab notification")
            withAnimation {
                selectedTab = .decks
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToStudyTab)) { _ in
            print("📲 Received switchToStudyTab notification")
            withAnimation {
                selectedTab = .study
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToCafeTab)) { _ in
            print("📲 Received switchToCafeTab notification")
            withAnimation {
                selectedTab = .cafe
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToHomeTab)) { _ in
            print("📲 Received switchToHomeTab notification")
            withAnimation {
                selectedTab = .home
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .switchToProfileTab)) { _ in
            print("📲 Received switchToProfileTab notification")
            withAnimation {
                selectedTab = .profile
            }
        }
        // ✅ ADDED: Force view refresh when language changes
        .id(localization.currentLanguage)
    }
    
    private var currentTheme: LayRunaTheme.ThemeMode {
        switch selectedTab {
        case .home, .profile:
            return .gold
        case .decks, .study, .classroom, .cafe:
            return .purple
        }
    }
}

// MARK: - Preview

#Preview {
    LayRunaMainTabView()
        .environmentObject(UserSession.shared)
}


