import Foundation

/// Codable ignores unknown keys. Check the wire tree first so an invented
/// field (e.g. a model-supplied reviewState) cannot silently acquire meaning.
public enum KnowledgeExtractionShape {
    private struct ShapeRule {
        let name: String
        let required: Set<String>
        let optional: Set<String>
    }

    /// The first structural problem, described only with the schema's own key
    /// names and array indices (never a model-supplied key or value), so it is
    /// safe to log publicly and to send back in a repair request. `nil` when
    /// the shape is valid or the reply is not JSON at all.
    public static func diagnose(_ data: Data) -> String? {
        guard let raw = try? JSONSerialization.jsonObject(with: data) else { return "not_json" }
        let schema: [ShapeRule] = [
            ShapeRule(name: "entities", required: ["ref", "kind", "name", "aliases"], optional: ["knownEntity"]),
            ShapeRule(name: "assertions", required: ["ref", "subject", "predicate", "modality", "polarity", "claimKind",
                "authorityStatus", "confidence", "attributedToSegmentID", "evidence"],
                optional: ["object", "value", "validFrom", "validTo"]),
            ShapeRule(name: "events", required: ["ref", "entity", "assertion", "kind"], optional: ["occurredAt"])
        ]
        let rootRequired: Set<String> = ["version", "entities", "assertions", "events", "examinedSegmentIDs"]
        guard let root = raw as? [String: Any] else { return "root: not an object" }
        if let missing = rootRequired.subtracting(root.keys).sorted().first { return "root: missing \(missing)" }
        if Set(root.keys).subtracting(rootRequired).isEmpty == false { return "root: unexpected key" }
        for rule in schema {
            let (name, required, optional) = (rule.name, rule.required, rule.optional)
            guard let items = root[name] as? [Any] else { return "\(name): not an array" }
            for (index, item) in items.enumerated() {
                guard let object = item as? [String: Any] else { return "\(name)[\(index)]: not an object" }
                if let missing = required.subtracting(object.keys).sorted().first { return "\(name)[\(index)]: missing \(missing)" }
                if !Set(object.keys).subtracting(required.union(optional)).isEmpty { return "\(name)[\(index)]: unexpected key" }
                if name == "assertions", let evidence = object["evidence"] as? [Any] {
                    for (offset, entry) in evidence.enumerated() {
                        guard let ev = entry as? [String: Any], Set(["segmentIDs", "quote"]).isSubset(of: ev.keys) else {
                            return "assertions[\(index)].evidence[\(offset)]: missing segmentIDs or quote"
                        }
                    }
                }
            }
        }
        return problem(in: raw)
    }

    static func check(_ data: Data) throws {
        let raw: Any
        do { raw = try JSONSerialization.jsonObject(with: data) } catch { throw KnowledgeExtractionError.invalidJSON }
        if problem(in: raw) != nil { throw KnowledgeExtractionError.invalidSchema }
    }

    /// The first nested problem, named by schema keys and indices only (never a model-supplied key or value).
    /// One walk serves `check` and `diagnose`, so the location always names what rejected the reply.
    static func problem(in raw: Any) -> String? {
        let rootKeys: Set<String> = ["version", "entities", "assertions", "events", "examinedSegmentIDs"]
        guard let root = raw as? [String: Any], Set(root.keys) == rootKeys else { return "root: shape" }
        func objects(_ name: String) -> [Any]? { root[name] as? [Any] }
        guard let entities = objects("entities"), let assertions = objects("assertions"), let events = objects("events") else {
            return "root: arrays"
        }
        for (index, entity) in entities.enumerated() {
            guard let item = fits(entity, required: ["ref", "kind", "name", "aliases"], optional: ["knownEntity"]) else {
                return "entities[\(index)]: shape"
            }
            if let known = item["knownEntity"], !(known is NSNull), !(known is String) {
                return "entities[\(index)].knownEntity: not a string"
            }
        }
        for (index, entry) in assertions.enumerated() {
            let name = "assertions[\(index)]"
            guard let assertion = fits(entry, required: ["ref", "subject", "predicate", "modality", "polarity", "claimKind",
                "authorityStatus", "confidence", "attributedToSegmentID", "evidence"],
                optional: ["object", "value", "validFrom", "validTo"]) else { return "\(name): shape" }
            if let value = assertion["value"], !(value is NSNull) {
                guard let typed = fits(value, required: ["type", "value"], optional: ["unit", "precision"]) else {
                    return "\(name).value: shape"
                }
                // A JSON `null` is an absent optional (models write `"unit": null` on every non-number value);
                // only a real stray value is a schema break.
                let kind = typed["type"] as? String
                if present(typed["unit"]) != nil, kind != "number" { return "\(name).value: unit on a non-number" }
                if present(typed["precision"]) != nil, kind != "date" { return "\(name).value: precision on a non-date" }
            }
            for field in ["validFrom", "validTo"] where !dateFits(assertion[field]) { return "\(name).\(field): shape" }
            guard let evidence = assertion["evidence"] as? [Any] else { return "\(name).evidence: not an array" }
            for (offset, citation) in evidence.enumerated()
            where fits(citation, required: ["segmentIDs", "quote"], optional: ["startMs", "endMs"]) == nil {
                return "\(name).evidence[\(offset)]: shape"
            }
        }
        for (index, entry) in events.enumerated() {
            guard let event = fits(entry, required: ["ref", "entity", "assertion", "kind"], optional: ["occurredAt"]) else {
                return "events[\(index)]: shape"
            }
            if !dateFits(event["occurredAt"]) { return "events[\(index)].occurredAt: shape" }
        }
        return nil
    }

    private static func present(_ raw: Any?) -> Any? {
        guard let raw, !(raw is NSNull) else { return nil }
        return raw
    }

    private static func dateFits(_ raw: Any?) -> Bool {
        guard let raw, !(raw is NSNull) else { return true }
        return fits(raw, required: ["text", "precision"], optional: []) != nil
    }

    private static func fits(_ raw: Any, required: Set<String>, optional: Set<String>) -> [String: Any]? {
        guard let object = raw as? [String: Any], required.isSubset(of: Set(object.keys)),
              Set(object.keys).isSubset(of: required.union(optional)) else { return nil }
        return object
    }
}

extension KnowledgeExtraction {
    /// Models often wrap JSON in a Markdown fence or a sentence of prose. Keep
    /// only the outermost object so the strict decoder sees the document the
    /// model meant; nothing inside it is changed, so the validation is unchanged.
    public static func normalizedReply(_ reply: String) -> Data {
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end else {
            return Data(reply.utf8)
        }
        return Data(reply[start...end].utf8)
    }
}
