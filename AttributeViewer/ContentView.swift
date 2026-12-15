
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import Darwin

// MARK: - ContentView

struct ContentView: View {

    @State private var selectedTab: ViewerTab = .general
    @State private var selectedItemID: String?

    @State private var currentURL: URL?

    @State private var generalItems: [AttributeItem] = []
    @State private var extendedItems: [AttributeItem] = []

    @State private var showAlert = false
    @State private var alertMessage = ""

    @State private var valueController = ValueTextController()

    private var currentItems: [AttributeItem] {
        switch selectedTab {
        case .general:
            return generalItems
        case .attributes:
            return extendedItems
        default:
            return []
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
        case .attributes:
            return "拡張属性は見つかりませんでした"
        default:
            return "このタブは次の実装段階で対応します"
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
            loadItem(url)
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
            loadItem(url)
        }
    }

    // MARK: Load Item

    private func loadItem(_ url: URL) {
        do {
            let newGeneral = try BasicInfoReader.read(url)
            let newExtended = ExtendedAttributeReader.read(url)

            currentURL = url
            generalItems = newGeneral
            extendedItems = newExtended

            selectedTab = .general
            selectedItemID = newGeneral.first?.id

        } catch {
            alertMessage = "ファイル情報を取得できませんでした。\n\n\(error.localizedDescription)"
            showAlert = true
        }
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
        panel.nameFieldStringValue =
            url.lastPathComponent + "_metadata.txt"

        guard panel.runModal() == .OK,
              let destination = panel.url else {
            return
        }

        let header = """
        AttributeViewer
        File: \(url.lastPathComponent)
        Path: \(url.path)
        Tab: \(selectedTab.title)

        """

        let body = currentItems.map { item in
            """
            \(item.key)
            CLASS: \(item.kind)
            \(item.value)

            """
        }.joined(separator: "\n")

        do {
            try (header + body).write(
                to: destination,
                atomically: true,
                encoding: .utf8
            )
        } catch {
            alertMessage = "テキストを保存できませんでした。\n\n\(error.localizedDescription)"
            showAlert = true
        }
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

// MARK: - Preview

#Preview {
    ContentView()
}
