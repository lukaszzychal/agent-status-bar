import SwiftUI
import AgentStatusCore

/// Colours the author can change in config.json (`needsInputColor`, e.g. "#FF2D92").
enum Palette {
    static var needsInput = Color(red: 1, green: 0.84, blue: 0.04)   // #FFD60A; orange was hard to see on the menu bar
}

extension Color {
    init?(hex: String) {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else { return nil }
        self.init(.sRGB, red: Double((value >> 16) & 0xFF) / 255, green: Double((value >> 8) & 0xFF) / 255,
                  blue: Double(value & 0xFF) / 255)
    }
}

extension SessionStatus {
    var color: Color {
        switch self {
        case .needsInput: return Palette.needsInput
        case .error: return .red
        case .running: return .blue
        case .done: return .green
        }
    }
}
