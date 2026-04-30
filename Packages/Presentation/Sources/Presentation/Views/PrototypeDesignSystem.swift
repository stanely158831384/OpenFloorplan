import SwiftUI

enum PrototypeDesignSystem {
    static let brand = Color(hex: 0x194C99)
    static let brandLight = Color.dynamic(light: Color(hex: 0x194C99).opacity(0.1), dark: Color(hex: 0x6FA3FF).opacity(0.22))
    static let bg = Color.dynamic(light: Color(hex: 0xF2F2F7), dark: Color(hex: 0x0F1115))
    static let card = Color.dynamic(light: .white, dark: Color(hex: 0x1A1D24))
    static let field = Color.dynamic(light: .white, dark: Color(hex: 0x252A34))
    static let textSecondary = Color.dynamic(light: Color(hex: 0x8A8A8E), dark: Color(hex: 0xA8AFBD))
    static let success = Color(hex: 0x34C759)
    static let radius: CGFloat = 14
}

struct PrototypeCardModifier: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(16)
            .background(PrototypeDesignSystem.card)
            .clipShape(RoundedRectangle(cornerRadius: PrototypeDesignSystem.radius, style: .continuous))
    }
}

extension View {
    func prototypeCard() -> some View {
        modifier(PrototypeCardModifier())
    }

    @ViewBuilder
    func inlineNavigationBarTitleDisplayModeIfSupported() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }
}

extension Color {
    init(hex: UInt, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    static func dynamic(light: Color, dark: Color) -> Color {
        #if canImport(UIKit)
        return Color(UIColor { trait in
            trait.userInterfaceStyle == .dark ? UIColor(dark) : UIColor(light)
        })
        #elseif canImport(AppKit)
        return Color(NSColor(name: nil) { appearance in
            if appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                return NSColor(dark)
            }
            return NSColor(light)
        })
        #else
        return light
        #endif
    }
}
