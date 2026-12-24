#if canImport(UIKit)
import UIKit
import Lexical

// MARK: - Type-Safe Configuration

public struct MarkdownEditorConfiguration {
    public let theme: MarkdownTheme
    public let features: MarkdownFeatureSet
    public let behavior: EditorBehavior
    public let logging: LoggingConfiguration
    public let commandBar: CommandBarContent

    public init(
        theme: MarkdownTheme = .default,
        features: MarkdownFeatureSet = .standard,
        behavior: EditorBehavior = .default,
        logging: LoggingConfiguration = .default,
        commandBar: CommandBarContent = .default
    ) {
        self.theme = theme
        self.features = features
        self.behavior = behavior
        self.logging = logging
        self.commandBar = commandBar
    }
}

// MARK: - Fluent Configuration API

public extension MarkdownEditorConfiguration {
    /// Configure the editor theme
    func theme(_ theme: MarkdownTheme) -> MarkdownEditorConfiguration {
        return MarkdownEditorConfiguration(
            theme: theme,
            features: self.features,
            behavior: self.behavior,
            logging: self.logging,
            commandBar: self.commandBar
        )
    }

    /// Configure the enabled features
    func features(_ features: MarkdownFeatureSet) -> MarkdownEditorConfiguration {
        return MarkdownEditorConfiguration(
            theme: self.theme,
            features: features,
            behavior: self.behavior,
            logging: self.logging,
            commandBar: self.commandBar
        )
    }

    /// Configure the editor behavior
    func behavior(_ behavior: EditorBehavior) -> MarkdownEditorConfiguration {
        return MarkdownEditorConfiguration(
            theme: self.theme,
            features: self.features,
            behavior: behavior,
            logging: self.logging,
            commandBar: self.commandBar
        )
    }

    /// Configure the logging behavior
    func logging(_ logging: LoggingConfiguration) -> MarkdownEditorConfiguration {
        return MarkdownEditorConfiguration(
            theme: self.theme,
            features: self.features,
            behavior: self.behavior,
            logging: logging,
            commandBar: self.commandBar
        )
    }

    /// Configure the command bar content
    func commandBar(_ content: CommandBarContent) -> MarkdownEditorConfiguration {
        return MarkdownEditorConfiguration(
            theme: self.theme,
            features: self.features,
            behavior: self.behavior,
            logging: self.logging,
            commandBar: content
        )
    }

    /// Configure the command bar content using a builder
    func commandBar(@CommandBarContentBuilder content: () -> [CommandBarGroup]) -> MarkdownEditorConfiguration {
        return commandBar(CommandBarContent(content()))
    }
}

#endif

public struct MarkdownFeatureSet: OptionSet {
    public let rawValue: Int
    
    public static let headers = MarkdownFeatureSet(rawValue: 1 << 0)
    public static let lists = MarkdownFeatureSet(rawValue: 1 << 1)
    public static let codeBlocks = MarkdownFeatureSet(rawValue: 1 << 2)
    public static let quotes = MarkdownFeatureSet(rawValue: 1 << 3)
    public static let links = MarkdownFeatureSet(rawValue: 1 << 4)
    public static let inlineFormatting = MarkdownFeatureSet(rawValue: 1 << 5)
    /// Bullet lists without numbered ones. Part of `lists`.
    public static let bulletLists = MarkdownFeatureSet(rawValue: 1 << 6)
    /// Bold and italics alone. Part of `inlineFormatting`.
    public static let emphasis = MarkdownFeatureSet(rawValue: 1 << 7)
    
    public static let standard: MarkdownFeatureSet = [
        .headers, .lists, .codeBlocks, .quotes, .links, .inlineFormatting
    ]

    /// Headings, bullet lists, bold and italics: what a page of plain writing needs. With `SourceFormatting.preserved`,
    /// everything else stays the text it is.
    public static let writing: MarkdownFeatureSet = [.headers, .bulletLists, .emphasis]
    
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }
}

#if canImport(UIKit)
// MARK: - Result Types

public enum MarkdownEditorResult<T> {
    case success(T)
    case failure(MarkdownEditorError)
    
    public var value: T? {
        if case .success(let value) = self {
            return value
        }
        return nil
    }
}

public extension MarkdownEditorConfiguration {
    /// Default configuration with balanced settings for most use cases
    static let `default` = MarkdownEditorConfiguration(
        theme: .default,
        features: .standard,
        behavior: .default,
        logging: .default,
        commandBar: .default
    )
}

public enum MarkdownEditorError: LocalizedError {
    case invalidMarkdown(String)
    case serializationFailed
    case editorStateCorrupted
    case unsupportedFeature(String)
    case emptyBlockDocument
    case emptyBlockID(index: Int)
    case duplicateBlockID(MarkdownBlockID)
    case invalidBlockMarkdown(index: Int, reason: String)
    case blockTypeMismatch(index: Int, expected: MarkdownBlockType, actual: MarkdownBlockType)
    case missingBlockID(index: Int)
    case unsupportedRootBlock(index: Int)
    
    public var errorDescription: String? {
        switch self {
        case .invalidMarkdown(let details):
            return "Invalid markdown format: \(details)"
        case .serializationFailed:
            return "Failed to serialize editor state"
        case .editorStateCorrupted:
            return "Editor state is corrupted"
        case .unsupportedFeature(let feature):
            return "Unsupported feature: \(feature)"
        case .emptyBlockDocument:
            return "A block document must contain at least one block"
        case .emptyBlockID(let index):
            return "Block \(index) has an empty ID"
        case .duplicateBlockID(let id):
            return "Duplicate block ID: \(id.rawValue)"
        case .invalidBlockMarkdown(let index, let reason):
            return "Block \(index) is invalid: \(reason)"
        case .blockTypeMismatch(let index, let expected, let actual):
            return "Block \(index) declares \(expected) but parses as \(actual)"
        case .missingBlockID(let index):
            return "Block \(index) has no durable ID"
        case .unsupportedRootBlock(let index):
            return "Root block \(index) cannot be exported as Markdown"
        }
    }
}

// MARK: - Editor Behavior

public struct EditorBehavior {
    public let autoSave: Bool
    public let autoCorrection: Bool
    public let smartQuotes: Bool
    public let returnKeyBehavior: ReturnKeyBehavior
    public let startWithTitle: Bool
    public let sourceFormatting: SourceFormatting

    /// How Markdown is written back.
    public enum SourceFormatting {
        /// The whole document in one style, whatever it was read from.
        case canonical
        /// Every block as it was read, down to its blank lines, until it is edited. Lines are blocks of their own, text is never
        /// escaped, and only the syntax of the enabled features means something. Bold and italics can go over several blocks.
        case preserved
    }

    public enum ReturnKeyBehavior {
        case insertLineBreak
        case insertParagraph
        case smart // Context-aware behavior
    }
    
    public init(
        autoSave: Bool,
        autoCorrection: Bool,
        smartQuotes: Bool,
        returnKeyBehavior: ReturnKeyBehavior,
        startWithTitle: Bool = true,
        sourceFormatting: SourceFormatting = .canonical
    ) {
        self.autoSave = autoSave
        self.autoCorrection = autoCorrection
        self.smartQuotes = smartQuotes
        self.returnKeyBehavior = returnKeyBehavior
        self.startWithTitle = startWithTitle
        self.sourceFormatting = sourceFormatting
    }
    
    public static let `default` = EditorBehavior(
        autoSave: true,
        autoCorrection: true,
        smartQuotes: true,
        returnKeyBehavior: .smart,
        startWithTitle: true
    )
}

#endif

// MARK: - Formatting Types

public enum MarkdownBlockType: Equatable, Hashable, Sendable {
    case paragraph
    case heading(level: HeadingLevel)
    case codeBlock
    case quote
    case unorderedList
    case orderedList
    
    public enum HeadingLevel: Int, CaseIterable, Sendable {
        case h1 = 1, h2, h3, h4, h5, h6
        
#if canImport(UIKit)
        var lexicalType: HeadingTagType {
            switch self {
            case .h1: return .h1
            case .h2: return .h2
            case .h3: return .h3
            case .h4: return .h4
            case .h5: return .h5
            case .h6: return .h5  // Map h6 to h5 since HeadingTagType only goes to h5
            }
        }
#endif

        public var displayTitle: String {
            switch self {
            case .h1: return "Title"
            case .h2: return "Subtitle"
            case .h3: return "Heading 3"
            case .h4: return "Heading 4"
            case .h5: return "Heading 5"
            case .h6: return "Heading 6"
            }
        }
    }
}

extension MarkdownBlockType.HeadingLevel: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawValue = try container.decode(String.self)
        guard let value = Self.allCases.first(where: { "h\($0.rawValue)" == rawValue }) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Expected a heading level from h1 through h6"
            )
        }
        self = value
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode("h\(rawValue)")
    }
}

extension MarkdownBlockType: Codable {
    private enum CodingKeys: String, CodingKey {
        case type
        case level
    }

    private enum Tag: String, Codable {
        case paragraph
        case heading
        case codeBlock
        case quote
        case unorderedList
        case orderedList
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(Tag.self, forKey: .type) {
        case .paragraph:
            self = .paragraph
        case .heading:
            self = .heading(level: try container.decode(HeadingLevel.self, forKey: .level))
        case .codeBlock:
            self = .codeBlock
        case .quote:
            self = .quote
        case .unorderedList:
            self = .unorderedList
        case .orderedList:
            self = .orderedList
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .paragraph:
            try container.encode(Tag.paragraph, forKey: .type)
        case .heading(let level):
            try container.encode(Tag.heading, forKey: .type)
            try container.encode(level, forKey: .level)
        case .codeBlock:
            try container.encode(Tag.codeBlock, forKey: .type)
        case .quote:
            try container.encode(Tag.quote, forKey: .type)
        case .unorderedList:
            try container.encode(Tag.unorderedList, forKey: .type)
        case .orderedList:
            try container.encode(Tag.orderedList, forKey: .type)
        }
    }
}

public struct InlineFormatting: OptionSet {
    public let rawValue: Int
    
    public static let bold = InlineFormatting(rawValue: 1 << 0)
    public static let italic = InlineFormatting(rawValue: 1 << 1)
    public static let strikethrough = InlineFormatting(rawValue: 1 << 2)
    public static let code = InlineFormatting(rawValue: 1 << 3)
    
    public init(rawValue: Int) {
        self.rawValue = rawValue
    }
}

extension InlineFormatting: CustomStringConvertible {
    public var description: String {
        var parts: [String] = []
        if contains(.bold) { parts.append("bold") }
        if contains(.italic) { parts.append("italic") }
        if contains(.strikethrough) { parts.append("strikethrough") }
        if contains(.code) { parts.append("code") }
        return parts.isEmpty ? "none" : parts.joined(separator: ", ")
    }
}

extension InlineFormatting {
    /// Get the markdown syntax for this formatting
    public var markdownSyntax: (prefix: String, suffix: String) {
        // For simplicity, use the first format found
        if contains(.bold) { return ("**", "**") }
        if contains(.italic) { return ("*", "*") }
        if contains(.strikethrough) { return ("~~", "~~") }
        if contains(.code) { return ("`", "`") }
        return ("", "")
    }
}

#if canImport(UIKit)
// MARK: - Logging Configuration

public struct LoggingConfiguration {
    public let isEnabled: Bool
    public let level: LogLevel
    public let includeTimestamps: Bool
    public let includeDetailedState: Bool
    
    public enum LogLevel: Int, Comparable {
        case none = 0
        case error = 1
        case warning = 2
        case info = 3
        case debug = 4
        case verbose = 5
        
        public static func < (lhs: LogLevel, rhs: LogLevel) -> Bool {
            return lhs.rawValue < rhs.rawValue
        }
    }
    
    public init(
        isEnabled: Bool = false,
        level: LogLevel = .error,
        includeTimestamps: Bool = false,
        includeDetailedState: Bool = false
    ) {
        self.isEnabled = isEnabled
        self.level = level
        self.includeTimestamps = includeTimestamps
        self.includeDetailedState = includeDetailedState
    }
    
    public static let `default` = LoggingConfiguration()
    
    public static let verbose = LoggingConfiguration(
        isEnabled: true,
        level: .verbose,
        includeTimestamps: true,
        includeDetailedState: true
    )
    
    public static let debug = LoggingConfiguration(
        isEnabled: true,
        level: .debug,
        includeTimestamps: false,
        includeDetailedState: false
    )
    
    public static let production = LoggingConfiguration(
        isEnabled: true,
        level: .error,
        includeTimestamps: true,
        includeDetailedState: false
    )
}
#endif
