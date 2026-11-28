import Foundation

public enum LinkState: Equatable, Sendable {
    case idle
    case connecting
    /// `maxValue`: characteristic value size (ATT MTU − 3), the largest chunk.
    case connected(maxValue: Int)
    case disconnected(reason: String?)

    public var maxValue: Int? {
        if case .connected(let m) = self { m } else { nil }
    }

    public var isConnected: Bool { maxValue != nil }

    public var label: String {
        switch self {
        case .idle: "Not connected"
        case .connecting: "Connecting…"
        case .connected(let m): "Connected (max value \(m))"
        case .disconnected(let reason): reason.map { "Disconnected: \($0)" } ?? "Disconnected"
        }
    }
}

/// Moves raw characteristic values. One `write` = one write to `rx`; one `onReceive` =
/// one notification on `tx`. Framing lives above this, in `PhoneController`.
/// Implementations: `FakeLink` (in-app device), `BLELink` (CoreBluetooth, Phase 2).
@MainActor
public protocol Link: AnyObject {
    var state: LinkState { get }
    var onState: (@MainActor (LinkState) -> Void)? { get set }
    var onReceive: (@MainActor (Data) -> Void)? { get set }
    func connect()
    func disconnect()
    /// Delivered in order. Implementations queue as needed and never call
    /// `onReceive` / `onState` from inside `write`.
    func write(_ chunk: Data)
}
