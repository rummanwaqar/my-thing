import Foundation
import Observation

/// The phone's side of the protocol: framing, acks, and what to send when. The only
/// place with link behaviour; views and platform adapters just feed it and read it.
@MainActor @Observable
public final class PhoneController {
    /// Where outgoing content comes from. Platform adapters fill these in.
    public struct Sources {
        public var time: @MainActor () -> TimeSync
        public var calendar: @MainActor () -> CalendarSnapshot
        public var config: @MainActor () -> DeviceConfig

        public init(time: @escaping @MainActor () -> TimeSync,
                    calendar: @escaping @MainActor () -> CalendarSnapshot,
                    config: @escaping @MainActor () -> DeviceConfig) {
            self.time = time
            self.calendar = calendar
            self.config = config
        }
    }

    public private(set) var linkState: LinkState
    /// The last `Hello`, kept after disconnect.
    public private(set) var device: Hello?
    /// What the device holds as far as the phone knows: from `Hello`, then from acks.
    public private(set) var deviceConfigHash: String?
    public private(set) var deviceCalendarHash: String?
    /// By type code.
    public private(set) var lastSent: [UInt8: Date] = [:]
    public private(set) var lastAcked: [UInt8: Date] = [:]
    public private(set) var lastError: String?
    public private(set) var log: [FrameLogEntry] = []
    public var awaitingAck: Int { pending.count }

    /// Pomodoro events from the device; the app passes them to `PomodoroAlerts`.
    @ObservationIgnored public var onPomodoro: (@MainActor (PomodoroUpdate) -> Void)?

    public static let logLimit = 500

    @ObservationIgnored private let link: any Link
    @ObservationIgnored private let sources: Sources
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var sender = MessageSender()
    @ObservationIgnored private var receiver = MessageReceiver()
    @ObservationIgnored private var chunksIn = 0
    @ObservationIgnored private var nextLogID = 0
    private var pending: [UInt8: Pending] = [:]

    private struct Pending {
        var type: UInt8
        /// For Calendar/Config: becomes the device's hash once acked.
        var hash: String?
    }

    public init(link: any Link, sources: Sources, now: @escaping () -> Date = Date.init) {
        self.link = link
        self.sources = sources
        self.now = now
        self.linkState = link.state
        link.onState = { [weak self] in self?.linkChanged($0) }
        link.onReceive = { [weak self] in self?.received($0) }
    }

    // MARK: actions

    public func connect() { link.connect() }
    public func disconnect() { link.disconnect() }

    public func clearLog() { log.removeAll() }
    public func clearError() { lastError = nil }

    /// Call when the calendar or config changed: sends whatever the device doesn't have.
    public func pushIfChanged() {
        guard linkState.isConnected else { return }
        let config = ConfigUpdate(config: sources.config())
        if config.hash != deviceConfigHash { send(.config(config)) }
        let calendar = sources.calendar()
        if calendar.hash != deviceCalendarHash { send(.calendar(calendar)) }
    }

    public func send(_ message: Message) {
        guard let maxValue = linkState.maxValue else {
            note(.problem, "Not sent, not connected: \(MessageType.name(for: message.typeCode))")
            return
        }
        let seq: UInt8, chunks: [Data], payload: Data
        do {
            payload = try Codec.encode(message)
            (seq, chunks) = try sender.encode(message, maxValue: maxValue)
        } catch {
            fail("Encoding \(MessageType.name(for: message.typeCode)) failed: \(error)")
            return
        }
        switch message {
        case .ack, .error: break
        case .calendar(let c): pending[seq] = Pending(type: message.typeCode, hash: c.hash)
        case .config(let c): pending[seq] = Pending(type: message.typeCode, hash: c.hash)
        default: pending[seq] = Pending(type: message.typeCode)
        }
        lastSent[message.typeCode] = now()
        append(.sent, type: message.typeCode, seq: seq, payload: payload, chunks: chunks.count)
        chunks.forEach(link.write)
    }

    // MARK: link events

    private func linkChanged(_ state: LinkState) {
        linkState = state
        switch state {
        case .connected(let maxValue):
            receiver = MessageReceiver()
            chunksIn = 0
            pending.removeAll()
            note(.info, "Connected, max value \(maxValue)")
            send(.time(sources.time()))
        case .disconnected(let reason):
            if !pending.isEmpty {
                let unacked = pending.sorted { $0.key < $1.key }
                    .map { "\(MessageType.name(for: $0.value.type)) #\($0.key)" }
                note(.problem, "No ack for: " + unacked.joined(separator: ", "))
            }
            pending.removeAll()
            note(.info, reason.map { "Disconnected: \($0)" } ?? "Disconnected")
        case .idle, .connecting:
            break
        }
    }

    private func received(_ chunk: Data) {
        chunksIn += 1
        guard let output = receiver.push(chunk) else { return }
        let chunks = chunksIn
        chunksIn = 0

        switch output {
        case .message(let seq, let message):
            let payload = (try? Codec.encode(message)) ?? Data()
            append(.received, type: message.typeCode, seq: seq, payload: payload, chunks: chunks)
            handle(message, seq: seq)
        case .failed(let seq, let error):
            fail("Bad frame from device (seq \(seq.map(String.init) ?? "?")): \(error)")
            send(.error(ErrorReport(seq: seq, code: error.code, message: String(describing: error))))
        }
    }

    private func handle(_ message: Message, seq: UInt8) {
        switch message {
        case .ack(let ack):
            guard let p = pending.removeValue(forKey: ack.seq) else { return }
            lastAcked[p.type] = now()
            if p.type == MessageType.config.rawValue { deviceConfigHash = p.hash }
            if p.type == MessageType.calendar.rawValue { deviceCalendarHash = p.hash }

        case .error(let report):
            if let s = report.seq { pending.removeValue(forKey: s) }
            fail("Device reported \(report.code)" + (report.message.map { ": \($0)" } ?? ""))

        case .unknown(let type, _):
            note(.info, String(format: "Ignored unknown type 0x%02x", type))

        case .hello(let hello):
            send(.ack(Ack(seq: seq)))
            device = hello
            deviceConfigHash = hello.configHash
            deviceCalendarHash = hello.calendarHash
            pushIfChanged()

        case .syncRequest(let request):
            send(.ack(Ack(seq: seq)))
            var done = Set<SyncItem>()
            for item in request.want where done.insert(item).inserted {
                switch item {
                case .time: send(.time(sources.time()))
                case .calendar: send(.calendar(sources.calendar()))
                case .config: send(.config(ConfigUpdate(config: sources.config())))
                default: note(.info, "Ignored unknown sync item \"\(item.rawValue)\"")
                }
            }

        case .pomodoro(let update):
            send(.ack(Ack(seq: seq)))
            onPomodoro?(update)

        case .time, .calendar, .config:
            send(.ack(Ack(seq: seq)))
            note(.problem, "Unexpected \(MessageType.name(for: message.typeCode)) from device, ignored")
        }
    }

    // MARK: log

    private func fail(_ text: String) {
        lastError = text
        note(.problem, text)
    }

    private func note(_ kind: FrameLogEntry.Kind, _ text: String) {
        append(kind, type: nil, seq: nil, payload: Data(), chunks: 0, note: text)
    }

    private func append(_ kind: FrameLogEntry.Kind, type: UInt8?, seq: UInt8?, payload: Data, chunks: Int, note: String? = nil) {
        log.append(FrameLogEntry(id: nextLogID, time: now(), kind: kind, type: type, seq: seq,
                                 bytes: payload.count, chunks: chunks, payload: payload, note: note))
        nextLogID += 1
        if log.count > Self.logLimit { log.removeFirst(log.count - Self.logLimit) }
    }
}
