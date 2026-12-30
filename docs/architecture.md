# Architecture

## Scope and responsibilities

The Spring Boot backend is the central service of CampusFlow. Web and Android clients consume JSON through `/api/v1`; the gateway submits absolute occupancy and environmental readings and polls for commands. Actual BLE wiring, device firmware and gateway protocol are responsibilities of the embedded integration, not implemented by this backend. The diagrams describe the intended integrated system; backend HTTP behavior has been verified with virtual devices.

```mermaid
flowchart TB
    Client[Web and Android] -->|JWT| HTTP[REST controllers and DTOs]
    Gateway[Device gateway] -->|X-API-Key| HTTP
    HTTP --> Sec[Security and device authorization]
    Sec --> Services[Feature services / transactions]
    Services --> Repos[Spring Data JPA repositories]
    Repos --> DB[(MariaDB)]
    Migration[Flyway migrations] --> DB
```

The security filter chain authenticates human JWTs before controller execution; device authentication is enforced in the device-access logic. The diagram is a logical responsibility view, not a literal method call order.

## Modules

| Package | Responsibility |
|---|---|
| `facility`, `device` | Facility lifecycle, registered device identity and heartbeat |
| `occupancy` | Event ingestion, authoritative source, current state and history |
| `command`, `measurement` | Pending commands, acknowledgments and environmental readings |
| `user`, `security` | Registration, login, roles and credential verification |
| `schedule`, `favorite` | Opening hours and personal facility selection |
| `analytics`, `notification` | Statistics, predictions and threshold alerts |
| `docs` | OpenAPI configuration |

## Occupancy ingestion

```mermaid
sequenceDiagram
    participant G as Gateway
    participant A as REST API / service
    participant D as MariaDB
    G->>A: POST /occupancy/events (key, UUID, sequence, absolute count)
    A->>D: Authenticate device and lock relevant rows
    A->>D: Check duplicate / sequence and authoritative source
    alt Exact retry
        A-->>G: 200 DUPLICATE
    else New accepted event
        A->>D: Persist history and update state if applicable
        A->>D: Persist eligible notifications in transaction
        A-->>G: 201 APPLIED or HISTORICAL
    else Invalid or conflicting event
        A-->>G: Appropriate 4xx response
    end
```

The gateway sends absolute counts, not increments. UUID and device/sequence uniqueness provide idempotency; older events may enrich history without replacing newer state. A facility has at most one authoritative occupancy source. The original source must be disabled administratively before a replacement can send a fresh `SNAPSHOT`; history remains intact. Database write locks protect updates, including facility soft deletion. The counter must preserve its sequence across restarts. See [telemetry](telemetry-api.md) for precise rules.

No reading means unknown, not zero. Device heartbeat timeout is 60 seconds and measurement freshness timeout is 120 seconds by default. Values may be retained when stale; a heartbeat alone does not make an old count fresh. Availability is clamped at zero when occupancy exceeds capacity.

## Command flow

```mermaid
sequenceDiagram
    participant Admin
    participant API as Backend
    participant G as Gateway
    Admin->>API: POST /devices/{id}/commands (SET_OCCUPANCY)
    G->>API: GET /devices/{id}/commands/pending
    API-->>G: Pending command
    Note over G: Apply correction once (physical behavior to verify)
    G->>API: PATCH /devices/{id}/commands/{commandId}
    G->>API: POST /occupancy/events (new absolute reading)
    Admin->>API: GET /facilities/{id}/occupancy
    API-->>Admin: Updated occupancy
```

The final read is an explicit client request, not a server push. An acknowledgment does not itself update occupancy. A failed command records its error; retries must avoid repeating physical effects.

## Design decisions

| Decision | Rationale and trade-off |
|---|---|
| Modular monolith | One deployable application and simple transactions; modules are not independent services. |
| Relational storage | Referential integrity and consistent writes; MariaDB is a required runtime dependency. |
| Event history plus current state | Efficient current reads and historical analysis, at the cost of retaining two representations. |
| REST and polling | Simple cross-platform contract and retry behavior; polling adds delay compared with a push channel. |
| Separate human and device credentials | Least privilege across callers; device key provisioning is operational work. |
| Flyway and Docker | Repeatable schema and runtime setup; credentials and volumes require explicit handling. |
| Historical average prediction | Transparent baseline with little data; limited accuracy and no holiday adjustment. |

## Security boundaries

Public registration assigns STUDENT; administrator operations require ADMIN. JWTs use a signed HS256 token with issuer, audience and 900-second expiration; current roles are loaded from storage. Passwords are BCrypt hashes, device keys are random and stored as hashes. CORS is restricted to configured browser origins. Local Docker exposes only the application loopback port and does not publish MariaDB. Remote HTTPS and production secret handling are not implemented. See [authentication](auth-api.md) and [Docker](docker.md).
