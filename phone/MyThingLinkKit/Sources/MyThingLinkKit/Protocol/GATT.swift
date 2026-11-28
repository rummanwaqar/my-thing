/// Wire constants shared with my-thing. See `phone/protocol/PROTOCOL.md`.
public enum MyThingLinkKit {
    /// Sent in `Hello` by the device; bumped on breaking wire changes.
    public static let protocolVersion = 1
}

/// GATT layout. Characteristic UUIDs share the service's base, differing in the first group.
public enum GATT {
    public static let service = "B4D50000-6545-4A99-9F0B-84004C55486E"
    /// Phone → device frames (write).
    public static let rx = "B4D50001-6545-4A99-9F0B-84004C55486E"
    /// Device → phone frames (notify).
    public static let tx = "B4D50002-6545-4A99-9F0B-84004C55486E"
    /// Protocol and firmware version (read).
    public static let info = "B4D50003-6545-4A99-9F0B-84004C55486E"
}
