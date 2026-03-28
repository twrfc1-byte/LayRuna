import SwiftUI

struct MicButton: View {
    let isRecording: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: isRecording ? "mic.fill" : "mic")
                .font(LayRunaTheme.Typography.title(28))
                .padding(16)
                .background(Circle().strokeBorder(.blue, lineWidth: 2))
        }
        .accessibilityLabel("accessibility.microphone".localized)
    }
}
