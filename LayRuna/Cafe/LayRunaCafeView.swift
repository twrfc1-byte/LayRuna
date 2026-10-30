// LayRunaCafeView.swift
// LayRuna - Practice Café
// END-GAME (Oct 2026): the Café is now "call plus live captions" (docs/END_GAME_SPEC.md §1 #8,
// §2 "Café"), implemented in Cafe/CafeCall/. This view keeps the initializers every caller uses
// (Home, LayRunaBar tab, Classroom hub, layer study) and the lock screen, and presents the call.
// The previous chat-style Café (LayRunaCafeViewModel) is no longer shown.

import SwiftUI

struct LayRunaCafeView: View {
    @Environment(\.dismiss) var dismiss

    // Can initialize with either a Deck or Layer
    var deck: Deck?
    var layer: Layer?
    var onClose: (() -> Void)?

    // Initialize with a Deck (backwards compatible). No layer → free Café on the current layer.
    init(deck: Deck? = nil, onClose: (() -> Void)? = nil) {
        self.deck = deck
        self.layer = nil
        self.onClose = onClose
    }

    // Initialize with a Layer (preferred)
    init(layer: Layer, onClose: (() -> Void)? = nil) {
        self.deck = nil
        self.layer = layer
        self.onClose = onClose
    }

    var body: some View {
        // LOCK CHECK: Show locked view if café not unlocked (a layer's Café opens at 90% on its deck)
        if !CafeLockHelper.isCafeUnlocked || !isLayerCafeOpen {
            lockedView
        } else {
            CafeCallView(layer: layer, onClose: closeCafe)
        }
    }

    /// Lesson → Deck → Café: when opened for a specific layer, its deck must be at 90%.
    private var isLayerCafeOpen: Bool {
        guard let layer else { return true }
        return CafeLockHelper.isCafeUnlocked(for: layer.code)
    }

    private func closeCafe() {
        if let onClose = onClose { onClose() } else { dismiss() }
    }

    // MARK: - Locked View
    
    private var lockedView: some View {
        VStack(spacing: 24) {
            Spacer()
            
            // Lock icon
            ZStack {
                Circle()
                    .fill(Color.gray.opacity(0.2))
                    .frame(width: 120, height: 120)
                
                Image(systemName: "lock.fill")
                    .font(LayRunaTheme.Typography.title(28))
                    .foregroundColor(.gray)
            }
            
            Text("cafe.locked".localized)
                .font(LayRunaTheme.Typography.title(28))
                    .fontWeight(.bold)
                .foregroundColor(LayRunaTheme.Purple.textPrimary)
            
            Text(isLayerCafeOpen ? CafeLockHelper.lockedMessage : CafeLockHelper.lockedMessage(for: layer?.code ?? ""))
                .font(LayRunaTheme.Typography.body(16))
                .foregroundColor(LayRunaTheme.Purple.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            
            // Progress indicator if in progress
            if let layer = CafeLockHelper.layerToComplete {
                let progress = UserDefaults.standard.double(forKey: "layer_progress_\(layer.code)")
                if progress > 0 {
                    VStack(spacing: 8) {
                        ProgressView(value: progress)
                            .progressViewStyle(LinearProgressViewStyle(tint: LayRunaTheme.Purple.primary))
                            .frame(width: 200)
                        
                        Text("\(Int(progress * 100))% \("common.complete".localized)")
                            .font(LayRunaTheme.Typography.body(14))
                            .foregroundColor(LayRunaTheme.Purple.textSecondary)
                    }
                    .padding(.top, 8)
                }
            }
            
            Spacer()
            
            // Back button
            Button {
                if let onClose = onClose { onClose() } else { dismiss() }
            } label: {
                Text("cafe.back_to_study".localized)
                    .font(LayRunaTheme.Typography.body(16))
                    .fontWeight(.semibold)
                    .foregroundColor(LayRunaTheme.Purple.textPrimary)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(LayRunaTheme.Purple.primary)
                    .cornerRadius(25)
            }
            .padding(.horizontal, 40)
            .padding(.bottom, 40)
        }
        .background(
            AmbientBackgroundView(theme: .purple)
        )
    }
}
