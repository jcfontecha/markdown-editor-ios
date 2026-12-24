# MarkdownEditor for iOS and macOS

A WYSIWYG markdown editor for UIKit and AppKit, built on [Lexical-iOS](https://github.com/jcfontecha/lexical-ios) with a Swift API designed for app integration.

![iOS](https://img.shields.io/badge/iOS-17.0%2B-blue.svg)
![macOS](https://img.shields.io/badge/macOS-14.0%2B-blue.svg)
![Swift](https://img.shields.io/badge/Swift-5.9%2B-orange.svg)
![Swift Package Manager](https://img.shields.io/badge/Swift%20Package%20Manager-compatible-brightgreen.svg)

## Overview

`MarkdownEditor` ships two supported entry points:

- `MarkdownEditorView` (a `UIView` on iOS, an `NSView` on macOS)
- `MarkdownEditor` (SwiftUI)

Lexical is the single source of truth; a thin internal bridge owns formatting, block-type, smart-backspace, and export operations on top of it.

## Key Features

- ⚡ Real-time WYSIWYG markdown editing
- 🧱 Optional SwiftUI wrapper with the UIKit or AppKit view under the hood
- 🎨 Theme system with spacing and typography customization
- 📚 Built-in list and block styling presets
- 📐 Stable top-level block IDs and row geometry for companion interfaces
- 🧠 Structured command and logging infrastructure
- ✂️ Streaming replacement helpers for LLM-style text updates
- 🧪 Swift Testing + XCTest coverage in the demo test target

## Requirements

- iOS 17.0+ or macOS 14.0+
- Xcode 15.0+
- Swift 5.9+

## Installation

### Swift Package Manager

```swift
// Package.swift
let package = Package(
    dependencies: [
        .package(url: "https://github.com/jcfontecha/markdown-editor-ios.git", from: "1.0.0")
    ]
)
```

In Xcode, add package URL:
`https://github.com/jcfontecha/markdown-editor-ios.git`

### Lexical dependency

The default dependency is remote:

- `https://github.com/jcfontecha/lexical-ios.git`

If you are working on Lexical internals, temporarily switch the package dependency in `Package.swift` to a local checkout:

```swift
.package(path: "../lexical-ios")
```

## Quick Start

### SwiftUI

```swift
import SwiftUI
import MarkdownEditor

struct ContentView: View {
    @State private var markdownText = "# Hello world\n\nStart writing…"

    var body: some View {
        MarkdownEditor(
            text: $markdownText,
            configuration: .default
                .theme(.default)
                .features(.standard),
            placeholderText: "Write something…"
        )
        .padding()
    }
}
```

### UIKit

```swift
import UIKit
import MarkdownEditor

final class EditorViewController: UIViewController {
    private let editor = MarkdownEditorView()

    override func viewDidLoad() {
        super.viewDidLoad()

        view.addSubview(editor)
        editor.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            editor.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            editor.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            editor.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            editor.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
        ])

        let document = MarkdownDocument(content: "# Title\n\nSwiftUI and UIKit integration sample.")
        _ = editor.loadMarkdown(document)
    }
}
```

For a content-only UIKit surface (no internal scroll container), use:

- `MarkdownEditorContentView` in place of `MarkdownEditorView`.
- `isScrollEnabled: false` on the SwiftUI wrapper.

### AppKit

The Mac has the same views, with the same configuration, delegate and Markdown calls, around a real `NSTextView`: the keys, menus, input methods, spelling and dragging of the system work on the text as it shows.

```swift
import AppKit
import MarkdownEditor

let editor = MarkdownEditorView()
editor.frame = window.contentView!.bounds
editor.autoresizingMask = [.width, .height]
window.contentView?.addSubview(editor)
window.makeFirstResponder(editor.textView)
_ = editor.loadMarkdown(MarkdownDocument(content: "# Title\n\nWords"))
```

- `scrollView` is what the text scrolls in. Its `contentInsets` keep room for what lies over the text. `MarkdownEditorContentView` has it too while `isScrollEnabled` is on. Off, the view is as high as its text.
- `textView` is an `NSTextView`. `textContainerInsets` is the room around the text, for each side on its own, and `caretRect(at:)` says where the caret is.
- Undo is in the Edit menu through `undo:` and `redo:`, which the text view answers.
- `autoCorrection` and `smartQuotes` do no more than the system settings allow.
- The command bar, the input accessory and the cursor delegate are for touch, and only on iOS.

## Core Components

- `MarkdownEditorView`: Full-screen text editor component
- `MarkdownEditorContentView`: Embeddable content view when you manage scrolling yourself
- `MarkdownEditorLayout`: Lexical-free block identity, geometry, observation, and minimum-height façade
- `MarkdownCommandBar`: Optional glass keyboard command bar for format actions
- `ZeroWidthSpaceFixPlugin`: Internal list-editing resilience
- `StreamingTextSmoother`: Streaming cadence helper for incremental text replacement
- `MarkdownEditor`: SwiftUI wrapper around `MarkdownEditorView`

## Configuration

### Theme presets

```swift
let defaultEditor = MarkdownEditorView(configuration: .init(theme: .default))
let compactEditor = MarkdownEditorView(configuration: .init(theme: .compact))
let spaciousEditor = MarkdownEditorView(configuration: .init(theme: .spacious))
let traditionalEditor = MarkdownEditorView(configuration: .init(theme: .traditional))
```

### Feature sets

```swift
let features: MarkdownFeatureSet = [.headers, .lists, .codeBlocks, .quotes, .links, .inlineFormatting]
let editor = MarkdownEditorView(configuration: .init(features: features))
```

`.writing` is headings, bullet lists, bold and italics alone.

### Behavior

```swift
let behavior = EditorBehavior(
    autoSave: true,
    autoCorrection: true,
    smartQuotes: true,
    returnKeyBehavior: .smart,
    startWithTitle: true
)

let editor = MarkdownEditorView(configuration: .init(behavior: behavior))
```

### Keeping the source as it was written

By default the editor exports the whole document in one style. With
`sourceFormatting: .preserved` it gives every block back exactly as it was read,
blank lines and marker style included, until that block is edited:

```swift
let configuration = MarkdownEditorConfiguration(
    features: .writing,
    behavior: EditorBehavior(
        autoSave: false,
        autoCorrection: true,
        smartQuotes: true,
        returnKeyBehavior: .smart,
        startWithTitle: false,
        sourceFormatting: .preserved
    )
)
```

In this mode every line is a block of its own, text is never escaped, and only
the syntax of the enabled features means something: with `.writing`, a link, a
quote or a numbered list is the text it is, on the page and in the export. Bold
and italics can go over several blocks. Streaming sessions, `MarkdownBlockDocument`
and a companion layout are for the default mode.

### Logging

```swift
let logging = LoggingConfiguration(
    isEnabled: true,
    level: .debug,
    includeTimestamps: true,
    includeDetailedState: false
)

let editor = MarkdownEditorView(configuration: .init(logging: logging))
```

## API Reference

### Load / Export

```swift
let result = editor.loadMarkdown(MarkdownDocument(content: markdownString))
switch result {
case .success:
    // document loaded
case .failure(let error):
    // handle MarkdownEditorError
    let _ = error
}

let exportResult = editor.exportMarkdown()
switch exportResult {
case .success(let document):
    let markdown = document.content
case .failure(let error):
    // handle MarkdownEditorError
    let _ = error
}
```

### Commands

```swift
// Use InlineFormatting(rawValue:) for combinations
editor.applyFormatting(.init(rawValue: InlineFormatting.bold.rawValue | InlineFormatting.italic.rawValue))
editor.setBlockType(.heading(level: .h1))
editor.setBlockType(.unorderedList)
let current = editor.getCurrentFormatting()
let blockType = editor.getCurrentBlockType()
editor.undo()
editor.redo()
```

### Changing and marking the text from outside

For an editor with `sourceFormatting: .preserved`, on `MarkdownEditorContentView`:

```swift
// Changes only the lines that differ, and leaves the caret on its words. Undo starts afresh from here.
// Returns false, and does nothing, while a character is being composed.
editor.updateMarkdown(newMarkdown)

// The same as one step of the undo history: undo() takes back this change and nothing else.
editor.updateMarkdown(newMarkdown, isUndoable: true)

// Colours parts of the text without touching the document or its history.
editor.setMarks([MarkdownMark(range: NSRange(location: 0, length: 5), background: .systemYellow)])

// Keeps room open below a paragraph with a view of yours over it, for something that is on its way there. It is never
// in the document, its history or what is copied, and it moves with the paragraph as people type.
editor.setGaps([MarkdownGap(after: place, height: 32, view: waiting)])

// Where ranges of the Markdown are in the text view.
let shown = editor.textRanges(ofMarkdown: [range])
```

`MarkdownDocument(content: markdown).plainText(features: .writing)` gives the words
without their marks, for a place that shows no Markdown.

### Structured blocks and companion layout

Use `MarkdownBlockDocument` when an integration needs durable identity for
top-level blocks. Its IDs survive live editing, block conversion, undo/redo,
and structured load/export.

```swift
let layout = MarkdownEditorLayout()

let editor = MarkdownEditor(
    text: $markdown,
    isScrollEnabled: false,
    blockLayout: layout
)

let observation = layout.observe { rows in
    for row in rows {
        // row.id, row.blockType, row.textRange, and row.rect
    }
}

_ = layout.setMinimumHeight(96, for: blockID)
```

`MarkdownEditorView` and `MarkdownEditorContentView` each expose the same
façade through `blockLayout`. Rows are direct root children in document order;
a whole list is one row. Their rectangles form a contiguous, non-overlapping
vertical partition and update after edits, wrapping, inset, width, and layout
changes. `setMinimumHeight(_:for:)` owns the extra bottom padding it derives,
so repeating the same measure → pad → remeasure cycle converges.

Block identity has one intentional persistence boundary: IDs survive live
editing, history, and `MarkdownBlockDocument` structured load/export, but
plain Markdown has nowhere to carry them. Exporting to a Markdown string and
loading that string again mints new IDs.

### Delegate

```swift
class MyController: UIViewController, MarkdownEditorDelegate {
    func markdownEditorDidChange(_ editor: any MarkdownEditorInterface) {}
    func markdownEditor(_ editor: any MarkdownEditorInterface, didLoadDocument document: MarkdownDocument) {}
    func markdownEditor(_ editor: any MarkdownEditorInterface, didAutoSave document: MarkdownDocument) {}
    func markdownEditor(_ editor: any MarkdownEditorInterface, didEncounterError error: MarkdownEditorError) {}
    func markdownEditor(_ editor: any MarkdownEditorInterface, didChangeEditingState isEditing: Bool) {}

    // These have defaults that do nothing.
    func markdownEditorDidChangeSelection(_ editor: any MarkdownEditorInterface) {}
    func markdownEditorDidBeginEditing(_ editor: any MarkdownEditorInterface) {}
    func markdownEditorDidEndEditing(_ editor: any MarkdownEditorInterface) {}
    func markdownEditor(_ editor: any MarkdownEditorInterface, menuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? { nil }
}
```

### Command bar integration

```swift
let commandBar = MarkdownCommandBar()
commandBar.editor = editor
editor.textView.inputAccessoryView = commandBar
```

## Repository layout

```text
MarkdownEditor/
├── Package.swift
├── README.md
├── Sources/
│   └── MarkdownEditor/
│       ├── MarkdownConfiguration.swift
│       ├── MarkdownDocument.swift
│       ├── MarkdownEditor.swift          # The view + protocolized interface
│       ├── MarkdownEditor+AppKit.swift   # What only the Mac's view does
│       ├── Platform.swift                # The names the two platforms share
│       ├── MarkdownTheme.swift
│       ├── StreamingReplacementEditing.swift
│       ├── StreamingTextSmoother.swift
│       ├── MarkdownCommandBar.swift
│       ├── MarkdownCommandLogger.swift
│       ├── MarkdownLogger.swift
│       ├── ZeroWidthSpaceFixPlugin.swift
│       ├── SwiftUIMarkdownEditor.swift  # SwiftUI wrapper
│       └── MarkdownLexicalBridge.swift  # Internal operations bridge
├── Tests/
│   └── MarkdownEditorTests/
└── Demo/
    ├── MarkdownEditor.xcodeproj
    └── MarkdownEditor/
```

## Build and development commands

- `make build markdown-editor`
- `make build demo-app`
- `make build`
- `make build demo-app --verbose`
- `sim run`

## Docs

- `docs/BUILDING.md`
- `Demo/LIST_STYLING_EXAMPLES.md`
- `Tests/MarkdownEditorTests/README.md`

## Security & Governance

- See `SECURITY.md`
- See `CONTRIBUTING.md`
- See `CODE_OF_CONDUCT.md`
- See `CHANGELOG.md`

## License

MIT License. See `LICENSE`.
