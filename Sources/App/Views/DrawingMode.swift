import SwiftUI

/// What clicking or pressing keys does on a drawing, when it isn't the usual.
enum DrawingMode: Equatable {
    /// `isSilencing` is whether keys really do nothing else.
    case listening(isSilencing: Bool), painting, erasing

    var name: String {
        switch self {
        case .listening: "Listening"
        case .painting: "Painting"
        case .erasing: "Erasing"
        }
    }

    var symbol: String {
        switch self {
        case .listening: "ear"
        case .painting: "paintbrush.fill"
        case .erasing: "eraser.fill"
        }
    }

    var explanation: String {
        switch self {
        case .listening(isSilencing: true): "Press a key on your keyboard to pick it. Keys do nothing else. Hold Esc to stop."
        case .listening(isSilencing: false): "Press a key to pick it. Keys still do their usual job, until you let the app control the Mac."
        case .painting: "Click or drag across keys to color them."
        case .erasing: "Click or drag across keys to remove their own color."
        }
    }

    /// Dark enough for white text, in light and dark.
    var color: Color {
        switch self {
        case .listening: Color(red: 0.05, green: 0.42, blue: 0.85)
        case .painting: Color(red: 0.08, green: 0.48, blue: 0.27)
        case .erasing: Color(red: 0.78, green: 0.17, blue: 0.24)
        }
    }
}

extension DrawingMode {
    /// For the buttons that turn a mode on, which are text on the window's own color.
    var buttonColor: Color {
        let bright = switch self {
        case .listening: NSColor(red: 0.42, green: 0.70, blue: 1, alpha: 1)
        case .painting: NSColor(red: 0.38, green: 0.82, blue: 0.54, alpha: 1)
        case .erasing: NSColor(red: 1, green: 0.52, blue: 0.55, alpha: 1)
        }
        return Theme.adaptive(NSColor(color), dark: bright)
    }
}

/// Puts a colored outline around the drawing while a mode is on, with a label that says what the mode does.
struct ModeFrame<Content: View>: View {
    let mode: DrawingMode?
    let stop: () -> Void
    @ViewBuilder let content: Content

    /// The height the label adds above the drawing.
    static var labelHeight: CGFloat { 40 }
    private let gap: CGFloat = 7

    var body: some View {
        VStack(spacing: 0) {
            if let mode { label(mode) }
            content
        }
        .background {
            if let mode { RoundedRectangle(cornerRadius: 14).strokeBorder(mode.color, lineWidth: 4).padding([.horizontal, .bottom], -gap) }
        }
        .onChange(of: mode) { AccessibilityNotification.Announcement(mode.map { "\($0.name). \($0.explanation)" } ?? "Stopped").post() }
    }

    private func label(_ mode: DrawingMode) -> some View {
        HStack(spacing: 8) {
            Image(systemName: mode.symbol)
            Text(mode.name).fontWeight(.bold).fixedSize()
            Text(mode.explanation).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 8)
            Button(action: stop) {
                Text("Stop").fontWeight(.semibold).padding(.horizontal, 10).padding(.vertical, 3).background(.white.opacity(0.22), in: .capsule).contentShape(.capsule)
            }
            .buttonStyle(.plain).fixedSize().accessibilityLabel("Stop \(mode.name.lowercased())")
        }
        .foregroundStyle(.white).padding(.horizontal, 8)
        .frame(height: Self.labelHeight - gap)
        .background { UnevenRoundedRectangle(topLeadingRadius: 14, topTrailingRadius: 14).fill(mode.color).padding(.horizontal, -gap) }
        .padding(.bottom, gap)
    }
}
