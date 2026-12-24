# Changelog

## Unreleased

- `EditorBehavior.sourceFormatting: .preserved`: every block is written back as it was read until it is edited. The default stays `.canonical`.
- `MarkdownFeatureSet.writing`, `.bulletLists` and `.emphasis`, and `MarkdownDocument.plainText(features:)`.
- `updateMarkdown(_:isUndoable:)`: a change from outside can be one step of the undo history.
- `updateMarkdown(_:)`, `setMarks(_:)` and `textRanges(ofMarkdown:)` for changing and marking the text from outside.
- `setGaps(_:)`: room below a paragraph with a view over it, which is never part of the text.
- Builds for the Mac: reading Markdown (`MarkdownDocument`, `MarkdownFeatureSet`, `MarkdownBlockDocument`). The editor itself is iPhone and iPad only.
- Themes: fixed line heights, tracking, and bullets drawn as dots.
- Delegate: selection, focus and edit menu, each with a default.
- Fixed: the caret, the selection handles and the highlight are as high as the letters, whatever the line height and the space between paragraphs.
- Fixed: a content view with no command bar recursed forever when asked for its accessory view.
- Repository hygiene pass for public release readiness.
- Removed debug-print artifacts from production entry points and sample/demo code.
- Updated build, dependency, and API documentation references.
- Added governance files: LICENSE, CONTRIBUTING, CODE_OF_CONDUCT, SECURITY, CHANGELOG.
- Added docs index at `docs/README.md`.

## 0.0.0 (initial setup)

- Initial public package content for `MarkdownEditor`.
