// The extraction logs through the app's `os.Logger` wrapper; here its messages are accepted and dropped.
public enum LogPrivacy { case `public`, `private` }

public struct LogText: ExpressibleByStringInterpolation {
    public struct StringInterpolation: StringInterpolationProtocol {
        public init(literalCapacity: Int, interpolationCount: Int) {}
        public mutating func appendLiteral(_ literal: String) {}
        public mutating func appendInterpolation<T>(_ value: T, privacy: LogPrivacy = .private) {}
    }
    public init(stringLiteral value: String) {}
    public init(stringInterpolation: StringInterpolation) {}
}

public struct DroppedLog: Sendable {
    public var atNotice: Self { self }
    public var atError: Self { self }
    public func notice(_ message: LogText) {}
    public func error(_ message: LogText) {}
}

public enum AppLog { public static let knowledge = DroppedLog() }
