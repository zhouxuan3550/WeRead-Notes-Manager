import Foundation

enum SidebarItem: Hashable, CaseIterable, Identifiable {
    case dashboard
    case allNotes
    case todayReview
    case randomNotes
    case readingReport
    case favorites
    case unreviewed
    case books
    case tags
    case topicClusters
    case knowledgeGraph
    case writingCards
    case askAI
    case writingAssistant
    case trash
    case syncHistory
    case settings

    var id: String { label }

    var label: String {
        switch self {
        case .dashboard: return "今日温故"
        case .allNotes: return "全局搜索"
        case .todayReview: return "沉浸复习"
        case .randomNotes: return "随机笔记"
        case .readingReport: return "阅读报告"
        case .favorites: return "我的收藏"
        case .unreviewed: return "未复习"
        case .books: return "我的书架"
        case .tags: return "标签"
        case .topicClusters: return "主题聚类"
        case .knowledgeGraph: return "知识图谱"
        case .writingCards: return "写作素材"
        case .askAI: return "AI 工作台"
        case .writingAssistant: return "AI 写作"
        case .trash: return "回收站"
        case .syncHistory: return "同步历史"
        case .settings: return "设置"
        }
    }

    var systemImage: String {
        switch self {
        case .dashboard: return "house"
        case .allNotes: return "magnifyingglass"
        case .todayReview: return "rectangle.stack"
        case .randomNotes: return "shuffle"
        case .readingReport: return "doc.text.magnifyingglass"
        case .favorites: return "star"
        case .unreviewed: return "eye.slash"
        case .books: return "books.vertical"
        case .tags: return "tag"
        case .topicClusters: return "circle.grid.2x2"
        case .knowledgeGraph: return "network"
        case .writingCards: return "text.badge.plus"
        case .askAI: return "sparkles"
        case .writingAssistant: return "wand.and.stars"
        case .trash: return "trash"
        case .syncHistory: return "clock.arrow.circlepath"
        case .settings: return "gearshape.fill"
        }
    }
}
