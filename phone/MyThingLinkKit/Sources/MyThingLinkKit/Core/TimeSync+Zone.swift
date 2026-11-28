import Foundation

extension TimeSync {
    /// The `Time` message for `date` in `zone`, including the next offset change so the
    /// device can follow DST without the phone.
    public init(at date: Date, in zone: TimeZone) {
        let next = zone.nextDaylightSavingTimeTransition(after: date)
        self.init(utc: Int64(date.timeIntervalSince1970.rounded(.down)),
                  offsetS: zone.secondsFromGMT(for: date),
                  zone: zone.identifier,
                  nextDstChange: next.map { Int64($0.timeIntervalSince1970.rounded(.down)) },
                  nextOffsetS: next.map { zone.secondsFromGMT(for: $0) })
    }
}
