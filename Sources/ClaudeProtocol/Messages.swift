import Foundation

public enum MessageKind: String, Sendable {
    /// `status` carries a trimmed statusLine payload (`StatusLine.trimmed`), not hook stdin.
    case permission, event, cancel, status
}

public enum Decision: String, Sendable {
    case allow, deny
}

public enum MessageError: Error, Equatable {
    case notJSON
    case unsupportedVersion
    case missingField(String)
    case invalidField(String)
}

/// hook → app. `payload` is the hook's stdin, unchanged; `cancel` carries none.
public struct HookMessage: Sendable, Equatable {
    public let kind: MessageKind
    public let id: String
    public let payload: JSONValue?

    public init(kind: MessageKind, id: String, payload: JSONValue?) {
        self.kind = kind
        self.id = id
        self.payload = payload
    }

    public func encodedLine() -> Data {
        var fields: [JSONMember] = [
            JSONMember("v", .integer(ClaudeProtocol.version)),
            JSONMember("kind", .string(kind.rawValue)),
            JSONMember("id", .string(id)),
        ]
        if let payload { fields.append(JSONMember("payload", payload)) }
        return Data((JSONValue.object(fields).compactText() + "\n").utf8)
    }

    public static func decode(line: some Collection<UInt8>) throws -> HookMessage {
        let value = try MessageFields.parseVersioned(line)
        let id = try MessageFields.id(in: value)
        guard let kindText = value["kind"]?.stringValue else {
            throw MessageError.missingField("kind")
        }
        guard let kind = MessageKind(rawValue: kindText) else {
            throw MessageError.invalidField("kind")
        }
        let payload = value["payload"]
        if kind != .cancel, payload?.members == nil {
            throw MessageError.invalidField("payload")
        }
        return HookMessage(kind: kind, id: id, payload: kind == .cancel ? nil : payload)
    }
}

/// app → hook, only for `permission`. No reply means pass.
public struct HookReply: Sendable, Equatable {
    public let id: String
    public let decision: Decision

    public init(id: String, decision: Decision) {
        self.id = id
        self.decision = decision
    }

    public func encodedLine() -> Data {
        let value = JSONValue.object([
            "v": .integer(ClaudeProtocol.version),
            "id": .string(id),
            "decision": .string(decision.rawValue),
        ])
        return Data((value.compactText() + "\n").utf8)
    }

    public static func decode(line: some Collection<UInt8>) throws -> HookReply {
        let value = try MessageFields.parseVersioned(line)
        let id = try MessageFields.id(in: value)
        guard let decisionText = value["decision"]?.stringValue else {
            throw MessageError.missingField("decision")
        }
        guard let decision = Decision(rawValue: decisionText) else {
            throw MessageError.invalidField("decision")
        }
        return HookReply(id: id, decision: decision)
    }
}

private enum MessageFields {
    static func parseVersioned(_ line: some Collection<UInt8>) throws -> JSONValue {
        var trimmed = Array(line)
        if trimmed.last == UInt8(ascii: "\n") { trimmed.removeLast() }
        guard let value = try? JSONValue.parse(trimmed), value.members != nil else {
            throw MessageError.notJSON
        }
        guard value["v"] == JSONValue.integer(ClaudeProtocol.version) else {
            throw MessageError.unsupportedVersion
        }
        return value
    }

    static func id(in value: JSONValue) throws -> String {
        guard let id = value["id"]?.stringValue else { throw MessageError.missingField("id") }
        guard !id.isEmpty, id.count <= ClaudeProtocol.maximumIDLength else {
            throw MessageError.invalidField("id")
        }
        return id
    }
}

/// The only stdout `topnoty-hook` ever prints: a bare allow or deny for one request.
public enum PermissionOutput {
    public static func render(_ decision: Decision) -> Data {
        let value = JSONValue.object([
            "hookSpecificOutput": .object([
                "hookEventName": .string(HookEventName.permissionRequest.rawValue),
                "decision": .object(["behavior": .string(decision.rawValue)]),
            ])
        ])
        return Data((value.compactText() + "\n").utf8)
    }
}
