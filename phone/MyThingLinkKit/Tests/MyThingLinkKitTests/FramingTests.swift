import Foundation
import Testing
@testable import MyThingLinkKit

private func payload(_ n: Int) -> Data { Data((0..<n).map { UInt8($0 % 251) }) }

private func reassemble(_ chunks: [Data]) throws -> RawMessage? {
    var r = Reassembler()
    var out: RawMessage?
    for (i, c) in chunks.enumerated() {
        out = try r.push(c)
        if i < chunks.count - 1 { #expect(out == nil) }
    }
    return out
}

@Test func headerLayout() throws {
    let chunks = try Framing.chunks(type: 0x11, seq: 7, payload: payload(0x0102), maxValue: 512)
    #expect(chunks.count == 1)
    #expect(Array(chunks[0].prefix(4)) == [0x11, 7, 0x02, 0x01]) // total_len little-endian
}

// maxValue 20 = MTU 23 (minimum), 182 = MTU 185 (typical iPhone), 512 = attribute max.
@Test(arguments: [20, 182, 512])
func splitAndReassemble(maxValue: Int) throws {
    let step = maxValue - 4
    for size in [0, 1, step - 1, step, step + 1, 3 * step, 3 * step + 1, 20_000, Framing.maxPayload] {
        let data = payload(size)
        let chunks = try Framing.chunks(type: 0x11, seq: 3, payload: data, maxValue: maxValue)
        #expect(chunks.count == max(1, (size + step - 1) / step), "size \(size)")
        #expect(chunks.allSatisfy { $0.count <= maxValue })
        #expect(try reassemble(chunks) == RawMessage(type: 0x11, seq: 3, payload: data), "size \(size)")
    }
}

@Test func emptyPayloadIsOneHeaderOnlyChunk() throws {
    let chunks = try Framing.chunks(type: 0x7E, seq: 1, payload: Data(), maxValue: 20)
    #expect(chunks == [Data([0x7E, 1, 0, 0])])
    var r = Reassembler()
    #expect(try r.push(chunks[0]) == RawMessage(type: 0x7E, seq: 1, payload: Data()))
}

@Test func maxValueAboveAttributeLimitIsClamped() throws {
    let chunks = try Framing.chunks(type: 1, seq: 0, payload: payload(2000), maxValue: 4096)
    #expect(chunks.allSatisfy { $0.count <= 512 })
}

@Test func slicedInputIsHandled() throws {
    // Data slices keep their parent's indices; make sure neither side assumes 0-based.
    let big = payload(100)
    let slice = big[37..<77]
    let chunks = try Framing.chunks(type: 1, seq: 0, payload: slice, maxValue: 20)
    let shifted = chunks.map { (Data([0xAA]) + $0)[1...] }
    #expect(try reassemble(shifted.map { $0 })?.payload == Data(slice))
}

@Test func tooLargeAndTooSmallAreErrors() {
    #expect(throws: ProtocolError.payloadTooLarge(Framing.maxPayload + 1)) {
        try Framing.chunks(type: 1, seq: 0, payload: payload(Framing.maxPayload + 1), maxValue: 512)
    }
    #expect(throws: ProtocolError.invalidMaxValue(4)) {
        try Framing.chunks(type: 1, seq: 0, payload: payload(1), maxValue: 4)
    }
}

// MARK: reassembly edge cases

@Test func newMessageMidwayDropsTheOldOne() throws {
    let a = try Framing.chunks(type: 0x11, seq: 1, payload: payload(100), maxValue: 20)
    let b = try Framing.chunks(type: 0x10, seq: 2, payload: payload(30), maxValue: 20)
    var r = Reassembler()
    for c in a.prefix(3) { #expect(try r.push(c) == nil) }
    #expect(try r.push(b[0]) == nil)
    #expect(try r.push(b[1]) == RawMessage(type: 0x10, seq: 2, payload: payload(30)))
    // The rest of `a` alone can't complete it.
    var out: RawMessage?
    for c in a.dropFirst(3) { out = try r.push(c) }
    #expect(out == nil)
}

@Test func shortChunkIsAnErrorAndStateRecovers() throws {
    var r = Reassembler()
    let first = try Framing.chunks(type: 0x11, seq: 1, payload: payload(40), maxValue: 20)
    _ = try r.push(first[0])
    #expect(throws: ProtocolError.chunkTooShort(3)) { try r.push(Data([1, 2, 3])) }
    let next = try Framing.chunks(type: 0x10, seq: 2, payload: payload(5), maxValue: 20)
    #expect(try r.push(next[0]) == RawMessage(type: 0x10, seq: 2, payload: payload(5)))
}

@Test func overflowIsAnError() throws {
    var r = Reassembler()
    // Claims 3 bytes, carries 5.
    #expect(throws: ProtocolError.chunkOverflow(totalLen: 3, received: 5)) {
        try r.push(Data([0x10, 0, 3, 0, 1, 2, 3, 4, 5]))
    }
}

@Test func seqWraps() throws {
    var s = MessageSender(firstSeq: 254)
    let seqs = try (0..<3).map { _ in try s.encode(.ack(Ack(seq: 0)), maxValue: 20).seq }
    #expect(seqs == [254, 255, 0])
}

// MARK: sender + receiver

@Test func receiverDecodesAndReportsErrors() throws {
    var sender = MessageSender()
    var receiver = MessageReceiver()

    let sent = Message.syncRequest(SyncRequest(want: [.calendar]))
    let (seq, chunks) = try sender.encode(sent, maxValue: 20)
    var outputs = chunks.compactMap { receiver.push($0) }
    #expect(outputs == [.message(seq: seq, sent)])

    // Unknown type: reassembled, handed up as .unknown for the caller to ignore.
    let unknown = try Framing.chunks(type: 0x42, seq: 9, payload: payload(30), maxValue: 20)
    outputs = unknown.compactMap { receiver.push($0) }
    #expect(outputs == [.message(seq: 9, .unknown(type: 0x42, payload: payload(30)))])

    // Bad JSON in a known type.
    let bad = try Framing.chunks(type: MessageType.time.rawValue, seq: 10, payload: Data("{}".utf8), maxValue: 20)
    guard case .failed(10, .badJSON)? = receiver.push(bad[0]) else { Issue.record("expected badJSON"); return }

    // Garbage chunk.
    #expect(receiver.push(Data([0xFF])) == .failed(seq: nil, .chunkTooShort(1)))
}

@Test func hundredEventCalendarFitsAndSurvivesMinimumMTU() throws {
    let snapshot = CalendarSnapshot(generatedAt: 0, windowStart: 0, windowEnd: 604_800,
                                    events: (0..<100).map(Examples.event))
    let message = Message.calendar(snapshot)
    let size = try Codec.encode(message).count
    #expect(size < Framing.maxPayload / 2, "100 events = \(size) bytes")

    var sender = MessageSender()
    var receiver = MessageReceiver()
    let (seq, chunks) = try sender.encode(message, maxValue: 20)
    #expect(chunks.compactMap { receiver.push($0) } == [.message(seq: seq, message)])
}
