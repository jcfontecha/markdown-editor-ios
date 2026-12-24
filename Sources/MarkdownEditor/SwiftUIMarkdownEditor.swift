import Lexical
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

// MARK: - SwiftUI Wrapper

/// A SwiftUI Markdown editor, on iPhone and iPad with a configurable keyboard command bar.
@available(iOS 17.0, *)
public struct MarkdownEditor: View {
    
    // MARK: - Properties
    
    /// Binding to the markdown content
    @Binding private var text: String
    
    /// Configuration for the editor
    public let configuration: MarkdownEditorConfiguration
    
    /// Optional placeholder text
    public let placeholderText: String?
    
    /// Whether scrolling is enabled (default: true)
    public let isScrollEnabled: Bool

    /// Content insets applied to the text container
    public let contentInsets: PlatformEdgeInsets

    /// Optional binding to track editing state
    @Binding private var isEditing: Bool

    /// An optional externally owned block-layout façade.
    public let blockLayout: MarkdownEditorLayout?
    
    // MARK: - Initialization
    
    /// Create a new SwiftUI markdown editor
    /// - Parameters:
    ///   - text: Binding to the markdown string
    ///   - configuration: Editor configuration
    ///   - placeholderText: Optional placeholder text
    ///   - isScrollEnabled: Whether scrolling is enabled (default: true)
    ///   - isEditing: Optional binding to track editing state
    public init(
        text: Binding<String>,
        configuration: MarkdownEditorConfiguration = .default,
        placeholderText: String? = nil,
        isScrollEnabled: Bool = true,
        contentInsets: PlatformEdgeInsets = PlatformEdgeInsets(),
        isEditing: Binding<Bool> = .constant(false),
        blockLayout: MarkdownEditorLayout? = nil
    ) {
        self._text = text
        self.configuration = configuration
        self.placeholderText = placeholderText
        self.isScrollEnabled = isScrollEnabled
        self.contentInsets = contentInsets
        self._isEditing = isEditing
        self.blockLayout = blockLayout
    }
    
    // MARK: - Body
    
    public var body: some View {
        MarkdownEditorRepresentable(
            text: $text,
            configuration: configuration,
            placeholderText: placeholderText,
            isScrollEnabled: isScrollEnabled,
            contentInsets: contentInsets,
            isEditing: $isEditing,
            blockLayout: blockLayout
        )
    }
}

// MARK: - Representable

@available(iOS 17.0, *)
private struct MarkdownEditorRepresentable {
    @Binding var text: String
    let configuration: MarkdownEditorConfiguration
    let placeholderText: String?
    let isScrollEnabled: Bool
    let contentInsets: PlatformEdgeInsets
    @Binding var isEditing: Bool
    let blockLayout: MarkdownEditorLayout?
    
    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }
    
    func makeView(coordinator: Coordinator) -> PlatformView {
        if isScrollEnabled {
            // Use the wrapper with built-in scroll management
            let editor = MarkdownEditorView(
                configuration: configuration,
                blockLayout: blockLayout
            )
            editor.placeholderText = placeholderText
            editor.delegate = coordinator
            editor.identify(as: "markdown-editor")
            editor.textView.identify(as: "markdown-editor-text-view")
            
            // Store reference in coordinator
            coordinator.editor = editor

            // Apply content insets
            if !contentInsets.isZero {
                editor.textView.room = contentInsets
            }

            // Load initial text (including empty text to trigger title mode)
            let document = MarkdownDocument(content: text)
            _ = editor.loadMarkdown(document)

            return editor
        } else {
            // Use content-only view for flexible embedding
            let contentView = MarkdownEditorContentView(
                configuration: configuration,
                blockLayout: blockLayout
            )
            contentView.placeholderText = placeholderText
            contentView.delegate = coordinator
            contentView.identify(as: "markdown-editor")
            contentView.textView.identify(as: "markdown-editor-text-view")
            
            // Store reference in coordinator
            coordinator.contentView = contentView

            // Apply content insets
            if !contentInsets.isZero {
                contentView.textView.room = contentInsets
            }

            // Load initial text (including empty text to trigger title mode)
            let document = MarkdownDocument(content: text)
            _ = contentView.loadMarkdown(document)

            return contentView
        }
    }
    
    func update(_ view: PlatformView, coordinator: Coordinator) {
        // SwiftUI may hand this view new bindings (e.g. another document) while
        // keeping the coordinator; callbacks must write to the current ones.
        coordinator.parent = self

        // Handle both MarkdownEditorView and MarkdownEditorContentView
        if let editorView = view as? MarkdownEditorView {
            // Update placeholder if it changed
            if editorView.placeholderText != placeholderText {
                editorView.placeholderText = placeholderText
            }
            
            // Avoid pushing external text while the editor is actively editing to prevent race conditions
            if coordinator.isUpdatingFromEditor { return }
            if editorView.textView.isFirstResponder || isEditing { return }
            
            // Update text if it changed externally
            let result = editorView.exportMarkdown()
            if case .success(let document) = result {
                if document.content != text {
                    let newDocument = MarkdownDocument(content: text)
                    _ = editorView.loadMarkdown(newDocument)
                }
            }
        } else if let contentView = view as? MarkdownEditorContentView {
            // Update placeholder if it changed
            if contentView.placeholderText != placeholderText {
                contentView.placeholderText = placeholderText
            }
            
            // Avoid pushing external text while the editor is actively editing to prevent race conditions
            if coordinator.isUpdatingFromEditor { return }
            if contentView.textView.isFirstResponder || isEditing { return }
            
            // Update text if it changed externally
            let result = contentView.exportMarkdown()
            if case .success(let document) = result {
                if document.content != text {
                    let newDocument = MarkdownDocument(content: text)
                    _ = contentView.loadMarkdown(newDocument)
                }
            }
        }
    }
    
    class Coordinator: MarkdownEditorDelegate {
        var parent: MarkdownEditorRepresentable
        var editor: MarkdownEditorView?
        var contentView: MarkdownEditorContentView?
        var isUpdatingFromEditor = false
        
        init(_ parent: MarkdownEditorRepresentable) {
            self.parent = parent
        }
        
        func markdownEditorDidChange(_ editor: any MarkdownEditorInterface) {
            // Update the binding when content changes (works for both view types).
            // Write synchronously: the caller already dispatched onto the main
            // queue, so a nested async hop just creates a race where Save
            // can read a stale binding before the latest keystroke lands.
            let result = editor.exportMarkdown()
            if case .success(let document) = result {
                isUpdatingFromEditor = true
                parent.text = document.content
                isUpdatingFromEditor = false
            }
        }
        
        func markdownEditor(_ editor: any MarkdownEditorInterface, didChangeEditingState isEditing: Bool) {
            DispatchQueue.main.async { [weak self] in
                self?.parent.isEditing = isEditing
            }
        }
    }
}

#if canImport(UIKit)
extension MarkdownEditorRepresentable: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { makeView(coordinator: context.coordinator) }
    func updateUIView(_ view: UIView, context: Context) { update(view, coordinator: context.coordinator) }
}
#else
extension MarkdownEditorRepresentable: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { makeView(coordinator: context.coordinator) }
    func updateNSView(_ view: NSView, context: Context) { update(view, coordinator: context.coordinator) }
}
#endif

// MARK: - Simple, Clean API

@available(iOS 17.0, *)
public extension MarkdownEditor {
    /// Create a markdown editor with fluent configuration
    init(
        text: Binding<String>,
        placeholderText: String? = nil,
        isScrollEnabled: Bool = true,
        contentInsets: PlatformEdgeInsets = PlatformEdgeInsets(),
        isEditing: Binding<Bool> = .constant(false),
        blockLayout: MarkdownEditorLayout? = nil,
        @ConfigurationBuilder configuration: () -> MarkdownEditorConfiguration
    ) {
        self.init(
            text: text,
            configuration: configuration(),
            placeholderText: placeholderText,
            isScrollEnabled: isScrollEnabled,
            contentInsets: contentInsets,
            isEditing: isEditing,
            blockLayout: blockLayout
        )
    }
}

// MARK: - Configuration Builder

@resultBuilder
public struct ConfigurationBuilder {
    public static func buildBlock(_ configuration: MarkdownEditorConfiguration) -> MarkdownEditorConfiguration {
        configuration
    }
}


// MARK: - Usage Examples in Documentation

/*
 Example Usage:
 
 ```swift
 struct ContentView: View {
     @State private var markdownText = "# Hello World"
     
     var body: some View {
         VStack {
             MarkdownEditor(
                 text: $markdownText,
                 configuration: .default
                     .theme(.default)
                     .features(.standard),
                 placeholderText: "Start writing..."
             )
             // For flexible embedding in custom scroll views, use isScrollEnabled: false
             // Example: MarkdownEditor(text: $text, isScrollEnabled: false)
             
         HStack {
             Button("Export") {
                     // `markdownText` is always kept in sync with editor changes.
                 }
             }
         }
     }
 }
 
 // Example with flexible embedding:
 struct ContentViewWithHeader: View {
     @State private var markdownText = "# Hello World"
     
     var body: some View {
         ScrollView {
             VStack {
                 Text("Custom Header")
                     .font(.title)
                     .padding()
                 
                 MarkdownEditor(
                     text: $markdownText,
                     isScrollEnabled: false // Key: disable internal scrolling
                 )
                 
                 Text("Custom Footer")
                     .padding()
             }
         }
     }
 }
 ```
 */
