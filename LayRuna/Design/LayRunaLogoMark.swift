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

struct LayRunaLogoMark: View {
    @Binding var isAnimating: Bool
    
    // Brand colors (LayRuna Logo Guide: Olive #87702c, Blue #044d68)
    private let olive = Color(hex: "87702c")
    private let blue = Color(hex: "044d68")
    
    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let scale = size / 100.0
            
            ZStack {
                Canvas { context, canvasSize in
                    let cx = canvasSize.width / 2
                    let cy = canvasSize.height / 2
                    let s = min(canvasSize.width, canvasSize.height) / 100.0
                    
                    // === OLIVE "L" SHAPE (Logo Guide #87702c) ===
                    
                    // Vertical stroke: (-16, -24) to (-16, 16)
                    var lVertical = Path()
                    lVertical.move(to: CGPoint(x: cx + (-16 * s), y: cy + (-24 * s)))
                    lVertical.addLine(to: CGPoint(x: cx + (-16 * s), y: cy + (16 * s)))
                    context.stroke(
                        lVertical,
                        with: .color(Color(hex: "87702c")),
                        style: StrokeStyle(lineWidth: 5.5 * s, lineCap: .round, lineJoin: .round)
                    )
                    
                    // Bottom curve: (-16, 16) Q (-12, 18) (4, 18)
                    var lCurve = Path()
                    lCurve.move(to: CGPoint(x: cx + (-16 * s), y: cy + (16 * s)))
                    lCurve.addQuadCurve(
                        to: CGPoint(x: cx + (4 * s), y: cy + (18 * s)),
                        control: CGPoint(x: cx + (-12 * s), y: cy + (18 * s))
                    )
                    context.stroke(
                        lCurve,
                        with: .color(Color(hex: "87702c")),
                        style: StrokeStyle(lineWidth: 5.5 * s, lineCap: .round, lineJoin: .round)
                    )
                    
                    // === BLUE "R" SHAPE (Logo Guide #044d68) ===
                    
                    // Shared vertical stem: (-16, -24) to (-16, -4)
                    var rStem = Path()
                    rStem.move(to: CGPoint(x: cx + (-16 * s), y: cy + (-24 * s)))
                    rStem.addLine(to: CGPoint(x: cx + (-16 * s), y: cy + (-4 * s)))
                    context.stroke(
                        rStem,
                        with: .color(Color(hex: "044d68")),
                        style: StrokeStyle(lineWidth: 5.0 * s, lineCap: .round, lineJoin: .round)
                    )
                    
                    // R bump: (-16, -18) Q (-10,-24) (2,-24) Q (14,-24) (18,-16) Q (20,-10) (16,-4) Q (12,2) (4,2)
                    var rBump = Path()
                    rBump.move(to: CGPoint(x: cx + (-16 * s), y: cy + (-18 * s)))
                    rBump.addQuadCurve(
                        to: CGPoint(x: cx + (2 * s), y: cy + (-24 * s)),
                        control: CGPoint(x: cx + (-10 * s), y: cy + (-24 * s))
                    )
                    rBump.addQuadCurve(
                        to: CGPoint(x: cx + (18 * s), y: cy + (-16 * s)),
                        control: CGPoint(x: cx + (14 * s), y: cy + (-24 * s))
                    )
                    rBump.addQuadCurve(
                        to: CGPoint(x: cx + (16 * s), y: cy + (-4 * s)),
                        control: CGPoint(x: cx + (20 * s), y: cy + (-10 * s))
                    )
                    rBump.addQuadCurve(
                        to: CGPoint(x: cx + (4 * s), y: cy + (2 * s)),
                        control: CGPoint(x: cx + (12 * s), y: cy + (2 * s))
                    )
                    context.stroke(
                        rBump,
                        with: .color(Color(hex: "044d68")),
                        style: StrokeStyle(lineWidth: 5.0 * s, lineCap: .round, lineJoin: .round)
                    )
                    
                    // R leg: (4, 2) to (16, 18)
                    var rLeg = Path()
                    rLeg.move(to: CGPoint(x: cx + (4 * s), y: cy + (2 * s)))
                    rLeg.addLine(to: CGPoint(x: cx + (16 * s), y: cy + (18 * s)))
                    context.stroke(
                        rLeg,
                        with: .color(Color(hex: "044d68")),
                        style: StrokeStyle(lineWidth: 4.5 * s, lineCap: .round, lineJoin: .round)
                    )
                    
                    // Top serif: (-12, -24) to (0, -24)
                    var serif = Path()
                    serif.move(to: CGPoint(x: cx + (-12 * s), y: cy + (-24 * s)))
                    serif.addLine(to: CGPoint(x: cx + (0 * s), y: cy + (-24 * s)))
                    context.stroke(
                        serif,
                        with: .color(Color(hex: "044d68").opacity(0.7)),
                        style: StrokeStyle(lineWidth: 3.0 * s, lineCap: .round)
                    )
                    
                    // === DECORATIVE DOTS ===
                    
                    // Olive dot at L-R junction bottom
                    let oliveDot = Path(ellipseIn: CGRect(
                        x: cx + (4 * s) - (2.5 * s),
                        y: cy + (18 * s) - (2.5 * s),
                        width: 5.0 * s,
                        height: 5.0 * s
                    ))
                    context.fill(oliveDot, with: .color(Color(hex: "87702c").opacity(0.8)))
                    
                    // Blue dot at R leg end
                    let blueDot = Path(ellipseIn: CGRect(
                        x: cx + (16 * s) - (2.0 * s),
                        y: cy + (18 * s) - (2.0 * s),
                        width: 4.0 * s,
                        height: 4.0 * s
                    ))
                    context.fill(blueDot, with: .color(Color(hex: "044d68").opacity(0.6)))
                    
                    // Subtle dot at stem junction
                    let junctionDot = Path(ellipseIn: CGRect(
                        x: cx + (-16 * s) - (2.0 * s),
                        y: cy + (-4 * s) - (2.0 * s),
                        width: 4.0 * s,
                        height: 4.0 * s
                    ))
                    context.fill(junctionDot, with: .color(Color(hex: "1e293b").opacity(0.3)))
                }
                
                // Subtle glow when animating
                if isAnimating {
                    Circle()
                        .fill(
                            RadialGradient(
                                colors: [olive.opacity(0.15), .clear],
                                center: .center,
                                startRadius: size * 0.1,
                                endRadius: size * 0.5
                            )
                        )
                        .scaleEffect(isAnimating ? 1.1 : 0.9)
                        .animation(
                            .easeInOut(duration: 2.0).repeatForever(autoreverses: true),
                            value: isAnimating
                        )
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

// MARK: - Preview

#Preview {
    ZStack {
        Color(hex: "020617")
            .ignoresSafeArea()
        
        VStack(spacing: 24) {
            LayRunaLogoMark(isAnimating: .constant(true))
                .frame(width: 120, height: 120)
            
            Text("LayRuna")
                .font(LayRunaTheme.Typography.title(28))
                    .fontWeight(.bold)
                .foregroundColor(.white)
                .tracking(4)
        }
    }
}
