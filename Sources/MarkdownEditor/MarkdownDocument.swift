import Foundation

// MARK: - Document Model

public struct MarkdownDocument {
    public let content: String
    public let metadata: DocumentMetadata

    public init(content: String, metadata: DocumentMetadata = .default) {
        self.content = content
        self.metadata = metadata
    }
}

extension MarkdownDocument {
    /// The words without what makes them headings, lists, bold and so on, for a place that shows no Markdown. A mark that isn't one
    /// stays, as in `2 * 3 * 4`. The line breaks between blocks are those of the Markdown.
    /// - Parameter features: What counts as Markdown. It reads the text as an editor with these does, when that has
    ///   `SourceFormatting.preserved`.
    public func plainText(features: MarkdownFeatureSet = .standard) -> String {
        MarkdownSource(content, syntax: MarkdownSyntax(features)).plainText
    }
}

/// Metadata associated with a markdown document
public struct DocumentMetadata: Equatable, Codable, Sendable {
    public let createdAt: Date
    public let modifiedAt: Date
    public let version: String

    public init(createdAt: Date = Date(), modifiedAt: Date = Date(), version: String = "1.0") {
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.version = version
    }

    public static let `default` = DocumentMetadata()
}
