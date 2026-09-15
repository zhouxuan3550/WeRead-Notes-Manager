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
    let onImport: () -> Void
    let onExport: () -> Void
    let onSync: () -> Void
    let onSearch: () -> Void

    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                GlassEffectContainer(spacing: 10) {
                    commandContents
                }
            } else {
                commandContents
                    .padding(DesignSystem.Spacing.sm)
                    .premiumGlassPanel(cornerRadius: DesignSystem.CornerRadius.md, elevation: .sm)
            }
        }
    }

    private var commandContents: some View {
        HStack(spacing: DesignSystem.Spacing.sm) {
            CommandIconButton(icon: "square.and.arrow.down", title: "导入", action: onImport)
                .keyboardShortcut("i", modifiers: .command)
            CommandIconButton(icon: "square.and.arrow.up", title: "导出", action: onExport)
                .keyboardShortcut("e", modifiers: .command)
            CommandIconButton(icon: "arrow.triangle.2.circlepath", title: "同步微信读书", isBusy: isSyncing, action: onSync)
                .keyboardShortcut("s", modifiers: [.command, .shift])
                .disabled(isSyncing)
            SearchField(text: $searchText, onCommit: onSearch)
        }
    }
}

private struct CommandIconButton: View {
    let icon: String
    let title: String
    var isActive = false
    var isBusy = false
    let action: () -> Void
    @Environment(\.themePalette) private var palette

    var body: some View {
        Group {
            if #available(macOS 26.0, *) {
                Button(action: action) {
                    label
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
            } else {
                Button(action: action) {
                    label
                }
                .buttonStyle(.plain)
                .modifier(CommandButtonFallback(isActive: isActive))
            }
        }
        .help(title)
        .animation(isBusy ? .linear(duration: 0.9).repeatForever(autoreverses: false) : .default, value: isBusy)
    }

    private var label: some View {
        Image(systemName: icon)
            .font(.system(size: 19, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(isActive ? palette.accent : palette.textPrimary)
            .rotationEffect(.degrees(isBusy ? 360 : 0))
            .frame(width: 42, height: 42)
    }
}

private struct CommandButtonFallback: ViewModifier {
    @Environment(\.themePalette) private var palette
    let isActive: Bool

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26.0, *) {
                content
            } else {
                content
                    .background(Circle().fill(isActive ? palette.accentSoft.opacity(0.92) : palette.surfaceElevated.opacity(0.92)))
                    .overlay(Circle().stroke(isActive ? palette.accent.opacity(0.46) : palette.borderSubtle, lineWidth: 0.8))
            }
        }
    }
}

private struct SearchField: View {
    @Binding var text: String
    let onCommit: () -> Void
    @Environment(\.themePalette) private var palette
    @FocusState private var isFocused: Bool
    @State private var isExpanded = false

    var body: some View {
        Group {
            if isExpanded || !text.isEmpty {
                expandedSearch
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .leading)))
            } else {
                collapsedTrigger
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(DesignSystem.Animation.fast, value: isExpanded)
        .onAppear {
            isExpanded = !text.isEmpty
        }
        .onChange(of: isFocused) { _, focused in
            if !focused && text.isEmpty {
                isExpanded = false
            }
        }
        .onChange(of: isExpanded) { _, expanded in
            if expanded {
                isFocused = true
            }
        }
        .onExitCommand {
            if text.isEmpty {
                isExpanded = false
            } else {
                text = ""
            }
        }
    }

    private var expandedSearch: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(palette.textSecondary)

            TextField("搜索书名、作者、书摘", text: $text)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(palette.textPrimary)
                .tint(palette.textSecondary)
                .focused($isFocused)
                .onSubmit(onCommit)

            Button {
                if text.isEmpty {
                    isExpanded = false
                } else {
                    text = ""
                }
            } label: {
                Image(systemName: text.isEmpty ? "xmark" : "xmark.circle.fill")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(palette.textTertiary)
            }
            .buttonStyle(.plain)
            .help(text.isEmpty ? "收起搜索" : "清除搜索")
        }
        .padding(.horizontal, 12)
        .frame(width: 284, height: 36)
        .modifier(SearchGlassEffect(isFocused: isFocused))
    }

    private var collapsedTrigger: some View {
        Group {
            if #available(macOS 26.0, *) {
                Button { isExpanded = true } label: { searchIcon }
                    .buttonStyle(.glass)
                    .buttonBorderShape(.circle)
            } else {
                Button { isExpanded = true } label: { searchIcon }
                    .buttonStyle(.plain)
                    .modifier(SearchButtonFallback())
            }
        }
        .help("搜索书名、作者、书摘")
        .accessibilityLabel("搜索书名、作者、书摘")
    }

    private var searchIcon: some View {
        Image(systemName: "magnifyingglass")
            .font(.system(size: 17, weight: .medium))
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(palette.textPrimary)
            .frame(width: 42, height: 42)
    }
}

private struct SearchButtonFallback: ViewModifier {
    @Environment(\.themePalette) private var palette

    func body(content: Content) -> some View {
        content
            .background(Circle().fill(palette.surfaceElevated.opacity(0.92)))
            .overlay(Circle().stroke(palette.borderSubtle, lineWidth: 0.8))
    }
}

private struct SearchGlassEffect: ViewModifier {
    @Environment(\.themePalette) private var palette
    let isFocused: Bool

    func body(content: Content) -> some View {
        Group {
            if #available(macOS 26.0, *) {
                content.glassEffect(.regular.interactive(), in: .capsule)
            } else {
                content
                    .background(Capsule().fill(isFocused ? palette.surfaceElevated.opacity(0.96) : palette.surfaceElevated.opacity(0.76)))
                    .overlay(Capsule().stroke(palette.borderSubtle, lineWidth: 0.8))
            }
        }
    }
}
