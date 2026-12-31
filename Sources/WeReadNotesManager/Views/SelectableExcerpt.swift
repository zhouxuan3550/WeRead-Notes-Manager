import SwiftUI
import AppKit
import SwiftData

struct SelectableExcerpt: NSViewRepresentable {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var palette
    let note: ReadingNote
    @Environment(\.modelContext) private var db
    let size: CGFloat
    var spacing: CGFloat = 6
    var paragraph: CGFloat = 4
    var serif = true

    var onSelection: ((String) -> Void)?

    final class ExcerptView: NSTextView {
        var report: ((String) -> Void)?
        override func mouseDown(with event: NSEvent) {
            super.mouseDown(with: event)
            reportSelection()
        }
        override func keyUp(with event: NSEvent) {
            super.keyUp(with: event)
            reportSelection()
        }
        func reportSelection() {
            let range = selectedRange()
            guard range.length > 0, NSMaxRange(range) <= (string as NSString).length else { report?(""); return }
            report?((string as NSString).substring(with: range))
        }
        var collect: ((String) -> Void)?
        @objc func saveSelection() {
            let range = selectedRange()
            guard range.length > 0, NSMaxRange(range) <= (string as NSString).length else { return }
            collect?((string as NSString).substring(with:range))
        }
        var ask: ((String) -> Void)?
        override func menu(for event: NSEvent) -> NSMenu? {
            let menu = super.menu(for: event) ?? NSMenu()
            if selectedRange().length > 0 {
                let item = NSMenuItem(title: "向 AI 询问所选文字", action: #selector(askAboutSelection), keyEquivalent: "")
                item.target = self
                item.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: nil)
                menu.insertItem(.separator(), at: 0)
                menu.insertItem(item, at: 0)
                let save = NSMenuItem(title:"存为写作素材",action:#selector(saveSelection),keyEquivalent:"")
                save.target = self
                menu.insertItem(save,at:0)
            }
            return menu
        }
        @objc func askAboutSelection() {
            let range = selectedRange()
            guard range.length > 0, NSMaxRange(range) <= (string as NSString).length else { return }
            ask?((string as NSString).substring(with: range))
        }
    }

    func makeNSView(context: Context) -> ExcerptView {
        let view = ExcerptView()
        view.isEditable = false
        view.isSelectable = true
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return view
    }

    func updateNSView(_ view: ExcerptView, context: Context) {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = spacing
        style.paragraphSpacing = paragraph
        let font = NSFont.systemFont(ofSize: size)
        let text = NSAttributedString(string: note.highlight, attributes: [
            .font: NSFont(descriptor: font.fontDescriptor.withDesign(serif ? .serif : .default) ?? font.fontDescriptor, size: size) ?? font,
            .foregroundColor: NSColor(palette.textPrimary), .paragraphStyle: style
        ])
        if view.attributedString() != text { view.textStorage?.setAttributedString(text) }
        view.report = onSelection
        view.collect = { [db,note] selected in
            let card = WritingCard(noteID:note.id, bookTitle:note.book?.title, highlight:selected,coreIdea:selected,
                                   scenarios:["选摘"],quote:selected,extensions:[],counter:"",example:"")
            db.insert(card)
            do { try db.save(); vm.notice = WorkspaceNotice("已存为写作素材") } catch {
                db.delete(card)
                NSAlert(error:error).runModal()
            }
        }
        view.ask = { [vm, note] selection in
            vm.assistant.start(notes: [note], title: "所选文字与原摘录", question: "结合上下文，解释「\(selection)」。")
        }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ExcerptView, context: Context) -> CGSize? {
        guard let width = proposal.width, width.isFinite, width > 0, let container = nsView.textContainer,
              let layout = nsView.layoutManager else { return nil }
        container.containerSize = CGSize(width: width, height: .greatestFiniteMagnitude)
        layout.ensureLayout(for: container)
        return CGSize(width: width, height: ceil(layout.usedRect(for: container).height) + 2)
    }
}

struct HoverAsk: ViewModifier {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.themePalette) private var palette
    @State private var hover = false
    let note: ReadingNote
    func body(content: Content) -> some View {
        content.overlay(alignment: .topTrailing) {
            if hover {
                Button("询问书摘", systemImage: "sparkles") { vm.assistant.start(notes: [note]) }
                    .labelStyle(.iconOnly).buttonStyle(.plain)
                    .foregroundStyle(palette.accent).padding(7)
                    .background(palette.surfaceElevated, in: RoundedRectangle(cornerRadius: 6))
                    .padding(4).help("询问这条书摘")
            }
        }.onHover { hover = $0 }
    }
}
