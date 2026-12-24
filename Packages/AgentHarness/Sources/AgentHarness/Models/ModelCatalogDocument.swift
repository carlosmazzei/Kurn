import Foundation

/// The model catalog (`kurn.model-catalog`, schema 1): the one place model facts are written.
/// Per exact model ID it states the capacity, capabilities and list prices; per ID prefix
/// (`families`) the capabilities and prices a whole family shares; per built-in provider
/// (`providers`) its default model and the fallback names for its picker.
///
/// `catalog/model-catalog-v1.json` is that document. It is compiled into the app
/// (`ModelCatalogDocument.bundled`, through the generated `BundledModelCatalog`) and served raw so
/// reviewed facts reach the app between releases (`ModelCatalogOverlay`).
///
/// It is read strictly: a document of another format or schema, a malformed version, too many
/// models, an ID outside the allowed characters, or a number outside its plausible range is
/// refused whole rather than partly applied. It can only change what the app estimates (context
/// window, output limit, capabilities, cost); it names no endpoint and carries nothing that is sent.
public struct ModelCatalogDocument: Sendable, Equatable {
    public static let format = "kurn.model-catalog"
    public static let schema = 1
    public static let maxBytes = 256 * 1_024
    public static let maxModels = 2_000
    static let maxIDLength = 128
    static let tokenRange = 1_024...20_000_000
    static let priceRange = 0.0...10_000.0
    static let multiplierRange = 0.0...10.0
    static let maxFamilies = 256
    static let maxProviders = 64
    static let maxProviderModels = 64

    public struct Pricing: Sendable, Equatable {
        /// USD per million input and output tokens.
        public let inputPerMillion: Double
        public let outputPerMillion: Double
        /// Cache reads and writes as multiples of the input rate.
        public let cacheRead: Double
        public let cacheWrite: Double
    }

    public struct Entry: Sendable, Equatable {
        public let contextTokens: Int?
        public let maxOutputTokens: Int?
        public let limitKind: AgentContextResolution.LimitKind?
        public let tools: AgentModelCapabilities.Support?
        public let reasoning: AgentModelCapabilities.Support?
        public let imageInput: AgentModelCapabilities.Support?
        public let pricing: Pricing?
    }

    /// A built-in provider's names: the model it starts with and the ones its picker falls back to
    /// when its own listing is unreachable or empty. Keyed by the provider's identifier.
    public struct Provider: Sendable, Equatable {
        public let defaultModel: String?
        public let fallbackModels: [String]
    }

    public enum ValidationError: Error, Equatable {
        case tooLarge, malformed, unsupportedFormat, unsupportedSchema, invalidVersion, tooManyModels
        case tooManyFamilies, tooManyProviders
        case invalidProvider(String)
        case invalidModelID(String)
        case outOfRange(model: String, field: String)
    }

    /// The day the facts were reviewed (`yyyy-MM-dd`); later documents supersede earlier ones.
    public let version: String
    /// Keyed by lowercase model ID (an uppercase one is refused), without a vendor prefix.
    public let models: [String: Entry]
    /// Keyed by lowercase ID prefix. What a family states applies to a model with no exact entry
    /// of its own, the longest matching prefix winning, and only for capabilities and prices: a
    /// window or output limit is never inherited by name.
    public let families: [String: Entry]
    /// Keyed by the built-in provider's identifier.
    public let providers: [String: Provider]

    public init(version: String, models: [String: Entry], families: [String: Entry] = [:],
                providers: [String: Provider] = [:]) {
        self.version = version
        self.models = models
        self.families = families
        self.providers = providers
    }

    /// The version recorded as a run's `catalogVersion` when one of these facts was used.
    public var provenance: String { "remote-\(version)" }

    /// The catalog compiled into the app. It is the document the repository publishes, so a
    /// failure to read it is a build defect that the package tests catch, never a runtime state.
    public static let bundled: ModelCatalogDocument = {
        do {
            return try decode(Data(BundledModelCatalog.json.utf8))
        } catch {
            // static-policy:allow fatal-error - generated from the published file and decoded by the package tests
            preconditionFailure("The bundled model catalog is unreadable: \(error)")
        }
    }()

    /// A document older than the bundled one has nothing the app does not already know better.
    public static var bundledVersion: String { bundled.version }

    /// Reads and validates `data`, or throws the first rule it breaks.
    public static func decode(_ data: Data) throws -> ModelCatalogDocument {
        guard data.count <= maxBytes else { throw ValidationError.tooLarge }
        let wire: Wire
        do { wire = try JSONDecoder().decode(Wire.self, from: data) } catch { throw ValidationError.malformed }
        guard wire.format == format else { throw ValidationError.unsupportedFormat }
        guard wire.schema == schema else { throw ValidationError.unsupportedSchema }
        guard isVersion(wire.version) else { throw ValidationError.invalidVersion }
        guard wire.models.count <= maxModels else { throw ValidationError.tooManyModels }
        var models: [String: Entry] = [:]
        for (id, value) in wire.models {
            guard isModelID(id) else { throw ValidationError.invalidModelID(id) }
            models[id] = try value.entry(model: id)
        }
        let wireFamilies = wire.families ?? [:]
        guard wireFamilies.count <= maxFamilies else { throw ValidationError.tooManyFamilies }
        var families: [String: Entry] = [:]
        for (prefix, value) in wireFamilies {
            guard isModelID(prefix) else { throw ValidationError.invalidModelID(prefix) }
            let entry = try value.entry(model: prefix)
            // A window by name would hand a new model a capacity nobody reviewed.
            if entry.contextTokens != nil { throw ValidationError.outOfRange(model: prefix, field: "context") }
            if entry.maxOutputTokens != nil { throw ValidationError.outOfRange(model: prefix, field: "maxOutput") }
            if entry.limitKind != nil { throw ValidationError.outOfRange(model: prefix, field: "limit") }
            families[prefix] = entry
        }
        let wireProviders = wire.providers ?? [:]
        guard wireProviders.count <= maxProviders else { throw ValidationError.tooManyProviders }
        var providers: [String: Provider] = [:]
        for (id, value) in wireProviders {
            guard (1...maxIDLength).contains(id.count), id.unicodeScalars.allSatisfy({ isProviderCharacter($0) }) else {
                throw ValidationError.invalidProvider(id)
            }
            providers[id] = try value.provider(id: id)
        }
        return ModelCatalogDocument(version: wire.version, models: models, families: families, providers: providers)
    }

    /// The lowercase last path component of a model name (`models/gemini-…`, `openai/gpt-oss-…`).
    static func normalized(_ model: String) -> String {
        let name = model.split(separator: "/").last.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
        // Aggregators write Claude versions with dots (`claude-sonnet-5.5`); the vendor's IDs use dashes.
        return name.hasPrefix("claude-") ? name.replacingOccurrences(of: ".", with: "-") : name
    }

    /// What the document's family prefixes say about `model`: the longest matching prefix among the
    /// families whose entry satisfies `states`.
    func family(for model: String, states: (Entry) -> Bool) -> Entry? {
        let name = Self.normalized(model)
        return families
            .filter { name.hasPrefix($0.key) && states($0.value) }
            .max { $0.key.count < $1.key.count }?
            .value
    }

    /// The list price for `model`: its exact entry's, else the longest matching family's.
    public func pricing(for model: String) -> Pricing? {
        entry(for: model)?.pricing ?? family(for: model, states: { $0.pricing != nil })?.pricing
    }

    /// The capabilities for `model` and whether they come from its own entry or from a family.
    func capabilities(for model: String) -> (entry: Entry, isFamily: Bool)? {
        func states(_ entry: Entry) -> Bool { entry.tools != nil || entry.reasoning != nil || entry.imageInput != nil }
        if let entry = entry(for: model), states(entry) { return (entry, false) }
        return family(for: model, states: states).map { ($0, true) }
    }

    /// The entry for `model`, matched like the bundled catalogs: the last path component, lowercased,
    /// exactly or as a documented date-shaped snapshot (`-yyyy-mm-dd`) of an exact entry.
    public func entry(for model: String) -> Entry? {
        let name = Self.normalized(model)
        guard !name.isEmpty else { return nil }
        if let entry = models[name] { return entry }
        guard name.count > 11 else { return nil }
        let suffix = String(name.suffix(11))
        guard suffix.range(of: #"^-\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil else { return nil }
        return models[String(name.dropLast(11))]
    }

    static func isVersion(_ value: String) -> Bool {
        value.range(of: #"^\d{4}-\d{2}-\d{2}$"#, options: .regularExpression) != nil
    }

    static func isProviderCharacter(_ scalar: Unicode.Scalar) -> Bool {
        ("a"..."z").contains(scalar) || ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar) || scalar == "-" || scalar == "_"
    }

    /// A model name as a provider lists it: it may carry a vendor path (`openai/gpt-oss-120b`).
    static func isListedName(_ value: String) -> Bool {
        (1...maxIDLength).contains(value.count)
            && value.unicodeScalars.allSatisfy { $0.value > 0x20 && $0.value < 0x7F }
    }

    static func isModelID(_ value: String) -> Bool {
        guard (1...maxIDLength).contains(value.count) else { return false }
        return value.unicodeScalars.allSatisfy { scalar in
            ("a"..."z").contains(scalar) || ("0"..."9").contains(scalar) || ".-_:".unicodeScalars.contains(scalar)
        }
    }

    private struct Wire: Decodable {
        let format: String
        let schema: Int
        let version: String
        let models: [String: WireEntry]
        let families: [String: WireEntry]?
        let providers: [String: WireProvider]?
    }

    private struct WireProvider: Decodable {
        let defaultModel: String?
        let fallbackModels: [String]?

        func provider(id: String) throws -> Provider {
            let fallback = fallbackModels ?? []
            guard fallback.count <= ModelCatalogDocument.maxProviderModels,
                  fallback.allSatisfy(ModelCatalogDocument.isListedName),
                  defaultModel.map(ModelCatalogDocument.isListedName) ?? true else {
                throw ValidationError.invalidProvider(id)
            }
            return Provider(defaultModel: defaultModel, fallbackModels: fallback)
        }
    }

    private struct WireEntry: Decodable {
        struct Price: Decodable {
            let input: Double
            let output: Double
            let cacheRead: Double?
            let cacheWrite: Double?
        }
        let context: Int?
        let maxOutput: Int?
        let limit: String?
        let tools: String?
        let reasoning: String?
        let imageInput: String?
        let price: Price?

        func entry(model: String) throws -> Entry {
            func fail(_ field: String) -> ValidationError { .outOfRange(model: model, field: field) }
            if let context, !ModelCatalogDocument.tokenRange.contains(context) { throw fail("context") }
            if let maxOutput {
                guard maxOutput >= 1, maxOutput <= (context ?? ModelCatalogDocument.tokenRange.upperBound) else {
                    throw fail("maxOutput")
                }
            }
            func parse<Value: RawRepresentable>(_ raw: String?, _ field: String) throws -> Value? where Value.RawValue == String {
                guard let raw else { return nil }
                guard let value = Value(rawValue: raw) else { throw fail(field) }
                return value
            }
            let pricing: Pricing? = try price.map { price in
                let read = price.cacheRead ?? 1, write = price.cacheWrite ?? 1
                guard ModelCatalogDocument.priceRange.contains(price.input), price.input.isFinite else { throw fail("price.input") }
                guard ModelCatalogDocument.priceRange.contains(price.output), price.output.isFinite else { throw fail("price.output") }
                guard ModelCatalogDocument.multiplierRange.contains(read) else { throw fail("price.cacheRead") }
                guard ModelCatalogDocument.multiplierRange.contains(write) else { throw fail("price.cacheWrite") }
                return Pricing(inputPerMillion: price.input, outputPerMillion: price.output, cacheRead: read, cacheWrite: write)
            }
            return Entry(contextTokens: context, maxOutputTokens: maxOutput, limitKind: try parse(limit, "limit"),
                         tools: try parse(tools, "tools"), reasoning: try parse(reasoning, "reasoning"),
                         imageInput: try parse(imageInput, "imageInput"), pricing: pricing)
        }
    }
}

/// The catalog document the process applies over the bundled catalogs, installed by the host once
/// it has one it trusts. Facts it states win; facts it leaves out fall back to the bundled ones.
public enum ModelCatalogOverlay {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var document: ModelCatalogDocument?
    }

    private static let box = Box()

    public static var current: ModelCatalogDocument? {
        box.lock.lock()
        defer { box.lock.unlock() }
        return box.document
    }

    /// Applies `document`, or removes the overlay with nil. A document older than the bundled
    /// catalogs or than the one already applied is refused (returns false), and so is one dated more
    /// than two days after `now`, which would otherwise shut out every later correction.
    @discardableResult
    public static func install(_ document: ModelCatalogDocument?, now: Date = Date()) -> Bool {
        box.lock.lock()
        defer { box.lock.unlock() }
        guard let document else {
            box.document = nil
            return true
        }
        guard document.version >= ModelCatalogDocument.bundledVersion,
              document.version >= box.document?.version ?? "",
              document.version <= latestAcceptableVersion(now: now) else { return false }
        box.document = document
        return true
    }

    static func latestAcceptableVersion(now: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: now.addingTimeInterval(2 * 24 * 60 * 60))
    }

    /// The applied entry for `model` with the document's provenance, if any.
    public static func entry(for model: String) -> (entry: ModelCatalogDocument.Entry, provenance: String)? {
        guard let document = current, let entry = document.entry(for: model) else { return nil }
        return (entry, document.provenance)
    }
}

/// Reads that combine the installed overlay with the bundled catalog.
public enum ModelCatalog {
    /// The list price for `model`: an installed remote catalog's exact entry, else the bundled
    /// catalog's exact entry, else the bundled family whose prefix is the longest match.
    public static func pricing(for model: String) -> ModelCatalogDocument.Pricing? {
        ModelCatalogOverlay.entry(for: model)?.entry.pricing ?? ModelCatalogDocument.bundled.pricing(for: model)
    }

    /// A built-in provider's default model and fallback names, keyed by the provider's identifier.
    public static func provider(_ id: String) -> ModelCatalogDocument.Provider? {
        ModelCatalogDocument.bundled.providers[id]
    }
}
