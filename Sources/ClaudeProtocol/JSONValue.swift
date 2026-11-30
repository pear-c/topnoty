/// JSON value that keeps object member order and number lexemes, so a settings file can be
/// edited and written back without reordering what its owner wrote.
public enum JSONValue: Sendable, Hashable {
    case null
    case bool(Bool)
    case number(String)
    case string(String)
    case array([JSONValue])
    case object([JSONMember])

    public subscript(key: String) -> JSONValue? {
        guard case .object(let members) = self else { return nil }
        return members.last { $0.key == key }?.value
    }

    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    public var arrayValue: [JSONValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    public var members: [JSONMember]? {
        if case .object(let value) = self { return value }
        return nil
    }

    /// Replaces the member in place when the key exists, otherwise appends it.
    public func setting(_ key: String, to value: JSONValue) -> JSONValue {
        guard let members else { return self }
        guard members.contains(where: { $0.key == key }) else {
            return .object(members + [JSONMember(key, value)])
        }
        return .object(members.map { $0.key == key ? JSONMember(key, value) : $0 })
    }

    public func removing(_ key: String) -> JSONValue {
        guard let members else { return self }
        return .object(members.filter { $0.key != key })
    }
}

public struct JSONMember: Sendable, Hashable {
    public let key: String
    public let value: JSONValue

    public init(_ key: String, _ value: JSONValue) {
        self.key = key
        self.value = value
    }
}

extension JSONValue {
    public static func object(_ pairs: KeyValuePairs<String, JSONValue>) -> JSONValue {
        .object(pairs.map { JSONMember($0.key, $0.value) })
    }

    public static func integer(_ value: Int) -> JSONValue {
        .number(String(value))
    }
}
