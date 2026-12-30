# Database design

MariaDB stores 11 application tables. Nine Flyway SQL migrations create the schema; `flyway_schema_history` is an additional metadata table. Hibernate validates mappings against the schema (`ddl-auto: validate`) rather than creating tables at startup. Timestamps for recorded events are stored in UTC; weekly opening hours are local Europe/Paris times.

## Entity relationships

```mermaid
erDiagram
    facilities ||--o{ devices : contains
    facilities ||--o{ occupancy_events : records
    devices ||--o{ occupancy_events : reports
    facilities ||--o| occupancy_states : has
    devices ||--o| occupancy_states : source
    devices ||--o{ device_commands : receives
    users ||--o{ device_commands : requests
    facilities ||--o{ sensor_measurements : contains
    devices ||--o{ sensor_measurements : reports
    facilities ||--o{ opening_hours : schedules
    users ||--o{ favorites : selects
    facilities ||--o{ favorites : referenced
    users ||--o{ notifications : receives
    facilities o|--o{ notifications : related
    users ||--o| notification_preferences : configures
```

The composite device/facility foreign keys additionally enforce that readings and state refer to a device belonging to the same facility. A device belongs to one facility and can therefore be the source of at most one current state. One state per facility is enforced by its primary key.

## Tables

| Table | Primary key | Main constraints / purpose |
|---|---|---|
| `facilities` | `id` | Positive capacity; active flag for soft deletion |
| `devices` | `id` | Unique device identifier, facility FK, key hash |
| `occupancy_events` | `id` | Unique event UUID and `(device_id, sequence_number)`; nonnegative values |
| `occupancy_states` | `facility_id` | One current state per facility; authoritative source FK |
| `users` | `id` | Unique email, password hash, STUDENT or ADMIN |
| `device_commands` | `id` | Device/requester FK; pending or terminal state and completion time |
| `sensor_measurements` | `id` | Device/facility FK; type, value, unit, recorded time |
| `opening_hours` | `id` | Facility FK, ISO weekday 1–7, unique interval start |
| `favorites` | `(user_id, facility_id)` | Unique user/facility association |
| `notifications` | `id` | User FK, optional facility FK, unread/read timestamp |
| `notification_preferences` | `user_id` | Optional per-user settings; threshold between 1 and 100 |

## Migrations

| Version | Change |
|---|---|
| V1 | Facilities |
| V2 | Devices |
| V3 | Occupancy history and state; composite device/facility integrity |
| V4 | Users |
| V5 | Device commands |
| V6 | Sensor measurements |
| V7 | Opening hours |
| V8 | Favorites |
| V9 | Notifications and preferences |

Source of truth: [`src/main/resources/db/migration`](https://github.com/muhammad-abdallah/CampusFlow-TFSD/tree/main/src/main/resources/db/migration). Never edit an already applied migration for a schema change; add a new version and verify upgrades. Database integration tests exercise schema constraints and entity mapping.

## Integrity, querying and persistence

Foreign keys protect relationships; unique keys enforce identity and prevent duplicate events. Indexes support facility/time history and measurements, pending commands and per-user notifications. Services enforce additional rules such as one pending command per device, non-overlapping opening intervals, authorization and valid measurement units. SQL constraints are not a replacement for request validation.

Local application and test databases are separate. Docker volumes retain MariaDB data after a normal restart or `down`. The clean-checkout acceptance test verified persistence of a synthetic account after restarting both containers. Do not use `down -v` on data you want to retain; do not regenerate credentials while reusing initialized volumes. Operational backup/restore testing remains outside the verified scope. See [Docker](docker.md).
