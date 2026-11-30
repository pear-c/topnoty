import ClaudeProtocol
import Foundation
import Testing

@Suite struct JSONValueTests {
    @Test func preservesMemberOrderAndNumberLexemes() throws {
        let text = #"{"z":1,"a":[1.50,-0,2e10,true,null],"m":{"y":"x"}}"#
        #expect(try JSONValue.parse(text).compactText() == text)
    }

    @Test func prettyTextMatchesJavaScriptStringify() throws {
        let value = try JSONValue.parse(#"{"a":[],"b":{},"c":[1,{"d":"e"}],"f":"g"}"#)
        let expected = """
            {
              "a": [],
              "b": {},
              "c": [
                1,
                {
                  "d": "e"
                }
              ],
              "f": "g"
            }
            """
        #expect(value.prettyText() == expected)
    }

    @Test func escapesRoundTrip() throws {
        let original = JSONValue.string("q\" b\\ n\n t\t c\u{1} 한글 😀 /")
        let text = original.compactText()
        #expect(text == #""q\" b\\ n\n t\t c\u0001 한글 😀 /""#)
        #expect(try JSONValue.parse(text) == original)
        #expect(try JSONValue.parse(#""\ud83d\ude00\u00e9\/""#) == .string("😀é/"))
    }

    @Test(arguments: [
        "", "{", "{\"a\"}", "[1,]", "01", "1.", "-", "\"\\x\"", "\"\\ud83d\"", "{} x", "tru",
        "\"a\u{01}\"",
    ])
    func rejectsMalformed(_ text: String) {
        #expect(throws: JSONParseError.self) { try JSONValue.parse(text) }
    }

    @Test func rejectsDeepNesting() {
        let text = String(repeating: "[", count: 300) + String(repeating: "]", count: 300)
        #expect(throws: JSONParseError.tooDeep) { try JSONValue.parse(text) }
    }

    @Test func settingReplacesInPlaceOrAppends() {
        let value = JSONValue.object(["a": .integer(1), "b": .integer(2)])
        #expect(value.setting("a", to: .null).compactText() == #"{"a":null,"b":2}"#)
        #expect(value.setting("c", to: .null).compactText() == #"{"a":1,"b":2,"c":null}"#)
        #expect(value.removing("a").compactText() == #"{"b":2}"#)
    }
}

@Suite struct MessageTests {
    @Test func hookMessageRoundTrips() throws {
        let payload = JSONValue.object(["hook_event_name": .string("PermissionRequest")])
        let message = HookMessage(kind: .permission, id: "abc", payload: payload)
        let line = message.encodedLine()
        #expect(line.last == UInt8(ascii: "\n"))
        #expect(line.filter { $0 == UInt8(ascii: "\n") }.count == 1)
        #expect(try HookMessage.decode(line: line) == message)
        #expect(
            String(decoding: line, as: UTF8.self)
                == #"{"v":1,"kind":"permission","id":"abc","payload":{"hook_event_name":"PermissionRequest"}}"#
                + "\n")
    }

    @Test func cancelCarriesNoPayload() throws {
        let line = HookMessage(kind: .cancel, id: "abc", payload: nil).encodedLine()
        #expect(
            String(decoding: line, as: UTF8.self) == #"{"v":1,"kind":"cancel","id":"abc"}"# + "\n")
        #expect(try HookMessage.decode(line: line).payload == nil)
    }

    @Test(arguments: [Decision.allow, .deny])
    func replyRoundTrips(_ decision: Decision) throws {
        let reply = HookReply(id: "abc", decision: decision)
        #expect(try HookReply.decode(line: reply.encodedLine()) == reply)
    }

    @Test(arguments: [
        #"{"v":2,"id":"a","decision":"allow"}"#,
        #"{"v":1,"decision":"allow"}"#,
        #"{"v":1,"id":"","decision":"allow"}"#,
        #"{"v":1,"id":"a","decision":"ask"}"#,
        #"{"v":1,"id":"a"}"#,
        #"[1]"#,
        "not json",
    ])
    func replyRejectsInvalid(_ text: String) {
        #expect(throws: MessageError.self) { try HookReply.decode(line: Array(text.utf8)) }
    }

    @Test(arguments: [
        #"{"v":1,"kind":"permission","id":"a"}"#,
        #"{"v":1,"kind":"event","id":"a","payload":[]}"#,
        #"{"v":1,"kind":"other","id":"a","payload":{}}"#,
        #"{"kind":"event","id":"a","payload":{}}"#,
    ])
    func messageRejectsInvalid(_ text: String) {
        #expect(throws: MessageError.self) { try HookMessage.decode(line: Array(text.utf8)) }
    }

    @Test func permissionOutputIsBareDecision() throws {
        let allow = String(decoding: PermissionOutput.render(.allow), as: UTF8.self)
        #expect(
            allow
                == #"{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}"#
                + "\n")
        let deny = try JSONValue.parse(PermissionOutput.render(.deny).dropLast())
        #expect(deny["hookSpecificOutput"]?["decision"]?.members?.map(\.key) == ["behavior"])
        #expect(deny["hookSpecificOutput"]?["decision"]?["behavior"] == .string("deny"))
    }

    @Test func socketPathIsUnderApplicationSupport() {
        let url = BridgePaths.socketURL(home: URL(fileURLWithPath: "/Users/me"))
        #expect(
            url.path(percentEncoded: false)
                == "/Users/me/Library/Application Support/TopNoty/bridge.sock")
    }

    @Test func hookTimeoutOutlastsWait() {
        #expect(
            TimeInterval(ClaudeProtocol.permissionHookTimeoutSeconds)
                > ClaudeProtocol.permissionWaitSeconds)
    }
}
