import SwiftUI

struct VaultView: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    @State private var plan: MarkdownVault?
    @State private var applied = false
    @State private var status = ""
    @State private var busy = false
    @State private var confirmClose = false
    @State private var version = 0
    @State private var scan: Task<Void, Never>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("更新 Markdown 书库").font(.title2.bold())
                Spacer()
                Button("选择文件夹…") { select() }.disabled(busy || applied)
                Button("关闭") { if applied { confirmClose = true } else { dismiss() } }.disabled(busy)
            }
            Text("独立导出全库原文与批注，每本书一个文件。只更新生成区，不清理旧文件。")
                .foregroundStyle(.secondary)
            if let plan {
                Text(plan.folder.path).lineLimit(1).truncationMode(.middle)
                HStack {
                    ForEach([MarkdownVault.Status.create, .update, .conflict, .same], id: \.self) { kind in
                        Text(kind.rawValue + " \(plan.changes.filter { $0.status == kind }.count)")
                    }
                }
                List(plan.changes) { change in
                    HStack {
                        Text(change.status.rawValue).foregroundStyle(change.status == .conflict ? Color.orange : .secondary)
                        Text(change.name)
                        Spacer()
                        Text(change.reason).font(.caption)
                    }
                }
            } else {
                ContentUnavailableView("选择目录预览变更", systemImage: "folder")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            HStack {
                if busy { ProgressView().controlSize(.small) }
                Text(status).textSelection(.enabled)
                Spacer()
                if let scan { Button("取消扫描") { scan.cancel() } }
                if let plan, !plan.writes.isEmpty {
                    Button(applied ? "撤销本次更新" : "写入 \(plan.writes.count - 1) 个文件") {
                        update(plan, undo: applied)
                    }.disabled(busy).flatActionButton(.accent, height: 30)
                }
            }
        }.padding(18).frame(width: 730, height: 480).scrollContentBackground(.hidden).interactiveDismissDisabled(busy || applied)
        .confirmationDialog("关闭后无法在此撤销本次更新。", isPresented: $confirmClose, titleVisibility: .visible) {
            Button("完成并关闭") { dismiss() }
        }
    }

    private func select() {
        let p = NSOpenPanel()
        p.canChooseDirectories = true
        p.canChooseFiles = false
        p.canCreateDirectories = true
        guard p.runModal() == .OK, let folder = p.url else { return }
        plan = nil; status = ""; busy = true; version = vm.booksVersion
        scan = Task {
            defer { busy = false; scan = nil }
            do {
                var books = [VaultBook]()
                for book in vm.books where !book.activeNotes.isEmpty {
                    try Task.checkCancellation()
                    books.append(VaultBook(book))
                    await Task.yield()
                }
                let snapshot = books
                let worker = Task.detached { try MarkdownVault.preview(snapshot, folder: folder) }
                plan = try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
            } catch is CancellationError { status = "已取消" }
            catch { status = error.localizedDescription }
        }
    }

    private func update(_ plan: MarkdownVault, undo: Bool) {
        guard undo || version == vm.booksVersion else { status = "本机书摘已改变，请重新预览"; return }
        busy = true
        Task {
            defer { busy = false }
            do {
                try await Task.detached { try plan.apply(undo: undo) }.value
                applied = !undo
                status = undo ? "已撤销" : "完成，冲突项已跳过。关闭前可撤销。"
                if undo { self.plan = nil }
            } catch { status = error.localizedDescription }
        }
    }
}
