//
//  KnowledgeCorroboration.swift
//  KurnCore
//
//  G5: the same statement said in several meetings is one relationship, not one
//  line per claim. Graph edges are folded by the temporal reducer's statement
//  identity: the same two identities, predicate and polarity, tentative claims
//  apart from established ones (a proposal never corroborates a decision) and
//  inferred claims apart from stated ones. A symmetric predicate folds both
//  directions. Nothing is dropped: a group lists every claim it folds, so each
//  claim and its evidence stay reachable. Pure and order-independent.
//

import Foundation

public enum KnowledgeCorroboration {
    public struct Group: Equatable, Sendable {
        /// The claim the group is drawn with: the first of its claims in input order, so the nearest when the
        /// input is a graph's edges.
        public let edge: KnowledgeGraph.Edge
        /// Every claim stating it, sorted by ID; at least one.
        public let factIDs: [UUID]

        public var isCorroborated: Bool { factIDs.count > 1 }

        public init(edge: KnowledgeGraph.Edge, factIDs: [UUID]) {
            self.edge = edge
            self.factIDs = factIDs
        }
    }

    /// The edges folded by statement, in the order each group's first edge appears.
    public static func fold(_ edges: [KnowledgeGraph.Edge]) -> [Group] {
        var order: [String] = []
        var members: [String: [KnowledgeGraph.Edge]] = [:]
        for edge in edges {
            let key = statement(edge)
            if members[key] == nil { order.append(key) }
            members[key, default: []].append(edge)
        }
        return order.compactMap { key in
            guard let group = members[key], let first = group.first else { return nil }
            let ids = Array(Set(group.map(\.factID))).sorted { $0.uuidString < $1.uuidString }
            return Group(edge: first, factIDs: ids)
        }
    }

    /// What an edge states, independent of which meeting stated it.
    static func statement(_ edge: KnowledgeGraph.Edge) -> String {
        statement(subjectID: edge.sourceID, predicate: edge.predicate, objectID: edge.targetID, value: nil,
                  polarity: edge.polarity, modality: edge.modality)
    }

    /// What a claim states, independent of which meeting stated it: its ends (either order for a symmetric
    /// predicate) or value, predicate and polarity, with tentative and inferred claims kept apart.
    public static func statement(subjectID: UUID, predicate: KnowledgePredicate, objectID: UUID?, value: KnowledgeTypedValue?,
                                 polarity: KnowledgePolarity, modality: KnowledgeModality) -> String {
        var ends = [subjectID.uuidString, objectID?.uuidString ?? valueKey(value)]
        if objectID != nil, predicate.rule.isSymmetric { ends.sort() }
        let tentative = KnowledgeTemporalReducer.tentative.contains(modality) ? "tentative" : "established"
        return [ends[0], predicate.rawValue, ends[1], polarity.rawValue, tentative, modality == .inferred ? "inferred" : "stated"]
            .joined(separator: "|")
    }

    private static func valueKey(_ value: KnowledgeTypedValue?) -> String {
        switch value {
        case let .string(text): "string:" + text
        case let .enumeration(text): "enum:" + text
        case let .number(number, unit): "number:" + String(number) + ":" + (unit ?? "")
        case let .boolean(flag): "boolean:" + String(flag)
        case let .date(date): "date:" + date.text
        case nil: "none"
        }
    }
}
