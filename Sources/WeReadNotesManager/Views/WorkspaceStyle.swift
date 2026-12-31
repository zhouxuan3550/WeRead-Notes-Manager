import SwiftUI
import SwiftData

struct WorkspaceNotice: Identifiable {
    let id = UUID()
    let message: String
    let deleted: UUID?
    init(_ message: String, deleted: UUID? = nil) {
        self.message = message
        self.deleted = deleted
    }
}

struct ParentLink: View {
    let item: SidebarItem
    @Environment(AppViewModel.self) private var vm
    var body: some View {
        Button("返回" + item.label, systemImage: "chevron.left") {
            vm.selectedSidebarItem = item
        }
        .buttonStyle(.link).keyboardShortcut("[", modifiers: .command)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 20).padding(.top, 12)
    }
}

struct FavoriteFeedback: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduce
    func body(content: Content) -> some View {
        content.contentTransition(.symbolEffect(.replace))
            .animation(reduce ? nil : .easeOut(duration: 0.16), value: active)
    }
}

struct QuestionScope: Identifiable {
    let id = UUID()
    let ids: [UUID]
    let seed: String
    let judgment: String
}

enum WorkspaceLayout {
    static let page = Font.title2
    static let section = Font.title3
    static let body = Font.body
    static let caption = Font.caption
    static let reading = Font.system(size: 18)
    static func panelWidth(_ available: CGFloat, minimum: CGFloat) -> CGFloat? {
        guard available >= 880, available >= minimum + 341 else { return nil }
        return min(available >= 1120 ? 392 : 352, available - minimum - 1)
    }
}

struct WorkspaceFeedback: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.modelContext) private var context
    @Environment(\.themePalette) private var p

    var body: some View {
        if let notice = vm.notice {
            HStack(spacing: 16) {
                Label(notice.message, systemImage: "checkmark.circle.fill")
                    .foregroundStyle(p.textPrimary, p.accent)
                if let id = notice.deleted {
                    Button("撤销") {
                        if let note = vm.books.lazy.flatMap({ $0.notes }).first(where: { $0.id == id && $0.isInTrash }) {
                            vm.restoreNote(note, context: context)
                        }
                        vm.notice = nil
                    }.buttonStyle(.link)
                }
                Button("关闭", systemImage: "xmark") { vm.notice = nil }.labelStyle(.iconOnly).buttonStyle(.plain)
            }
            .padding(12).background(p.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(p.borderMedium))
            .padding(.bottom, 16)
            .task(id: notice.id) {
                try? await Task.sleep(for: .seconds(notice.deleted == nil ? 2 : 7))
                if !Task.isCancelled, vm.notice?.id == notice.id { vm.notice = nil }
            }
        }
    }
}

struct ReadingEmpty: View {
    let title: String
    let icon: String
    @Environment(\.themePalette) private var p
    var body: some View {
        VStack(spacing: 12) {
            SidebarBrandLogo().frame(width: 72, height: 72)
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: icon).foregroundStyle(p.accent)
                        .padding(6).background(p.surface, in: Circle()).offset(x: 10)
                }.accessibilityHidden(true)
            Text(title).font(WorkspaceLayout.section).foregroundStyle(p.textPrimary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
