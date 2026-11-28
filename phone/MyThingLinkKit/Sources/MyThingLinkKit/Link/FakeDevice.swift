import Foundation
import Observation

/// Simulated my-thing: stores what the phone sends, acks it, and sends device
/// messages on demand. Uses the same framing code from the device side, so every
/// fake round trip exercises the codec in both directions.
@MainActor @Observable
public final class FakeDevice {
    public var firmware = "0.1.0-fake"
    /// Send `Hello` as soon as the link comes up, like the real device.
    public var autoHello = true

    // What the device has stored, like `/var/lib/pomodoro/` on the real one.
    public private(set) var configHash: String?
    public private(set) var calendarHash: String?
    public private(set) var config: DeviceConfig?
    public private(set) var calendar: CalendarSnapshot?
    public private(set) var time: TimeSync?
    /// Every decoded message from the phone, newest last (capped).
    public private(set) var received: [Message] = []
    /// Seq the next device message will carry.
    public var nextSeq: UInt8 { sender.nextSeq }

    @ObservationIgnored var transmit: ((Data) -> Void)?
    @ObservationIgnored private var sender = MessageSender()
    @ObservationIgnored private var receiver = MessageReceiver()
    @ObservationIgnored private var maxValue = 20
    @ObservationIgnored private let now: () -> Date

    public init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    // MARK: device messages

    public func sendHello() {
        send(.hello(Hello(firmware: firmware, configHash: configHash, calendarHash: calendarHash,
                          lastTimeSync: time?.utc)))
    }

    public func sendSyncRequest(_ want: [SyncItem]) {
        send(.syncRequest(SyncRequest(want: want)))
    }

    /// With `ends_at`, as when the device has had a `Time`.
    public func sendPomodoroStarted(seconds: Int, phase: PomodoroPhase = .focus) {
        let event: PomodoroEvent = phase == .break ? .breakStarted : .started
        send(.pomodoro(PomodoroUpdate(event: event, phase: phase, endsAt: epoch(now()) + Int64(seconds))))
    }

    /// With `remaining_s`, as when the device has had no `Time` since boot.
    public func sendPomodoroStartedWithoutTime(seconds: Int, phase: PomodoroPhase = .focus) {
        let event: PomodoroEvent = phase == .break ? .breakStarted : .started
        send(.pomodoro(PomodoroUpdate(event: event, phase: phase, remainingS: seconds)))
    }

    public func sendPomodoro(_ event: PomodoroEvent, phase: PomodoroPhase = .focus) {
        send(.pomodoro(PomodoroUpdate(event: event, phase: phase)))
    }

    public func send(_ message: Message) {
        guard let (_, chunks) = try? sender.encode(message, maxValue: maxValue) else { return }
        chunks.forEach { transmit?($0) }
    }

    // MARK: faults

    /// A well-formed frame of a type the phone doesn't know.
    public func sendUnknownType() {
        let seq = sender.nextSeq
        sender = MessageSender(firstSeq: seq &+ 1)
        let chunks = (try? Framing.chunks(type: 0x42, seq: seq, payload: Data(#"{"from":"the future"}"#.utf8),
                                          maxValue: maxValue)) ?? []
        chunks.forEach { transmit?($0) }
    }

    /// A chunk too short to have a header.
    public func sendGarbageChunk() {
        transmit?(Data([0xFF, 0x00]))
    }

    /// A known type whose JSON doesn't match.
    public func sendBadJSON() {
        let seq = sender.nextSeq
        sender = MessageSender(firstSeq: seq &+ 1)
        let chunks = (try? Framing.chunks(type: MessageType.syncRequest.rawValue, seq: seq,
                                          payload: Data(#"{"wants":"everything"}"#.utf8), maxValue: maxValue)) ?? []
        chunks.forEach { transmit?($0) }
    }

    /// Like a fresh install: next `Hello` has no hashes.
    public func forgetStoredData() {
        configHash = nil
        calendarHash = nil
        config = nil
        calendar = nil
        time = nil
    }

    public func clearReceived() { received.removeAll() }

    // MARK: link side (called by FakeLink)

    func connected(maxValue: Int) {
        self.maxValue = maxValue
        receiver = MessageReceiver()
        if autoHello { sendHello() }
    }

    func disconnected() {
        receiver = MessageReceiver()
    }

    func receive(_ chunk: Data) {
        switch receiver.push(chunk) {
        case nil:
            return
        case .failed(let seq, let error)?:
            send(.error(ErrorReport(seq: seq, code: error.code, message: String(describing: error))))
        case .message(let seq, let message)?:
            received.append(message)
            if received.count > 200 { received.removeFirst(received.count - 200) }
            store(message)
            switch message {
            case .ack, .error, .unknown: break
            default: send(.ack(Ack(seq: seq)))
            }
        }
    }

    private func store(_ message: Message) {
        switch message {
        case .time(let t): time = t
        case .calendar(let c): calendar = c; calendarHash = c.hash
        case .config(let c): config = c.config; configHash = c.hash
        default: break
        }
    }

    private func epoch(_ date: Date) -> Int64 { Int64(date.timeIntervalSince1970.rounded(.down)) }
}
