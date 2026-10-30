import SwiftUI
import Combine

struct RecoveryBannerView: View {
    let message: String
    var onRetry: (() -> Void)? = nil
    let onDismiss: () -> Void
    var supportURL: URL? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundColor(.white)
                Text(message).font(.subheadline).lineLimit(3).foregroundColor(.white)
                Spacer()
                Button(action: onDismiss) { Image(systemName: "xmark").font(.caption).foregroundColor(.white) }
            }
            HStack(spacing: 12) {
                if let onRetry = onRetry {
                    Button(action: onRetry) { Text("common.retry".localized).font(.subheadline.weight(.medium)).foregroundColor(.white) }
                }
                if let url = supportURL {
                    Link(destination: url) { Text("common.get_help".localized).font(.subheadline).foregroundColor(.white.opacity(0.9)) }
                }
            }
        }
        .padding(12)
        .background(Color.orange.opacity(0.95))
        .cornerRadius(12)
        .padding(.horizontal)
        .padding(.top, 8)
        .shadow(radius: 4)
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.spring(), value: message)
    }
}
