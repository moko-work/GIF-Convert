import SwiftUI
import UIKit

enum ThemeColor: String, CaseIterable, Identifiable {
    case green, orange, blue
    var id: String { rawValue }
    var label: String {
        switch self {
        case .green: return "グリーン"
        case .orange: return "オレンジ"
        case .blue: return "ブルー"
        }
    }
    var color: Color {
        switch self {
        case .green:
            return Color(UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 0.184, green: 0.749, blue: 0.373, alpha: 1)
                    : UIColor(red: 0.090, green: 0.631, blue: 0.282, alpha: 1)
            })
        case .orange:
            return Color(UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 1.0, green: 0.624, blue: 0.039, alpha: 1)
                    : UIColor(red: 1.0, green: 0.584, blue: 0.0, alpha: 1)
            })
        case .blue:
            return Color(UIColor { trait in
                trait.userInterfaceStyle == .dark
                    ? UIColor(red: 0.039, green: 0.518, blue: 1.0, alpha: 1)
                    : UIColor(red: 0.0, green: 0.478, blue: 1.0, alpha: 1)
            })
        }
    }
    static var current: ThemeColor {
        ThemeColor(rawValue: UserDefaults.standard.string(forKey: "themeColor") ?? "") ?? .green
    }
}

extension Color {
    static var themeAccent: Color { ThemeColor.current.color }
    static let pageBackground = Color(uiColor: .systemGroupedBackground)
    static let cardBackground = Color(uiColor: .secondarySystemGroupedBackground)
    static let subtleBackground = Color(uiColor: .tertiarySystemGroupedBackground)
    static let separatorColor = Color(uiColor: .separator)
}

enum Appearance {
    static func colorScheme(_ value: String) -> ColorScheme? {
        switch value {
        case "light": return .light
        case "dark": return .dark
        default: return nil
        }
    }
}

enum Format {
    static func bytes(_ bytes: Int64) -> String {
        if bytes <= 0 { return "0 KB" }
        let units = ["バイト", "KB", "MB", "GB", "TB"]
        var value = Double(bytes)
        var unit = 0
        while value >= 1000 && unit < units.count - 1 {
            value /= 1000
            unit += 1
        }
        if unit == 0 { return "\(bytes) バイト" }
        let text = value >= 100 ? String(format: "%.0f", value) : String(format: "%.1f", value)
        return "\(text.hasSuffix(".0") ? String(text.dropLast(2)) : text) \(units[unit])"
    }
}

struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
