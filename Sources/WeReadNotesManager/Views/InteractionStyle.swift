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
    let isSyncing: Bool
    let syncState: SyncState
    let onImport: () -> Void
    let onExport: () -> Void
    let onSync: () -> Void
    let onSearch: () -> Void

    @Environment(\.themePalette) private var palette
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Text("今天，想重读些什么？")
                    .font(WorkspaceLayout.page).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button("搜索", systemImage: "magnifyingglass", action: onSearch)
                    .help("搜索书摘")
                Button("同步微信读书", systemImage: "arrow.triangle.2.circlepath", action: onSync)
                    .disabled(isSyncing).keyboardShortcut("s", modifiers: [.command, .shift])
                    .help("同步微信读书")
                Menu {
                    Button("导入文件", systemImage: "square.and.arrow.down", action: onImport)
                    Button("导出书摘", systemImage: "square.and.arrow.up", action: onExport)
                } label: {
                    Label("导入与导出", systemImage: "ellipsis.circle")
                }.fixedSize().menuStyle(.borderlessButton).menuIndicator(.hidden).help("导入与导出")
            }
            .buttonStyle(.plain).labelStyle(.iconOnly).font(.system(size: 16))
            .foregroundStyle(palette.textPrimary).frame(height: 36)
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
            }
        }
    }
}
