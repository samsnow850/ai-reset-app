import SwiftUI
import UIKit

enum Theme {
    static let canvas = Color(light: 0xEEF1F2, dark: 0x0E1215)
    static let surface = Color(light: 0xF9FAFA, dark: 0x1A2025)
    static let ink = Color(light: 0x2E3A40, dark: 0xE4EBEE)
    static let onInk = Color(light: 0xF9FAFA, dark: 0x12181B)
    static let secondaryText = Color(light: 0x6B777D, dark: 0x93A1A8)
    static let track = Color(light: 0xDFE4E7, dark: 0x2A3238)
    static let chip = Color(light: 0xE6EAEC, dark: 0x232A30)

    static let mint = Color(hex: 0x3CBF8E)
    static let coral = Color(hex: 0xE25C5C)
    static let amber = Color(hex: 0xE9A23B)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    init(hexString: String) {
        let cleaned = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        self.init(hex: UInt32(cleaned, radix: 16) ?? 0x2E3A40)
    }

    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1
            )
        })
    }
}

enum BrandLogo {
    /// Real app logo for well-known services (asset name), matched by service name.
    static func asset(for serviceName: String?) -> String? {
        guard let key = serviceName?.lowercased().trimmingCharacters(in: .whitespaces) else { return nil }
        switch key {
        case "claude": return "brand-claude"
        case "chatgpt": return "brand-chatgpt"
        case "codex": return "brand-codex"
        case "gemini": return "brand-gemini"
        case "cursor": return "brand-cursor"
        case "antigravity": return "brand-antigravity"
        default: return nil
        }
    }
}

/// Rounded-square service badge: the real brand logo for known services,
/// otherwise an SF Symbol on a soft tinted background.
struct ServiceBadge: View {
    let symbol: String
    let tintHex: String
    var size: CGFloat = 34
    /// Service name; when it matches a known brand the logo is shown instead of `symbol`.
    var brand: String? = nil

    var body: some View {
        let tint = Color(hexString: tintHex)
        if let asset = BrandLogo.asset(for: brand) {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(Theme.chip)
                .frame(width: size, height: size)
                .overlay {
                    Image(asset)
                        .resizable()
                        .scaledToFit()
                        .foregroundStyle(Theme.ink)
                        .padding(size * 0.17)
                }
                .accessibilityHidden(true)
        } else {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(tint.opacity(0.16))
                .frame(width: size, height: size)
                .overlay {
                    Image(systemName: symbol)
                        .font(.system(size: size * 0.48, weight: .semibold))
                        .foregroundStyle(tint)
                }
                .accessibilityHidden(true)
        }
    }
}

/// Thin capsule progress bar used on the dashboard.
struct CapsuleBar: View {
    let fraction: Double
    let color: Color

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                Capsule()
                    .fill(color)
                    .frame(width: max(geo.size.height, geo.size.width * min(max(fraction, 0), 1)))
            }
        }
        .frame(height: 8)
        .animation(.smooth(duration: 0.6), value: fraction)
    }
}
