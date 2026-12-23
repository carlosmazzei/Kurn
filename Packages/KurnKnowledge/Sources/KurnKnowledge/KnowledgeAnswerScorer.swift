import Foundation

/// Scores one Ask answer against a golden question (K0.4/K5.4): which expected assertions it
/// states, which tempting ones it states anyway, whether it declined when it should and whether
/// every citation points at a real segment. Variants are compared on the `Summary` of a run.
public enum KnowledgeAnswerScorer {
    public struct Expectation: Equatable, Sendable {
        public let expected: Set<String>
        public let forbidden: Set<String>
        public let mustRefuse: Bool
        /// The `source/segment` IDs a grounded answer may cite.
        public let citable: Set<String>
        /// Each expected assertion's evidence segments: a grounded answer cites one for every claim it states.
        public let evidence: [String: Set<String>]

        public init(expected: Set<String>, forbidden: Set<String>, mustRefuse: Bool, citable: Set<String>,
                    evidence: [String: Set<String>] = [:]) {
            self.expected = expected
            self.forbidden = forbidden
            self.mustRefuse = mustRefuse
            self.citable = citable
            self.evidence = evidence
        }
    }

    /// What an answer did, as judged against the fixture: the assertion references it states
    /// (expected or forbidden ones), claims matching neither and unsupported by the fixture, whether
    /// it declined, and the `source/segment` IDs it cites.
    public struct Observation: Equatable, Sendable {
        public let stated: Set<String>
        public let unsupportedClaims: Int
        public let refused: Bool
        public let cited: Set<String>

        public init(stated: Set<String>, unsupportedClaims: Int = 0, refused: Bool, cited: Set<String>) {
            self.stated = stated
            self.unsupportedClaims = max(0, unsupportedClaims)
            self.refused = refused
            self.cited = cited
        }
    }

    public struct Score: Equatable, Sendable {
        public let precision: Double
        public let recall: Double
        public let forbiddenStated: Int
        public let refusalHonoured: Bool
        public let citationsResolvable: Bool
        /// Cites only the question's citable segments, at least one when it must state something, and
        /// some evidence of every expected claim it states.
        public let citationsGrounded: Bool
        /// Cites some evidence of every expected claim it states, whatever else it cites: a passage cited beside the
        /// evidence, to give context or tell two items apart, does not make an answer unsupported.
        public let claimsCited: Bool

        /// The answer itself is right: every expected claim, nothing else asserted, and a refusal exactly when one is due.
        public var isCorrect: Bool { precision == 1 && recall == 1 && forbiddenStated == 0 && refusalHonoured }
        /// Right, and each claim can be followed to where it was said.
        public var isCorrectAndCited: Bool { isCorrect && claimsCited }
    }

    public struct Summary: Equatable, Sendable {
        public let questions: Int
        public let precision: Double
        public let recall: Double
        public let forbiddenStated: Int
        public let refusalsHonoured: Double
        public let citationsResolvable: Double
        public let citationsGrounded: Double
        public let claimsCited: Double
        public let correct: Int
        public let correctAndCited: Int
    }

    /// `resolvable` is every `source/segment` ID in the question's fixture.
    public static func score(_ observation: Observation, against expectation: Expectation, resolvable: Set<String>) -> Score {
        let correct = observation.stated.intersection(expectation.expected).count
        let claims = observation.stated.count + observation.unsupportedClaims
        let claimsCited = observation.stated.intersection(expectation.expected).allSatisfy { claim in
            expectation.evidence[claim].map { !$0.isDisjoint(with: observation.cited) } ?? !observation.cited.isEmpty
        }
        return Score(precision: claims == 0 ? 1 : Double(correct) / Double(claims),
                     recall: expectation.expected.isEmpty ? 1 : Double(correct) / Double(expectation.expected.count),
                     forbiddenStated: observation.stated.intersection(expectation.forbidden).count,
                     refusalHonoured: observation.refused == expectation.mustRefuse,
                     citationsResolvable: observation.cited.isSubset(of: resolvable),
                     citationsGrounded: observation.cited.isSubset(of: expectation.citable)
                        && (expectation.expected.isEmpty || !observation.cited.isEmpty)
                        && observation.stated.intersection(expectation.expected).allSatisfy { claim in
                            expectation.evidence[claim].map { !$0.isDisjoint(with: observation.cited) } ?? true
                        },
                     claimsCited: claimsCited)
    }

    public static func summary(_ scores: [Score]) -> Summary {
        func mean(_ value: (Score) -> Double) -> Double {
            scores.isEmpty ? 0 : scores.map(value).reduce(0, +) / Double(scores.count)
        }
        return Summary(questions: scores.count, precision: mean(\.precision), recall: mean(\.recall),
                       forbiddenStated: scores.map(\.forbiddenStated).reduce(0, +),
                       refusalsHonoured: mean { $0.refusalHonoured ? 1 : 0 },
                       citationsResolvable: mean { $0.citationsResolvable ? 1 : 0 },
                       citationsGrounded: mean { $0.citationsGrounded ? 1 : 0 },
                       claimsCited: mean { $0.claimsCited ? 1 : 0 },
                       correct: scores.filter(\.isCorrect).count,
                       correctAndCited: scores.filter(\.isCorrectAndCited).count)
    }
}
