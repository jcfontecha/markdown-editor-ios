#if canImport(UIKit)
import Combine
import Foundation
import Lexical
import UIKit

public struct MarkdownBlockGeometry: Equatable {
    public let id: MarkdownBlockID
    public let blockType: MarkdownBlockType
    public let textRange: NSRange

    /// A contiguous row rectangle in document-content coordinates.
    public let rect: CGRect

    public init(
        id: MarkdownBlockID,
        blockType: MarkdownBlockType,
        textRange: NSRange,
        rect: CGRect
    ) {
        self.id = id
        self.blockType = blockType
        self.textRange = textRange
        self.rect = rect
    }
}

@MainActor
public final class MarkdownEditorLayout: ObservableObject {
    @Published public private(set) var blocks: [MarkdownBlockGeometry] = []

    private weak var lexicalView: LexicalView?
    private weak var identityCoordinator: MarkdownBlockIdentityCoordinator?
    /// Applies a layout-only editor update without recording an undo step.
    private var updateOutsideHistory: ((() throws -> Void) throws -> Void)?
    private var layoutRemoval: Editor.RemovalHandler?
    private var structureObservation: MarkdownEditorObservation?
    private var observers: [UUID: ([MarkdownBlockGeometry]) -> Void] = [:]

    public init() {}

    deinit {
        layoutRemoval?()
    }

    @discardableResult
    public func observe(
        _ observer: @escaping ([MarkdownBlockGeometry]) -> Void
    ) -> MarkdownEditorObservation {
        let id = UUID()
        observers[id] = observer
        observer(blocks)
        return MarkdownEditorObservation { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }

    /// Sets a minimum row height by deriving only the bottom padding needed to
    /// reach it. Passing `nil` clears the layout-owned padding.
    @discardableResult
    public func setMinimumHeight(
        _ minimumHeight: CGFloat?,
        for blockID: MarkdownBlockID
    ) -> MarkdownEditorResult<Void> {
        guard let lexicalView, let identityCoordinator, let updateOutsideHistory else {
            return .failure(.unsupportedFeature("Block layout is not attached to an editor"))
        }
        guard minimumHeight.map({ $0.isFinite && $0 >= 0 }) ?? true else {
            return .failure(.unsupportedFeature("Minimum block height must be finite and nonnegative"))
        }
        guard let entry = identityCoordinator.layoutEntries.first(where: {
            $0.descriptor.id == blockID
        }) else {
            return .failure(.unsupportedFeature("No block exists with ID \(blockID.rawValue)"))
        }
        guard blocks.contains(where: { $0.id == blockID }) else {
            return .failure(.unsupportedFeature("Block \(blockID.rawValue) has not been laid out"))
        }

        var previousPadding: CGFloat = 0
        try? lexicalView.editor.read {
            let node: Node? = getNodeByKey(key: entry.nodeKey)
            previousPadding = node?.getAdditionalBlockLevelAttributes()?.paddingBottom ?? 0
        }

        if let nodeRange = lexicalView.editor.characterRange(
            forNodeKey: entry.nodeKey
        ) {
            let invalidationRange =
                nodeRange.length > 0
                ? nodeRange
                : NSRange(
                    location: max(0, nodeRange.location - 1),
                    length: nodeRange.location > 0 ? 1 : 0
                )
            lexicalView.layoutManager.invalidateLayout(
                forCharacterRange: invalidationRange,
                actualCharacterRange: nil
            )
        }
        lexicalView.superview?.setNeedsLayout()
        lexicalView.superview?.layoutIfNeeded()
        lexicalView.setNeedsLayout()
        lexicalView.layoutIfNeeded()
        lexicalView.textView.setNeedsLayout()
        lexicalView.textView.layoutIfNeeded()
        guard let currentGeometry = lexicalView.geometry(
            forNodeKey: entry.nodeKey
        ) else {
            return .failure(.unsupportedFeature("Block \(blockID.rawValue) has not been laid out"))
        }
        let baseHeight = max(0, currentGeometry.rect.height - previousPadding)
        let newPadding = minimumHeight.map { max(0, $0 - baseHeight) } ?? 0
        let tolerance = 1 / max(lexicalView.traitCollection.displayScale, 1)
        guard abs(newPadding - previousPadding) >= tolerance else {
            return .success(())
        }

        do {
            try updateOutsideHistory {
                guard let node: Node = getNodeByKey(key: entry.nodeKey) else {
                    throw MarkdownEditorError.unsupportedFeature(
                        "No block exists with ID \(blockID.rawValue)"
                    )
                }
                try node.setAdditionalBlockLevelAttributes(
                    newPadding == 0
                        ? nil
                        : BlockLevelAttributes(paddingBottom: newPadding)
                )
            }
            return .success(())
        } catch let error as MarkdownEditorError {
            return .failure(error)
        } catch {
            return .failure(.editorStateCorrupted)
        }
    }

    internal func attach(
        lexicalView: LexicalView,
        identityCoordinator: MarkdownBlockIdentityCoordinator,
        updateOutsideHistory: @escaping (() throws -> Void) throws -> Void
    ) {
        if let current = self.lexicalView {
            if current === lexicalView { return }
            layoutRemoval?()
            structureObservation?.cancel()
            layoutRemoval = nil
            structureObservation = nil
            publish([])
        }

        self.lexicalView = lexicalView
        self.identityCoordinator = identityCoordinator
        self.updateOutsideHistory = updateOutsideHistory
        identityCoordinator.activateStructureTracking()
        structureObservation = identityCoordinator.observe { [weak self] _ in
            self?.refresh()
        }
        layoutRemoval = lexicalView.registerLayoutListener { [weak self] _ in
            self?.refresh()
        }
        refresh()
    }

    internal func refreshForTesting() {
        refresh()
    }

    private func refresh() {
        guard let lexicalView, let identityCoordinator else { return }
        let entries = identityCoordinator.layoutEntries
        let geometries = lexicalView.geometries(
            forNodeKeys: entries.map(\.nodeKey)
        )
        let measured = entries.compactMap { entry -> (
            MarkdownBlockIdentityCoordinator.LayoutEntry,
            NodeGeometry
        )? in
            guard let geometry = geometries[entry.nodeKey] else { return nil }
            return (entry, geometry)
        }

        let next = Self.partitionRows(measured)
        publish(next)
    }

    private func publish(_ next: [MarkdownBlockGeometry]) {
        guard next != blocks else { return }
        blocks = next
        for observer in Array(observers.values) {
            observer(next)
        }
    }

    private static func partitionRows(
        _ measured: [(
            MarkdownBlockIdentityCoordinator.LayoutEntry,
            NodeGeometry
        )]
    ) -> [MarkdownBlockGeometry] {
        guard measured.isEmpty == false else { return [] }

        let boundaries = zip(measured, measured.dropFirst()).map { current, next in
            (current.1.rect.maxY + next.1.rect.minY) / 2
        }

        return measured.enumerated().map { index, value in
            let (entry, geometry) = value
            let minY = index == 0 ? geometry.rect.minY : boundaries[index - 1]
            let maxY = index == measured.count - 1 ? geometry.rect.maxY : boundaries[index]
            return MarkdownBlockGeometry(
                id: entry.descriptor.id,
                blockType: entry.descriptor.blockType,
                textRange: geometry.characterRange,
                rect: CGRect(
                    x: geometry.rect.minX,
                    y: minY,
                    width: geometry.rect.width,
                    height: max(0, maxY - minY)
                )
            )
        }
    }
}
#endif
