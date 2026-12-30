# CampusFlow backend — handover and demonstration

CampusFlow provides facility discovery, occupancy reporting and history, device
management, user accounts, commands, environmental readings, schedules, favorites,
statistics, historical-average predictions and in-app notifications. It is a
Spring Boot / Java 25 modular monolith, using Gradle, JPA, MariaDB 11.8 and Flyway.

## Start from a clean checkout

Install Docker Engine with Compose v2 and Buildx, Git and Python 3. Use a user
with access to the Docker daemon. Run all commands from `backend/` (or the
standalone backend repository root). Port 8080 must be free.

```bash
bash scripts/campusflow-docker.sh --verify
```

This provisions a private `.env.docker`, runs the isolated MariaDB test suite,
builds the application image and starts the backend and its database. It does
not require a native Java or MariaDB installation. Allow outbound access for
Docker images and Gradle dependencies. Keep `.env.docker` out of Git.

```bash
curl -fsS http://127.0.0.1:8080/actuator/health
docker compose --env-file .env.docker -p campusflow-backend ps
```

If no administrator account exists in this Docker database:

```bash
bash scripts/campusflow-docker.sh --bootstrap-admin
```

Choose a new private email/password (minimum 12 characters). The bootstrap
container does not publish an additional host port. Stop it with Ctrl+C once
startup is complete. An already existing administrator is not reset by this
command. The regular backend remains running. Never commit credentials.

For interactive API documentation, explicitly enable Swagger for local use:

```bash
CF_DOCKER_DOCS_ENABLED=true docker compose --env-file .env.docker \
  -p campusflow-backend up -d --wait backend
```

Open <http://127.0.0.1:8080/swagger-ui.html>. Login at `/api/v1/auth/login`,
then use the returned access token with the bearer authorization scheme.
The static contract is `docs/openapi.json` (38 operations at the current
baseline); update it if the API changes.

## Synthetic demonstration data (optional)

```bash
bash scripts/campusflow-demo.sh --seed
```

Only run against a local demonstration database. This explicitly creates a new
batch of clearly labeled synthetic records via the public application API:
three facilities, one student account, three virtual devices, schedules,
favorites, historical readings, fresh readings and environmental measurements.
It also simulates one successful SET_OCCUPANCY command and checks a prediction
and crowd alert. It does not use direct SQL or bypass authentication. No real
campus facilities or hardware are created. Each invocation creates a distinct
batch; this is intentional, not idempotent. A partial failure may leave some
records; no automatic deletion is performed. Keep the printed state file path:
that private JSON contains the student credentials and virtual device keys.

To refresh the live demo readings later, run the command printed by the seeder:

```bash
bash scripts/campusflow-demo.sh --refresh /path/to/private/demo-state.json
```

Occupancy becomes stale after about 120 seconds without a new reading; the
simulated device becomes offline after about 60 seconds without communication.
Refresh just before demonstrating the UI. Do not mix virtual counters with
actual embedded devices; provision a new device/facility for hardware testing.
Never send the state JSON to GitLab or put device keys into frontend code.

## Integration contracts

- Web and mobile: JWT bearer access token, role-based permissions, `/api/v1`.
- Gateway: `X-API-Key`, registered numeric device ID for device routes and stable
  device identifier for occupancy events. Absolute counts, persistent sequence
  numbers, unique event UUIDs, UTC timestamps. Poll pending commands and report
  execution results; submit a new occupancy event after a successful correction.
- API references: `docs/auth-api.md`, `docs/telemetry-api.md`,
  `docs/commands-measurements-api.md`, `docs/discovery-api.md`,
  `docs/analytics-api.md`, `docs/openapi.json`.
- The backend binds to loopback by default. A phone or a gateway on another
  machine cannot use the host's `localhost`. Arrange a trusted test network or
  authenticated HTTPS tunnel, then configure client base URLs and exact browser
  CORS origins. Do not expose demo credentials or plain HTTP to the Internet.

## Acceptance demonstration (actual hardware still required)

1. Start the stack and confirm health; log in as administrator and student.
2. Create and browse facilities, schedules and favorites; student writes to
   administrator-only routes must be rejected.
3. Pair actual embedded devices and gateway; verify the firmware payload and
   sequence behavior against `docs/telemetry-api.md`.
4. Walk through the monitored entrance in both directions. Verify count and
   availability in both clients, then test lost connection and reconnection.
5. Send an administrator command; verify its physical effect and acknowledgment.
   Check environmental readings, statistics, predictions and notifications.
6. Restart containers without removing volumes; verify that data persists.
7. For the final collaborative release, repeat clean-checkout acceptance and
   verify the team GitLab pipeline on the intended release commit.

The demo script simulates the gateway; it does not validate BLE or firmware.
Earlier shared GitLab backend pipelines and independent GitHub Actions
workflows have passed. See [CI verification](ci.md) for the distinction
between backend evidence and final collaborative acceptance.
Production HTTPS, operational backup/restore, rate limiting, refresh tokens and
hardware integration are separate tasks. Historical predictions are descriptive
averages, not an independently validated machine-learning model.

## Stop the stack

```bash
docker compose --env-file .env.docker -p campusflow-backend down
```

Do not use `down -v` unless you intend to delete the database volumes.
See `docs/docker.md` and `docs/ci.md` for more details.
