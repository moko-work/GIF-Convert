import AVKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct ConvertView: View {
    @State private var items: [PickedItem] = []
    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var showingFileImporter = false

    @State private var maxWidth = 0
    @State private var repeatCount = 1
    @State private var backgroundIsBlack = false
    @State private var fps = 30
    @State private var startText = "0"
    @State private var lengthText = "0"
    @State private var photoInterval = 0.1
    @State private var photoFitCover = false

    @State private var busy = false
    @State private var progress = 0.0
    @State private var convertTask: Task<Void, Never>?
    @State private var result: ConvertResult?
    @State private var errorText: String?
    @State private var noticeText: String?
    @State private var showingShare = false
    @State private var videoDuration: Double?
    @FocusState private var numberFieldFocused: Bool

    private var mode: ConversionMode? {
        let kinds = items.map(\.kind)
        if items.count == 1 && kinds[0] == .gif { return .gifToVideo }
        if items.count == 1 && kinds[0] == .video { return .videoToGif }
        if items.count >= 2 && kinds.allSatisfy({ $0 == .photo }) { return .photosToGif }
        return nil
    }

    private var problem: String? {
        if items.isEmpty || mode != nil { return nil }
        if items.count == 1 && items[0].kind == .photo {
            return "写真は2枚以上選んでください。"
        }
        return "GIF・動画は1つだけ、写真は複数枚だけ、という組み合わせで選んでください。"
    }

    private var estimatedFrames: Int? {
        guard mode == .videoToGif, let videoDuration else { return nil }
        let start = max(0, Double(startText) ?? 0)
        let lengthInput = max(0, Double(lengthText) ?? 0)
        let available = max(0, videoDuration - start)
        let length = lengthInput > 0 ? min(lengthInput, available) : available
        return max(1, Int(length * Double(fps)))
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geometry in
                ScrollView {
                    Group {
                        if geometry.size.width >= 700 {
                            HStack(alignment: .top, spacing: 16) {
                                VStack(alignment: .leading, spacing: 16) { leftColumn }
                                    .frame(maxWidth: .infinity)
                                VStack(alignment: .leading, spacing: 16) { rightColumn }
                                    .frame(width: 360)
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 16) {
                                leftColumn
                                rightColumn
                            }
                        }
                    }
                    .frame(maxWidth: 1120)
                    .frame(maxWidth: .infinity)
                    .padding(16)
                    .padding(.bottom, 24)
                }
            }
            .background(Color.pageBackground)
            .navigationTitle("GIF変換")
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { numberFieldFocused = false }
                }
            }
        }
        .onChange(of: pickerItems) { newItems in
            guard !newItems.isEmpty else { return }
            pickerItems = []
            Task { await loadPickerItems(newItems) }
        }
        .fileImporter(
            isPresented: $showingFileImporter,
            allowedContentTypes: [.gif, .movie, .image],
            allowsMultipleSelection: true
        ) { outcome in
            switch outcome {
            case .success(let urls):
                loadFiles(urls)
            case .failure:
                errorText = "ファイルを開けませんでした。"
            }
        }
        .sheet(isPresented: $showingShare) {
            if let result {
                ShareSheet(items: [result.url])
            }
        }
    }

    @ViewBuilder
    private var leftColumn: some View {
        modeCard
        pickCard
        if !items.isEmpty {
            previewCard
        } else {
            placeholderCard
        }
        if let result {
            resultCard(result)
        }
    }

    @ViewBuilder
    private var rightColumn: some View {
        if let mode {
            Text(mode == .photosToGif ? "写真 \(items.count)枚 → GIF" : mode.label)
                .font(.title3.bold())
            settingsCard
            convertButton
        } else {
            summaryCard
        }
        if busy {
            progressCard
        }
        if let problem {
            Text(problem)
                .font(.subheadline)
                .foregroundStyle(.red)
        }
        if let errorText {
            Text(errorText)
                .font(.subheadline)
                .foregroundStyle(.red)
        }
        if let noticeText {
            Text(noticeText)
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var modeCard: some View {
        HStack(spacing: 8) {
            modeChip("GIF → 動画", active: mode == .gifToVideo)
            modeChip("動画 → GIF", active: mode == .videoToGif)
            modeChip("写真 → GIF", active: mode == .photosToGif)
        }
    }

    private func modeChip(_ title: String, active: Bool) -> some View {
        Text(title)
            .font(.subheadline.bold())
            .foregroundStyle(active ? Color.themeAccent : Color.secondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 12)
            .background(
                active ? Color.themeAccent.opacity(0.1) : Color.cardBackground,
                in: RoundedRectangle(cornerRadius: 14)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .stroke(active ? Color.themeAccent : Color.clear, lineWidth: 1)
            }
    }

    private var placeholderCard: some View {
        VStack(spacing: 10) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text("ここにプレビューが出ます")
                .font(.headline)
            Text("GIF・動画・写真を選んでください")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 300)
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
                .foregroundStyle(Color.secondary.opacity(0.4))
        }
    }

    private var summaryCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("変換の設定")
                .font(.headline)
            Text("選んだ内容に合わせて、ここに設定が出ます。幅は元のまま、動画 → GIFは30fpsが既定です。滑らかにするほど容量と変換時間が増えます。")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
    }

    private var pickCard: some View {
        VStack(spacing: 12) {
            PhotosPicker(
                selection: $pickerItems,
                matching: .any(of: [.images, .videos]),
                photoLibrary: .shared()
            ) {
                Label("写真・動画を選ぶ", systemImage: "photo.on.rectangle.angled")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(.white)
                    .background(Color.themeAccent, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(busy)

            Button {
                showingFileImporter = true
            } label: {
                Label("ファイルを選ぶ", systemImage: "folder")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(Color.themeAccent)
                    .background(Color.subtleBackground, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(PressableButtonStyle())
            .disabled(busy)

            Text("GIF 1つ → 動画　・　動画 1つ → GIF　・　写真複数枚 → GIF")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            if !items.isEmpty {
                Button("選び直す", role: .destructive) {
                    items = []
                    result = nil
                    videoDuration = nil
                    errorText = nil
                    noticeText = nil
                }
                .font(.subheadline)
                .disabled(busy)
            }
        }
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            if items.count == 1 {
                singlePreview(items[0])
            } else {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    HStack(spacing: 12) {
                        thumbnailView(item)
                            .frame(width: 64, height: 48)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        Text("\(index + 1). \(item.name)")
                            .font(.subheadline)
                            .lineLimit(1)
                        Spacer()
                        Button {
                            items.swapAt(index, index - 1)
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .disabled(index == 0 || busy)
                        Button {
                            items.swapAt(index, index + 1)
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .disabled(index == items.count - 1 || busy)
                        Button(role: .destructive) {
                            items.remove(at: index)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .disabled(busy)
                    }
                    .buttonStyle(PressableButtonStyle())
                }
            }
        }
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
    }

    @ViewBuilder
    private func singlePreview(_ item: PickedItem) -> some View {
        switch item.kind {
        case .gif:
            AnimatedImageView(url: item.url)
                .frame(maxWidth: .infinity)
                .frame(height: 260)
        case .video:
            VideoPlayer(player: mutedPlayer(url: item.url))
                .frame(height: 260)
                .clipShape(RoundedRectangle(cornerRadius: 12))
        case .photo:
            thumbnailView(item)
                .frame(maxWidth: .infinity)
                .frame(height: 260)
        }
        Text(item.name)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }

    @ViewBuilder
    private func thumbnailView(_ item: PickedItem) -> some View {
        if let thumbnail = item.thumbnail {
            Image(uiImage: thumbnail)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                Color.subtleBackground
                Image(systemName: "photo")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func mutedPlayer(url: URL) -> AVPlayer {
        let player = AVPlayer(url: url)
        player.isMuted = true
        return player
    }

    private var settingsCard: some View {
        VStack(spacing: 0) {
            settingRow("幅") {
                Picker("幅", selection: $maxWidth) {
                    Text("元のまま").tag(0)
                    Text("最大 1080px").tag(1080)
                    Text("最大 720px").tag(720)
                    Text("最大 480px").tag(480)
                    Text("最大 320px").tag(320)
                }
                .pickerStyle(.menu)
            }
            if mode == .gifToVideo {
                Divider()
                settingRow("繰り返し") {
                    Picker("繰り返し", selection: $repeatCount) {
                        Text("1回").tag(1)
                        Text("2回").tag(2)
                        Text("3回").tag(3)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 180)
                }
                Divider()
                backgroundRow
            }
            if mode == .videoToGif {
                Divider()
                settingRow("フレームレート") {
                    Picker("フレームレート", selection: $fps) {
                        Text("12 fps").tag(12)
                        Text("15 fps").tag(15)
                        Text("24 fps").tag(24)
                        Text("30 fps").tag(30)
                        Text("50 fps").tag(50)
                    }
                    .pickerStyle(.menu)
                }
                Divider()
                settingRow("開始（秒）") {
                    TextField("0", text: $startText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                        .focused($numberFieldFocused)
                }
                Divider()
                settingRow("長さ（秒、0で最後まで）") {
                    TextField("0", text: $lengthText)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                        .focused($numberFieldFocused)
                }
                if let estimatedFrames, estimatedFrames > 600 {
                    Divider()
                    Text("約\(estimatedFrames)フレームになります。容量と変換時間が大きくなります。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                }
            }
            if mode == .photosToGif {
                Divider()
                settingRow("1枚あたり") {
                    Picker("1枚あたり", selection: $photoInterval) {
                        Text("0.03秒").tag(0.03)
                        Text("0.05秒").tag(0.05)
                        Text("0.1秒").tag(0.1)
                        Text("0.2秒").tag(0.2)
                        Text("0.5秒").tag(0.5)
                        Text("1秒").tag(1.0)
                        Text("2秒").tag(2.0)
                    }
                    .pickerStyle(.menu)
                }
                Divider()
                settingRow("合わせ方") {
                    Picker("合わせ方", selection: $photoFitCover) {
                        Text("全体を表示").tag(false)
                        Text("切り抜いて埋める").tag(true)
                    }
                    .pickerStyle(.menu)
                }
                Divider()
                backgroundRow
            }
        }
        .padding(.horizontal, 16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
        .disabled(busy)
    }

    private var backgroundRow: some View {
        settingRow("背景") {
            Picker("背景", selection: $backgroundIsBlack) {
                Text("白").tag(false)
                Text("黒").tag(true)
            }
            .pickerStyle(.segmented)
            .frame(width: 140)
        }
    }

    private func settingRow<Content: View>(
        _ title: String, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack {
            Text(title)
            Spacer()
            content()
        }
        .padding(.vertical, 10)
    }

    private var convertButton: some View {
        Button {
            startConversion()
        } label: {
            Text("変換する")
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
                .foregroundStyle(.white)
                .background(Color.themeAccent, in: RoundedRectangle(cornerRadius: 16))
        }
        .buttonStyle(PressableButtonStyle())
        .disabled(busy)
        .opacity(busy ? 0.5 : 1)
    }

    private var progressCard: some View {
        VStack(spacing: 12) {
            ProgressView(value: progress)
                .tint(Color.themeAccent)
            HStack {
                Text("変換中… \(Int(progress * 100))%")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("中止", role: .destructive) {
                    convertTask?.cancel()
                }
                .font(.subheadline.bold())
            }
        }
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
    }

    private func resultCard(_ result: ConvertResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("できました")
                .font(.headline)
            if result.isVideo {
                VideoPlayer(player: AVPlayer(url: result.url))
                    .frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .id(result.url)
            } else {
                AnimatedImageView(url: result.url)
                    .frame(maxWidth: .infinity)
                    .frame(height: 260)
            }
            Text("\(result.url.lastPathComponent)　\(Format.bytes(result.byteCount))")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            HStack(spacing: 12) {
                Button {
                    saveResult(result)
                } label: {
                    Label("写真に保存", systemImage: "square.and.arrow.down")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .foregroundStyle(.white)
                        .background(Color.themeAccent, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PressableButtonStyle())
                Button {
                    showingShare = true
                } label: {
                    Label("共有", systemImage: "square.and.arrow.up")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .foregroundStyle(Color.themeAccent)
                        .background(Color.subtleBackground, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(PressableButtonStyle())
            }
        }
        .padding(16)
        .background(Color.cardBackground, in: RoundedRectangle(cornerRadius: 18))
    }

    @MainActor
    private func loadPickerItems(_ pickerItems: [PhotosPickerItem]) async {
        errorText = nil
        var loaded: [PickedItem] = []
        for (index, pickerItem) in pickerItems.enumerated() {
            let type = pickerItem.supportedContentTypes.first
            guard let itemKind = kind(of: type, fileName: "") else { continue }
            guard let data = try? await pickerItem.loadTransferable(type: Data.self) else { continue }
            let ext = type?.preferredFilenameExtension ?? "dat"
            let name = "item-\(index + 1).\(ext)"
            guard let url = try? FileStore.importData(data, name: name) else { continue }
            loaded.append(PickedItem(url: url, name: name, kind: itemKind))
        }
        if loaded.isEmpty {
            errorText = "選んだ項目を読み込めませんでした。"
            return
        }
        await addItems(loaded)
    }

    private func loadFiles(_ urls: [URL]) {
        errorText = nil
        var loaded: [PickedItem] = []
        for url in urls {
            guard let itemKind = kind(of: UTType(filenameExtension: url.pathExtension), fileName: url.lastPathComponent) else {
                continue
            }
            guard let copied = try? FileStore.importFile(at: url) else { continue }
            loaded.append(PickedItem(url: copied, name: url.lastPathComponent, kind: itemKind))
        }
        if loaded.isEmpty {
            errorText = "対応していないファイルです。"
            return
        }
        Task { await addItems(loaded) }
    }

    @MainActor
    private func addItems(_ newItems: [PickedItem]) async {
        items.append(contentsOf: newItems)
        result = nil
        noticeText = nil
        for item in newItems {
            if item.kind == .video {
                videoDuration = await Converter.videoDuration(url: item.url)
            }
            if let thumbnail = await Converter.thumbnail(url: item.url, kind: item.kind),
               let index = items.firstIndex(where: { $0.id == item.id }) {
                items[index].thumbnail = thumbnail
            }
        }
    }

    private func startConversion() {
        guard let mode, !busy else { return }
        let options = ConvertOptions(
            maxWidth: maxWidth,
            repeatCount: repeatCount,
            backgroundIsBlack: backgroundIsBlack,
            fps: fps,
            startSeconds: max(0, Double(startText) ?? 0),
            lengthSeconds: max(0, Double(lengthText) ?? 0),
            photoInterval: photoInterval,
            photoFitCover: photoFitCover
        )
        let currentItems = items
        busy = true
        progress = 0
        result = nil
        errorText = nil
        noticeText = nil
        convertTask = Task.detached(priority: .userInitiated) {
            do {
                let handler: ProgressHandler = { value in
                    Task { @MainActor in progress = value }
                }
                let converted: ConvertResult
                switch mode {
                case .gifToVideo:
                    converted = try await Converter.gifToVideo(
                        item: currentItems[0], options: options, progress: handler
                    )
                case .videoToGif:
                    converted = try await Converter.videoToGif(
                        item: currentItems[0], options: options, progress: handler
                    )
                case .photosToGif:
                    converted = try await Converter.photosToGif(
                        items: currentItems, options: options, progress: handler
                    )
                }
                await MainActor.run {
                    result = converted
                    busy = false
                    progress = 1
                }
            } catch is CancellationError {
                await MainActor.run {
                    busy = false
                    noticeText = "中止しました。"
                }
            } catch {
                await MainActor.run {
                    busy = false
                    errorText = (error as? LocalizedError)?.errorDescription ?? "変換に失敗しました。"
                }
            }
        }
    }

    private func saveResult(_ result: ConvertResult) {
        Task {
            do {
                try await Converter.saveToPhotoLibrary(result: result)
                await MainActor.run {
                    noticeText = "写真アプリに保存しました。"
                    errorText = nil
                }
            } catch {
                await MainActor.run {
                    errorText = (error as? LocalizedError)?.errorDescription ?? "写真アプリへ保存できませんでした。"
                }
            }
        }
    }
}
