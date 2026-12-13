//

import Foundation

/// The entity-identity holdout (roadmap K0.4 / K7.6): a generated corpus plants each entity's name in text
/// as a canonical form, an alias or a misspelling, and records which written surface meant which entity.
/// `label` maps what one extraction pass produced (`Observed`) back to that ground truth; `pairs` lists the
/// cross-meeting same-kind entity pairs the resolver would consider merging; `score` runs
/// `KnowledgeEntityResolver` on those pairs and reports precision/recall per merge rule and per score
/// threshold — the numbers that gate automatic merging.
///
/// Labelling never uses the resolver's scoring — only exact normalized equality, plus the fixed
/// framing-word strip in `stripped(_:kind:)` as a second chance — so a weak resolver cannot flatter
/// its own measurement.
public enum KnowledgeIdentityHoldout {

    /// One planted mention, decoded from a fixture's `identity.mentions`.
    public struct Mention: Codable, Equatable, Sendable {
        public let source: String
        public let segmentIDs: [String]
        /// The fixture entity ref this mention belongs to ("e4"), not an extraction UUID.
        public let entity: String
        /// The words as written in the segment.
        public let surface: String
        public let form: Form
        /// A filler mention the corpus plants only to vary the surface: no fact rests on it.
        /// Absent in older fixtures, so it decodes to false.
        public let echo: Bool

        public init(source: String, segmentIDs: [String], entity: String, surface: String, form: Form,
                    echo: Bool = false) {
            self.source = source
            self.segmentIDs = segmentIDs
            self.entity = entity
            self.surface = surface
            self.form = form
            self.echo = echo
        }

        private enum CodingKeys: String, CodingKey {
            case source, segmentIDs, entity, surface, form, echo
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            source = try container.decode(String.self, forKey: .source)
            segmentIDs = try container.decode([String].self, forKey: .segmentIDs)
            entity = try container.decode(String.self, forKey: .entity)
            surface = try container.decode(String.self, forKey: .surface)
            form = try container.decode(Form.self, forKey: .form)
            echo = try container.decodeIfPresent(Bool.self, forKey: .echo) ?? false
        }
    }

    public enum Form: String, Codable, Sendable {
        case canonical, alias, misspelling
    }

    /// What one extraction pass produced for one entity in one meeting: the name it minted, the aliases it
    /// reported, the fixture segment IDs its assertions cited, and the library entity it already knew it
    /// was (`knownEntity`, G2) when it wrote one.
    public struct Observed: Equatable, Sendable {
        public let id: UUID
        public let meeting: String
        public let kind: KnowledgeEntityKind
        public let name: String
        public let aliases: [String]
        public let citedSegmentIDs: Set<String>
        public let knownEntity: UUID?

        public init(id: UUID, meeting: String, kind: KnowledgeEntityKind, name: String, aliases: [String] = [],
                    citedSegmentIDs: Set<String>, knownEntity: UUID? = nil) {
            self.id = id
            self.meeting = meeting
            self.kind = kind
            self.name = name
            self.aliases = aliases
            self.citedSegmentIDs = citedSegmentIDs
            self.knownEntity = knownEntity
        }
    }

    /// A fixture entity as planted: its kind, canonical name and the alias forms the corpus lists for it.
    public struct Truth: Equatable, Sendable {
        public let kind: KnowledgeEntityKind
        public let name: String
        public let aliases: [String]

        public init(kind: KnowledgeEntityKind = .project, name: String, aliases: [String] = []) {
            self.kind = kind
            self.name = name
            self.aliases = aliases
        }
    }

    /// Which fixture entity an observed entity is, by the ground truth.
    public enum Label: Equatable, Sendable {
        case entity(String)
        case ambiguous([String])
        case unknown

        public var entity: String? {
            if case let .entity(ref) = self { return ref }
            return nil
        }
    }

    /// One cross-meeting same-kind pair of labelled observed entities; `same` is the ground-truth verdict.
    public struct Pair: Equatable, Sendable {
        public let a: Observed
        public let b: Observed
        public let same: Bool
    }

    /// One rule's confusion counts over the pairs (overall, or one entity kind).
    public struct Row: Equatable, Sendable {
        public let rule: String
        public let kind: KnowledgeEntityKind?
        /// Pairs that are the same entity in truth.
        public let positives: Int
        public let negatives: Int
        public let truePositives: Int
        public let falsePositives: Int

        public var predictedPositives: Int { truePositives + falsePositives }
        /// Nil when the rule predicts nothing: a rule that merges nothing has no precision to claim.
        public var precision: Double? {
            predictedPositives == 0 ? nil : Double(truePositives) / Double(predictedPositives)
        }
        public var recall: Double {
            positives == 0 ? 0 : Double(truePositives) / Double(positives)
        }
    }

    /// The holdout's measurement: label coverage, then one row per merge rule overall and per kind.
    public struct Report: Equatable, Sendable {
        public let observed: Int
        public let labelled: Int
        public let ambiguous: Int
        public let unknown: Int
        public let pairs: Int
        public let rows: [Row]

        /// The lowest score threshold whose precision reaches `minimum`, with the recall that threshold
        /// keeps, or nil when no listed threshold is precise enough. A threshold that predicts nothing has
        /// no precision and never qualifies. `kind` restricts the rows to one entity kind; nil is the
        /// overall row.
        public func threshold(atPrecision minimum: Double = 0.98,
                              kind: KnowledgeEntityKind? = nil) -> (threshold: Double, recall: Double)? {
            let candidates = rows.filter { $0.kind == kind && $0.rule.hasPrefix("score>=") }
                .compactMap { row -> (Double, Row)? in
                    guard let text = row.rule.split(separator: ">=").last,
                          let threshold = Double(text) else { return nil }
                    return (threshold, row)
                }
                .sorted { $0.0 < $1.0 }
            for (threshold, row) in candidates where (row.precision ?? 0) >= minimum {
                return (threshold, row.recall)
            }
            return nil
        }

        /// Deterministic log lines: the coverage counts, then one line per rule (overall first, then per
        /// kind, both sorted), ready for the holdout's report.
        public func lines(prefix: String = "[identity-eval]") -> [String] {
            var output = [
                "\(prefix) observed=\(observed) labelled=\(labelled) ambiguous=\(ambiguous) unknown=\(unknown) pairs=\(pairs)"
            ]
            for row in rows.sorted(by: { ($0.rule, $0.kind?.rawValue ?? "") < ($1.rule, $1.kind?.rawValue ?? "") }) {
                let scope = row.kind.map { " kind=\($0.rawValue)" } ?? ""
                let precision = row.precision.map { String(format: "%.3f", $0) } ?? "n/a"
                output.append(
                    "\(prefix) rule=\(row.rule)\(scope) pos=\(row.positives) neg=\(row.negatives)"
                    + " tp=\(row.truePositives) fp=\(row.falsePositives)"
                    + " precision=\(precision) recall=\(String(format: "%.3f", row.recall))"
                )
            }
            return output
        }
    }

    /// The score thresholds measured as merge rules.
    public static let thresholds = [0.50, 0.60, 0.70, 0.75, 0.80, 0.90, 1.00]

    /// The generic framing words `label` strips after `normalizedName` before its second-chance
    /// comparison: a leading "the" for every kind, and the kind's own framing word at either end —
    /// "project" for `.project`, "team" for `.team`. Extraction models add and drop these freely
    /// ("the Kestrel Lagoon project" for a mention written "Project Kestrel Lagoon"); stripping them
    /// keeps the comparison exact-equality still, never a score. Other kinds strip only "the".
    public static func stripped(_ normalized: String, kind: KnowledgeEntityKind) -> String {
        var name = normalized
        if name.hasPrefix("the ") { name = String(name.dropFirst("the ".count)) }
        let word: String? = switch kind {
        case .project: "project"
        case .team: "team"
        default: nil
        }
        if let word {
            if name.hasPrefix("\(word) ") { name = String(name.dropFirst(word.count + 1)) }
            if name.hasSuffix(" \(word)") { name = String(name.dropLast(word.count + 1)) }
        }
        return name
    }

    /// Labels every observed entity by exact normalized equality against the ground truth. An observed
    /// entity is `ref` when its normalized name or one of its normalized aliases equals the normalized
    /// surface of a mention whose segment is among its cited segments — or equals that mention entity's
    /// canonical name or listed aliases, so a model that writes the canonical name where the text had an
    /// alias still labels. When exact equality fails, both sides are compared once more through
    /// `stripped(_:kind:)` — a fixed word list, still equality, never the resolver's score. Two
    /// different refs make it `ambiguous`; none makes it `unknown`. A third rule covers entities that
    /// cite no segment — echo mentions let the model mint a name with no fact resting on it, so nothing
    /// is cited: the same equality (plus the strip) is tried once more against every truth entity's
    /// canonical name and aliases, and labels only when exactly one truth entity of the same kind
    /// matches. That is safe on this corpus because planted names are unique by construction — a
    /// collision can only be a same-name pair planted on purpose, and it labels `ambiguous` — while a
    /// filler name that is not planted stays `unknown`. The segment-gated rules win whenever they
    /// match: a cited segment names the entity the text means, over any name the truth happens to share.
    public static func label(_ observed: [Observed], mentions: [Mention],
                             entities: [String: Truth] = [:]) -> [UUID: Label] {
        struct Surfaced {
            let ref: String
            let segments: Set<String>
            let names: Set<String>
        }
        let surfaced = mentions.map { mention -> Surfaced in
            var names = [KnowledgeEntityResolver.normalizedName(mention.surface)]
            if let truth = entities[mention.entity] {
                names.append(KnowledgeEntityResolver.normalizedName(truth.name))
                names += truth.aliases.map(KnowledgeEntityResolver.normalizedName)
            }
            return Surfaced(ref: mention.entity, segments: Set(mention.segmentIDs),
                            names: Set(names.filter { !$0.isEmpty }))
        }
        var labels: [UUID: Label] = [:]
        for entity in observed {
            let names = Set(([entity.name] + entity.aliases)
                .map(KnowledgeEntityResolver.normalizedName).filter { !$0.isEmpty })
            let namesStripped = Set(names.map { stripped($0, kind: entity.kind) }.filter { !$0.isEmpty })
            let refs = Set(surfaced.compactMap { mention -> String? in
                guard !mention.segments.isDisjoint(with: entity.citedSegmentIDs) else { return nil }
                if !mention.names.isDisjoint(with: names) { return mention.ref }
                let strippedMention = Set(mention.names.map { stripped($0, kind: entity.kind) }
                    .filter { !$0.isEmpty })
                return namesStripped.isDisjoint(with: strippedMention) ? nil : mention.ref
            })
            // Third rule: nothing cited (echo-derived entities cite no segment) — exact or stripped
            // equality of the observed name/aliases against the truth entities' names and aliases,
            // gated to the same kind, valid only when it singles out one truth entity.
            let named = refs.isEmpty ? Set(entities.compactMap { element -> String? in
                let (ref, truth) = element
                guard truth.kind == entity.kind else { return nil }
                var truthNames = [KnowledgeEntityResolver.normalizedName(truth.name)]
                truthNames += truth.aliases.map(KnowledgeEntityResolver.normalizedName)
                let truthNamesSet = Set(truthNames.filter { !$0.isEmpty })
                if !names.isDisjoint(with: truthNamesSet) { return ref }
                let truthStripped = Set(truthNamesSet.map { stripped($0, kind: entity.kind) }
                    .filter { !$0.isEmpty })
                return namesStripped.isDisjoint(with: truthStripped) ? nil : ref
            }) : refs
            switch named.count {
            case 0: labels[entity.id] = .unknown
            case 1: labels[entity.id] = .entity(named.first!)
            default: labels[entity.id] = .ambiguous(named.sorted())
            }
        }
        return labels
    }

    /// Every unordered pair of observed entities from different meetings of the same kind where both sides
    /// labelled to a fixture entity — the pairs a merge would consider.
    public static func pairs(_ observed: [Observed], labels: [UUID: Label]) -> [Pair] {
        var found: [Pair] = []
        for first in observed.indices {
            for second in (first + 1)..<observed.count {
                let (a, b) = (observed[first], observed[second])
                guard a.meeting != b.meeting, a.kind == b.kind,
                      let refA = labels[a.id]?.entity, let refB = labels[b.id]?.entity else { continue }
                found.append(Pair(a: a, b: b, same: refA == refB))
            }
        }
        return found.sorted { lhs, rhs in
            lhs.a.id.uuidString == rhs.a.id.uuidString ? lhs.b.id.uuidString < rhs.b.id.uuidString
                : lhs.a.id.uuidString < rhs.a.id.uuidString
        }
    }

    /// Runs the resolver over every pair and counts each merge rule's true and false positives: the exact
    /// name, exact-or-alias and known-entity rules, the union `exactOrAliasOrKnown` and the marginal
    /// `knownOnly` (predicted by the hint and not by `exactOrAlias`), plus a score threshold per level.
    public static func score(pairs: [Pair], profile: KnowledgeEntityResolutionProfile) throws -> Report {
        struct Accumulator {
            var positives = 0, negatives = 0, truePositives = 0, falsePositives = 0
        }
        func value(_ entity: Observed) -> KnowledgeEntityResolutionValue {
            KnowledgeEntityResolutionValue(id: entity.id, kind: entity.kind, name: entity.name, aliases: entity.aliases)
        }
        var counts: [String: [KnowledgeEntityKind?: Accumulator]] = [:]
        func bump(_ rule: String, _ kind: KnowledgeEntityKind?, same: Bool, predicted: Bool,
                  into table: inout [String: [KnowledgeEntityKind?: Accumulator]]) {
            var count = table[rule, default: [:]][kind, default: Accumulator()]
            if same { count.positives += 1 } else { count.negatives += 1 }
            if predicted {
                if same { count.truePositives += 1 } else { count.falsePositives += 1 }
            }
            table[rule, default: [:]][kind] = count
        }
        for pair in pairs {
            let match = try KnowledgeEntityResolver.rank(value(pair.a), candidates: [value(pair.b)],
                                                         profile: profile).first
            var predicted: [String: Bool] = [
                "exactName": match?.exactName ?? false,
                "exactOrAlias": match.map { $0.exactName || $0.aliasMatch } ?? false,
                "knownEntity": pair.a.knownEntity == pair.b.id || pair.b.knownEntity == pair.a.id
            ]
            predicted["exactOrAliasOrKnown"] = (predicted["exactOrAlias"] ?? false) || (predicted["knownEntity"] ?? false)
            predicted["knownOnly"] = (predicted["knownEntity"] ?? false) && !(predicted["exactOrAlias"] ?? false)
            for threshold in thresholds {
                predicted[String(format: "score>=%.2f", threshold)] = match.map { $0.score >= threshold } ?? false
            }
            for (rule, hit) in predicted.sorted(by: { $0.key < $1.key }) {
                bump(rule, nil, same: pair.same, predicted: hit, into: &counts)
                bump(rule, pair.a.kind, same: pair.same, predicted: hit, into: &counts)
            }
        }
        let rows = counts.sorted { $0.key < $1.key }.flatMap { rule, byKind in
            byKind.sorted { ($0.key?.rawValue ?? "") < ($1.key?.rawValue ?? "") }.map { kind, count in
                Row(rule: rule, kind: kind, positives: count.positives, negatives: count.negatives,
                    truePositives: count.truePositives, falsePositives: count.falsePositives)
            }
        }
        let involved = Set(pairs.flatMap { [$0.a.id, $0.b.id] })
        return Report(observed: involved.count, labelled: involved.count, ambiguous: 0, unknown: 0,
                      pairs: pairs.count, rows: rows)
    }

    /// `score` plus the coverage counts the report's header line needs: observed entities that never
    /// pair (a singleton kind) and the ambiguous/unknown labelling outcomes still count.
    public static func report(observed: [Observed], labels: [UUID: Label], pairs: [Pair],
                              profile: KnowledgeEntityResolutionProfile) throws -> Report {
        let scored = try score(pairs: pairs, profile: profile)
        return Report(
            observed: observed.count,
            labelled: labels.values.filter { $0.entity != nil }.count,
            ambiguous: labels.values.filter { if case .ambiguous = $0 { return true }; return false }.count,
            unknown: labels.values.filter { $0 == .unknown }.count,
            pairs: scored.pairs, rows: scored.rows
        )
    }
}
