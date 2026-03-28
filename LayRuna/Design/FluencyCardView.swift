//
//  FluencyCardView.swift
//  LayRuna
//
//  State-of-the-art fluency display: gauge, score, level, and 7-day trend.
//  Supports gold (Profile) and purple (Home) themes.
//

import SwiftUI

enum FluencyCardStyle {
    case compact   // Small: score + level only (e.g. stat in triptych)
    case full     // Full card: gauge + score + level + trend
}

struct FluencyCardView: View {
    @ObservedObject private var fluency = FluencyService.shared
    
    var style: FluencyCardStyle = .full
    var theme: LayRunaTheme.ThemeMode = .purple
    
    private var primaryColor: Color {
        theme == .purple ? LayRunaTheme.Purple.primary : LayRunaTheme.Gold.primary
    }
    
    private var gradient: LinearGradient {
        theme == .purple
            ? LinearGradient(
                colors: [LayRunaTheme.Purple.primary, LayRunaTheme.Purple.primaryLight],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            : LinearGradient(
                colors: [LayRunaTheme.Gold.primary, LayRunaTheme.Gold.primaryLight],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
    }
    
    private var textPrimary: Color {
        theme == .purple ? LayRunaTheme.Purple.textPrimary : LayRunaTheme.Gold.textPrimary
    }
    
    private var textSecondary: Color {
        theme == .purple ? LayRunaTheme.Purple.textSecondary : LayRunaTheme.Gold.textSecondary
    }
    
    var body: some View {
        switch style {
        case .compact:
            compactView
        case .full:
            fullCardView
        }
    }
    
    // MARK: - Compact (e.g. stat pill)
    
    private var compactView: some View {
        VStack(spacing: LayRunaTheme.Spacing.xs) {
            ZStack {
                Circle()
                    .stroke(textPrimary.opacity(0.15), lineWidth: 3)
                    .frame(width: 48, height: 48)
                Circle()
                    .trim(from: 0, to: CGFloat(fluency.currentScore) / 100)
                    .stroke(gradient, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .frame(width: 48, height: 48)
                    .rotationEffect(.degrees(-90))
                Text("\(fluency.currentScore)")
                    .font(LayRunaTheme.Typography.title(16))
                    .fontWeight(.bold)
                    .foregroundColor(textPrimary)
            }
            Text("fluency.your_fluency".localized)
                .font(LayRunaTheme.Typography.caption(10))
                .foregroundColor(textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, LayRunaTheme.Spacing.md)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                .fill(Color.white.opacity(0.05))
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.lg)
                        .stroke(primaryColor.opacity(0.25), lineWidth: 1)
                )
        )
    }
    
    // MARK: - Full card (gauge + trend)
    
    private var fullCardView: some View {
        VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.lg) {
            // Header
            HStack(spacing: LayRunaTheme.Spacing.sm) {
                Image(systemName: "waveform.path.ecg")
                    .font(LayRunaTheme.Typography.headline(18))
                    .foregroundStyle(gradient)
                Text("fluency.your_fluency".localized)
                    .font(LayRunaTheme.Typography.headline(16))
                    .fontWeight(.bold)
                    .foregroundColor(textPrimary)
            }
            
            HStack(alignment: .center, spacing: LayRunaTheme.Spacing.xl) {
                // Gauge
                fluencyGauge
                
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.sm) {
                    Text("\(fluency.currentScore)")
                        .font(LayRunaTheme.Typography.display(36))
                        .fontWeight(.bold)
                        .foregroundColor(textPrimary)
                    Text("fluency.score_out_of".localized)
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(textSecondary)
                    Text(fluency.currentLevel.displayName)
                        .font(LayRunaTheme.Typography.headline(14))
                        .foregroundStyle(gradient)
                        .padding(.horizontal, LayRunaTheme.Spacing.sm)
                        .padding(.vertical, 4)
                        .background(
                            Capsule()
                                .fill(primaryColor.opacity(0.15))
                        )
                }
                Spacer(minLength: 0)
            }
            
            // 7-day trend
            if !fluency.last7Days.isEmpty {
                VStack(alignment: .leading, spacing: LayRunaTheme.Spacing.xs) {
                    Text("fluency.trend_7_days".localized)
                        .font(LayRunaTheme.Typography.caption(11))
                        .foregroundColor(textSecondary)
                    trendBars
                }
            }
        }
        .padding(LayRunaTheme.Spacing.lg)
        .background(
            RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl)
                .fill(theme == .purple ? LayRunaTheme.Purple.surface.opacity(0.8) : LayRunaTheme.Gold.surface.opacity(0.8))
                .overlay(
                    RoundedRectangle(cornerRadius: LayRunaTheme.Radius.xl)
                        .stroke(primaryColor.opacity(0.2), lineWidth: 1)
                )
                .shadow(color: primaryColor.opacity(0.15), radius: 16, x: 0, y: 8)
        )
    }
    
    private var fluencyGauge: some View {
        let progress = CGFloat(fluency.currentScore) / 100
        return ZStack {
            // Background ring
            Circle()
                .stroke(textPrimary.opacity(0.12), lineWidth: 10)
                .frame(width: 100, height: 100)
            
            // Progress ring with gradient
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(
                    gradient,
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: fluency.currentScore)
            
            // Glow
            Circle()
                .trim(from: 0, to: min(progress, 1))
                .stroke(primaryColor.opacity(0.4), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .frame(width: 100, height: 100)
                .rotationEffect(.degrees(-90))
                .blur(radius: 6)
        }
        .frame(width: 100, height: 100)
    }
    
    private var trendBars: some View {
        let maxScore = fluency.last7Days.map(\.score).max() ?? 1
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(fluency.last7Days) { day in
                VStack(spacing: 4) {
                    RoundedRectangle(cornerRadius: 3)
                        .fill(
                            LinearGradient(
                                colors: [primaryColor.opacity(0.9), primaryColor.opacity(0.5)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .frame(height: max(4, (day.score / max(maxScore, 0.01)) * 28))
                    Text(dayLabel(for: day.date))
                        .font(LayRunaTheme.Typography.caption(12))
                        .foregroundColor(textSecondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .frame(height: 44)
    }
    
    private func dayLabel(for date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "fluency.today".localized }
        let formatter = DateFormatter()
        formatter.dateFormat = "EEE"
        return formatter.string(from: date).prefix(1).uppercased()
    }
}

// MARK: - Preview

#Preview("Fluency Card - Purple") {
    ZStack {
        AmbientBackgroundView(theme: .purple)
        FluencyCardView(style: .full, theme: .purple)
            .padding()
    }
}

#Preview("Fluency Card - Gold") {
    ZStack {
        AmbientBackgroundView(theme: .gold)
        FluencyCardView(style: .full, theme: .gold)
            .padding()
    }
}
