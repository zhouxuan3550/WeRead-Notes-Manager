import SwiftUI

struct ReaderCommands: View {
    @Environment(AppViewModel.self) private var vm
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var focused: Bool
    @State private var index = 0
    struct Choice {
        let icon: String
        let label: String
        let run: () -> Void
    }
    private var choices: [Choice] {
        let options = query.isEmpty ? SidebarItem.primary : SidebarItem.allCases.filter {
            $0 != .askAI && $0.label.localizedCaseInsensitiveContains(query)
        }
        var result = options.map { item in
            Choice(icon:item.systemImage,label:item.label) {
                vm.selectedBook = nil
                vm.selectedNote = nil
                vm.study = nil
                if item == .projects { vm.openStudy(.library) } else { vm.selectedSidebarItem = item }
            }
        }
        if !query.isEmpty {
            for book in vm.books.lazy.filter({ $0.title.localizedCaseInsensitiveContains(query) }).prefix(6) {
                result.append(Choice(icon:"book",label:book.title) {
                    vm.selectedSidebarItem = .books; vm.selectedBook = book; vm.selectedNote = nil
                })
            }
            for note in vm.allNotes.lazy.filter({ $0.highlight.localizedCaseInsensitiveContains(query) || $0.userNote?.localizedCaseInsensitiveContains(query) == true }).prefix(12) {
                result.append(Choice(icon:"quote.opening",label:(note.book?.title ?? "") + " · " + String(note.highlight.prefix(50))) {
                    vm.selectedSidebarItem = .books; vm.selectedBook = note.book; vm.selectedNote = note
                })
            }
        }
        return result
    }
    var body: some View {
        let items = choices
        VStack {
            TextField("搜索功能、书名、书摘或想法",text:$query).textFieldStyle(.plain).font(.title3).focused($focused)
                .onChange(of: query) { _,_ in index = 0 }
                .onSubmit { if items.indices.contains(index) { items[index].run(); dismiss() } }
                .onKeyPress(.downArrow) { index = max(0,min(index+1,items.count-1)); return .handled }
                .onKeyPress(.upArrow) { index = max(0,index-1); return .handled }
            Divider()
            ScrollViewReader { proxy in
                ScrollView {
                    if items.isEmpty { Text("无匹配结果") }
                    ForEach(items.indices,id:\.self) { i in
                        Button {
                            items[i].run()
                            dismiss()
                        } label: {
                            Label(items[i].label,systemImage:items[i].icon).lineLimit(1)
                                .frame(maxWidth:.infinity,alignment:.leading).padding(9).contentShape(Rectangle())
                                .background(Color.accentColor.opacity(i == index ? 0.14 : 0),in:RoundedRectangle(cornerRadius:6))
                        }.buttonStyle(.plain).id(i)
                    }
                }.onChange(of:index) { _,i in proxy.scrollTo(i) }
            }
        }.padding(20).frame(width:540,height:430).onAppear { focused = true }.onExitCommand { dismiss() }
    }
}
