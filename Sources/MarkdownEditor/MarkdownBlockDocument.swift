import Foundation

public struct MarkdownBlockID: RawRepresentable, Hashable, Codable, Sendable {
    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }
}

public struct MarkdownBlock: Equatable, Codable, Sendable {
    public let id: MarkdownBlockID
    public let blockType: MarkdownBlockType
    public let markdown: String

    public init(id: MarkdownBlockID, blockType: MarkdownBlockType, markdown: String) {
        self.id = id
        self.blockType = blockType
        self.markdown = markdown
    }
}

public struct MarkdownBlockDocument: Equatable, Codable, Sendable {
    public let blocks: [MarkdownBlock]
    public let metadata: DocumentMetadata

    public init(blocks: [MarkdownBlock], metadata: DocumentMetadata = .default) {
        self.blocks = blocks
        self.metadata = metadata
    }
}

public struct MarkdownBlockDescriptor: Equatable, Sendable {
    public let id: MarkdownBlockID
    public let blockType: MarkdownBlockType

    public init(id: MarkdownBlockID, blockType: MarkdownBlockType) {
        self.id = id
        self.blockType = blockType
    }
}

public struct MarkdownBlockStructureChange: Equatable, Sendable {
    public let generation: UInt64
    public let previous: [MarkdownBlockDescriptor]
    public let current: [MarkdownBlockDescriptor]

    public init(
        generation: UInt64,
        previous: [MarkdownBlockDescriptor],
        current: [MarkdownBlockDescriptor]
    ) {
        self.generation = generation
        self.previous = previous
        self.current = current
    }

    public var insertedIDs: Set<MarkdownBlockID> {
        Set(current.map(\.id)).subtracting(previous.map(\.id))
    }

    public var removedIDs: Set<MarkdownBlockID> {
        Set(previous.map(\.id)).subtracting(current.map(\.id))
    }

    public var orderChanged: Bool {
        let previousIDs = previous.map(\.id)
        let currentIDs = current.map(\.id)
        let retainedIDs = Set(previousIDs).intersection(currentIDs)
        return previousIDs.filter(retainedIDs.contains) != currentIDs.filter(retainedIDs.contains)
    }
}

@MainActor
public final class MarkdownEditorObservation {
    private var cancellation: (() -> Void)?

    internal init(cancellation: @escaping () -> Void) {
        self.cancellation = cancellation
    }

    public func cancel() {
        cancellation?()
        cancellation = nil
    }

    deinit {
        cancellation?()
    }
}
