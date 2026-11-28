import Foundation
import Testing
@testable import MyThingLinkKit

// Checks phone/protocol/frames/ against `Examples`. The Rust side tests against the
// same files. To rewrite them after a deliberate wire change:
//   REGENERATE_FRAMES=1 swift test --filter GoldenFrames

private let framesDir = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // MyThingLinkKitTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // MyThingLinkKit
    .deletingLastPathComponent() // phone
    .appendingPathComponent("protocol/frames")

private let regenerate = ProcessInfo.processInfo.environment["REGENERATE_FRAMES"] == "1"

/// One chunk per line as hex, header and payload separated by a space. `#` lines are comments.
private func hexFile(name: String, seq: UInt8, message: Message) throws -> String {
    let payload = try Codec.encode(message)
    let chunks = try Framing.chunks(type: message.typeCode, seq: seq, payload: payload, maxValue: Examples.maxValue)
    let hex = { (d: Data) in d.map { String(format: "%02x", $0) }.joined() }
    var lines = [String(format: "# %@: type 0x%02x (%@), seq %d, total_len %d, max_value %d, %d chunks",
                        name, message.typeCode, MessageType.name(for: message.typeCode), seq, payload.count,
                        Examples.maxValue, chunks.count)]
    lines += chunks.map { hex($0.prefix(4)) + ($0.count > 4 ? " " + hex($0.dropFirst(4)) : "") }
    return lines.joined(separator: "\n") + "\n"
}

/// Human-readable envelope: the body is the payload JSON, pretty-printed.
private func jsonFile(seq: UInt8, message: Message) throws -> String {
    let body = try JSONSerialization.jsonObject(with: Codec.encode(message))
    let envelope: [String: Any] = [
        "type": MessageType.name(for: message.typeCode),
        "type_code": Int(message.typeCode),
        "seq": Int(seq),
        "max_value": Examples.maxValue,
        "body": body,
    ]
    let data = try JSONSerialization.data(withJSONObject: envelope,
                                          options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return String(decoding: data, as: UTF8.self) + "\n"
}

private func parseHex(_ text: String) -> [Data] {
    text.split(separator: "\n").filter { !$0.hasPrefix("#") }.map { line in
        let digits = Array(line.filter { !$0.isWhitespace })
        return Data(stride(from: 0, to: digits.count, by: 2).map { UInt8(String(digits[$0...$0 + 1]), radix: 16)! })
    }
}

@Suite struct GoldenFrames {
    @Test(arguments: Examples.all.map(\.name))
    func example(name: String) throws {
        let (_, seq, message) = Examples.all.first { $0.name == name }!
        let hexURL = framesDir.appendingPathComponent("\(name).hex")
        let jsonURL = framesDir.appendingPathComponent("\(name).json")
        let expectedHex = try hexFile(name: name, seq: seq, message: message)
        let expectedJSON = try jsonFile(seq: seq, message: message)

        if regenerate {
            try expectedHex.write(to: hexURL, atomically: true, encoding: .utf8)
            try expectedJSON.write(to: jsonURL, atomically: true, encoding: .utf8)
        }

        // Encoding matches the committed bytes.
        let hex = try String(contentsOf: hexURL, encoding: .utf8)
        #expect(hex == expectedHex, "\(name).hex is stale; see REGENERATE_FRAMES")

        // Decoding the committed bytes gives the message back.
        var receiver = MessageReceiver()
        let outputs = parseHex(hex).compactMap { receiver.push($0) }
        #expect(outputs == [.message(seq: seq, message)])

        // The .json body decodes to the same message.
        let envelope = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: jsonURL)) as? [String: Any])
        let body = try JSONSerialization.data(withJSONObject: try #require(envelope["body"]))
        #expect(try Codec.decode(type: UInt8(envelope["type_code"] as! Int), payload: body) == message)
        #expect(envelope["seq"] as? Int == Int(seq))

        // Example hashes are real, so the Rust side can trust them.
        if case .calendar(let c) = message { #expect(c.hashIsValid) }
        if case .config(let c) = message { #expect(c.hashIsValid) }
    }

    @Test func everyMessageTypeHasAnExample() {
        let covered = Set(Examples.all.map(\.message.typeCode))
        #expect(covered == Set(MessageType.allCases.map(\.rawValue)))
    }

    // Skipped while regenerating: tests run in parallel, so files may not be written yet.
    @Test(.disabled(if: regenerate)) func noStrayFiles() throws {
        let expected = Set(Examples.all.flatMap { ["\($0.name).hex", "\($0.name).json"] })
        let present = Set(try FileManager.default.contentsOfDirectory(atPath: framesDir.path)
            .filter { $0.hasSuffix(".hex") || $0.hasSuffix(".json") })
        #expect(present == expected)
    }
}
