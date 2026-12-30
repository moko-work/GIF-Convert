import SwiftUI

@main
struct GifConvertApp: App {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("themeColor") private var themeColor = "green"

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint((ThemeColor(rawValue: themeColor) ?? .green).color)
                .preferredColorScheme(Appearance.colorScheme(appearance))
        }
    }
}
