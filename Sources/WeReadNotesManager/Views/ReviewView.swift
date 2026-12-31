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

    var body: some View {
        @Bindable var plan = appVM.plan
        let notes = plan.remaining(appVM.dueNotes)
        let currentIndex = cursor.index(count: notes.count)
        let current = notes[safe: currentIndex]

        VStack(spacing: 0) {
            header(index: currentIndex, count: notes.count, current: current)
            HStack {
                Picker("复习节奏", selection: $plan.mode) {
                    ForEach(DailyPlan.Mode.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).labelsHidden().frame(width: 230)
                Spacer()
                Text("完成 \(plan.state.completed.count) · 稍后 \(plan.state.deferred.count)").foregroundStyle(palette.textSecondary)
                Menu {
                    if let current {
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
                } label: { Image(systemName: "ellipsis.circle") }.menuStyle(.borderlessButton).fixedSize()
                    .accessibilityLabel("复习偏好")
            }.padding(.horizontal, 24).padding(.bottom, 12)
            Divider()

            if notes.isEmpty {
                ContentUnavailableView(
                    "本轮复习结束",
                    systemImage: "checkmark.seal",
                    description: Text("今天已完成 \(plan.state.completed.count) 条，稍后 \(plan.state.deferred.count) 条。")
                )
            } else if appVM.assistant.visible, appVM.assistant.thread.action == .quiz,
                      appVM.assistant.thread.scope.first == current?.id,
                      appVM.assistant.thread.turns.count < 2 {
                ContentUnavailableView("主动回忆", systemImage: "text.bubble", description: Text("先试着用自己的话回答。"))
            } else if let current {
                let showAnswer = cursor.revealedID == current.id
                FlipCardView(note: current, isFlipped: showAnswer)
                    .id(current.id)
                    .onTapGesture { cursor.revealedID = showAnswer ? nil : current.id }
                    .frame(maxWidth: 740)
                    .padding(.horizontal, 32)
                    .padding(.top, 24)
                Divider()
                HStack(spacing: 12) {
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
                                plan.complete(current.id)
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
                        if SpacedRepetitionService.snooze(current, context: modelContext) {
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
                .frame(height: 76)
            }
        }
        .tint(palette.accent)
        .onChange(of: appVM.booksVersion, initial: true) { _, _ in plan.prepare(appVM.dueNotes) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in plan.prepare(appVM.dueNotes) }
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

    private func header(index: Int, count: Int, current: ReadingNote?) -> some View {
        HStack(spacing: 12) {
            Text("今日复习")
                .font(.title2.weight(.semibold))
                .foregroundStyle(palette.textPrimary)
            Text("\(count) 条待复习")
                .foregroundStyle(palette.textSecondary)
            Spacer()
            if let current {
                Button("AI 出题", systemImage: "sparkles") {
                    appVM.assistant.start(.quiz, notes: [current])
                    appVM.assistant.send(appVM, context: modelContext)
                }.flatActionButton(height: 30).disabled(appVM.assistant.busy)
            }
            if count > 0 {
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
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
        .frame(height: 60)
        .overlay(alignment: .bottom) {
            if count > 0 {
                ProgressView(value: Double(appVM.plan.state.completed.count), total: Double(count + appVM.plan.state.completed.count))
                    .progressViewStyle(.linear)
                    .accessibilityLabel("本轮复习进度")
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
