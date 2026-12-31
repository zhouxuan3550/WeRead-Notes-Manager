import SwiftUI

struct HoverLift: ViewModifier {
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .animation(DesignSystem.Animation.default, value: isHovering)
            .onHover { hovering in
                isHovering = hovering
            }
    }
}

extension View {
    func hoverLift() -> some View {
        modifier(HoverLift())
    }
}

struct CommandBar: View {
    @Binding var searchText: String
    let isAutoSyncEnabled: Bool
    let isSyncing: Bool
    let syncState: SyncState
    let onImport: () -> Void
    let onExport: () -> Void
    let onSync: () -> Void
    let onSearch: () -> Void

    @Environment(\.themePalette) private var palette
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: "magnifyingglass").foregroundStyle(palette.textSecondary)
                    TextField("搜索书名、作者、书摘", text: $searchText)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .onSubmit(onSearch)
                        .onExitCommand { searchText = ""; focused = false }
                    if !searchText.isEmpty {
                        Button { searchText = "" } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.plain).help("清除搜索").accessibilityLabel("清除搜索")
                    }
                }
                .padding(.horizontal, 12)
                .frame(height: 34)
                .appFieldSurface(cornerRadius: 7, isActive: focused)
                Button(action: onImport) { Image(systemName: "square.and.arrow.down") }
                    .flatActionButton().help("导入文件").accessibilityLabel("导入文件")
                Button(action: onExport) { Image(systemName: "square.and.arrow.up") }
                    .flatActionButton().help("导出书摘").accessibilityLabel("导出书摘")
                Button(action: onSync) {
                    Label(isSyncing ? "同步中" : "同步", systemImage: "arrow.triangle.2.circlepath")
                        .frame(width: 67)
                }
                .flatActionButton(.accent)
                .disabled(isSyncing)
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .help("同步微信读书")
            }
            if syncState.isSyncing {
                HStack {
                    Text(syncState.progress?.detail ?? "正在同步微信读书").lineLimit(1)
                    Spacer()
                    ProgressView(value: syncState.progress?.fractionCompleted).frame(width: 140)
                }.font(.callout).foregroundStyle(palette.textSecondary)
            } else if let error = syncState.lastError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(palette.warning)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let message = syncState.lastMessage {
                Text(message).font(.callout).foregroundStyle(palette.textSecondary)
            }
        }
    }
}
