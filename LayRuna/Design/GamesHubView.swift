//
//  GamesHubView.swift
//  LayRuna
//
//  Main hub for mini-games
//  FIXED: Renamed GameCard -> MiniGameCard to avoid conflict with StudyHubView
//

// ✅ LOCALIZED: All user-facing strings now use .localized

import SwiftUI
import Combine

struct GamesHubView: View {
    @StateObject private var viewModel = GamesHubViewModel()
    @State private var selectedGame: MiniGameType?
    
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 24) {
                    // Header
                    headerSection
                    
                    // Daily Challenge Banner
                    dailyChallengeBanner
                    
                    // Games Grid
                    gamesGrid
                    
                    // Stats Section
                    statsSection
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("games.title".localized)
            .navigationDestination(item: $selectedGame) { game in
                destinationView(for: game)
            }
        }
        .onAppear {
            viewModel.loadUserStats()
        }
    }
    
    // MARK: - Header
    private var headerSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("games.subtitle".localized)
                .font(.title2)
                .fontWeight(.bold)
            
            Text("games.description".localized)
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    // MARK: - Daily Challenge
    private var dailyChallengeBanner: some View {
        Button {
            selectedGame = .speedRound
        } label: {
            HStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(LinearGradient(
                            colors: [.orange, .red],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ))
                        .frame(width: 56, height: 56)
                    
                    Image(systemName: "flame.fill")
                        .font(.title2)
                        .foregroundColor(LayRunaTheme.Purple.textPrimary)
                }
                
                VStack(alignment: .leading, spacing: 4) {
                    Text("games.daily_challenge".localized)
                        .font(.headline)
                        .foregroundColor(.primary)
                    
                    Text("games.beat_high_score".localized)
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
                
                Spacer()
                
                Image(systemName: "chevron.right")
                    .foregroundColor(.secondary)
            }
            .padding()
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
        }
        .buttonStyle(.plain)
    }
    
    // MARK: - Games Grid
    private var gamesGrid: some View {
        LazyVGrid(columns: [
            GridItem(.flexible(), spacing: 16),
            GridItem(.flexible(), spacing: 16)
        ], spacing: 16) {
            MiniGameCard(
                title: "games.flash_match".localized,
                subtitle: "games.memory_matching".localized,
                icon: "square.grid.2x2.fill",
                color: .blue,
                isLocked: false
            ) {
                selectedGame = .flashMatch
            }
            
            MiniGameCard(
                title: "games.speed_round".localized,
                subtitle: "games.beat_the_clock".localized,
                icon: "bolt.fill",
                color: .orange,
                isLocked: false
            ) {
                selectedGame = .speedRound
            }
            
            MiniGameCard(
                title: "games.listening".localized,
                subtitle: "games.audio_challenge".localized,
                icon: "ear.fill",
                color: .purple,
                isLocked: false
            ) {
                selectedGame = .listening
            }
            
            MiniGameCard(
                title: "games.scenario".localized,
                subtitle: "games.real_conversations".localized,
                icon: "bubble.left.and.bubble.right.fill",
                color: .green,
                isLocked: false
            ) {
                selectedGame = .scenario
            }
            
            MiniGameCard(
                title: "games.storytelling".localized,
                subtitle: "games.storytelling_subtitle".localized,
                icon: "book.closed.fill",
                color: .purple,
                isLocked: false
            ) {
                selectedGame = .storytelling
            }
            
            MiniGameCard(
                title: "games.alphabet".localized,
                subtitle: "games.alphabet_subtitle".localized,
                icon: "character.bubble.fill",
                color: .teal,
                isLocked: false
            ) {
                selectedGame = .alphabet
            }
            
            MiniGameCard(
                title: "games.numbers".localized,
                subtitle: "games.numbers_subtitle".localized,
                icon: "number.circle.fill",
                color: .orange,
                isLocked: false
            ) {
                selectedGame = .numbers
            }
        }
    }
    
    // MARK: - Stats Section
    private var statsSection: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("games.your_stats".localized)
                .font(.headline)
            
            HStack(spacing: 12) {
                MiniGameStatBox(
                    value: "\(viewModel.totalGamesPlayed)",
                    label: "games.games_played".localized,
                    icon: "gamecontroller.fill",
                    color: .blue
                )
                
                MiniGameStatBox(
                    value: "\(viewModel.currentStreak)",
                    label: "profile.day_streak".localized,
                    icon: "flame.fill",
                    color: .orange
                )
                
                MiniGameStatBox(
                    value: "\(viewModel.highScore)",
                    label: "games.high_score".localized,
                    icon: "star.fill",
                    color: .yellow
                )
            }
        }
        .padding()
        .background(Color(.systemBackground))
        .cornerRadius(16)
    }
    
    // MARK: - Navigation Destinations
    @ViewBuilder
    private func destinationView(for game: MiniGameType) -> some View {
        switch game {
        case .flashMatch:
            FlashMatchGameView()
        case .speedRound:
            SpeedRoundGameView()
        case .listening:
            ListeningGameView()
        case .scenario:
            ScenarioGameView()
        case .storytelling:
            StorytellingGameView()
        case .alphabet:
            AlphabetGameView()
        case .numbers:
            NumbersGameView()
        }
    }
}

// MARK: - Game Type Enum (renamed to avoid conflicts)
enum MiniGameType: String, Identifiable, Hashable {
    case flashMatch
    case speedRound
    case listening
    case scenario
    case storytelling
    case alphabet
    case numbers
    
    var id: String { rawValue }
}

// MARK: - Mini Game Card Component (renamed from GameCard)
struct MiniGameCard: View {
    let title: String
    let subtitle: String
    let icon: String
    let color: Color
    let isLocked: Bool
    let action: () -> Void
    
    var body: some View {
        Button(action: action) {
            VStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 16)
                        .fill(color.opacity(0.15))
                        .frame(width: 64, height: 64)
                    
                    Image(systemName: isLocked ? "lock.fill" : icon)
                        .font(.title)
                        .foregroundColor(isLocked ? .gray : color)
                }
                
                VStack(spacing: 4) {
                    Text(title)
                        .font(.headline)
                        .foregroundColor(isLocked ? .gray : .primary)
                    
                    Text(subtitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 20)
            .background(Color(.systemBackground))
            .cornerRadius(16)
            .shadow(color: .black.opacity(0.05), radius: 8, y: 4)
            .overlay(
                RoundedRectangle(cornerRadius: 16)
                    .stroke(color.opacity(0.2), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .disabled(isLocked)
    }
}

// MARK: - Stat Box Component (renamed to avoid potential conflicts)
struct MiniGameStatBox: View {
    let value: String
    let label: String
    let icon: String
    let color: Color
    
    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundColor(color)
            
            Text(value)
                .font(.title2)
                .fontWeight(.bold)
            
            Text(label)
                .font(.caption)
                .foregroundColor(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .background(color.opacity(0.1))
        .cornerRadius(12)
    }
}

// MARK: - View Model
@MainActor
class GamesHubViewModel: ObservableObject {
    @Published var totalGamesPlayed: Int = 0
    @Published var currentStreak: Int = 0
    @Published var highScore: Int = 0
    
    func loadUserStats() {
        totalGamesPlayed = UserDefaults.standard.integer(forKey: "games_total_played")
        currentStreak = UserDefaults.standard.integer(forKey: "games_streak")
        highScore = UserDefaults.standard.integer(forKey: "games_high_score")
    }
}

#Preview {
    GamesHubView()
}
