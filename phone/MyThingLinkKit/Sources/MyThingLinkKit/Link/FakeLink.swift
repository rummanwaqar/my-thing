import Foundation
import Observation

/// A `Link` to a simulated my-thing inside the app. Chunks travel through one ordered
/// queue with an optional delay per chunk, so the log reads like a real link.
@MainActor @Observable
public final class FakeLink: Link {
    public private(set) var state: LinkState = .idle
    @ObservationIgnored public var onState: (@MainActor (LinkState) -> Void)?
    @ObservationIgnored public var onReceive: (@MainActor (Data) -> Void)?

    /// Used for the next connection. 20 = MTU 23 (minimum), 182 = MTU 185 (typical iPhone).
    public var maxValue = 182
    public let device: FakeDevice

    @ObservationIgnored private let chunkDelay: Duration
    @ObservationIgnored private let connectDelay: Duration
    @ObservationIgnored private var queue: [(toPhone: Bool, chunk: Data)] = []
    @ObservationIgnored private var pump: Task<Void, Never>?
    @ObservationIgnored private var connecting: Task<Void, Never>?

    public init(device: FakeDevice = FakeDevice(),
                chunkDelay: Duration = .milliseconds(10),
                connectDelay: Duration = .milliseconds(300)) {
        self.device = device
        self.chunkDelay = chunkDelay
        self.connectDelay = connectDelay
        device.transmit = { [weak self] in self?.enqueue(toPhone: true, $0) }
    }

    public func connect() {
        switch state {
        case .connecting, .connected: return
        case .idle, .disconnected: break
        }
        setState(.connecting)
        connecting = Task { [weak self, connectDelay] in
            if connectDelay > .zero { try? await Task.sleep(for: connectDelay) }
            guard let self, self.state == .connecting else { return }
            self.setState(.connected(maxValue: self.maxValue))
            self.device.connected(maxValue: self.maxValue)
            self.connecting = nil
        }
    }

    public func disconnect() {
        guard state != .idle, !isDisconnected else { return }
        queue.removeAll()
        connecting?.cancel()
        connecting = nil
        device.disconnected()
        setState(.disconnected(reason: "device went away"))
    }

    public func write(_ chunk: Data) {
        guard state.isConnected else { return }
        enqueue(toPhone: false, chunk)
    }

    /// Waits until the connect delay and every queued chunk (including replies they
    /// trigger) have been delivered. For tests.
    public func drain() async {
        while true {
            if let c = connecting { await c.value; continue }
            if let p = pump { await p.value; continue }
            return
        }
    }

    // MARK: private

    private var isDisconnected: Bool {
        if case .disconnected = state { true } else { false }
    }

    private func setState(_ new: LinkState) {
        state = new
        onState?(new)
    }

    private func enqueue(toPhone: Bool, _ chunk: Data) {
        guard state.isConnected else { return }
        queue.append((toPhone, chunk))
        guard pump == nil else { return }
        pump = Task { [weak self] in
            guard let self else { return }
            while !self.queue.isEmpty {
                if self.chunkDelay > .zero { try? await Task.sleep(for: self.chunkDelay) }
                guard self.state.isConnected, !self.queue.isEmpty else { break }
                let (toPhone, chunk) = self.queue.removeFirst()
                if toPhone { self.onReceive?(chunk) } else { self.device.receive(chunk) }
            }
            // No suspension between the loop's last check and this, so nothing is stranded.
            self.pump = nil
        }
    }
}
