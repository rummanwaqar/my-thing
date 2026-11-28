import Foundation
import Testing
@testable import MyThingLinkKit

/// PhoneController driven through FakeLink + FakeDevice with no delays.
@MainActor
final class Harness {
    static let date = Date(timeIntervalSince1970: 1796025300)
    static let time = TimeSync(at: date, in: TimeZone(identifier: "Europe/Amsterdam")!)

    var config = DeviceConfig.defaults
    var calendar = Examples.calendar
    var pomodoros: [PomodoroUpdate] = []
    let link: FakeLink
    var device: FakeDevice { link.device }
    private(set) var controller: PhoneController!

    init(maxValue: Int = 182) {
        link = FakeLink(device: FakeDevice(now: { Harness.date }), chunkDelay: .zero, connectDelay: .zero)
        link.maxValue = maxValue
        link.device.autoHello = false
        controller = PhoneController(
            link: link,
            sources: .init(time: { Harness.time },
                           calendar: { [unowned self] in self.calendar },
                           config: { [unowned self] in self.config }),
            now: { Harness.date })
        controller.onPomodoro = { [unowned self] in self.pomodoros.append($0) }
    }

    func connect() async {
        controller.connect()
        await link.drain()
    }

    /// Everything the device got from the phone except acks.
    var deviceGot: [Message] {
        device.received.filter { if case .ack = $0 { false } else { true } }
    }

    var deviceAcks: [UInt8] {
        device.received.compactMap { if case .ack(let a) = $0 { a.seq } else { nil } }
    }

    var deviceErrors: [ErrorReport] {
        device.received.compactMap { if case .error(let e) = $0 { e } else { nil } }
    }

    /// Connect, full sync, disconnect: the device now holds current config and calendar.
    func syncedThenDisconnected() async {
        await connect()
        device.sendSyncRequest([.calendar, .config])
        await link.drain()
        link.disconnect()
        device.clearReceived()
    }
}

@MainActor @Suite struct ControllerTests {
    @Test func connectSendsTime() async {
        let h = Harness()
        await h.connect()
        #expect(h.controller.linkState == .connected(maxValue: 182))
        #expect(h.deviceGot == [.time(Harness.time)])
        #expect(h.device.time == Harness.time)
    }

    @Test func helloFromFreshDeviceGetsConfigAndCalendar() async {
        let h = Harness()
        await h.connect()
        h.device.sendHello()
        await h.link.drain()
        #expect(h.deviceGot == [.time(Harness.time), .config(ConfigUpdate(config: .defaults)), .calendar(Examples.calendar)])
        #expect(h.controller.device?.firmware == "0.1.0-fake")
    }

    @Test func helloWithMatchingHashesSendsNothingElse() async {
        let h = Harness()
        await h.syncedThenDisconnected()
        await h.connect()
        h.device.sendHello()
        await h.link.drain()
        #expect(h.deviceGot == [.time(Harness.time)])
    }

    @Test func helloWithStaleConfigSendsOnlyConfig() async {
        let h = Harness()
        await h.syncedThenDisconnected()
        h.config.lockGraceS = 120
        await h.connect()
        h.device.sendHello()
        await h.link.drain()
        #expect(h.deviceGot == [.time(Harness.time), .config(ConfigUpdate(config: h.config))])
        #expect(h.device.config?.lockGraceS == 120)
    }

    @Test func syncRequestSendsWhatIsAskedEvenIfUnchanged() async {
        let h = Harness()
        await h.syncedThenDisconnected()
        await h.connect()
        h.device.sendSyncRequest([.calendar, .calendar, SyncItem(rawValue: "weather"), .time])
        await h.link.drain()
        #expect(h.deviceGot == [.time(Harness.time), .calendar(Examples.calendar), .time(Harness.time)])
    }

    @Test func acksUpdateWhatThePhoneThinksTheDeviceHas() async {
        let h = Harness()
        await h.connect()
        #expect(h.controller.deviceCalendarHash == nil)
        h.device.sendSyncRequest([.calendar, .config])
        await h.link.drain()
        #expect(h.controller.deviceCalendarHash == Examples.calendar.hash)
        #expect(h.controller.deviceConfigHash == ConfigUpdate(config: .defaults).hash)
        #expect(h.controller.awaitingAck == 0)
        #expect(h.controller.lastAcked[MessageType.calendar.rawValue] == Harness.date)
    }

    @Test func pushIfChangedSendsOnlyWhatChanged() async {
        let h = Harness()
        await h.connect()
        h.device.sendSyncRequest([.calendar, .config])
        await h.link.drain()
        h.device.clearReceived()

        h.controller.pushIfChanged()
        await h.link.drain()
        #expect(h.deviceGot.isEmpty)

        h.calendar = CalendarSnapshot(generatedAt: 1, windowStart: 1, windowEnd: 2, events: [])
        h.controller.pushIfChanged()
        await h.link.drain()
        #expect(h.deviceGot == [.calendar(h.calendar)])
    }

    @Test func phoneAcksDeviceMessages() async {
        let h = Harness()
        await h.connect()
        let first = h.device.nextSeq
        h.device.sendSyncRequest([])
        h.device.sendPomodoro(.paused)
        await h.link.drain()
        #expect(h.deviceAcks == [first, first + 1])
    }

    @Test func pomodoroIsForwarded() async {
        let h = Harness()
        await h.connect()
        h.device.sendPomodoroStarted(seconds: 10)
        h.device.sendPomodoroStartedWithoutTime(seconds: 10, phase: .break)
        h.device.sendPomodoro(.cancelled)
        await h.link.drain()
        #expect(h.pomodoros == [
            PomodoroUpdate(event: .started, phase: .focus, endsAt: 1796025310),
            PomodoroUpdate(event: .breakStarted, phase: .break, remainingS: 10),
            PomodoroUpdate(event: .cancelled, phase: .focus),
        ])
    }

    @Test func garbageChunkGetsErrorAndLinkKeepsWorking() async {
        let h = Harness()
        await h.connect()
        h.device.sendGarbageChunk()
        await h.link.drain()
        #expect(h.deviceErrors.map(\.code) == ["bad_frame"])
        #expect(h.deviceErrors.first?.seq == 0) // second byte of the garbage
        #expect(h.controller.lastError != nil)

        h.device.sendSyncRequest([.config])
        await h.link.drain()
        #expect(h.device.config == .defaults)
    }

    @Test func badJSONGetsErrorWithSeq() async {
        let h = Harness()
        await h.connect()
        let first = h.device.nextSeq
        h.device.sendSyncRequest([])
        h.device.sendBadJSON()
        await h.link.drain()
        #expect(h.deviceErrors.map(\.seq) == [first + 1])
        #expect(h.deviceErrors.map(\.code) == ["bad_json"])
        #expect(h.deviceAcks == [first])
    }

    @Test func unknownTypeIsIgnoredWithoutAck() async {
        let h = Harness()
        await h.connect()
        h.device.sendUnknownType()
        await h.link.drain()
        #expect(h.deviceAcks.isEmpty)
        #expect(h.deviceErrors.isEmpty)
        #expect(h.controller.lastError == nil)
    }

    @Test func deviceErrorIsShown() async {
        let h = Harness()
        await h.connect()
        h.device.send(.error(ErrorReport(seq: 0, code: "bad_json", message: "nope")))
        await h.link.drain()
        #expect(h.controller.lastError == "Device reported bad_json: nope")
        #expect(h.controller.awaitingAck == 0) // the Time it refers to is no longer awaited
    }

    @Test func calendarSurvivesMinimumMTU() async {
        let h = Harness(maxValue: 20)
        await h.connect()
        h.device.sendSyncRequest([.calendar])
        await h.link.drain()
        #expect(h.device.calendar == Examples.calendar)
        let entry = h.controller.log.last { $0.kind == .sent && $0.type == MessageType.calendar.rawValue }
        #expect(entry?.chunks == 59)
    }

    @Test func sendingWhileDisconnectedIsANoOp() async {
        let h = Harness()
        h.controller.send(.time(Harness.time))
        await h.link.drain()
        #expect(h.device.received.isEmpty)
        #expect(h.controller.log.last?.kind == .problem)
    }

    @Test func disconnectReportsUnackedMessages() async {
        let h = Harness()
        h.link.device.autoHello = false
        h.controller.connect()
        await h.link.drain()
        // Time is in flight: the queue delivers it only when drained, so disconnect first.
        h.controller.send(.config(ConfigUpdate(config: .defaults)))
        h.link.disconnect()
        #expect(h.controller.log.contains { $0.kind == .problem && ($0.note ?? "").hasPrefix("No ack for: ") })
        #expect(h.controller.awaitingAck == 0)
    }

    @Test func logIsCapped() async {
        let h = Harness()
        await h.connect()
        for _ in 0..<(PhoneController.logLimit + 50) { h.controller.send(.ack(Ack(seq: 0))) }
        #expect(h.controller.log.count == PhoneController.logLimit)
    }
}

@MainActor @Test func clearErrorClearsIt() async {
    let h = Harness()
    await h.connect()
    h.device.sendGarbageChunk()
    await h.link.drain()
    #expect(h.controller.lastError != nil)
    h.controller.clearError()
    #expect(h.controller.lastError == nil)
}
