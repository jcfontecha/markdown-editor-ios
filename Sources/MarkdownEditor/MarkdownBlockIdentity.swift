#if canImport(UIKit)
import Foundation
import Lexical
import LexicalListPlugin

private let markdownBlockIDState = NodeStateKey<String?>(
    "dev.markdowneditor.block-id",
    defaultValue: nil
)

struct MarkdownRootIdentitySnapshot {
    struct Entry {
        let key: NodeKey
        let id: MarkdownBlockID?
    }

    let entries: [Entry]
}

enum MarkdownBlockIdentityReconciliation {
    case inheritReplacements
    case freshInsertions
}

func markdownBlockType(for node: Node) -> MarkdownBlockType? {
    if let heading = node as? HeadingNode {
        switch heading.getTag() {
        case .h1: return .heading(level: .h1)
        case .h2: return .heading(level: .h2)
        case .h3: return .heading(level: .h3)
        case .h4: return .heading(level: .h4)
        case .h5: return .heading(level: .h5)
        }
    }
    if node is ParagraphNode { return .paragraph }
    if node is CodeNode { return .codeBlock }
    if node is QuoteNode { return .quote }
    if let list = node as? ListNode {
        return list.getListType() == .number ? .orderedList : .unorderedList
    }
    return nil
}

enum MarkdownBlockIdentity {
    static func id(for node: Node) -> MarkdownBlockID? {
        guard let rawValue = node.getState(markdownBlockIDState),
              !rawValue.isEmpty else {
            return nil
        }
        return MarkdownBlockID(rawValue: rawValue)
    }

    @discardableResult
    static func setID(_ id: MarkdownBlockID, on node: Node) throws -> Node {
        try node.setState(markdownBlockIDState, id.rawValue)
    }

    @discardableResult
    static func assignFreshID(to node: Node) throws -> MarkdownBlockID {
        let id = MarkdownBlockID(rawValue: UUID().uuidString.lowercased())
        _ = try setID(id, on: node)
        return id
    }

    static func transferID(from source: Node, to destination: Node) throws {
        if let id = id(for: source) {
            _ = try setID(id, on: destination)
        }
    }

    static func captureRoot() -> MarkdownRootIdentitySnapshot {
        let entries = getRoot()?.getChildren().map {
            MarkdownRootIdentitySnapshot.Entry(key: $0.key, id: id(for: $0))
        } ?? []
        return MarkdownRootIdentitySnapshot(entries: entries)
    }

    static func reconcileRoot(
        from before: MarkdownRootIdentitySnapshot,
        mode: MarkdownBlockIdentityReconciliation
    ) throws {
        guard let root = getRoot() else { return }
        let current = root.getChildren()
        let previousByKey = Dictionary(uniqueKeysWithValues: before.entries.map { ($0.key, $0.id) })

        if mode == .freshInsertions {
            for node in current where previousByKey[node.key] == nil {
                _ = try node.setState(markdownBlockIDState, nil)
            }
        } else {
            inheritIDsAcrossChangedSegments(before: before.entries, current: current)
        }

        var nodesByID: [MarkdownBlockID: [Node]] = [:]
        for node in current {
            if let id = id(for: node) {
                nodesByID[id, default: []].append(node)
            }
        }

        for (id, nodes) in nodesByID where nodes.count > 1 {
            let preserved = nodes.first { node in
                previousByKey[node.key] == id
            }
            var keptOne = false
            for node in nodes {
                if !keptOne, node.key == preserved?.key {
                    keptOne = true
                    continue
                }
                if preserved == nil, !keptOne {
                    keptOne = true
                    continue
                }
                _ = try assignFreshID(to: node)
            }
        }

        for node in current where id(for: node) == nil {
            _ = try assignFreshID(to: node)
        }
    }

    private static func inheritIDsAcrossChangedSegments(
        before: [MarkdownRootIdentitySnapshot.Entry],
        current: [Node]
    ) {
        let oldIndexByKey = Dictionary(uniqueKeysWithValues: before.enumerated().map { ($0.element.key, $0.offset) })
        let common = current.enumerated().compactMap { newIndex, node -> (old: Int, new: Int)? in
            guard let oldIndex = oldIndexByKey[node.key] else { return nil }
            return (oldIndex, newIndex)
        }

        guard zip(common, common.dropFirst()).allSatisfy({ pair in
            pair.0.old < pair.1.old
        }) else {
            return
        }

        let anchors = [(-1, -1)] + common.map { ($0.old, $0.new) } + [(before.count, current.count)]
        for (left, right) in zip(anchors, anchors.dropFirst()) {
            let oldSegment = Array(before[(left.0 + 1)..<right.0])
            let newSegment = Array(current[(left.1 + 1)..<right.1])
            guard !oldSegment.isEmpty, !newSegment.isEmpty else { continue }

            if oldSegment.count == newSegment.count {
                for (old, new) in zip(oldSegment, newSegment) where id(for: new) == nil {
                    guard let oldID = old.id else { continue }
                    _ = try? setID(oldID, on: new)
                }
            } else if let inheritedID = oldSegment.first?.id,
                      let lineageNode = newSegment.first,
                      id(for: lineageNode) == nil {
                _ = try? setID(inheritedID, on: lineageNode)
            }
        }
    }
}

@MainActor
final class MarkdownBlockIdentityCoordinator {
    struct LayoutEntry {
        let descriptor: MarkdownBlockDescriptor
        let nodeKey: NodeKey
    }

    private struct StructureEntry: Equatable {
        let nodeKey: NodeKey
        let blockType: MarkdownBlockType?
    }

    private weak var editor: Editor?
    private var removals: [Editor.RemovalHandler] = []
    private var observers: [UUID: (MarkdownBlockStructureChange) -> Void] = [:]
    private var descriptors: [MarkdownBlockDescriptor] = []
    private(set) var layoutEntries: [LayoutEntry] = []
    private var structure: [StructureEntry] = []
    private var generation: UInt64 = 0
    private var isStructureTrackingActive = false
    private(set) var descriptorTraversalCount = 0
    private(set) var publishCount = 0

    init(editor: Editor) {
        self.editor = editor

        for nodeType in [
            NodeType.root,
            .paragraph,
            .heading,
            .quote,
            .code,
            .list,
            .linebreak,
            .text,
            .element,
            .codeHighlight
        ] {
            removals.append(editor.addNodeTransform(nodeType: nodeType) { node in
                if let root = node as? RootNode {
                    for child in root.getChildren() where MarkdownBlockIdentity.id(for: child) == nil {
                        _ = try MarkdownBlockIdentity.assignFreshID(to: child)
                    }
                    return
                }
                guard node.getParent() is RootNode,
                      MarkdownBlockIdentity.id(for: node) == nil else { return }
                _ = try MarkdownBlockIdentity.assignFreshID(to: node)
            })
        }

        try? editor.update {
            try MarkdownBlockIdentity.reconcileRoot(
                from: MarkdownRootIdentitySnapshot(entries: []),
                mode: .freshInsertions
            )
        }
        removals.append(editor.registerUpdateListener { [weak self] _, _, _ in
            MainActor.assumeIsolated {
                self?.publishIfChanged()
            }
        })
    }

    deinit {
        removals.forEach { $0() }
    }

    func observe(
        _ observer: @escaping (MarkdownBlockStructureChange) -> Void
    ) -> MarkdownEditorObservation {
        activateStructureTracking()
        let id = UUID()
        observers[id] = observer
        return MarkdownEditorObservation { [weak self] in
            self?.observers.removeValue(forKey: id)
        }
    }

    func activateStructureTracking() {
        guard !isStructureTrackingActive else { return }
        isStructureTrackingActive = true
        descriptors = readDescriptors()
    }

    private func publishIfChanged() {
        guard isStructureTrackingActive else { return }
        guard readStructure() != structure else { return }
        let current = readDescriptors()
        guard current != descriptors else { return }
        publishCount += 1
        generation &+= 1
        let change = MarkdownBlockStructureChange(
            generation: generation,
            previous: descriptors,
            current: current
        )
        descriptors = current
        for observer in observers.values {
            observer(change)
        }
    }

    private func readDescriptors() -> [MarkdownBlockDescriptor] {
        descriptorTraversalCount += 1
        guard let editor else { return [] }
        var entries: [LayoutEntry] = []
        var currentStructure: [StructureEntry] = []
        try? editor.read {
            let children = getRoot()?.getChildren() ?? []
            currentStructure = children.map {
                StructureEntry(
                    nodeKey: $0.key,
                    blockType: markdownBlockType(for: $0)
                )
            }
            entries = children.compactMap { node in
                guard let id = MarkdownBlockIdentity.id(for: node),
                      let blockType = markdownBlockType(for: node) else {
                    return nil
                }
                return LayoutEntry(
                    descriptor: MarkdownBlockDescriptor(id: id, blockType: blockType),
                    nodeKey: node.key
                )
            }
        }
        layoutEntries = entries
        structure = currentStructure
        return entries.map(\.descriptor)
    }

    private func readStructure() -> [StructureEntry] {
        guard let editor else { return [] }
        var result: [StructureEntry] = []
        try? editor.read {
            result = getRoot()?.getChildren().map {
                StructureEntry(
                    nodeKey: $0.key,
                    blockType: markdownBlockType(for: $0)
                )
            } ?? []
        }
        return result
    }
}
#endif
