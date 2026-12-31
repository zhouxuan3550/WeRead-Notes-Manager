import SwiftData
import SwiftUI

struct ReviewCursor {
    private var position = 0
    var revealedID: UUID?

    func index(count: Int) -> Int {
        min(position, max(0, count - 1))
    }

    mutating func move(_ delta: Int, count: Int) {
        position = min(max(0, index(count: count) + delta), max(0, count - 1))
        revealedID = nil
    }

    mutating func didRemove(countBefore: Int) {
        // 下一条会补到原位；移除末条时回退一位。
        move(0, count: countBefore - 1)
    }
}

struct ReviewView: View {
    @Environment(AppViewModel.self) private var appVM
    @Environment(\.modelContext) private var modelContext
    @Environment(\.themePalette) private var palette
    @State private var cursor = ReviewCursor()
    @State private var saveFailed = false
    var selection: [UUID]? = nil
    var finish: (() -> Void)? = nil
    @State private var graded = Set<UUID>()
    @State private var deferred = Set<UUID>()

    var body: some View {
        @Bindable var plan = appVM.plan
        let notes = selection.map { ids in
            let map = appVM.activeNoteMap
            return ids.filter { !graded.contains($0) && !deferred.contains($0) }.compactMap { map[$0] }
        } ?? plan.remaining(appVM.dueNotes)
        let currentIndex = cursor.index(count: notes.count)
        let current = notes[safe: currentIndex]

        VStack(spacing: 0) {
            ReadingHeader("复习", detail: "待复习 \(notes.count) 条") {
                if let finish {
                    Button("返回列表", systemImage: "chevron.left", action: finish).keyboardShortcut(.cancelAction)
                } else {
                    Button("未复习", systemImage: "tray") { appVM.selectedSidebarItem = .unreviewed }
                Menu {
                    if let current {
                        Button("AI 出题", systemImage: "sparkles") {
                            appVM.assistant.start(.quiz, notes: [current])
                            appVM.assistant.send(appVM, context: modelContext)
                        }.disabled(appVM.assistant.busy)
                        Divider()
                        Button("已掌握，不再安排") {
                            if appVM.review(current, grade: .easy, context: modelContext) { plan.complete(current.id, master: true) }
                            else { saveFailed = true }
                        }
                        Button("不再推荐这条") { plan.hide(current.id) }
                    }
                    Button("恢复推荐已隐藏和已掌握的笔记") {
                        plan.resetExclusions()
                        plan.prepare(appVM.dueNotes)
                    }
                } label: { Label("复习偏好", systemImage: "ellipsis.circle") }.readingIcon("复习偏好")
                }
            }.readingColumn()
            HStack {
                if selection == nil {
                    ReadingTabs(options: DailyPlan.Mode.allCases, selection: $plan.mode, label: \.rawValue)
                } else { Text("所选书摘").font(.headline) }
                Spacer()
                Text("完成 \(selection == nil ? plan.state.completed.count : graded.count)  ·  稍后 \(selection == nil ? plan.state.deferred.count : deferred.count)")
                    .font(.callout).monospacedDigit().foregroundStyle(palette.textSecondary)
            }.readingColumn()
            Divider().readingColumn()
            let completed = selection == nil ? plan.state.completed.count : graded.count
            if !notes.isEmpty {
                GeometryReader { geo in
                    Capsule().fill(palette.accent)
                        .frame(width: geo.size.width * CGFloat(completed) / CGFloat(completed + notes.count))
                }.frame(height: 2).readingColumn()
                    .accessibilityElement().accessibilityLabel("本轮复习进度")
                    .accessibilityValue("完成 \(completed) 条，剩余 \(notes.count) 条")
            }

            if notes.isEmpty {
                VStack(spacing: 12) {
                    ReadingEmpty(title: "本轮复习结束", icon: "checkmark.seal.fill").frame(height: 120)
                    if let finish {
                        Button("返回列表", action: finish).flatActionButton()
                    } else {
                        Text("今天已完成 \(plan.state.completed.count) 条，稍后 \(plan.state.deferred.count) 条。")
                        .foregroundStyle(palette.textSecondary)
                        Button("回到今日阅读") { appVM.selectedSidebarItem = .dashboard }.flatActionButton(height: 34)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if appVM.assistant.visible, appVM.assistant.thread.action == .quiz,
                      appVM.assistant.thread.scope.first == current?.id,
                      appVM.assistant.thread.turns.count < 2 {
                ContentUnavailableView("主动回忆", systemImage: "text.bubble", description: Text("先试着用自己的话回答。"))
            } else if let current {
                let showAnswer = cursor.revealedID == current.id
                FlipCardView(note: current, isFlipped: showAnswer)
                    .id(current.id)
                    .onTapGesture { cursor.revealedID = showAnswer ? nil : current.id }
                    .readingColumn(width: 720)
                    .padding(.top, 32)
                Divider().readingColumn()
                HStack(spacing: 8) {
                    if !showAnswer { navigation(index: currentIndex, count: notes.count); Spacer() }
                    if showAnswer {
                        Button {
                            cursor.revealedID = nil
                        } label: {
                            Label("返回原文", systemImage: "arrow.uturn.backward")
                                .labelStyle(.iconOnly)
                                .frame(width: 32, height: 32)
                        }
                        .buttonStyle(.plain)
                        .help("返回原文")
                        .keyboardShortcut(.space, modifiers: [])

                        ForEach(ReviewGrade.allCases) { grade in
                            GradeButton(grade: grade) {
                                guard cursor.revealedID == current.id else { return }
                                guard appVM.review(current, grade: grade, context: modelContext) else {
                                    saveFailed = true
                                    return
                                }
                                if selection == nil { plan.complete(current.id) } else { graded.insert(current.id) }
                                cursor.didRemove(countBefore: notes.count)
                            }
                        }
                    } else {
                        Button {
                            cursor.revealedID = current.id
                        } label: {
                            Label("显示想法", systemImage: "eye")
                        }
                        .flatActionButton(.accent, height: 36)
                        .keyboardShortcut(.space, modifiers: [])
                    }
                    Button {
                        if selection != nil {
                            deferred.insert(current.id)
                            cursor.didRemove(countBefore: notes.count)
                        } else if SpacedRepetitionService.snooze(current, context: modelContext) {
                            plan.skip(current.id)
                            cursor.didRemove(countBefore: notes.count)
                        } else {
                            saveFailed = true
                        }
                    } label: {
                        Label("稍后", systemImage: "clock.arrow.circlepath")
                    }
                    .flatActionButton(height: 36)
                    .keyboardShortcut("s", modifiers: [])
                    .accessibilityLabel("稍后复习")
                }
                .frame(height: 76).readingColumn(width: 720)
            }
        }
        .tint(palette.accent)
        .onChange(of: appVM.booksVersion, initial: true) { _, _ in if selection == nil { plan.prepare(appVM.dueNotes) } }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in if selection == nil { plan.prepare(appVM.dueNotes) } }
        .onChange(of: plan.mode) { _, _ in cursor = ReviewCursor() }
        .onDisappear { appVM.readingFocus = nil }
        .onChange(of: current?.id, initial: true) { _, _ in
            appVM.readingFocus = current
            cursor.move(0, count: notes.count)
        }
        .alert("未能保存复习进度", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("笔记仍在待复习队列中，请重试。")
        }
    }

    private func navigation(index: Int, count: Int) -> some View {
        HStack(spacing: 10) {
            Button {
                cursor.move(-1, count: count)
            } label: {
                Label("上一条笔记", systemImage: "chevron.left")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
            }
            .disabled(index == 0)
            .keyboardShortcut(.leftArrow, modifiers: [])
            .help("上一条笔记")

            Text("\(index + 1) / \(count)")
                .monospacedDigit()
                .foregroundStyle(palette.textSecondary)

            Button {
                cursor.move(1, count: count)
            } label: {
                Label("下一条笔记", systemImage: "chevron.right")
                    .labelStyle(.iconOnly)
                    .frame(width: 28, height: 28)
            }
            .disabled(index == count - 1)
            .keyboardShortcut(.rightArrow, modifiers: [])
            .help("下一条笔记")
        }
        .buttonStyle(.plain)
        .foregroundStyle(palette.textSecondary)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
