
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Darwin
import CoreFoundation
import CoreServices
import ImageIO
import AVFoundation
import CoreMedia
import AudioToolbox
import Combine

// MARK: - ContentView

struct ContentView: View {

    @State private var selectedTab: ViewerTab = .general
    @State private var selectedItemID: String?

    @State private var currentURL: URL?

    @State private var generalItems: [AttributeItem] = []
    @State private var imageItems: [AttributeItem] = []
    @State private var videoItems: [AttributeItem] = []
    @State private var audioItems: [AttributeItem] = []
    @State private var extendedItems: [AttributeItem] = []

    @State private var currentMediaKind: MediaKind?
    @State private var currentIsDirectory = false
    @State private var isLoadingMedia = false
    @State private var mediaLoadID = UUID()
    @State private var scopedAccess: SecurityScopedAccess?
    @State private var isDropTargeted = false

    // Launch Services からのファイル／フォルダ受け取り窓口。
    // AppDelegate より先に Window が生成されても、要求を保持して後から処理する。
    @StateObject private var openRequestRelay = AppOpenRequestRelay.shared

    @State private var showAlert = false
    @State private var alertMessage = ""

    @State private var valueController = ValueTextController()

    private var currentItems: [AttributeItem] {
        switch selectedTab {
        case .general:
            return generalItems
        case .image:
            return imageItems
        case .video:
            return videoItems
        case .audio:
            return audioItems
        case .attributes:
            return extendedItems
        }
    }

    private var selectedItem: AttributeItem? {
        currentItems.first { $0.id == selectedItemID }
            ?? currentItems.first
    }

    var body: some View {
        VStack(spacing: 0) {

            // 1. メニュータブ

            MenuTabBar(selection: $selectedTab)
                .frame(height: 42)

            Divider()

            // 2. 属性一覧

            VStack(spacing: 8) {

                HStack {
                    Text(selectedTab.title)
                        .font(.system(size: 14, weight: .semibold))

                    Spacer()

                    Text(currentURL?.lastPathComponent ?? "ファイル未選択")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    if !currentItems.isEmpty {
                        Text("\(currentItems.count) 項目")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                AttributeListView(
                    items: currentItems,
                    selectedID: $selectedItemID,
                    extended: selectedTab == .attributes,
                    emptyMessage: emptyMessage
                )
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(height: 260)

            Divider()

            // 3. 選択した属性の値

            ValueViewerView(
                item: selectedItem,
                controller: valueController
            )
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(height: 100)

            Divider()

            // 4. 下部機能アイコン

            BottomActionBar(
                selection: $selectedTab,
                openFile: openFile,
                openFolder: openFolder,
                refresh: refresh,
                copy: copyValue,
                save: saveText,
                quit: quit
            )
            .frame(height: 120)
        }
        .frame(width: 800, height: 550)
        .background(Color(nsColor: .windowBackgroundColor))
        .onDrop(of: [UTType.fileURL], isTargeted: $isDropTargeted, perform: handleDrop)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 8)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8, 4]))
                    .padding(4)
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            consumePendingAppOpenURLs()
        }
        .onChange(of: openRequestRelay.generation) { _, _ in
            consumePendingAppOpenURLs()
        }
        .onChange(of: selectedTab) { _, _ in
            selectedItemID = currentItems.first?.id
        }
        .alert("AttributeViewer", isPresented: $showAlert) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(alertMessage)
        }
    }

    private var emptyMessage: String {
        if currentURL == nil {
            return "ファイルまたはフォルダを開いてください"
        }

        switch selectedTab {
        case .general:
            return "基本情報を取得できません"
        case .image:
            if currentIsDirectory { return "フォルダではイメージ情報を表示しません" }
            if currentMediaKind != .image { return "このファイルはイメージ形式ではありません" }
            return isLoadingMedia ? "イメージメタデータを取得しています…" : "イメージメタデータを取得できませんでした"
        case .video:
            if currentIsDirectory { return "フォルダではビデオ情報を表示しません" }
            if currentMediaKind != .video { return "このファイルはビデオ形式ではありません" }
            return isLoadingMedia ? "ビデオメタデータを取得しています…" : "ビデオメタデータを取得できませんでした"
        case .audio:
            if currentIsDirectory { return "フォルダではオーディオ情報を表示しません" }
            if currentMediaKind != .audio { return "このファイルはオーディオ形式ではありません" }
            return isLoadingMedia ? "オーディオメタデータを取得しています…" : "オーディオメタデータを取得できませんでした"
        case .attributes:
            return "拡張属性は見つかりませんでした"
        }
    }

    // MARK: Open File

    private func openFile() {
        let panel = NSOpenPanel()

        panel.title = "ファイルを開く"
        panel.prompt = "開く"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK,
           let url = panel.url {
            openURL(url)
        }
    }

    // MARK: Open Folder

    private func openFolder() {
        let panel = NSOpenPanel()

        panel.title = "フォルダを開く"
        panel.prompt = "開く"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false

        if panel.runModal() == .OK,
           let url = panel.url {
            openURL(url)
        }
    }

    // MARK: Load Item

    private func openURL(_ url: URL) {
        guard url.isFileURL else {
            alertMessage = "ローカルファイルまたはフォルダを指定してください。"
            showAlert = true
            return
        }

        // ファイルパネル／ドロップで得たセキュリティスコープを保持する。
        scopedAccess = SecurityScopedAccess(url: url)
        loadItem(url)
    }

    private func loadItem(_ url: URL) {
        do {
            // 既存のフォルダ／基本情報／拡張属性の読み取り処理は変更しない。
            let newGeneral = try BasicInfoReader.read(url)
            let newExtended = ExtendedAttributeReader.read(url)

            currentURL = url
            generalItems = newGeneral
            extendedItems = newExtended
            imageItems = []
            videoItems = []
            audioItems = []
            isLoadingMedia = false

            let resourceValues = try? url.resourceValues(forKeys: [.isDirectoryKey])
            currentIsDirectory = resourceValues?.isDirectory ?? false
            currentMediaKind = MediaKind.detect(url)

            selectedTab = .general
            selectedItemID = newGeneral.first?.id

            // 古いファイルの非同期読み取り結果が後から反映されないよう識別する。
            let requestID = UUID()
            mediaLoadID = requestID

            if let kind = currentMediaKind {
                isLoadingMedia = true
                Task { @MainActor in
                    let items = await MediaMetadataReader.read(url, kind: kind)

                    guard currentURL == url, mediaLoadID == requestID else {
                        return
                    }

                    isLoadingMedia = false
                    switch kind {
                    case .image:
                        imageItems = items
                    case .video:
                        videoItems = items
                    case .audio:
                        audioItems = items
                    }

                    if selectedTab == kind.viewerTab {
                        selectedItemID = items.first?.id
                    }
                }
            }

        } catch {
            alertMessage = "ファイル情報を取得できませんでした。\n\n\(error.localizedDescription)"
            showAlert = true
        }
    }

    // MARK: Drag and Drop

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        let fileURLType = UTType.fileURL.identifier

        guard let provider = providers.first(where: {
            $0.hasItemConformingToTypeIdentifier(fileURLType)
        }) else {
            return false
        }

        if providers.count > 1 {
            alertMessage = "複数の項目がドロップされました。現在の画面では先頭の項目を開きます。"
            showAlert = true
        }

        provider.loadItem(forTypeIdentifier: fileURLType, options: nil) { item, error in
            if let error {
                Task { @MainActor in
                    alertMessage = "ドロップした項目を開けませんでした。\n\n\(error.localizedDescription)"
                    showAlert = true
                }
                return
            }

            let droppedURL: URL?
            if let url = item as? URL {
                droppedURL = url
            } else if let url = item as? NSURL {
                droppedURL = url as URL
            } else if let data = item as? Data {
                droppedURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let string = item as? String,
                      let url = URL(string: string), url.isFileURL {
                droppedURL = url
            } else {
                droppedURL = nil
            }

            guard let url = droppedURL, url.isFileURL else {
                Task { @MainActor in
                    alertMessage = "ドロップされた項目からファイル URL を取得できませんでした。"
                    showAlert = true
                }
                return
            }

            Task { @MainActor in
                openURL(url)
            }
        }

        return true
    }

    private func consumePendingAppOpenURLs() {
        let urls = openRequestRelay.takePendingURLs()
        guard let url = urls.first else { return }

        if urls.count > 1 {
            alertMessage = "複数の項目がアプリにドロップされました。現在の画面では先頭の項目を開きます。"
            showAlert = true
        }

        openURL(url)
    }

    // MARK: Refresh

    private func refresh() {
        guard let url = currentURL else {
            alertMessage = "ファイルまたはフォルダを開いてください。"
            showAlert = true
            return
        }

        loadItem(url)
    }

    // MARK: Copy

    private func copyValue() {
        guard selectedItem != nil else { return }

        valueController.copySelectionOrEntireValue()

        // NSTextView がまだ生成されていない場合のフォールバック
        if valueController.textView == nil,
           let value = selectedItem?.value {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
        }
    }

    // MARK: Save Text

    private func saveText() {
        guard let url = currentURL else {
            alertMessage = "保存するファイルがありません。"
            showAlert = true
            return
        }

        let panel = NSSavePanel()
        panel.title = "テキスト保存"
        panel.prompt = "保存"
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = url.lastPathComponent + "_metadata.txt"

        guard panel.runModal() == .OK,
              let destination = panel.url else {
            return
        }

        // 現在表示しているタブを、キー<TAB>値 の形式で保存する。
        let lines = ["Key\tValue"] + currentItems.map { item in
            "\(escapeTSV(item.key))\t\(escapeTSV(item.value))"
        }
        let output = lines.joined(separator: "\n") + "\n"

        do {
            try output.write(
                to: destination,
                atomically: true,
                encoding: .utf8
            )
        } catch {
            alertMessage = "テキストを保存できませんでした。\n\n\(error.localizedDescription)"
            showAlert = true
        }
    }

    private func escapeTSV(_ value: String) -> String {
        let escaped = value.replacingOccurrences(of: "\"", with: "\"\"")
        if escaped.contains("\t") || escaped.contains("\n") || escaped.contains("\r") || escaped.contains("\"") {
            return "\"\(escaped)\""
        }
        return escaped
    }

    // MARK: Quit

    private func quit() {
        NSApplication.shared.terminate(nil)
    }
}

// MARK: - Tab

private enum ViewerTab: String, CaseIterable, Identifiable {

    case general
    case image
    case video
    case audio
    case attributes

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general:    return "基本情報"
        case .image:      return "イメージ"
        case .video:      return "ビデオ"
        case .audio:      return "オーディオ"
        case .attributes: return "拡張属性"
        }
    }

    var symbol: String {
        switch self {
        case .general:    return "info.circle"
        case .image:      return "photo"
        case .video:      return "video"
        case .audio:      return "waveform"
        case .attributes: return "list.bullet.rectangle"
        }
    }
}

// MARK: - Menu Tab Bar

private struct MenuTabBar: View {

    @Binding var selection: ViewerTab

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ViewerTab.allCases) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 5) {
                        HStack(spacing: 6) {
                            Image(systemName: tab.symbol)
                            Text(tab.title)
                        }
                        .font(.system(size: 12))
                        .foregroundStyle(
                            selection == tab
                                ? Color.accentColor
                                : Color.primary
                        )

                        Rectangle()
                            .fill(
                                selection == tab
                                    ? Color.accentColor
                                    : Color.clear
                            )
                            .frame(height: 3)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }
}

// MARK: - Attribute Item

private struct AttributeItem: Identifiable {

    let key: String
    let kind: String
    let preview: String
    let value: String

    var id: String { key }
}

// MARK: - File Type / Security Scope

private enum MediaKind: Equatable {
    case image
    case video
    case audio

    var viewerTab: ViewerTab {
        switch self {
        case .image: return .image
        case .video: return .video
        case .audio: return .audio
        }
    }

    static func detect(_ url: URL) -> MediaKind? {
        let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .contentTypeKey])
        guard values?.isDirectory != true else {
            return nil
        }

        let type = values?.contentType ?? UTType(filenameExtension: url.pathExtension)
        guard let type else { return nil }

        if type.conforms(to: .image) {
            return .image
        }

        let videoType = UTType("public.video")
        if type.conforms(to: .movie) || (videoType.map { type.conforms(to: $0) } ?? false) {
            return .video
        }

        if type.conforms(to: .audio) {
            return .audio
        }

        return nil
    }
}

private final class SecurityScopedAccess {
    private let url: URL
    private let didStartAccessing: Bool

    init(url: URL) {
        self.url = url
        self.didStartAccessing = url.startAccessingSecurityScopedResource()
    }

    deinit {
        if didStartAccessing {
            url.stopAccessingSecurityScopedResource()
        }
    }
}

private enum AttributeItemFactory {
    static func make(key: String, value: String, kind: String = "String") -> AttributeItem {
        let preview = value
            .replacingOccurrences(of: "\r\n", with: " ↵ ")
            .replacingOccurrences(of: "\n", with: " ↵ ")
            .replacingOccurrences(of: "\r", with: " ↵ ")

        return AttributeItem(
            key: key,
            kind: kind,
            preview: preview,
            value: value
        )
    }
}

// MARK: - Attribute List

private struct AttributeListView: View {

    let items: [AttributeItem]

    @Binding var selectedID: String?

    let extended: Bool
    let emptyMessage: String

    var body: some View {

        VStack(spacing: 0) {

            HStack(spacing: 10) {
                Text("属性名")
                    .frame(width: extended ? 330 : 310, alignment: .leading)

                if extended {
                    Text("CLASS")
                        .frame(width: 75, alignment: .leading)
                }

                Text("値")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor))

            Divider()

            ScrollView {
                if items.isEmpty {
                    Text(emptyMessage)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 100)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(items) { item in
                            Button {
                                selectedID = item.id
                            } label: {
                                HStack(spacing: 10) {
                                    Text(item.key)
                                        .frame(
                                            width: extended ? 330 : 310,
                                            alignment: .leading
                                        )

                                    if extended {
                                        Text(item.kind)
                                            .frame(width: 75, alignment: .leading)
                                            .foregroundStyle(.secondary)
                                    }

                                    Text(item.preview)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .font(.system(size: 11, design: .monospaced))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .contentShape(Rectangle())
                                .background(
                                    selectedID == item.id
                                        ? Color.accentColor.opacity(0.15)
                                        : Color.clear
                                )
                            }
                            .buttonStyle(.plain)

                            Divider()
                        }
                    }
                }
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(.quaternary, lineWidth: 1)
        }
    }
}

// MARK: - Value Viewer

private struct ValueViewerView: View {

    let item: AttributeItem?
    let controller: ValueTextController

    var body: some View {

        VStack(alignment: .leading, spacing: 5) {

            HStack {
                Text(item?.key ?? "選択した属性の値")
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)

                Spacer()

                Text(item?.kind ?? "")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }

            SelectableValueTextView(
                text: item?.value ?? "",
                controller: controller
            )
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5)
                    .stroke(.quaternary, lineWidth: 1)
            }
        }
    }
}

// MARK: - Copy Aware NSTextView

// 選択範囲があれば選択部分をコピー。
// 選択範囲がなければ全文をコピー。

private final class CopyAwareTextView: NSTextView {

    override func copy(_ sender: Any?) {

        if selectedRange().length > 0 {
            super.copy(sender)
            return
        }

        guard !string.isEmpty else { return }

        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(string, forType: .string)
    }
}

// MARK: - Value Text Controller

@MainActor
private final class ValueTextController {

    weak var textView: CopyAwareTextView?

    func copySelectionOrEntireValue() {
        textView?.copy(nil)
    }
}

// MARK: - Selectable Value Text

private struct SelectableValueTextView: NSViewRepresentable {

    let text: String

    let controller: ValueTextController

    func makeNSView(context: Context) -> NSScrollView {

        let scrollView = NSScrollView()

        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let textView = CopyAwareTextView()

        textView.string = text
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false

        textView.font = NSFont.monospacedSystemFont(
            ofSize: 11,
            weight: .regular
        )

        textView.textColor = .labelColor
        textView.textContainerInset = NSSize(width: 8, height: 6)

        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]

        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: 0,
            height: CGFloat.greatestFiniteMagnitude
        )

        scrollView.documentView = textView

        controller.textView = textView

        return scrollView
    }

    func updateNSView(
        _ scrollView: NSScrollView,
        context: Context
    ) {

        guard let textView = scrollView.documentView as? CopyAwareTextView
        else { return }

        controller.textView = textView

        if textView.string != text {
            textView.string = text
            textView.setSelectedRange(NSRange(location: 0, length: 0))

            DispatchQueue.main.async {
                textView.window?.makeFirstResponder(textView)
            }
        }
    }
}

// MARK: - Bottom Action Bar

private struct BottomActionBar: View {

    @Binding var selection: ViewerTab

    let openFile: () -> Void
    let openFolder: () -> Void
    let refresh: () -> Void
    let copy: () -> Void
    let save: () -> Void
    let quit: () -> Void

    var body: some View {

        HStack(spacing: 0) {

            ActionIconButton(
                asset: "ToolbarOpenFile",
                title: "ファイル",
                shortcut: "o",
                action: openFile
            )

            ActionIconButton(
                asset: "ToolbarOpenFolder",
                title: "フォルダ",
                shortcut: "o",
                modifiers: [.command, .shift],
                action: openFolder
            )

            TabIconButton(
                asset: "ToolbarInfo",
                title: "基本情報",
                tab: .general,
                shortcut: "i",
                selection: $selection
            )

            TabIconButton(
                asset: "ToolbarImage",
                title: "イメージ",
                tab: .image,
                shortcut: "p",
                selection: $selection
            )

            TabIconButton(
                asset: "ToolbarVideo",
                title: "ビデオ",
                tab: .video,
                shortcut: "m",
                selection: $selection
            )

            TabIconButton(
                asset: "ToolbarAudio",
                title: "オーディオ",
                tab: .audio,
                shortcut: "a",
                modifiers: [.command, .shift],
                selection: $selection
            )

            TabIconButton(
                asset: "ToolbarAttributes",
                title: "拡張属性",
                tab: .attributes,
                shortcut: "e",
                selection: $selection
            )

            ActionIconButton(
                asset: "ToolbarRefresh",
                title: "再読込",
                shortcut: "r",
                action: refresh
            )

            // ⌘C は NSTextView 側で処理するため
            // ボタンにショートカットを重複登録しない。

            ActionIconButton(
                asset: "ToolbarCopy",
                title: "コピー",
                action: copy
            )

            ActionIconButton(
                asset: "ToolbarSave",
                title: "テキスト保存",
                shortcut: "s",
                action: save
            )

            ActionIconButton(
                asset: "ToolbarQuit",
                title: "終了",
                shortcut: "q",
                action: quit
            )
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 5)
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

// MARK: - Action Icon Button

private struct ActionIconButton: View {

    let asset: String
    let title: String

    var shortcut: KeyEquivalent? = nil
    var modifiers: EventModifiers = .command

    let action: () -> Void

    private var button: some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(asset)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 64)

                Text(title)
                    .font(.system(size: 9))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
    }

    @ViewBuilder
    var body: some View {
        if let shortcut {
            button.keyboardShortcut(shortcut, modifiers: modifiers)
        } else {
            button
        }
    }
}

// MARK: - Tab Icon Button

private struct TabIconButton: View {

    let asset: String
    let title: String
    let tab: ViewerTab
    let shortcut: KeyEquivalent

    var modifiers: EventModifiers = .command

    @Binding var selection: ViewerTab

    var body: some View {

        Button {
            selection = tab
        } label: {
            VStack(spacing: 3) {
                Image(asset)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(width: 64, height: 64)
                    .padding(2)
                    .background(
                        selection == tab
                            ? Color.accentColor.opacity(0.15)
                            : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6)
                    )

                Text(title)
                    .font(.system(size: 9, weight: selection == tab ? .semibold : .regular))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .keyboardShortcut(shortcut, modifiers: modifiers)
    }
}

// MARK: - Basic Information Reader

private enum BasicInfoReader {

    static func read(_ url: URL) throws -> [AttributeItem] {

        let attributes = try FileManager.default.attributesOfItem(
            atPath: url.path
        )

        let resources = try? url.resourceValues(forKeys: [
            .isDirectoryKey,
            .isRegularFileKey,
            .isSymbolicLinkKey,
            .isHiddenKey,
            .isPackageKey,
            .isExecutableKey
        ])

        var rows: [AttributeItem] = []

        func add(
            _ key: String,
            _ value: String,
            _ kind: String = "String"
        ) {
            rows.append(
                AttributeItem(
                    key: key,
                    kind: kind,
                    preview: value.replacingOccurrences(
                        of: "\n",
                        with: " ↵ "
                    ),
                    value: value
                )
            )
        }

        // File System Metadata

        add("kMDItemFSName", url.lastPathComponent)

        add("kMDItemPath", url.path)

        if let type = attributes[.type] {
            add("NSFileType", String(describing: type))
        }

        let isDirectory = resources?.isDirectory ?? false

        let contentType: UTType

        if isDirectory {
            contentType = .folder
        } else {
            contentType =
                UTType(filenameExtension: url.pathExtension) ?? .data
        }

        add("kMDItemContentType", contentType.identifier)

        add(
            "kMDItemKind",
            contentType.localizedDescription ?? contentType.identifier
        )

        if let size = attributes[.size] as? NSNumber {
            add(
                "kMDItemFSSize",
                "\(ByteCountFormatter.string(fromByteCount: size.int64Value, countStyle: .file)) (\(size) bytes)",
                "Number"
            )
        }

        if let date = attributes[.creationDate] as? Date {
            add(
                "kMDItemFSCreationDate",
                formatDate(date),
                "Date"
            )
        }

        if let date = attributes[.modificationDate] as? Date {
            add(
                "kMDItemFSContentChangeDate",
                formatDate(date),
                "Date"
            )
        }

        // Owner / Group

        if let value = attributes[.ownerAccountName] {
            add("kMDItemFSOwnerUserName", String(describing: value))
        }

        if let value = attributes[.ownerAccountID] {
            add(
                "kMDItemFSOwnerUserID",
                String(describing: value),
                "Number"
            )
        }

        if let value = attributes[.groupOwnerAccountName] {
            add("kMDItemFSOwnerGroupName", String(describing: value))
        }

        if let value = attributes[.groupOwnerAccountID] {
            add(
                "kMDItemFSOwnerGroupID",
                String(describing: value),
                "Number"
            )
        }

        // POSIX Permissions

        if let permissions = attributes[.posixPermissions] as? NSNumber {
            let value = String(
                format: "%04o",
                permissions.intValue
            )

            add("NSFilePosixPermissions", value, "Number")
        }

        // URL Resource Values

        if let hidden = resources?.isHidden {
            add("kMDItemFSIsHidden", String(hidden), "Boolean")
        }

        if let directory = resources?.isDirectory {
            add("kMDItemFSIsDirectory", String(directory), "Boolean")
        }

        if let regular = resources?.isRegularFile {
            add("kMDItemFSIsRegularFile", String(regular), "Boolean")
        }

        if let symbolicLink = resources?.isSymbolicLink {
            add("kMDItemFSIsSymbolicLink", String(symbolicLink), "Boolean")
        }

        if let package = resources?.isPackage {
            add("NSURLIsPackageKey", String(package), "Boolean")
        }

        if let executable = resources?.isExecutable {
            add("kMDItemFSIsExecutable", String(executable), "Boolean")
        }

        // System File Information

        if let fileNumber = attributes[.systemFileNumber] {
            add(
                "NSFileSystemFileNumber",
                String(describing: fileNumber),
                "Number"
            )
        }

        if let referenceCount = attributes[.referenceCount] {
            add(
                "NSFileReferenceCount",
                String(describing: referenceCount),
                "Number"
            )
        }

        return rows
    }

    private static func formatDate(_ date: Date) -> String {

        let formatter = ISO8601DateFormatter()

        formatter.formatOptions = [
            .withInternetDateTime,
            .withFractionalSeconds
        ]

        return formatter.string(from: date)
    }
}

// MARK: - Extended Attribute Reader

private enum ExtendedAttributeReader {

    static func read(_ url: URL) -> [AttributeItem] {

        let path = url.path

        // まず属性名一覧の必要サイズを取得

        let listSize = path.withCString {
            listxattr($0, nil, 0, 0)
        }

        guard listSize >= 0 else {
            return [
                AttributeItem(
                    key: "読み取りエラー",
                    kind: "ERROR",
                    preview: String(cString: strerror(errno)),
                    value: String(cString: strerror(errno))
                )
            ]
        }

        guard listSize > 0 else {
            return []
        }

        // 属性名一覧を取得

        var nameBuffer = [CChar](
            repeating: 0,
            count: listSize
        )

        let actualSize = path.withCString { pathPointer in
            nameBuffer.withUnsafeMutableBufferPointer { buffer in
                listxattr(
                    pathPointer,
                    buffer.baseAddress,
                    buffer.count,
                    0
                )
            }
        }

        guard actualSize >= 0 else {
            return []
        }

        let nameBytes = nameBuffer
            .prefix(actualSize)
            .map { UInt8(bitPattern: $0) }

        let nameString = String(
            decoding: nameBytes,
            as: UTF8.self
        )

        let names = nameString
            .split(separator: "\0")
            .map(String.init)
            .sorted()

        return names.compactMap { name in

            guard let data = readValue(path: path, name: name) else {
                return nil
            }

            let decoded = decode(data)

            return AttributeItem(
                key: name,
                kind: decoded.kind,
                preview: decoded.preview,
                value: decoded.value
            )
        }
    }

    // MARK: Get EA Value

    private static func readValue(
        path: String,
        name: String
    ) -> Data? {

        let size = path.withCString { pathPointer in
            name.withCString { namePointer in
                getxattr(
                    pathPointer,
                    namePointer,
                    nil,
                    0,
                    0,
                    0
                )
            }
        }

        guard size >= 0 else {
            return nil
        }

        var data = Data(count: size)

        let actualSize = data.withUnsafeMutableBytes { buffer in
            path.withCString { pathPointer in
                name.withCString { namePointer in
                    getxattr(
                        pathPointer,
                        namePointer,
                        buffer.baseAddress,
                        buffer.count,
                        0,
                        0
                    )
                }
            }
        }

        guard actualSize >= 0 else {
            return nil
        }

        if actualSize < data.count {
            data = Data(data.prefix(actualSize))
        }

        return data
    }

    // MARK: Decode EA

    private static func decode(
        _ data: Data
    ) -> (kind: String, preview: String, value: String) {

        // Property List を先に判定

        var format = PropertyListSerialization.PropertyListFormat.xml

        if let object = try? PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: &format
        ),
        let xmlData = try? PropertyListSerialization.data(
            fromPropertyList: object,
            format: .xml,
            options: 0
        ),
        let xml = String(data: xmlData, encoding: .utf8) {

            return (
                "PLIST",
                "PLIST (\(data.count) bytes)",
                xml
            )
        }

        // UTF-8 String 判定

        if let string = String(data: data, encoding: .utf8) {

            let containsBinaryControl = string.unicodeScalars.contains {
                let value = $0.value

                return value < 0x20
                    && value != 0x09
                    && value != 0x0A
                    && value != 0x0D
            }

            if !containsBinaryControl {
                return (
                    "String",
                    string.replacingOccurrences(
                        of: "\n",
                        with: " ↵ "
                    ),
                    string
                )
            }
        }

        // Binary Data

        let hex = makeHexDump(data)

        return (
            "DATA",
            "\(data.count) bytes",
            hex
        )
    }

    // MARK: Hex Dump

    private static func makeHexDump(_ data: Data) -> String {

        let bytes = Array(data)

        guard !bytes.isEmpty else {
            return "(empty data)"
        }

        var lines: [String] = []

        for offset in stride(
            from: 0,
            to: bytes.count,
            by: 16
        ) {

            let end = min(offset + 16, bytes.count)
            let chunk = Array(bytes[offset..<end])

            let hex = chunk
                .map { String(format: "%02X", $0) }
                .joined(separator: " ")

            let ascii = chunk
                .map { byte -> String in
                    if byte >= 0x20 && byte <= 0x7E {
                        return String(UnicodeScalar(byte))
                    }
                    return "."
                }
                .joined()

            let paddedHex = hex.padding(
                toLength: 47,
                withPad: " ",
                startingAt: 0
            )

            lines.append(
                String(format: "%08X", offset)
                + "  "
                + paddedHex
                + "  |"
                + ascii
                + "|"
            )
        }

        return lines.joined(separator: "\n")
    }
}

// MARK: - Media Metadata Readers

private enum MediaMetadataReader {
    static func read(_ url: URL, kind: MediaKind) async -> [AttributeItem] {
        let spotlightItems = SpotlightMetadataReader.read(url, kind: kind)
        let nativeItems: [AttributeItem]

        switch kind {
        case .image:
            nativeItems = ImageMetadataReader.read(url)
        case .video, .audio:
            nativeItems = await AVMediaMetadataReader.read(url, kind: kind)
        }

        // Spotlight と各メディア用フレームワークの結果を結合する。
        // 同じキーがある場合は、具体的な値を持つネイティブ側を優先する。
        var result = spotlightItems
        for item in nativeItems {
            if let index = result.firstIndex(where: { $0.key == item.key }) {
                if !item.value.isEmpty {
                    result[index] = item
                }
            } else {
                result.append(item)
            }
        }
        return result
    }
}

// MARK: Spotlight Metadata

private enum SpotlightMetadataReader {
    private static let imageKeys = [
        "kMDItemPixelWidth", "kMDItemPixelHeight", "kMDItemPixelCount",
        "kMDItemResolutionWidth", "kMDItemResolutionHeight",
        "kMDItemColorSpace", "kMDItemBitsPerSample", "kMDItemHasAlpha",
        "kMDItemProfileName", "kMDItemOrientation", "kMDItemCameraMake",
        "kMDItemCameraModel", "kMDItemLensModel", "kMDItemFNumber",
        "kMDItemExposureTimeSeconds", "kMDItemISOSpeed", "kMDItemFocalLength",
        "kMDItemFocalLength35mm", "kMDItemFlashOnOff", "kMDItemWhiteBalance",
        "kMDItemMeteringMode", "kMDItemExposureProgram", "kMDItemLatitude",
        "kMDItemLongitude", "kMDItemAltitude", "kMDItemDateTimeOriginal",
        "kMDItemContentCreationDate", "kMDItemCreator", "kMDItemDescription",
        "kMDItemKeywords", "kMDItemWhereFroms"
    ]

    private static let videoKeys = [
        "kMDItemTitle", "kMDItemSubtitle", "kMDItemDescription",
        "kMDItemDurationSeconds", "kMDItemPixelWidth", "kMDItemPixelHeight",
        "kMDItemVideoFrameRate", "kMDItemVideoBitRate", "kMDItemAudioBitRate",
        "kMDItemTotalBitRate", "kMDItemCodecs", "kMDItemMediaTypes",
        "kMDItemDirector", "kMDItemProducer", "kMDItemGenre",
        "kMDItemContentCreationDate", "kMDItemRecordingDate", "kMDItemAuthor",
        "kMDItemComment", "kMDItemCopyright", "kMDItemWhereFroms",
        "kMDItemEncodingApplications"
    ]

    private static let audioKeys = [
        "kMDItemTitle", "kMDItemAlbum", "kMDItemArtist", "kMDItemAlbumArtist",
        "kMDItemComposer", "kMDItemLyricist", "kMDItemRecordingYear",
        "kMDItemRecordingDate", "kMDItemDurationSeconds", "kMDItemAudioBitRate",
        "kMDItemAudioSampleRate", "kMDItemAudioChannelCount",
        "kMDItemAudioEncodingApplication", "kMDItemMusicalGenre", "kMDItemTempo",
        "kMDItemKeySignature", "kMDItemTrackNumber", "kMDItemDiscNumber",
        "kMDItemComment", "kMDItemCopyright", "kMDItemWhereFroms",
        "kMDItemEncodingApplications"
    ]

    static func read(_ url: URL, kind: MediaKind) -> [AttributeItem] {
        let candidates: [String]
        switch kind {
        case .image: candidates = imageKeys
        case .video: candidates = videoKeys
        case .audio: candidates = audioKeys
        }

        guard let item = MDItemCreateWithURL(kCFAllocatorDefault, url as CFURL) else {
            return candidates.map { AttributeItemFactory.make(key: $0, value: "") }
        }

        let actualNames = (MDItemCopyAttributeNames(item) as? [String] ?? []).sorted()
        var orderedNames = candidates
        for name in actualNames where !orderedNames.contains(name) {
            orderedNames.append(name)
        }

        return orderedNames.map { name in
            guard let rawValue = MDItemCopyAttribute(item, name as CFString) else {
                return AttributeItemFactory.make(key: name, value: "")
            }

            let value = format(rawValue)
            return AttributeItemFactory.make(
                key: name,
                value: value,
                kind: valueKind(rawValue)
            )
        }
    }

    private static func format(_ value: Any) -> String {
        if let string = value as? String { return string }
        if let date = value as? Date { return formatDate(date) }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if let values = value as? [Any] {
            return values.map { format($0) }.joined(separator: ", ")
        }
        if let data = value as? Data { return "DATA (\(data.count) bytes)" }
        return String(describing: value)
    }

    private static func valueKind(_ value: Any) -> String {
        if value is String { return "String" }
        if value is Date { return "Date" }
        if let number = value as? NSNumber {
            return CFGetTypeID(number) == CFBooleanGetTypeID() ? "Boolean" : "Number"
        }
        if value is [Any] { return "Array" }
        if value is Data { return "DATA" }
        return "Metadata"
    }

    private static func formatDate(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }
}

// MARK: ImageIO Metadata

private enum ImageMetadataReader {
    private static let candidates = [
        "kCGImagePropertyPixelWidth", "kCGImagePropertyPixelHeight",
        "kCGImagePropertyDPIWidth", "kCGImagePropertyDPIHeight",
        "kCGImagePropertyOrientation", "kCGImagePropertyColorModel",
        "kCGImagePropertyDepth", "kCGImagePropertyHasAlpha",
        "kCGImagePropertyProfileName",
        "kCGImagePropertyExifDictionary.DateTimeOriginal",
        "kCGImagePropertyExifDictionary.DateTimeDigitized",
        "kCGImagePropertyExifDictionary.ExposureTime",
        "kCGImagePropertyExifDictionary.FNumber",
        "kCGImagePropertyExifDictionary.ISOSpeedRatings",
        "kCGImagePropertyExifDictionary.FocalLength",
        "kCGImagePropertyExifDictionary.FocalLenIn35mmFilm",
        "kCGImagePropertyExifDictionary.Flash",
        "kCGImagePropertyExifDictionary.MeteringMode",
        "kCGImagePropertyExifDictionary.ExposureProgram",
        "kCGImagePropertyExifDictionary.WhiteBalance",
        "kCGImagePropertyExifDictionary.LensModel",
        "kCGImagePropertyTIFFDictionary.Make",
        "kCGImagePropertyTIFFDictionary.Model",
        "kCGImagePropertyTIFFDictionary.Software",
        "kCGImagePropertyTIFFDictionary.DateTime",
        "kCGImagePropertyTIFFDictionary.Artist",
        "kCGImagePropertyTIFFDictionary.Copyright",
        "kCGImagePropertyGPSDictionary.Latitude",
        "kCGImagePropertyGPSDictionary.Longitude",
        "kCGImagePropertyGPSDictionary.Altitude",
        "kCGImagePropertyGPSDictionary.TimeStamp",
        "kCGImagePropertyIPTCDictionary.ObjectName",
        "kCGImagePropertyIPTCDictionary.Caption/Abstract",
        "kCGImagePropertyIPTCDictionary.Keywords"
    ]

    static func read(_ url: URL) -> [AttributeItem] {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return candidates.map { AttributeItemFactory.make(key: $0, value: "") }
        }

        var values: [String: (String, String)] = [:]
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any] {
            for key in properties.keys.sorted() {
                guard let value = properties[key] else { continue }
                flatten(value, rawKey: key, parent: "", into: &values)
            }
        }

        if let sourceType = CGImageSourceGetType(source) {
            values["kCGImageSourceType"] = (sourceType as String, "UTI")
        }
        values["kCGImageSourceImageCount"] = (String(CGImageSourceGetCount(source)), "Number")

        var orderedKeys = candidates
        for key in values.keys.sorted() where !orderedKeys.contains(key) {
            orderedKeys.append(key)
        }

        return orderedKeys.map { key in
            guard let entry = values[key] else {
                return AttributeItemFactory.make(key: key, value: "")
            }
            return AttributeItemFactory.make(key: key, value: entry.0, kind: entry.1)
        }
    }

    private static func flatten(
        _ value: Any,
        rawKey: String,
        parent: String,
        into result: inout [String: (String, String)]
    ) {
        let groupNames: [String: String] = [
            "{Exif}": "kCGImagePropertyExifDictionary",
            "{TIFF}": "kCGImagePropertyTIFFDictionary",
            "{GPS}": "kCGImagePropertyGPSDictionary",
            "{IPTC}": "kCGImagePropertyIPTCDictionary",
            "{JFIF}": "kCGImagePropertyJFIFDictionary",
            "{PNG}": "kCGImagePropertyPNGDictionary",
            "{MakerApple}": "kCGImagePropertyMakerAppleDictionary",
            "{HEICS}": "kCGImagePropertyHEICSDictionary"
        ]

        if let dictionary = value as? [String: Any] {
            let nextParent: String
            if parent.isEmpty {
                nextParent = groupNames[rawKey] ?? "kCGImageProperty\(rawKey)"
            } else {
                nextParent = "\(parent).\(rawKey)"
            }
            for key in dictionary.keys.sorted() {
                if let child = dictionary[key] {
                    flatten(child, rawKey: key, parent: nextParent, into: &result)
                }
            }
            return
        }

        let fullKey: String
        if parent.isEmpty {
            fullKey = "kCGImageProperty\(rawKey)"
        } else {
            fullKey = "\(parent).\(rawKey)"
        }

        let formatted = format(value)
        result[fullKey] = (formatted, valueKind(value))
    }

    private static func format(_ value: Any) -> String {
        if let string = value as? String { return string }
        if let date = value as? Date {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.string(from: date)
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if let array = value as? [Any] {
            return array.map { format($0) }.joined(separator: ", ")

        }
        if let data = value as? Data { return "DATA (\(data.count) bytes)" }
        return String(describing: value)
    }

    private static func valueKind(_ value: Any) -> String {
        if value is String { return "String" }
        if value is Date { return "Date" }
        if let number = value as? NSNumber {
            return CFGetTypeID(number) == CFBooleanGetTypeID() ? "Boolean" : "Number"
        }
        if value is [Any] { return "Array" }
        if value is Data { return "DATA" }
        return "Metadata"
    }
}

// MARK: AVFoundation Metadata

private enum AVMediaMetadataReader {
    static func read(_ url: URL, kind: MediaKind) async -> [AttributeItem] {
        let asset = AVURLAsset(url: url)
        var rows: [AttributeItem] = []

        func add(_ key: String, _ value: String, _ type: String = "String") {
            rows.append(AttributeItemFactory.make(key: key, value: value, kind: type))
        }

        if let duration = try? await asset.load(.duration), duration.seconds.isFinite,
           duration.seconds >= 0 {
            add("AVAsset.Duration", formatDuration(duration.seconds), "Time")
            add("AVAsset.DurationSeconds", String(format: "%.3f", duration.seconds), "Number")
        }

        if let metadata = try? await asset.load(.metadata) {
            var duplicateCounts: [String: Int] = [:]
            for item in metadata {
                let rawKey = item.commonKey?.rawValue
                    ?? item.identifier?.rawValue
                    ?? (item.key.map { String(describing: $0) } ?? "Unknown")
                let index = duplicateCounts[rawKey, default: 0]
                duplicateCounts[rawKey] = index + 1
                let suffix = index == 0 ? "" : ".\(index + 1)"
                let value: String
   

                let loadedValue = try? await item.load(.value)

                if let string = try? await item.load(.stringValue) {
                    value = string
                } else if let data = loadedValue as? Data {
                    value = "DATA (\(data.count) bytes)"
                } else if let number = loadedValue as? NSNumber {
                    value = number.stringValue
                } else {
                    value = loadedValue.map { String(describing: $0) } ?? ""
                }

                add("AVMetadata.\(rawKey)\(suffix)", value)
            }
        }

        if let tracks = try? await asset.load(.tracks) {
            let videoTracks = tracks.filter { $0.mediaType == .video }
            let audioTracks = tracks.filter { $0.mediaType == .audio }

            add("AVAsset.VideoTrackCount", String(videoTracks.count), "Number")
            add("AVAsset.AudioTrackCount", String(audioTracks.count), "Number")

            if kind == .video {
                for (index, track) in videoTracks.enumerated() {
                    let prefix = "AVAsset.VideoTrack[\(index + 1)]"

                    if let size = try? await track.load(.naturalSize),
                       size.width.isFinite, size.height.isFinite,
                       size.width > 0, size.height > 0 {
                        add("\(prefix).NaturalSize", "\(Int(abs(size.width))) × \(Int(abs(size.height)))", "Size")
                    }

                    if let frameRate = try? await track.load(.nominalFrameRate), frameRate > 0 {
                        add("\(prefix).FrameRate", String(format: "%.3f fps", frameRate), "Number")
                    }

                    if let dataRate = try? await track.load(.estimatedDataRate), dataRate > 0 {
                        add("\(prefix).EstimatedDataRate", String(format: "%.0f bps", dataRate), "Number")
                    }

                    if let descriptions = try? await track.load(.formatDescriptions),
                       let description = descriptions.first {
                        let subtype = CMFormatDescriptionGetMediaSubType(description)
                        add("\(prefix).Codec", fourCharacterCode(subtype))
                    }
                }
            }

            if kind == .audio {
                for (index, track) in audioTracks.enumerated() {
                    let prefix = "AVAsset.AudioTrack[\(index + 1)]"

                    if let dataRate = try? await track.load(.estimatedDataRate), dataRate > 0 {
                        add("\(prefix).EstimatedDataRate", String(format: "%.0f bps", dataRate), "Number")
                    }

                    if let descriptions = try? await track.load(.formatDescriptions),
                       let description = descriptions.first,
                       let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(description) {
                        let format = streamDescription.pointee
                        if format.mSampleRate > 0 {
                            add("\(prefix).SampleRate", String(format: "%.0f Hz", format.mSampleRate), "Number")
                        }
                        if format.mChannelsPerFrame > 0 {
                            add("\(prefix).ChannelCount", String(format.mChannelsPerFrame), "Number")
                        }
                        if format.mBitsPerChannel > 0 {
                            add("\(prefix).BitsPerChannel", String(format.mBitsPerChannel), "Number")
                        }

                        add("\(prefix).FormatID", fourCharacterCode(format.mFormatID))
                    }
                }
            }
        }

        if rows.isEmpty {
            add("AVFoundation", "メディア情報を取得できませんでした", "INFO")
        }
        return rows
    }

    private static func formatDuration(_ seconds: Double) -> String {
        let totalMilliseconds = Int((seconds * 1000).rounded())
        let hours = totalMilliseconds / 3_600_000
        let minutes = (totalMilliseconds % 3_600_000) / 60_000
        let secs = (totalMilliseconds % 60_000) / 1000
        let milliseconds = totalMilliseconds % 1000

        if hours > 0 {
            return String(format: "%d:%02d:%02d.%03d", hours, minutes, secs, milliseconds)
        }
        return String(format: "%02d:%02d.%03d", minutes, secs, milliseconds)
    }

    private static func fourCharacterCode(_ code: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xff),
            UInt8((code >> 16) & 0xff),
            UInt8((code >> 8) & 0xff),
            UInt8(code & 0xff)
        ]
        if let string = String(bytes: bytes, encoding: .macOSRoman),
           string.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value <= 0x7e }) {
            return string
        }
        return String(format: "0x%08X", code)
    }
}

// MARK: App Icon File / Folder Opening

// Launch Services から渡された URL を一時保管する。
// AppDelegate の openFiles が SwiftUI Window の生成より先に呼ばれても、
// ContentView の onAppear で後から確実に取り出せる。
@MainActor
final class AppOpenRequestRelay: ObservableObject {

    static let shared = AppOpenRequestRelay()

    @Published private(set) var generation: Int = 0

    private var pendingURLs: [URL] = []

    private init() {}

    func enqueue(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        pendingURLs.append(contentsOf: urls)
        generation &+= 1
    }

    func takePendingURLs() -> [URL] {
        let urls = pendingURLs
        pendingURLs.removeAll()
        return urls
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {

    // URL 配列として渡されるケース。
    func application(_ application: NSApplication, open urls: [URL]) {
        AppOpenRequestRelay.shared.enqueue(urls)
        application.activate(ignoringOtherApps: true)
    }

    // Launch Services から通常のファイル／フォルダとして渡されるケース。
    func application(_ sender: NSApplication, openFiles filenames: [String]) {
        let urls = filenames.map { URL(fileURLWithPath: $0) }
        AppOpenRequestRelay.shared.enqueue(urls)
        sender.activate(ignoringOtherApps: true)
        sender.reply(toOpenOrPrint: .success)
    }

    // 1項目だけ渡されるケース。
    func application(_ sender: NSApplication, openFile filename: String) -> Bool {
        let url = URL(fileURLWithPath: filename)
        AppOpenRequestRelay.shared.enqueue([url])
        sender.activate(ignoringOtherApps: true)
        return true
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return true
    }
}

// MARK: - Preview

#Preview {
    ContentView()
}
