import SwiftUI
import AppKit

// macOS 14 没有 SwiftUI 的像素级 scrollPosition，记录原生滚动视图的相对位置。
struct ReadingAnchor: NSViewRepresentable {
    let id: UUID
    func makeNSView(context: Context) -> Anchor { Anchor() }
    func updateNSView(_ view: Anchor, context: Context) {
        if view.id != id {
            view.id = id
            DispatchQueue.main.async { view.attach() }
        }
    }
    final class Anchor: NSView {
        var id: UUID?
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            DispatchQueue.main.async { [weak self] in self?.attach() }
        }
        func attach() {
            NotificationCenter.default.removeObserver(self)
            guard window != nil, let id, let scroll = enclosingScrollView,let document = scroll.documentView else { return }
            let ratio = UserDefaults.standard.double(forKey:"reader.offset." + id.uuidString)
            let range = max(0,document.bounds.height-scroll.contentView.bounds.height)
            if range > 0 { scroll.contentView.scroll(to:NSPoint(x:0,y:ratio * range)); scroll.reflectScrolledClipView(scroll.contentView) }
            NotificationCenter.default.addObserver(self,selector:#selector(save),name:NSScrollView.didEndLiveScrollNotification,object:scroll)
        }
        @objc func save() {
            guard let id,let scroll = enclosingScrollView,let doc = scroll.documentView else { return }
            let range = doc.bounds.height - scroll.contentView.bounds.height
            guard range > 0 else { return }
            UserDefaults.standard.set(min(1,max(0,scroll.contentView.bounds.minY/range)),forKey:"reader.offset." + id.uuidString)
        }
    }
}
