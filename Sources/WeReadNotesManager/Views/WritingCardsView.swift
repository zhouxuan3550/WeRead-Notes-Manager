import SwiftUI
import SwiftData
import AppKit

/// 写作素材卡库：浏览、复制、导出所有生成的素材卡。
struct WritingCardsView: View {
    let insert: (WritingCard) -> Void
    @Query(sort: \WritingCard.createdAt, order: .reverse) private var cards: [WritingCard]

    @State private var selectedCard: WritingCard?
    @State private var searchText = ""
    @State private var exportError: String?
    @Environment(\.themePalette) private var p

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if !cards.isEmpty {
                        ReadingField(title: "搜索素材、书名", text: $searchText).padding(12)
                    }
                    cardList
                }.frame(minWidth: 240, idealWidth: 280, maxWidth: 320)
                Divider()
                cardDetail
                    .frame(maxWidth: .infinity)
            }
        }.alert("导出失败", isPresented: Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })) {
            Button("好") {}
        } message: { Text(exportError ?? "") }
    }

    private var filteredCards: [WritingCard] {
        if searchText.isEmpty { return cards }
        return cards.filter {
            $0.coreIdea.localizedCaseInsensitiveContains(searchText) ||
            $0.highlight.localizedCaseInsensitiveContains(searchText) ||
            ($0.bookTitle?.localizedCaseInsensitiveContains(searchText) ?? false)
        }
    }

    private var cardList: some View {
        List(selection: $selectedCard) {
            if filteredCards.isEmpty {
                ContentUnavailableView(
                    searchText.isEmpty ? "还没有素材卡" : "没有匹配的素材",
                    systemImage: "rectangle.stack",
                    description: nil
                )
                .listRowBackground(Color.clear)
            } else {
                ForEach(filteredCards) { card in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(card.coreIdea)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(2)
                        HStack(spacing: 6) {
                            Text(card.bookTitle ?? "未知书籍")
                                .font(.callout)
                                .foregroundStyle(p.textSecondary)
                                .lineLimit(1)
                            Text("·")
                                .font(.callout)
                                .foregroundStyle(p.textSecondary)
                            Text(card.createdAt.shortString).fixedSize()
                                .font(.callout)
                                .foregroundStyle(p.textSecondary)
                        }
                    }
                    .padding(.vertical, 10).readingSelection(selectedCard == card)
                    .tag(card)
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden)
        .onChange(of: filteredCards.map(\.id), initial: true) {
            if selectedCard.map({ filteredCards.contains($0) }) != true { selectedCard = filteredCards.first }
        }
    }

    private var cardDetail: some View {
        ScrollView {
            if let card = selectedCard.flatMap({ filteredCards.contains($0) ? $0 : nil }) ?? filteredCards.first {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(alignment: .top, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(card.coreIdea)
                                .font(.system(size: 20, weight: .bold))
                            if let bookTitle = card.bookTitle {
                                Text("《\(bookTitle)》")
                                    .font(.system(size: 13))
                                    .foregroundStyle(p.textSecondary)
                            }
                        }
                    }
                    HStack(spacing: 16) {
                        Button("插入文稿", systemImage: "text.insert") { insert(card) }.buttonStyle(.link)
                        Spacer()
                        Button {
                            copyCard(card)
                        } label: {
                            Label("复制", systemImage: "doc.on.doc")
                        }
                        .labelStyle(.iconOnly).buttonStyle(.plain).help("复制素材")

                        Button {
                            exportMarkdown(card)
                        } label: {
                            Label("导出", systemImage: "square.and.arrow.up")
                        }
                        .labelStyle(.iconOnly).buttonStyle(.plain).help("导出素材")
                    }

                    cardSection("原文书摘", card.highlight)
                    cardSection("适用场景", card.scenarios.map { "· \($0)" }.joined(separator: "\n"))
                    if card.quote != card.highlight { cardSection("引用金句", card.quote) }
                    cardSection("延伸论点", card.extensions.map { "· \($0)" }.joined(separator: "\n"))
                    cardSection("反方视角", card.counter)
                    cardSection("案例提示", card.example)
                }
                .padding(24)

            }
        }
    }

    @ViewBuilder private func cardSection(_ title: String, _ content: String) -> some View {
        if !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(title).font(.system(size: 12, weight: .semibold)).foregroundStyle(p.textSecondary)
                Text(content).font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func copyCard(_ card: WritingCard) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(renderMarkdown(card), forType: .string)
    }

    private func exportMarkdown(_ card: WritingCard) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "writing-card-\(card.id.uuidString.prefix(8)).md"
        if panel.runModal() == .OK, let url = panel.url {
            do { try renderMarkdown(card).write(to: url, atomically: true, encoding: .utf8) }
            catch { exportError = error.localizedDescription }
        }
    }

    private func renderMarkdown(_ card: WritingCard) -> String {
        """
        # \(card.coreIdea)

        > \(card.quote)
        > ——《\(card.bookTitle ?? "未知书籍")》

        ## 原文书摘
        \(card.highlight)

        ## 适用场景
        \(card.scenarios.map { "- \($0)" }.joined(separator: "\n"))

        ## 延伸论点
        \(card.extensions.map { "- \($0)" }.joined(separator: "\n"))

        ## 反方视角
        \(card.counter)

        ## 案例提示
        \(card.example)
        """
    }
}
