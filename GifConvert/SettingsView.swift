import SwiftUI

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("themeColor") private var themeColor = "green"
    @State private var cacheBytes: Int64 = 0
    @State private var confirmingClearCache = false

    private var versionText: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
    }

    var body: some View {
        NavigationStack {
            Form {
                appearanceSection
                dataSection
                aboutSection
            }
            .padding(.bottom, 8)
            .navigationTitle("設定")
            .onAppear {
                cacheBytes = FileStore.cacheByteCount()
            }
            .confirmationDialog("変換結果の一時ファイルを削除しますか？", isPresented: $confirmingClearCache, titleVisibility: .visible) {
                Button("削除する", role: .destructive) {
                    FileStore.clearCache()
                    cacheBytes = FileStore.cacheByteCount()
                }
                Button("キャンセル", role: .cancel) {}
            }
        }
    }

    private var appearanceSection: some View {
        Section("外観") {
            Picker(selection: $appearance) {
                Text("システム").tag("system")
                Text("ライト").tag("light")
                Text("ダーク").tag("dark")
            } label: {
                Label("外観", systemImage: "circle.lefthalf.filled")
            }
            .pickerStyle(.segmented)
            Picker(selection: $themeColor) {
                ForEach(ThemeColor.allCases) { theme in
                    Label {
                        Text(theme.label)
                    } icon: {
                        Image(systemName: "circle.fill")
                            .foregroundStyle(theme.color)
                    }
                    .tag(theme.rawValue)
                }
            } label: {
                Label("テーマカラー", systemImage: "paintpalette")
            }
        }
    }

    private var dataSection: some View {
        Section("保存とデータ") {
            LabeledContent {
                Text(Format.bytes(cacheBytes))
            } label: {
                Label("一時ファイル", systemImage: "folder")
            }
            Text("変換結果はこの端末の中だけに置かれます。写真アプリへ保存するか、共有してから削除してください。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Button(role: .destructive) {
                confirmingClearCache = true
            } label: {
                Label("一時ファイルを削除", systemImage: "trash")
            }
            .disabled(cacheBytes == 0)
        }
    }

    private var aboutSection: some View {
        Section("アプリ情報") {
            NavigationLink { HelpView() } label: {
                Label("使い方", systemImage: "questionmark.circle")
            }
            if let url = URL(string: AppConfig.repositoryURL), !AppConfig.repositoryURL.isEmpty {
                Link(destination: url) {
                    HStack {
                        Label("リポジトリ", systemImage: "chevron.left.forwardslash.chevron.right")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let url = URL(string: AppConfig.discordURL), !AppConfig.discordURL.isEmpty {
                Link(destination: url) {
                    HStack {
                        Label("Discord", systemImage: "bubble.left.and.bubble.right")
                            .foregroundStyle(.primary)
                        Spacer()
                        Image(systemName: "arrow.up.right")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            NavigationLink { ReferencesView() } label: {
                Label("参考リポジトリ", systemImage: "books.vertical")
            }
            LabeledContent {
                Text(versionText)
            } label: {
                Label("バージョン", systemImage: "info.circle")
            }
        }
    }
}

private struct HelpView: View {
    var body: some View {
        List {
            Label("GIFを1つ選ぶと動画になります", systemImage: "play.rectangle")
            Label("動画を1つ選ぶとGIFになります", systemImage: "photo.stack")
            Label("写真を複数選ぶとGIFになります。順番は上下ボタンで変えられます", systemImage: "arrow.up.arrow.down")
            Label("変換はすべてこの端末の中で行われます", systemImage: "iphone")
            Label("できあがったら写真アプリへ保存するか、共有できます", systemImage: "square.and.arrow.up")
            Label("滑らかにするほど容量と変換時間が増えます", systemImage: "speedometer")
        }
        .padding(.bottom, 8)
        .navigationTitle("使い方")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ReferencesView: View {
    var body: some View {
        List {
            ForEach(Array(AppConfig.references.enumerated()), id: \.offset) { _, reference in
                if let url = URL(string: reference.url) {
                    Link(destination: url) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(reference.name).foregroundStyle(.primary)
                            if !reference.note.isEmpty {
                                Text(reference.note)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reference.name)
                        if !reference.note.isEmpty {
                            Text(reference.note)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(.bottom, 8)
        .navigationTitle("参考リポジトリ")
        .navigationBarTitleDisplayMode(.inline)
    }
}
