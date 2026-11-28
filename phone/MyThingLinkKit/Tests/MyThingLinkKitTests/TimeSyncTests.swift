import Foundation
import Testing
@testable import MyThingLinkKit

private func time(_ epoch: TimeInterval, _ zone: String) -> TimeSync {
    TimeSync(at: Date(timeIntervalSince1970: epoch), in: TimeZone(identifier: zone)!)
}

// Europe/Amsterdam springs forward 2027-03-28 01:00 UTC (+1 → +2), falls back 2027-10-31 01:00 UTC.

@Test func amsterdamBeforeSpringForward() {
    #expect(time(1806148800, "Europe/Amsterdam") ==
            TimeSync(utc: 1806148800, offsetS: 3600, zone: "Europe/Amsterdam",
                     nextDstChange: 1806195600, nextOffsetS: 7200))
}

@Test func amsterdamOneSecondBeforeTheChange() {
    let t = time(1806195599, "Europe/Amsterdam")
    #expect(t.offsetS == 3600)
    #expect(t.nextDstChange == 1806195600)
}

@Test func amsterdamAtTheChangeIsAlreadySummerTime() {
    let t = time(1806195600, "Europe/Amsterdam")
    #expect(t.offsetS == 7200)
    #expect(t.nextDstChange == 1824944400)
    #expect(t.nextOffsetS == 3600)
}

@Test func amsterdamSummer() {
    #expect(time(1806199200, "Europe/Amsterdam") ==
            TimeSync(utc: 1806199200, offsetS: 7200, zone: "Europe/Amsterdam",
                     nextDstChange: 1824944400, nextOffsetS: 3600))
}

@Test func southernHemisphere() {
    // Sydney is on summer time (+11) in January; it falls back to +10 on 2027-04-03 16:00 UTC.
    #expect(time(1799971200, "Australia/Sydney") ==
            TimeSync(utc: 1799971200, offsetS: 39600, zone: "Australia/Sydney",
                     nextDstChange: 1806768000, nextOffsetS: 36000))
}

@Test func zoneWithoutDSTOmitsTheChange() throws {
    let t = time(1799971200, "Asia/Kolkata")
    #expect(t == TimeSync(utc: 1799971200, offsetS: 19800, zone: "Asia/Kolkata"))
    let json = String(decoding: try Codec.encode(.time(t)), as: UTF8.self)
    #expect(!json.contains("next_"))
}

@Test func halfHourZoneWithDST() {
    // St John's, Newfoundland: −3:30 in winter.
    let t = time(1799971200, "America/St_Johns")
    #expect(t.offsetS == -12600)
    #expect(t.nextOffsetS == -9000)
}

@Test func fractionalSecondsRoundDown() {
    #expect(time(1799971200.999, "UTC").utc == 1799971200)
}
