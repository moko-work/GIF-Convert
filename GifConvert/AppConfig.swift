import Foundation

enum AppConfig {
    static let repositoryURL = "https://github.com/moko-work/GIF-Convert"
    static let discordURL = ""
    static let references: [(name: String, note: String, url: String)] = [
        (
            name: "swiftui-flx",
            note: "部品の作りの参考にしています（MIT）。",
            url: "https://github.com/Commencement-Technology/swiftui-flx"
        ),
        (
            name: "SkimUI",
            note: "色と操作感の参考にしています（MIT）。",
            url: "https://github.com/sunghyun-k/skim-ui-ios"
        ),
        (
            name: "live-wallpaper",
            note: "変換アプリの流れの参考にしています（MIT）。",
            url: "https://github.com/muhammadahmad665/live-wallpaper"
        )
    ]
}
