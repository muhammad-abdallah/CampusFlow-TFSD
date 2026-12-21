# CampusFlow: device commands and sensor measurements

Base path: `/api/v1`. Device routes use the numeric device ID from registration,
not the external device identifier. Human routes require a Bearer JWT.
Never send real credentials over unencrypted remote connections.

| Method | Path | Credential | Success |
|---|---|---|---|
| POST | `/devices/{id}/commands` | Admin JWT | 201 |
| GET | `/devices/{id}/commands?page=0&size=50` | Admin JWT | 200 |
| GET | `/devices/{id}/commands/{commandId}` | Admin JWT | 200 |
| GET | `/devices/{id}/commands/pending` | X-API-Key | 200 |
| PATCH | `/devices/{id}/commands/{commandId}` | X-API-Key | 200 |
| POST | `/devices/{id}/measurements` | X-API-Key | 201 |
| GET | `/facilities/{id}/measurements` | Student/Admin JWT | 200 |

## Commands

Administrator request body:

```json
{"commandType":"SET_OCCUPANCY","payload":{"occupancy":42}}
```

Only SET_OCCUPANCY is currently supported. Count must be a nonnegative integer;
counts may exceed capacity. At most one command is pending per device. A second
creation while one is pending returns 409. Commands stay PENDING until ACK;
no automatic expiration or cancellation is implemented. Polling returns a JSON
array, empty if none pending. The gateway must persist processed command IDs and
avoid repeating physical effects on retry, then acknowledge:

```json
{"status":"SUCCESS"}
```

or `{"status":"FAILED","errorMessage":"Sensor unavailable"}`. An identical
terminal ACK is idempotent; a conflicting ACK returns 409. The device must be
active and belong to an active facility. ACK does not change current occupancy:
send a new authenticated absolute-count occupancy event after changing the
embedded count. Firmware behavior and polling interval must be agreed with PCD.
Admin list is bounded by page/size (0-based, max 100 per page).

## Measurements

```json
{"measurementType":"TEMPERATURE","value":22.5,"unit":"C","timestamp":"2026-12-21T02:30:00Z"}
```

Replace timestamp with actual measurement time. Supported types: TEMPERATURE (C,
-100 to 150), HUMIDITY (% relative, 0 to 100), LIGHT_LUX (lux, nonnegative,
calibrated sensor only), LIGHT_RAW (raw, nonnegative). Nonfinite values are
rejected. Facility is inferred from authenticated device, not caller input.
Timestamp must be UTC-compatible ISO-8601, no more than 30s in the future.
Each submission is a separate sample; retransmissions are NOT deduplicated
(no unique measurement identifier in V6). This is separate from occupancy events.

History is paginated, newest first. Optional `from`/`to` UTC instants (default
last 24 hours, max 31 days), `page` (0), `size` (50, max 100). Returns content,
page, size, totalElements, totalPages. Valid communication updates lastSeenAt;
it does not refresh occupancy measurement freshness. Invalid credentials 401,
forbidden operations 403, missing resource 404, conflicts 409, invalid input 400.
