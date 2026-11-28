# Phone link protocol, v1

The iPhone app (`phone/`) and my-thing talk over Bluetooth LE. my-thing is the
peripheral (advertises, GATT server); the iPhone is the central.

The Swift implementation is `phone/MyThingLinkKit/Sources/MyThingLinkKit/Protocol/`. The
example frames in [`frames/`](frames/) are generated from it and are the reference for
other implementations: encode each `.json` body and you must get the `.hex`, decode the
`.hex` and you must get the body back.

## GATT

| | UUID | Properties |
|---|---|---|
| Service | `B4D50000-6545-4A99-9F0B-84004C55486E` | |
| `rx` | `B4D50001-6545-4A99-9F0B-84004C55486E` | write: phone → device frames |
| `tx` | `B4D50002-6545-4A99-9F0B-84004C55486E` | notify: device → phone frames |
| `info` | `B4D50003-6545-4A99-9F0B-84004C55486E` | read: protocol and firmware version |

All characteristics require an encrypted (bonded) link.

## Frames

One characteristic value (one write to `rx`, one notification on `tx`) is one chunk:

```
offset  size  field
0       1     type        message type code (table below)
1       1     seq         per sender, +1 per message (not per chunk), wraps 255 → 0
2       2     total_len   length of the whole payload, little-endian, 0..65535
4       n     chunk       the next n payload bytes
```

- **Every chunk repeats the 4-byte header.**
- `n` is at most `max_value − 4`, where `max_value` is the characteristic value size:
  ATT MTU − 3 (CoreBluetooth: `maximumWriteValueLength`), capped at 512. With the
  minimum MTU of 23 that is 16 payload bytes per chunk.
- An empty payload is one chunk with `total_len = 0`.
- A sender sends one message at a time: all chunks of a message before the next message.

**Reassembly.** Keep one message in progress. For each chunk:

1. Shorter than 4 bytes: error `bad_frame`, drop the message in progress.
2. If `(type, seq, total_len)` equals the message in progress, append the chunk.
   Otherwise drop the message in progress and start a new one with this chunk.
3. More than `total_len` bytes collected: error `bad_frame`, drop it.
4. Exactly `total_len` bytes: the message is complete; decode it.

**Unknown type codes** are reassembled like any other and then ignored, so either side can
be updated first.

## Message types

| Code | Name | Direction | Sent when |
|---|---|---|---|
| `0x01` | `Hello` | device → phone | right after the phone subscribes to `tx` |
| `0x02` | `SyncRequest` | device → phone | on connect, then every 15 min |
| `0x03` | `Pomodoro` | device → phone | on every timer state change |
| `0x10` | `Time` | phone → device | unprompted on every connect, and when asked |
| `0x11` | `Calendar` | phone → device | when asked, and when the phone's calendar changes |
| `0x12` | `Config` | phone → device | when asked, on `Hello` with a stale hash, when edited |
| `0x7E` | `Ack` | both | after every complete, decoded message |
| `0x7F` | `Error` | both | a message could not be reassembled or decoded |

## Payloads

UTF-8 JSON. Rules:

- Keys are snake_case. Times are integer UTC epoch seconds. No floating point numbers.
- Optional fields are omitted when absent; receivers also accept `null`.
- Unknown keys are ignored. String values from a fixed set (`want`, `event`, `phase`,
  `kind`) may grow; receivers ignore values they don't know.
- The Swift encoder sorts keys and does not escape `/`. Receivers must not depend on key
  order or whitespace.

### `Hello` (0x01)

```json
{"protocol":1,"firmware":"0.1.0","config_hash":"1f2e3d4c5b6a7980","calendar_hash":"0a1b2c3d4e5f6071","last_time_sync":1796025000}
```

| Field | | |
|---|---|---|
| `protocol` | int | protocol version, 1 |
| `firmware` | string | |
| `config_hash` | string? | `hash` of the last `Config` the device stored; absent if none |
| `calendar_hash` | string? | `hash` of the last `Calendar` the device stored; absent if none |
| `last_time_sync` | int? | when the device last received `Time`; absent if not since boot |

### `SyncRequest` (0x02)

```json
{"want":["time","calendar","config"]}
```

`want`: any of `time`, `calendar`, `config`. The phone sends each one asked for, even if
unchanged.

### `Pomodoro` (0x03)

```json
{"event":"started","phase":"focus","ends_at":1796027100}
{"event":"started","phase":"focus","remaining_s":1500}
{"event":"paused","phase":"focus"}
{"event":"break_started","phase":"break","ends_at":1796027400}
```

| Field | | |
|---|---|---|
| `event` | string | `started`, `paused`, `cancelled`, `finished`, `break_started` |
| `phase` | string? | `focus` or `break` |
| `ends_at` | int? | `started` / `break_started`: when the phase ends |
| `remaining_s` | int? | instead of `ends_at` when the device has had no `Time` since boot |

Resuming after a pause is another `started` with a new end. The phone schedules a local
notification on `started` / `break_started` and removes it on `paused` / `cancelled`;
`finished` is only a confirmation. Sending any of these twice is harmless.

### `Time` (0x10)

```json
{"utc":1796025300,"offset_s":3600,"zone":"Europe/Amsterdam","next_dst_change":1806195600,"next_offset_s":7200}
```

| Field | | |
|---|---|---|
| `utc` | int | now |
| `offset_s` | int | current offset from UTC, seconds east |
| `zone` | string | IANA zone name |
| `next_dst_change` | int? | next offset change; absent if the zone has none |
| `next_offset_s` | int? | offset after `next_dst_change` |

### `Calendar` (0x11)

Always the full snapshot, never a diff.

```json
{
  "hash": "bd3cc1c6080d1f1b",
  "generated_at": 1796025300,
  "window_start": 1796025300,
  "window_end": 1796630100,
  "events": [
    {"id":"6A1F0C2E-77B4-4E0A-9C51-2B8E3D4F5A60:1@1796027400","title":"Standup",
     "start":1796027400,"end":1796028300,"all_day":false,"calendar":"Work",
     "color":"#1a73e8","location":"285W 5th-4FL-Room 306 (6)","kind":"booked"}
  ]
}
```

| Field | | |
|---|---|---|
| `hash` | string | see Hashes; covers `window_start`, `window_end`, `events` |
| `generated_at` | int | when the phone built it (for "as of HH:MM") |
| `window_start`, `window_end` | int | local start of today to 7 days later; so the hash only changes when events do, or at midnight |
| `events[].id` | string | unique per occurrence (identifier `@` start) |
| `events[].title` | string | |
| `events[].start`, `end` | int | `end` exclusive. All-day: local midnights, `end` is the midnight after the last day |
| `events[].all_day` | bool | |
| `events[].calendar` | string | calendar name |
| `events[].color` | string | `#rrggbb` |
| `events[].location` | string? | raw; the device tidies room names |
| `events[].kind` | string | badge: `focus`, `booked`, `pending`, `other` |

Events are sorted by start, all-day first at equal start, then title, then `id`. Every event
overlapping the window is included, so the board has the whole of today (including events
that already ended) and multi-day events that started earlier. Cancelled events and events
I declined are left out.

### `Config` (0x12)

```json
{"hash":"6f1a903e928c496a","config":{"presets":[{"focus_min":25,"break_min":5},{"focus_min":50,"break_min":10},{"focus_min":15,"break_min":3}],"lock_grace_s":60,"brightness":80,"clock_24h":true}}
```

| Field | | |
|---|---|---|
| `hash` | string | covers `config` |
| `config.presets` | array | `focus_min`, `break_min`, 1..99 each |
| `config.lock_grace_s` | int | seconds without the phone before locking |
| `config.brightness` | int | 0..100 |
| `config.clock_24h` | bool | |

Which calendars to include is a phone-side setting and is not sent.

### `Ack` (0x7E)

```json
{"seq":1}
```

`seq` of the message being acknowledged. v1 has no retries: a missing ack is only logged.

### `Error` (0x7F)

```json
{"seq":9,"code":"bad_json","message":"expected key \"want\""}
```

| Field | | |
|---|---|---|
| `seq` | int? | of the offending message; absent if the chunk had no readable header |
| `code` | string | `bad_frame`, `bad_json`, `too_large` |
| `message` | string? | for logs only |

## Hashes

Computed **only by the phone**: the first 8 bytes of SHA-256 over the JSON encoding of the
covered content, as 16 lowercase hex characters. The device stores the `hash` it was sent
and echoes it in `Hello`; it never computes one. The phone uses the echo to skip sending
unchanged content.

## Example frames

[`frames/`](frames/) has one pair per message, all at `max_value` 20 (MTU 23), so most are
split into several chunks:

- `<name>.json`: `type`, `type_code`, `seq`, `max_value` and the `body` (payload JSON,
  pretty-printed; the payload on the wire is compact with sorted keys).
- `<name>.hex`: one chunk per line, header and payload separated by a space. Lines starting
  with `#` are comments.

Regenerate after a deliberate wire change, then review the diff:

```
cd phone/MyThingLinkKit && REGENERATE_FRAMES=1 swift test --filter GoldenFrames
```
