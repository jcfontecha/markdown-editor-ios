import MarkdownEditor
import SwiftUI
import UIKit

@available(iOS 17.0, *)
struct CompanionColumnDemo: View {
    @State private var markdown = companionColumnMarkdown
    @StateObject private var blockLayout = MarkdownEditorLayout()
    @State private var companionHeights: [MarkdownBlockID: CGFloat] = [:]
    @State private var heightCycle = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private let heightPatterns: [[CGFloat]] = [
        [44, 88, 60, 116, 52, 96],
        [96, 48, 124, 56, 104, 68],
        [60, 132, 48, 92, 72, 120]
    ]

    var body: some View {
        ScrollView {
            HStack(alignment: .top, spacing: 12) {
                MarkdownEditor(
                    text: $markdown,
                    configuration: companionConfiguration,
                    placeholderText: "Write…",
                    isScrollEnabled: false,
                    contentInsets: UIEdgeInsets(top: 12, left: 12, bottom: 12, right: 12),
                    blockLayout: blockLayout
                )
                .id(dynamicTypeSize)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)

                companionColumn
                    .frame(width: 84)
            }
            .padding(.horizontal, 12)
        }
        .accessibilityIdentifier("companion-column-demo")
        .navigationTitle("Companion Column")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    heightCycle = (heightCycle + 1) % heightPatterns.count
                    applyMinimumHeights(to: blockLayout.blocks)
                } label: {
                    Image(systemName: "arrow.up.and.down")
                }
                .accessibilityLabel("Change companion heights")
            }
        }
        .onReceive(blockLayout.$blocks) { _ in
            Task { @MainActor in
                applyMinimumHeights(to: blockLayout.blocks)
            }
        }
    }

    private var companionColumn: some View {
        let rows = blockLayout.blocks
        return ZStack(alignment: .topLeading) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                let desiredHeight = companionHeights[row.id] ?? desiredHeight(at: index)
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hue: Double(index % 8) / 8, saturation: 0.5, brightness: 0.9))
                    .frame(height: min(desiredHeight, row.rect.height))
                    .offset(y: row.rect.minY)
                    .accessibilityLabel("Companion \(index + 1)")
            }
        }
        .frame(height: rows.last?.rect.maxY ?? 0, alignment: .top)
        .animation(nil, value: rows)
    }

    private var companionConfiguration: MarkdownEditorConfiguration {
        .default
        .theme(dynamicTheme)
        .commandBar(
            CommandBarContent {
                CommandBarContent.undoRedoGroup
                CommandBarContent.formattingGroup
                CommandBarContent.listsGroup
                CommandBarContent.headingsGroup
                CommandBarGroup {
                    CommandBarItem.textButton(title: "P") {
                        $0.setBlockType(.paragraph)
                    }
                    CommandBarItem.textButton(title: "Quote") {
                        $0.setBlockType(.quote)
                    }
                    CommandBarItem.textButton(title: "Code") {
                        $0.setBlockType(.codeBlock)
                    }
                }
            }
        )
    }

    private var dynamicTheme: MarkdownTheme {
        MarkdownTheme(
            typography: TypographyTheme(
                body: UIFontMetrics(forTextStyle: .body).scaledFont(
                    for: .systemFont(ofSize: 16)
                ),
                h1: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(
                    for: .boldSystemFont(ofSize: 28)
                ),
                h2: UIFontMetrics(forTextStyle: .title1).scaledFont(
                    for: .boldSystemFont(ofSize: 24)
                ),
                h3: UIFontMetrics(forTextStyle: .title2).scaledFont(
                    for: .boldSystemFont(ofSize: 20)
                ),
                h4: UIFontMetrics(forTextStyle: .title3).scaledFont(
                    for: .boldSystemFont(ofSize: 18)
                ),
                h5: UIFontMetrics(forTextStyle: .headline).scaledFont(
                    for: .boldSystemFont(ofSize: 16)
                ),
                code: UIFontMetrics(forTextStyle: .body).scaledFont(
                    for: .monospacedSystemFont(ofSize: 14, weight: .regular)
                )
            ),
            colors: .default,
            spacing: .default
        )
    }

    private func desiredHeight(at index: Int) -> CGFloat {
        let pattern = heightPatterns[heightCycle]
        return pattern[index % pattern.count]
    }

    private func applyMinimumHeights(to rows: [MarkdownBlockGeometry]) {
        let liveIDs = Set(rows.map(\.id))
        companionHeights = companionHeights.filter { liveIDs.contains($0.key) }

        for (index, row) in rows.enumerated() {
            let height = desiredHeight(at: index)
            companionHeights[row.id] = height
            _ = blockLayout.setMinimumHeight(height, for: row.id)
        }
    }
}

private let companionColumnMarkdown = """
# Block layout

Edit this paragraph until it wraps across several lines.

## A heading

- First list item
- Second list item

> A quote stays aligned with its companion.

```
let first = "one"
let second = "two"
```

Scroll to keep editing below the fold.
"""

#Preview {
    NavigationStack {
        CompanionColumnDemo()
    }
}
