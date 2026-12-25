import AgentHarness
import Foundation

/// Every question of a saved conversation as a tree to move around in (NH09): the person's
/// questions in the order they were asked, each indented under the question it followed when that
/// question was followed by more than one, so a linear conversation reads as a flat list and each
/// place a question was asked again opens a level. Run entries are not part of it.
struct ChatBranchOutline: Equatable {
    struct Node: Equatable, Identifiable {
        /// The question's entry; opening it selects the newest leaf of its branch.
        let id: String
        let text: String
        let depth: Int
        /// Whether the question is on the branch shown.
        let isShown: Bool
        let label: String?
    }

    let nodes: [Node]

    /// Whether there is more than one branch to show.
    var hasBranches: Bool { nodes.contains { $0.depth > 0 } }

    init(nodes: [Node] = []) { self.nodes = nodes }

    init(tree: AgentSessionTree) {
        // By turn, not by entry: a question saved again (with its reply's steps or usage) is the
        // same question. Its newest entry is the one that opens.
        var questions: [UUID: (entry: AgentSessionEntry, text: String, asked: Int)] = [:]
        var turnOfEntry: [String: UUID] = [:]
        for entry in tree.entries where !AgentSessionTree.isRunEntry(entry) {
            if case .message(.content(let message)) = entry.payload, message.role == .user,
               let turn = ChatBranchPresentation.turnID(of: entry) {
                turnOfEntry[entry.id] = turn
                questions[turn] = (entry, message.text, questions[turn]?.asked ?? entry.ordinal)
            }
        }
        // The question each question followed: its nearest question ancestor.
        func parent(of entry: AgentSessionEntry) -> UUID? {
            var cursor = entry.parentID
            while let id = cursor, let ancestor = tree.entry(id) {
                if let turn = turnOfEntry[id] { return turn }
                cursor = ancestor.parentID
            }
            return nil
        }
        var children: [UUID?: [UUID]] = [:]
        for (turn, question) in questions { children[parent(of: question.entry), default: []].append(turn) }
        let shown = Set(tree.activePath.compactMap { turnOfEntry[$0.id] })
        var labels: [UUID: String] = [:]
        for (entryID, label) in tree.labels {
            if let turn = turnOfEntry[entryID] { labels[turn] = label }
        }
        var nodes: [Node] = []
        func visit(_ parentTurn: UUID?, depth: Int) {
            let ordered = (children[parentTurn] ?? []).sorted { (questions[$0]?.asked ?? 0) < (questions[$1]?.asked ?? 0) }
            let childDepth = ordered.count > 1 ? depth + 1 : depth
            for turn in ordered {
                guard let question = questions[turn] else { continue }
                nodes.append(Node(id: question.entry.id, text: question.text, depth: childDepth,
                                  isShown: shown.contains(turn), label: labels[turn]))
                visit(turn, depth: childDepth)
            }
        }
        visit(nil, depth: 0)
        self.nodes = nodes
    }
}
