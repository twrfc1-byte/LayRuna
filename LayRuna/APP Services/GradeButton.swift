import SwiftUI

enum GradeStyle {
    case again, good, easy

    var background: Color {
        switch self {
        case .again: return Color(.systemGray5)
        case .good:  return Color(.systemBlue)
        case .easy:  return Color(.systemGray5)
        }
    }

    var foreground: Color {
        switch self {
        case .again: return .primary
        case .good:  return .white
        case .easy:  return .primary
        }
    }
}

struct GradeButton: View {
    let title: String
    let style: GradeStyle
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.headline)
                .padding(.vertical, 10)
                .padding(.horizontal, 18)
                .background(style.background)
                .foregroundStyle(style.foreground)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
