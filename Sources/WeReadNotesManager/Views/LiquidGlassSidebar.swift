import SwiftUI
import AppKit

struct LiquidGlassSidebar: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.themePalette) private var palette

    @State private var hoverItem: SidebarItem?

    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        GeometryReader { g in
        let compact = g.size.height < 690
        VStack(alignment: .leading, spacing: 0) {
            topSection
                .padding(.top, 12)

            ScrollView {
                VStack(alignment: .leading, spacing: compact ? 4 : 8) {
                    ForEach(SidebarItem.primary) { item in
                        if item == .todayReview { separator }
                        sidebarItem(item)
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 16)
            }
            .scrollContentBackground(.hidden)

            bottomSection
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .controlSize(compact ? .small : .regular)
        .background(sidebarBackground)
        .overlay(alignment: .trailing) {
            Rectangle()
                .fill(palette.borderMedium.opacity(0.65))
                .frame(width: 0.5)
        }
        }
    }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                SidebarBrandLogo()
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .stroke(palette.borderSubtle, lineWidth: 0.8)
                    )

                VStack(alignment: .leading, spacing: 6) {
                    Text("树懒书摘")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(palette.textPrimary)
                        .tracking(0)
                    Text("微信读书笔记")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(palette.textTertiary)
                        .tracking(0)
                }
                Spacer(minLength: 0)
                Button { if appVM.scoped != nil { appVM.scoped = nil } else { appVM.assistant.toggle(appVM) } } label: {
                    Image(systemName: "sparkles").font(.system(size: 16, weight: .medium))
                        .foregroundStyle(palette.accent)
                        .frame(width: 28, height: 30)
                        .background((appVM.assistant.visible || appVM.scoped != nil) ? palette.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("阅读助手 (⌘J)").accessibilityLabel("阅读助手")
                .keyboardShortcut("j", modifiers: .command)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)

            Rectangle()
                .fill(palette.borderSubtle)
                .frame(height: 0.5)
                .padding(.horizontal, 16)
        }
    }

    private var sidebarBackground: some View {
        palette.surface
            .ignoresSafeArea()
    }

    private var separator: some View {
        Divider().padding(.horizontal, 8).padding(.vertical, 6)
    }

    private func sidebarItem(_ item: SidebarItem) -> some View {
        EnhancedSidebarRow(
            item: item,
            isSelected: appVM.selectedSidebarItem?.parent == item,
            isHovering: hoverItem == item,
            action: {
                withAnimation(reduce ? nil : .easeOut(duration: 0.16)) {
                    appVM.study = nil
                    appVM.scoped = nil
                    appVM.selectedSidebarItem = item
                    appVM.selectedBook = nil
                    appVM.selectedNote = nil
                }
            },
            onHover: { hovering in
                hoverItem = hovering ? item : nil
            }
        )
    }

    private var bottomSection: some View {
        VStack(spacing: 2) {
            Rectangle()
                .fill(palette.borderSubtle)
                .frame(height: 0.5)
                .padding(.horizontal, 16)
                .padding(.bottom, 5)

            sidebarItem(.trash)
            sidebarItem(.settings)
        }.padding(.horizontal, 10)
    }

}

struct SidebarBrandLogo: View {
    private static let image: NSImage? = {
        let resourceBundleURL = Bundle.main.resourceURL?
            .appendingPathComponent("WeReadNotesManager_WeReadNotesManager.bundle")
        let resourceBundle = resourceBundleURL.flatMap(Bundle.init(url:))
        let url = Bundle.main.url(forResource: "SidebarLogo", withExtension: "png")
            ?? resourceBundle?.url(forResource: "SidebarLogo", withExtension: "png")

        if let url {
            return NSImage(contentsOf: url)
        }
        #if SWIFT_PACKAGE
        if Bundle.main.bundleURL.pathExtension != "app" {
            return Bundle.module.url(forResource: "SidebarLogo", withExtension: "png").flatMap(NSImage.init(contentsOf:))
        }
        #endif
        return nil
    }()

    var body: some View {
        Group {
            if let image = Self.image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "book.closed")
                    .font(.system(size: 24, weight: .semibold))
                    .foregroundStyle(ThemePalette.brandBlue)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 侧栏行（从旧 EnhancedSidebar 迁移，保留复用）

struct EnhancedSidebarRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.controlSize) private var size
    let item: SidebarItem
    let isSelected: Bool
    let isHovering: Bool
    let action: () -> Void
    let onHover: (Bool) -> Void

    @Environment(\.themePalette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: item.systemImage)
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(iconColor)
                        .frame(width: 20)
                    Text(item.label)
                        .font(.system(size: 14, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(textColor)
                        .tracking(0)

                    Spacer(minLength: 4)
                }
            }
            .padding(.leading, 11)
            .padding(.trailing, 10)
            .frame(height: size == .small ? 31 : 36)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(backgroundFill)
            )
        }
        .buttonStyle(.plain)
        .contentShape(Rectangle())
        .onHover { onHover($0) }
        .animation(reduce ? nil : .easeOut(duration: 0.15), value: isSelected)
        .animation(reduce ? nil : .easeOut(duration: 0.15), value: isHovering)
        .accessibilityLabel(item.label)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : [.isButton])
    }

    private var backgroundFill: Color {
        if isSelected {
            return palette.accentSoft
        } else if isHovering {
            return palette.accent.opacity(0.08)
        }
        return .clear
    }

    private var iconColor: Color {
        if isSelected {
            return palette.accent
        } else if isHovering {
            return palette.accent.opacity(0.88)
        }
        return palette.textTertiary
    }

    private var textColor: Color {
        if isSelected {
            return palette.textPrimary
        } else if isHovering {
            return palette.textPrimary.opacity(0.92)
        }
        return palette.textSecondary
    }

}
