import Foundation
import Testing
@testable import MyThingLinkKit

private func json(_ m: Message) throws -> String {
    String(decoding: try Codec.encode(m), as: UTF8.self)
}

private func decode(_ type: MessageType, _ text: String) throws -> Message {
    try Codec.decode(type: type.rawValue, payload: Data(text.utf8))
}

@Test(arguments: Examples.all.map(\.message))
func roundTrip(_ message: Message) throws {
    #expect(try Codec.decode(type: message.typeCode, payload: Codec.encode(message)) == message)
}

@Test func keysAreSnakeCase() throws {
    let t = try json(.time(TimeSync(utc: 1, offsetS: 3600, zone: "UTC", nextDstChange: 2, nextOffsetS: 7200)))
    #expect(t == #"{"next_dst_change":2,"next_offset_s":7200,"offset_s":3600,"utc":1,"zone":"UTC"}"#)
    let c = try json(.config(ConfigUpdate(config: .defaults)))
    #expect(c.contains(#""clock_24h":true"#))
    #expect(c.contains(#""lock_grace_s":60"#))
    #expect(c.contains(#""focus_min":25"#))
    #expect(try json(.hello(Hello(firmware: "x"))).contains(#""protocol":1"#))
}

@Test func absentOptionalsAreOmitted() throws {
    #expect(try json(.hello(Hello(firmware: "0.1.0"))) == #"{"firmware":"0.1.0","protocol":1}"#)
}

@Test func nullOptionalsAreAccepted() throws {
    let m = try decode(.hello, #"{"protocol":1,"firmware":"0.1.0","config_hash":null,"calendar_hash":null,"last_time_sync":null}"#)
    #expect(m == .hello(Hello(firmware: "0.1.0")))
}

@Test func unknownKeysAreIgnored() throws {
    let m = try decode(.syncRequest, #"{"want":["time"],"added_in_v2":{"x":1}}"#)
    #expect(m == .syncRequest(SyncRequest(want: [.time])))
}

@Test func unknownEnumValuesRoundTrip() throws {
    let m = try decode(.syncRequest, #"{"want":["time","weather"]}"#)
    #expect(m == .syncRequest(SyncRequest(want: [.time, SyncItem(rawValue: "weather")])))
    let p = try decode(.pomodoro, #"{"event":"snoozed"}"#)
    #expect(p == .pomodoro(PomodoroUpdate(event: PomodoroEvent(rawValue: "snoozed"))))
}

@Test func unknownTypeKeepsPayload() throws {
    let m = try Codec.decode(type: 0x42, payload: Data("not even json".utf8))
    #expect(m == .unknown(type: 0x42, payload: Data("not even json".utf8)))
}

@Test func badJSONIsAnError() {
    #expect(throws: ProtocolError.self) { try decode(.syncRequest, #"{"wants":["time"]}"#) }
    #expect(throws: ProtocolError.self) { try decode(.time, "{") }
    #expect(throws: ProtocolError.self) { try decode(.ack, "") }
}

@Test func nonASCIIIsSentAsUTF8() throws {
    let text = try json(.calendar(Examples.calendar))
    #expect(text.contains("Café met Zoë ☕"))
}

// MARK: hashes

@Test func hashIs16HexChars() {
    let h = ConfigUpdate(config: .defaults).hash
    #expect(h.count == 16)
    #expect(h.allSatisfy { $0.isHexDigit && !$0.isUppercase })
}

@Test func calendarHashIgnoresGeneratedAt() {
    let a = Examples.calendar
    let b = CalendarSnapshot(generatedAt: a.generatedAt + 900, windowStart: a.windowStart,
                             windowEnd: a.windowEnd, events: a.events)
    #expect(a.hash == b.hash)
}

@Test func calendarHashTracksContent() {
    let a = Examples.calendar
    var events = a.events
    events[0].title = "Standup (moved)"
    let b = CalendarSnapshot(generatedAt: a.generatedAt, windowStart: a.windowStart, windowEnd: a.windowEnd, events: events)
    let c = CalendarSnapshot(generatedAt: a.generatedAt, windowStart: a.windowStart + 1, windowEnd: a.windowEnd, events: a.events)
    #expect(a.hash != b.hash)
    #expect(a.hash != c.hash)
    #expect(a.hashIsValid && b.hashIsValid)
}

@Test func configHashTracksContent() {
    var other = DeviceConfig.defaults
    other.lockGraceS = 90
    #expect(ConfigUpdate(config: .defaults).hash == ConfigUpdate(config: .defaults).hash)
    #expect(ConfigUpdate(config: .defaults).hash != ConfigUpdate(config: other).hash)
}

@Test func decodedHashIsCheckable() throws {
    guard case .config(var c) = try decode(.config, try json(.config(ConfigUpdate(config: .defaults)))) else {
        Issue.record("not a config"); return
    }
    #expect(c.hashIsValid)
    c.config.brightness = 10
    #expect(!c.hashIsValid)
}
