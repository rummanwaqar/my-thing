import Foundation
import Testing
@testable import MyThingLinkKit

@Test func defaultsAreWithinLimits() {
    #expect(DeviceConfig.defaults.clamped() == .defaults)
}

@Test func clampsEveryField() {
    let wild = DeviceConfig(presets: [.init(focusMin: 0, breakMin: 500), .init(focusMin: 50, breakMin: -3), .init(focusMin: 99, breakMin: 1)],
                            lockGraceS: 5, brightness: 0, clock24h: false)
    #expect(wild.clamped() == DeviceConfig(
        presets: [.init(focusMin: 1, breakMin: 99), .init(focusMin: 50, breakMin: 1), .init(focusMin: 99, breakMin: 1)],
        lockGraceS: 30, brightness: 5, clock24h: false))
    var high = DeviceConfig.defaults
    high.lockGraceS = 10_000
    high.brightness = 101
    #expect(high.clamped().lockGraceS == 300)
    #expect(high.clamped().brightness == 100)
}

@Test func presetCountIsFixed() {
    var short = DeviceConfig.defaults
    short.presets = [.init(focusMin: 40, breakMin: 8)]
    #expect(short.clamped().presets == [.init(focusMin: 40, breakMin: 8)] + DeviceConfig.defaults.presets.dropFirst())

    var long = DeviceConfig.defaults
    long.presets += [.init(focusMin: 5, breakMin: 1)]
    #expect(long.clamped().presets == DeviceConfig.defaults.presets)
}

@Test func storeAndLoad() {
    var c = DeviceConfig.defaults
    c.presets[1] = .init(focusMin: 45, breakMin: 15)
    c.clock24h = false
    #expect(DeviceConfig.load(from: c.stored()) == c)
}

@Test func loadFallsBackToDefaults() {
    #expect(DeviceConfig.load(from: nil) == .defaults)
    #expect(DeviceConfig.load(from: Data("{".utf8)) == .defaults)
    #expect(DeviceConfig.load(from: Data(#"{"presets":[]}"#.utf8)) == .defaults) // missing keys
}

@Test func loadClampsOldOrEditedValues() {
    let stored = Data(#"{"presets":[{"focus_min":200,"break_min":5}],"lock_grace_s":60,"brightness":80,"clock_24h":true}"#.utf8)
    let c = DeviceConfig.load(from: stored)
    #expect(c.presets.count == DeviceConfig.presetCount)
    #expect(c.presets[0].focusMin == 99)
}

@MainActor @Test func editedConfigIsPushedOnceAndThenSkipped() async {
    let h = Harness()
    await h.connect()
    h.device.sendHello()
    await h.link.drain()
    h.device.clearReceived()

    h.config.presets[0].focusMin = 30
    h.controller.pushIfChanged()
    h.controller.pushIfChanged() // second call before the ack: sent again (harmless, idempotent)
    await h.link.drain()
    #expect(h.deviceGot.count == 2)
    #expect(h.device.config?.presets[0].focusMin == 30)

    h.device.clearReceived()
    h.controller.pushIfChanged() // acked now: nothing to send
    await h.link.drain()
    #expect(h.deviceGot.isEmpty)
}
