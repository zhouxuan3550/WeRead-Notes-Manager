import SwiftUI

// 保留原有调用接口，所有控件使用同一套主题与扁平交互。
public struct MechanicalKeycap: View {
    public let keyText: String
    public var size: CGFloat
    public var font: Font
    public var keyColor: Color?


    public init(
        keyText: String,
        size: CGFloat = 20,
        font: Font = .system(size: 10, weight: .bold, design: .monospaced),
        keyColor: Color? = nil
    ) {
        self.keyText = keyText
        self.size = size
        self.font = font
        self.keyColor = keyColor
    }

    public var body: some View {
        Text(keyText).font(font).foregroundStyle(keyColor ?? .secondary)
            .frame(minWidth: size, minHeight: size)
    }
}

public struct KeycapComboView: View {
    public let keys: [String]
    public var label: String?
    public var keySize: CGFloat
    public var labelColor: Color?

    public init(keys: [String], label: String? = nil, keySize: CGFloat = 18, labelColor: Color? = nil) {
        self.keys = keys
        self.label = label
        self.keySize = keySize
        self.labelColor = labelColor
    }

    public var body: some View {
        HStack(spacing: 4) {
            Text(keys.joined()).monospaced()
            if let label { Text(label) }
        }
        .font(.system(size: max(11, keySize * 0.8)))
        .foregroundStyle(labelColor ?? .secondary)
    }
}

public struct TactileButtonStyle: ButtonStyle {
    public var isAccent: Bool
    public var customColor: Color?
    public var cornerRadius: CGFloat
    public var minHeight: CGFloat

    public init(
        isAccent: Bool = true,
        customColor: Color? = nil,
        cornerRadius: CGFloat = 8,
        minHeight: CGFloat = 32
    ) {
        self.isAccent = isAccent
        self.customColor = customColor
        self.cornerRadius = cornerRadius
        self.minHeight = minHeight
    }

    public func makeBody(configuration: Configuration) -> some View {
        FlatActionButtonStyle(style: isAccent ? .accent : .secondary, height: minHeight)
            .makeBody(configuration: configuration)
    }
}

public struct BreathingDropZoneView: View {
    public var isTargeted: Bool
    public var title: String
    public var subtitle: String?
    public var tags: [(name: String, color: Color)]
    public var onSelectFile: () -> Void

    public init(
        isTargeted: Bool,
        title: String = "拖入工程文件或书摘文件",
        subtitle: String? = nil,
        tags: [(name: String, color: Color)] = [
            ("TXT", .purple), ("MD", .blue), ("OCR", .orange), ("CSV", .green)
        ],
        onSelectFile: @escaping () -> Void
    ) {
        self.isTargeted = isTargeted
        self.title = title
        self.subtitle = subtitle
        self.tags = tags
        self.onSelectFile = onSelectFile
    }

    @Environment(\.themePalette) private var palette
    public var body: some View {
        Button(action: onSelectFile) {
            VStack(spacing: 9) {
                Image(systemName: "tray.and.arrow.down").font(.title2).foregroundStyle(palette.accent)
                Text(title).font(.headline)
                if let subtitle { Text(subtitle).foregroundStyle(palette.textSecondary) }
                Text(tags.map(\.name).joined(separator: "  /  ")).font(.caption).foregroundStyle(palette.textTertiary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(12)
            .background(isTargeted ? palette.accentSoft : palette.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(
                isTargeted ? palette.accent : palette.borderStrong,
                style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
        .buttonStyle(.plain)
    }
}

public struct MechanicalProgressBar: View {
    public var progress: Double
    public var totalSegments: Int
    public var accentColor: Color
    public var isAnimated: Bool
    public var showNotches: Bool


    public init(
        progress: Double,
        totalSegments: Int = 20,
        accentColor: Color = .blue,
        isAnimated: Bool = true,
        showNotches: Bool = true
    ) {
        self.progress = max(0.0, min(1.0, progress))
        self.totalSegments = max(6, totalSegments)
        self.accentColor = accentColor
        self.isAnimated = isAnimated
        self.showNotches = showNotches
    }

    public var body: some View {
        ProgressView(value: progress).progressViewStyle(.linear).tint(accentColor)
    }
}

public struct AsciiDataHudView: View {
    public let title: String
    public let lines: [(key: String, value: String)]
    public var accentColor: Color
    public var onCopy: (() -> Void)?


    public init(
        title: String,
        lines: [(key: String, value: String)],
        accentColor: Color = .cyan,
        onCopy: (() -> Void)? = nil
    ) {
        self.title = title
        self.lines = lines
        self.accentColor = accentColor
        self.onCopy = onCopy
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let onCopy {
                    Button(action: onCopy) { Image(systemName: "doc.on.doc") }
                        .buttonStyle(.plain).help("复制").accessibilityLabel("复制")
                }
            }
            ForEach(lines.indices, id: \.self) { i in
                HStack {
                    Text(lines[i].key).foregroundStyle(.secondary)
                    Spacer()
                    Text(lines[i].value).monospacedDigit().lineLimit(2)
                }
            }
        }.font(.callout).padding(12).glassPanel()
    }
}

public struct StackCardItem: Identifiable {
    public let id: UUID = UUID()
    public let title: String
    public let subtitle: String
    public let badgeText: String
    public let badgeColor: Color

    public init(title: String, subtitle: String, badgeText: String, badgeColor: Color) {
        self.title = title
        self.subtitle = subtitle
        self.badgeText = badgeText
        self.badgeColor = badgeColor
    }
}

public struct CardStackRevealView: View {
    public let items: [StackCardItem]
    public var maxVisible: Int = 4


    public init(items: [StackCardItem], maxVisible: Int = 4) {
        self.items = items
        self.maxVisible = maxVisible
    }

    public var body: some View {
        VStack(spacing: 5) {
            ForEach(items.prefix(maxVisible)) { item in
                HStack {
                    Text(item.badgeText).foregroundStyle(item.badgeColor)
                    Text(item.title).lineLimit(1)
                    Spacer()
                    Text(item.subtitle).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }.font(.callout).padding(10).glassPanel()
    }
}
