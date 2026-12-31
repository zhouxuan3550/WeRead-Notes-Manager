import SwiftUI

struct FlipCardView: View {
    let note: ReadingNote
    let isFlipped: Bool
    @Environment(\.themePalette) private var palette

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                if let book = note.book {
                    BookCoverView(book: book, size: .small)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(book.title)
                            .font(.headline)
                            .foregroundStyle(palette.textPrimary)
                            .lineLimit(2)
                        Text([book.author, note.chapter].compactMap { $0 }.joined(separator: " · "))
                            .font(.callout)
                            .foregroundStyle(palette.textSecondary)
                            .lineLimit(1)
                    }
                }
                Spacer()
                Label(isFlipped ? "我的想法" : "原文摘录",
                      systemImage: isFlipped ? "lightbulb" : "quote.opening")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(palette.brandBrown)
                    .fixedSize()
            }
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if isFlipped {
                        if let thought = note.userNote, !thought.isEmpty {
                            Text(thought)
                                .font(.serifBody)
                                .lineSpacing(6)
                        } else {
                            Text("这条摘录还没有想法")
                                .foregroundStyle(palette.textSecondary)
                        }
                        Label("原文摘录", systemImage: "quote.opening")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(palette.textSecondary)
                    }
                    Text(note.highlight)
                        .font(.system(size: isFlipped ? 17 : 25, weight: .medium, design: .serif))
                        .foregroundStyle(isFlipped ? palette.textSecondary : palette.textPrimary)
                        .lineSpacing(10)
                }
                .foregroundStyle(palette.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.vertical, 24)

            }
            .id(isFlipped)
        }
        .contentShape(Rectangle())
    }
}

struct GradeButton: View {
    let grade: ReviewGrade
    let action: () -> Void

    @Environment(\.themePalette) private var palette
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: grade.systemImage)
                    .foregroundStyle(color)
                Text(grade.label)
                    .foregroundStyle(palette.textPrimary)
            }
            .font(.body.weight(.medium))
            .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            .frame(width: 94, height: 36)
            .background(color.opacity(isHovering ? 0.16 : 0.07), in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(KeyEquivalent(Character("\(grade.rawValue + 1)")), modifiers: [])
        .help("\(grade.label) (\(grade.rawValue + 1))")
        .onHover { isHovering = $0 }
    }

    private var color: Color {
        switch grade {
        case .again: return palette.error
        case .hard: return palette.warning
        case .good: return palette.success
        case .easy: return palette.accent
        }
    }
}
