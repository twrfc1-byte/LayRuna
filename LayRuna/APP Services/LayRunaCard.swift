import SwiftUI

/// A reusable card component with gradient background support for LayRuna UI
struct LayRunaCard<Content: View>: View {
    let gradient: LinearGradient?
    let backgroundColor: Color?
    let cornerRadius: CGFloat
    let content: Content
    
    init(
        gradient: LinearGradient? = nil,
        backgroundColor: Color? = nil,
        cornerRadius: CGFloat = 12,
        @ViewBuilder content: () -> Content
    ) {
        self.gradient = gradient
        self.backgroundColor = backgroundColor ?? Color(.systemBackground)
        self.cornerRadius = cornerRadius
        self.content = content()
    }
    
    var body: some View {
        content
            .padding()
            .background(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .fill(
                        gradient != nil
                        ? AnyShapeStyle(gradient!)
                        : AnyShapeStyle(backgroundColor!)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(Color(.systemGray5), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 8, x: 0, y: 2)
    }
}


