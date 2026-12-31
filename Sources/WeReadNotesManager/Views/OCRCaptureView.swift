import SwiftUI
import Vision
import PDFKit
import CryptoKit
import AppKit
import SwiftData

// MARK: - OCR 拍书页识别
//
// 多页识别结果只驻留在校对窗口，确认后一次性写入。

// MARK: - 识别结果

struct OCRSegment: Identifiable, Hashable {
    let id = UUID()
    var text: String
    var isHighlight: Bool
    var isUserNote: Bool
    var confidence: Double
}

// MARK: - OCR 服务

enum OCRService {
    /// 识别图片里的文字，返回按段落切分的 OCRSegment 列表。
    static func recognize(image: NSImage) async -> [OCRSegment] {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return []
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.usesLanguageCorrection = true
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    continuation.resume(returning: parseObservations(request.results ?? []))
                } catch { continuation.resume(returning: []) }
            }
        }
    }

    /// 把识别结果切成"原文（划线）/ 想法"段
    static func parseObservations(_ observations: [VNRecognizedTextObservation]) -> [OCRSegment] {
        // 1. 按从上到下排
        let sorted = observations.sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }

        // 2. 取每条 observation 的 top candidate
        let lines = sorted.compactMap { obs -> (text: String, conf: Double)? in
            guard let candidate = obs.topCandidates(1).first else { return nil }
            return (candidate.string, Double(candidate.confidence))
        }

        // 3. 启发式切分：
        //    - 短行 (< 30 字) → 可能是想法标签
        //    - 引号包裹 → 原文
        //    - 其它 → 原文
        var segments: [OCRSegment] = []
        for line in lines {
            let trimmed = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { continue }

            let isQuoted = trimmed.contains("「") || trimmed.contains("『") ||
                            trimmed.contains("\"") || trimmed.contains("\"") ||
                            trimmed.contains("'") || trimmed.contains("'")
            let isShort = trimmed.count < 30
            let startsWithVerb = trimmed.hasPrefix("我") || trimmed.hasPrefix("觉得") ||
                                  trimmed.hasPrefix("其实") || trimmed.hasPrefix("可能")

            let isHighlight = isQuoted && !startsWithVerb
            let isUserNote = isShort && !isQuoted

            segments.append(OCRSegment(
                text: trimmed,
                isHighlight: isHighlight,
                isUserNote: isUserNote,
                confidence: line.conf
            ))
        }

        return segments
    }
}


struct ProofPage: Identifiable {
    let id = UUID()
    let name: String
    let image: NSImage
    let digest: Data
    var page = ""
    var lines: [ProofLine]
}

struct ProofLine: Identifiable {
    let id = UUID()
    var text: String
    var selected: Bool = true
    var marginal = false
    var uncertain = false
}

struct ProofBatch {
    var pages = [ProofPage]()

    func contains(_ digest: Data) -> Bool { pages.contains { $0.digest == digest } }

    mutating func merge(page i: Int, line j: Int) {
        guard pages.indices.contains(i), pages[i].lines.indices.contains(j) else { return }
        let next = j + 1 < pages[i].lines.count ? i : i + 1
        let k = next == i ? j + 1 : 0
        guard pages.indices.contains(next), pages[next].lines.indices.contains(k) else { return }
        let other = pages[next].lines.remove(at: k)
        pages[i].lines[j].text += other.text
        pages[i].lines[j].uncertain = pages[i].lines[j].uncertain || other.uncertain
    }

    struct Entry {
        var text: String
        var page: String?
        var thought: String?
        var personal = false
    }

    var selected: [Entry] {
        var result = [Entry]()
        for page in pages {
            var previous: Int?
            for row in page.lines where row.selected {
                let value = row.text.trimmingCharacters(in: .whitespacesAndNewlines)
                if value.isEmpty { continue }
                if row.marginal, let previous {
                    result[previous].thought = [result[previous].thought, value].compactMap { $0 }.joined(separator: "\n")
                } else {
                    if !row.marginal { previous = result.count }
                    result.append(Entry(text: value, page: page.page.isEmpty ? nil : page.page, personal: row.marginal))
                }
            }
        }
        return result
    }

    @MainActor func save(to bookID: UUID, chapter: String, container: ModelContainer) throws {
        let ctx = ModelContext(container)
        guard let book = try ctx.fetch(FetchDescriptor<Book>(predicate: #Predicate { $0.id == bookID })).first else {
            throw CocoaError(.fileNoSuchFile)
        }
        var entries = [BatchEntry]()
        let start = Date()
        for (i, item) in selected.enumerated() {
            let note = ReadingNote(book: book, chapter: chapter.isEmpty ? nil : chapter, highlight: item.text,
                                   userNote: item.thought, location: item.page,
                                   importedAt: start.addingTimeInterval(Double(i) * 0.001),
                                   source: "ocr", noteKind: item.personal ? "review" : (item.thought == nil ? "highlight" : "highlight_thought"),
                                   sourceHash: UUID().uuidString)
            ctx.insert(note)
            let source = ImportedNote(bookTitle: book.title, author: book.author, chapter: note.chapter, highlight: item.text,
                                      userNote: item.thought, location: item.page, createdAt: nil, source: "ocr", sourceID: nil)
            entries.append(BatchEntry(.added, source, note.id))
        }
        guard !entries.isEmpty else { return }
        book.updatedAt = Date()
        let record = ImportRecord(fileName: book.title, fileType: "image", source: "纸书校对", notesCreated: entries.count)
        record.changes = try JSONEncoder().encode(entries)
        ctx.insert(record)
        try ctx.save()
    }
}

struct OCRCaptureView: View {
    var initialURLs: [URL] = []
    @Environment(AppViewModel.self) private var vm
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @State private var batch = ProofBatch()
    @State private var undo: ProofBatch?
    @State private var index = 0
    @State private var bookID: UUID?
    @State private var chapter = ""
    @State private var job: Task<Void, Never>?
    @State private var status = ""
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("纸书校对台").font(.title2.bold())
                Spacer()
                if job != nil {
                    ProgressView().controlSize(.small)
                    Button("停止识别") { job?.cancel() }
                } else {
                    Button("添加图片或 PDF", systemImage: "plus") { pick() }
                    Button("粘贴图片", systemImage: "doc.on.clipboard") { paste() }
                }
            }
            if !status.isEmpty { Text(status).lineLimit(2).foregroundStyle(.secondary).help(status) }
            if batch.pages.indices.contains(index) {
                pageEditor(index)
            } else {
                ContentUnavailableView("拖入书页图片或 PDF", systemImage: "text.viewfinder",
                                       description: Text("支持连续添加多页，在本机识别。"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Divider()
            HStack {
                Picker("保存到", selection: $bookID) {
                    Text("选择书籍").tag(UUID?.none)
                    ForEach(vm.books) { book in Text(book.title).tag(Optional(book.id)) }
                }.frame(maxWidth: 250)
                TextField("章节（可选）", text: $chapter)
                Button("取消") { job?.cancel(); dismiss() }.keyboardShortcut(.cancelAction)
                Button("检查并导入 \(batch.selected.count) 条") { confirm = true }
                    .disabled(bookID == nil || batch.selected.isEmpty || job != nil)
                    .flatActionButton(.accent, height: 30)
            }
            if vm.books.isEmpty { Text("请先在书架新建一本书。") }
        }.padding(18).frame(width: 794, height: 530)
        .scrollContentBackground(.hidden)
        .dropDestination(for: URL.self) { urls, _ in
            guard job == nil else { return false }
            load(urls); return true
        }
        .onDisappear { job?.cancel() }
        .onAppear { bookID = vm.selectedBook?.id ?? vm.books.first?.id; if !initialURLs.isEmpty { load(initialURLs) } }
        .sheet(isPresented: $confirm) {
            VStack {
                Text("确认导入《" + (vm.books.first { $0.id == bookID }?.title ?? "") + "》").font(.headline)
                List(Array(batch.selected.enumerated()), id: \.offset) { _, entry in
                    VStack(alignment: .leading) {
                        Text((entry.page.map { "页码 \($0) · " } ?? "") + (entry.personal ? "旁批" : "原文")).foregroundStyle(.secondary)
                        Text(entry.text)
                        if let thought = entry.thought { Text("旁批：" + thought).foregroundStyle(.secondary) }
                    }
                }
                HStack {
                    Button("返回校对") { confirm = false }
                    Button("确认写入") { save() }
                }
            }.padding().frame(width: 600, height: 420)
        }
    }

    @ViewBuilder private func pageEditor(_ i: Int) -> some View {
        let page = batch.pages[i]
        HStack {
            Button("上一张") { index -= 1 }.disabled(i == 0)
            Text("\(i+1) / \(batch.pages.count) · \(page.name)").lineLimit(1).truncationMode(.middle)
            Button("下一张") { index += 1 }.disabled(i + 1 == batch.pages.count)
            SourceButtons(index: i, count: batch.pages.count, move: { to in
                batch.pages.swapAt(i, to); index = to; undo = nil
            }) {
                batch.pages.remove(at: i); index = max(0, i - 1); undo = nil
            }.disabled(job != nil)
            Spacer()
            TextField("实际页码", text: $batch.pages[i].page).frame(width: 90)
            Button("撤销合并") { if let undo { batch = undo; self.undo = nil } }.disabled(undo == nil || job != nil)
                .help("恢复到合并前的校对内容")
        }
        HStack {
            Image(nsImage: page.image).resizable().scaledToFit().frame(width: 256)
            VStack(alignment: .leading) {
                HStack {
                    Button("全选本页") { for j in page.lines.indices { batch.pages[i].lines[j].selected = true } }
                    Button("取消全选") { for j in page.lines.indices { batch.pages[i].lines[j].selected = false } }
                    Button("补一段") { batch.pages[i].lines.append(ProofLine(text: "")) }
                }
                Text("旁批附在本页上一条勾选的原文后；没有原文时单独保存。").font(.caption)
                if page.lines.isEmpty { Text("没有识别到文字，可手动补录。") }
                List {
                    ForEach($batch.pages[i].lines) { $row in
                        HStack(alignment: .top) {
                            Toggle("保留", isOn: $row.selected).labelsHidden()
                            VStack(alignment: .leading) {
                                TextField("校正文字", text: $row.text, axis: .vertical).lineLimit(1...8)
                                if row.uncertain { Text("识别不确定，请核对").foregroundStyle(.orange).font(.caption) }
                            }
                            Toggle("旁批", isOn: $row.marginal)
                            if let j = page.lines.firstIndex(where: { $0.id == row.id }),
                               j+1 < page.lines.count || (i+1 < batch.pages.count && !batch.pages[i+1].lines.isEmpty) {
                                Button(j+1 == page.lines.count ? "接下页" : "接下行") {
                                    undo = batch; batch.merge(page: i, line: j)
                                }.disabled(job != nil)
                            }
                        }
                    }
                }.id(page.id).buttonStyle(.borderless)
            }
        }.frame(maxHeight: .infinity)
    }

    private func pick() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image, .pdf]
        panel.allowsMultipleSelection = true
        if panel.runModal() == .OK { load(panel.urls) }
    }

    private func paste() {
        let pb = NSPasteboard.general
        if let image = pb.readObjects(forClasses: [NSImage.self])?.first as? NSImage {
            status = ""; undo = nil
            job = Task { await append(image, name: "剪贴板"); job = nil }
        } else if let url = pb.string(forType: .fileURL).flatMap(URL.init(string:)) {
            load([url])
        } else { status = "剪贴板没有图片" }
    }

    private func load(_ urls: [URL]) {
        status = ""; undo = nil
        job = Task {
            defer { job = nil }
            for url in urls {
                guard !Task.isCancelled else { return }
                if url.pathExtension.lowercased() == "pdf" {
                    guard let doc = PDFDocument(url: url), !doc.isLocked else { status = "无法读取 PDF"; continue }
                    for i in 0..<doc.pageCount {
                        guard !Task.isCancelled, batch.pages.count < 40 else { status = "已停止，每批最多 40 页"; return }
                        if let page = doc.page(at: i) {
                            let img = page.thumbnail(of: CGSize(width: 1600, height: 2100), for: .mediaBox)
                            await append(img, name: "\(url.lastPathComponent) · \(i+1)")
                        }
                    }
                } else if let image = NSImage(contentsOf: url) {
                    await append(image, name: url.lastPathComponent)
                } else { status = "无法读取 " + url.lastPathComponent }
            }
        }
    }

    private func append(_ image: NSImage, name: String) async {
        guard batch.pages.count < 40 else { status = "每批最多 40 页"; return }
        guard let data = image.tiffRepresentation else { status = "无法读取 " + name; return }
        let digest = Data(SHA256.hash(data: data))
        guard !batch.contains(digest) else { status = "已跳过重复图片：" + name; return }
        let rows = await OCRService.recognize(image: image)
        guard !Task.isCancelled else { return }
        batch.pages.append(ProofPage(name: name, image: image, digest: digest, lines: rows.map {
            ProofLine(text: $0.text, selected: $0.confidence >= 0.65, uncertain: $0.confidence < 0.65)
        }))
        if rows.isEmpty { status = "有图片未识别到文字，请校对或补录。" }
    }

    private func save() {
        guard let bookID else { return }
        do {
            try batch.save(to: bookID, chapter: chapter, container: context.container)
            vm.refreshBooks(context: context)
            NotificationCenter.default.post(name: .libraryContentChanged, object: nil)
            confirm = false
            dismiss()
        } catch { status = error.localizedDescription; confirm = false }
    }
}
