# CampusFlow telemetry API — provisional gateway contract

Base URL during local development: `http://127.0.0.1:8080/api/v1`.
Human-user JWT and administrator authorization are enforced; see auth-api.md.
Use HTTPS for remote traffic; keep the local demo private until deployment is secured.

## Device setup

1. Sign in as an administrator and use a Bearer JWT to create an active facility with `POST /facilities`.
2. Register a device with `POST /devices` and JSON fields `deviceIdentifier`,
   `name`, `facilityId` (numeric facility ID).
3. Provision the one-time returned `apiKey` to the gateway securely; never commit
   it to Git or embed it in public frontend/mobile code. MariaDB stores only its hash.
4. Store the returned numeric `device.id` for heartbeat requests and the chosen
   `deviceIdentifier` for event requests.

## Endpoints

| Method | Path | Credential | Result |
|---|---|---|---|
| POST | `/devices/{id}/heartbeat` | `X-API-Key` | 204 |
| POST | `/occupancy/events` | `X-API-Key` | 201 new; 200 exact retry |
| GET | `/facilities/{id}/occupancy` | Human JWT | 200 |
| GET | `/facilities/{id}/history` | Human JWT | 200, paginated |

Example event (replace sample ID and timestamp with actual values):

```json
{
  "eventId": "e2392672-7ac1-4c93-854b-c5c34949ba39",
  "deviceId": "DEVICE-001",
  "sequenceNumber": 42,
  "eventType": "SNAPSHOT",
  "occupancy": 73,
  "timestamp": "2026-12-21T02:30:00Z"
}
```

Send `Content-Type: application/json` and `X-API-Key` on the event request.
The device identifier is a string, not the numeric database ID. The count is
absolute, not a delta. Event types: `ENTER`, `EXIT`, `SNAPSHOT`. Event IDs are
UUIDs. Sequence numbers start at any nonnegative value and must increase and
persist through restarts. On retry, resend the exact same event ID, sequence,
count, event type and timestamp. Timestamp is UTC ISO-8601, stored to microseconds;
measurements more than 30 seconds in the future are rejected. The backend accepts
older valid events for history but does not let them replace newer sequence numbers.

The first accepted occupancy device becomes the authoritative source for its
facility. A different device's events are rejected while that source is enabled.
If the original counter must be replaced, an administrator must disable it with
`DELETE /devices/{id}`, register a replacement at the same facility and provision
its new key. The replacement's first accepted reading must be a `SNAPSHOT` with a
fresh timestamp (within the configured occupancy freshness window and future
clock tolerance). Its sequence starts independently. Prior events remain in
history; no alert is inferred by comparing counts from different devices.
The old reading is `STALE` until a replacement is accepted. If several replacement
devices attempt to claim the facility, the first valid snapshot wins; register
only the intended replacement. An offline but enabled source is never replaced
automatically.

Outcomes: `APPLIED` (current count updated), `HISTORICAL` (history only), and
`DUPLICATE` (exact retry). Conflicting event IDs or sequence numbers return 409.
Missing/invalid credentials return 401; disabled devices/facilities return 403.
Invalid payloads return 400. Authenticated reads of missing/disabled facilities return 404.

## Current reading

Includes facility ID, capacity, current occupancy, available capacity, percentage,
crowd level, status, measurement time and source device identifier. No measurement
means `UNKNOWN` with null occupancy, not zero. Count may exceed capacity; available
capacity is clamped to zero. Crowd levels: QUIET below 50%, MODERATE below 80%, BUSY
below 100%, FULL at 100%, OVERCROWDED above 100%. A stale reading retains its values
but is labeled `STALE`; heartbeat alone cannot make a stale measurement fresh.
Default device timeout is 60 seconds; measurement timeout is 120 seconds. Suggested
initial gateway heartbeat interval: 20 seconds; snapshot interval: 30 seconds.
These are proposed defaults to agree with the embedded team.

History accepts `from`, `to` (ISO UTC instants), `page` (zero-based), `size` (1–100).
Defaults to the last 24 hours, page 0, size 50. Maximum requested range is 31 days.
History is sorted by recorded time then database ID, both descending.
