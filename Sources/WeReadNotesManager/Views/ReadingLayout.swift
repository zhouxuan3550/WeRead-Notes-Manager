import SwiftUI

struct ReadingHeader<Tools: View>: View {
    let title: String
    let detail: String
    @ViewBuilder let tools: () -> Tools
    @Environment(\.themePalette) private var p

    init(_ title: String, detail: String = "", @ViewBuilder tools: @escaping () -> Tools) {
        self.title = title
        self.detail = detail
        self.tools = tools
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(title).font(WorkspaceLayout.page).foregroundStyle(p.textPrimary)
                .accessibilityAddTraits(.isHeader).fixedSize()
            if !detail.isEmpty {
                Text(detail).font(.callout).monospacedDigit().foregroundStyle(p.textSecondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            HStack(spacing: 14, content: tools)
                .buttonStyle(.plain).foregroundStyle(p.textSecondary)
                .menuStyle(.borderlessButton).menuIndicator(.hidden)
        }
        .frame(height: 36)
        .padding(.top, 22).padding(.bottom, 14)
    }
}

private struct ReadingSelection: ViewModifier {
    @Environment(\.themePalette) private var p
    let selected: Bool

    func body(content: Content) -> some View {
        content.frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 10)
            .foregroundStyle(p.textPrimary)
            .background(selected ? p.selectionBackground : .clear, in: RoundedRectangle(cornerRadius: 6))
            .overlay(alignment: .leading) {
                if selected { Capsule().fill(p.accent).frame(width: 3, height: 18) }
            }
            .background(p.background)
            .contentShape(Rectangle())
            .listRowInsets(EdgeInsets()).listRowSeparator(.hidden)
    }
}

extension View {
    func readingSelection(_ selected: Bool) -> some View { modifier(ReadingSelection(selected: selected)) }
}

struct ReadingField: View {
    let title: String
    @Binding var text: String
    var search = true
    @Environment(\.themePalette) private var palette
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            if search { Image(systemName: "magnifyingglass").foregroundStyle(palette.textSecondary) }
            TextField(title, text: $text, prompt: Text(title).foregroundColor(palette.textSecondary))
                .textFieldStyle(.plain).focused($focused).accessibilityLabel(title)
            if !text.isEmpty {
                Button("清空输入", systemImage: "xmark.circle.fill") { text = ""; focused = true }
                    .buttonStyle(.plain).readingIcon("清空输入")
            }
        }.padding(.horizontal, 10).frame(height: 34).appFieldSurface(isActive: focused)
    }
}

struct ReadingTabs<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String
    @Environment(\.themePalette) private var p

    var body: some View {
        HStack(spacing: 22) {
            ForEach(options, id: \.self) { option in
                let selected = selection == option
                Button { selection = option } label: {
                    Text(label(option)).font(.system(size: 13, weight: .medium))
                        .foregroundStyle(selected ? p.textPrimary : p.textSecondary)
                        .fixedSize().frame(height: 36)
                        .overlay(alignment: .bottom) {
                            Capsule().fill(selected ? p.accent : .clear).frame(height: 2)
                        }.contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }
}

extension View {
    func readingColumn(width: CGFloat = 920) -> some View {
        frame(maxWidth: width, alignment: .leading)
            .padding(.horizontal, 32).frame(maxWidth: .infinity)
    }

    func readingIcon(_ title: String) -> some View {
        labelStyle(.iconOnly).font(.system(size: 15)).fixedSize()
            .frame(minWidth: 24, minHeight: 28).help(title).accessibilityLabel(title)
    }
}
