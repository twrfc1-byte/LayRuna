// LayRunaLogoMark.swift
// LayRuna - Brand Logo Mark (LR Monogram) + Full Logo
// Replaces the old X logo with the new LayRuna identity

import SwiftUI

// MARK: - Full Logo (graphic + LAYRUNA + tagline) for splash, auth, onboarding

struct LayRunaFullLogo: View {
    /// Max width; height scales to maintain aspect ratio. Nil = no width constraint.
    var maxWidth: CGFloat? = 220
    
    var body: some View {
        Image("LayRunaLogoFull")
            .resizable()
            .scaledToFit()
            .frame(maxWidth: maxWidth)
    }
}