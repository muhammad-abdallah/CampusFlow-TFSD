# CampusFlow — Backend

[![CI](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/workflows/ci.yml)
[![Documentation](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/workflows/docs.yml/badge.svg?branch=main)](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/workflows/docs.yml)
[![Release](https://img.shields.io/github/v/release/muhammad-abdallah/CampusFlow-TFSD)](https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases)

**[Technical documentation website](https://muhammad-abdallah.github.io/CampusFlow-TFSD/)** |
**[TFSD assessment](README-TFSD.md)** |
**[Releases](https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases)**


CampusFlow is a semester project for the CPS2 master's programme. The backend provides a REST API for discovering campus facilities, reporting their occupancy and environmental measurements, and managing student preferences. It connects the web and Android clients to the registered device gateway and stores their data in a relational database.

## Features

- Facility and device administration; student registration and authentication.
- Current occupancy, available places, history and freshness information.
- Device heartbeats, sensor measurements and bidirectional occupancy correction commands.
- Facility search, weekly opening hours and personal favorites.
- Statistics, historical-average predictions and in-app notifications.

The backend has been tested with synthetic devices. Integration with the actual embedded hardware and both user interfaces remains to be verified.

## Technology

Java 25, Spring Boot 4.2.1, Spring MVC, Spring Security, Spring Data JPA/Hibernate, MariaDB 11.8, Flyway, Gradle Wrapper 9.9.4, JUnit 5/Mockito, springdoc OpenAPI, Docker Compose, GitHub Actions, GitLab CI and Material for MkDocs. The dependency versions are defined in `build.gradle`, `gradle/wrapper/gradle-wrapper.properties` and `compose.yaml`.

## Quick start

Prerequisites: Git, Bash, Python 3, curl, Docker Engine (or Docker Desktop), Compose v2 with `up --wait`, Buildx, access to the Docker daemon and Internet access on the first build. Run commands from the backend directory. No host Java or MariaDB installation is needed for this path. Port 8080 should be free.

```bash
bash scripts/campusflow-docker.sh --verify
curl -fsS http://127.0.0.1:8080/actuator/health
```

The script creates private local credentials in `.env.docker`, runs the Gradle build against a separate test database and starts the runtime stack after successful tests. The health endpoint should return `status: UP`. If port 8080 is occupied, run `--setup`, edit `CF_DOCKER_PORT` in `.env.docker` and repeat `--verify`; use the selected port in subsequent URLs.

### Administrator and API access

```bash
bash scripts/campusflow-docker.sh --bootstrap-admin
```

Enter a private email and a password of at least 12 characters (at most 72 UTF-8 bytes). After successful startup, stop the temporary bootstrap process with Ctrl+C. The regular server stays running. An existing administrator is not reset. Enable the interactive API documentation locally:

```bash
CF_DOCKER_DOCS_ENABLED=true docker compose --env-file .env.docker \
  -p campusflow-backend up -d --wait backend
```

Open [Swagger UI](http://127.0.0.1:8080/swagger-ui.html). Call `POST /api/v1/auth/login` and authorize with the returned access token. Students can also register using `POST /api/v1/auth/register`. Device routes use a separate `X-API-Key`, issued on registration by an administrator. See the [API guide](docs/openapi.md) and [static contract](docs/openapi.json).

### Optional demonstration

```bash
bash scripts/campusflow-demo.sh --seed
```

This creates synthetic facilities, a student, virtual devices and sample data through the API. It requires an administrator login. Keep the printed private state file; run the printed refresh command just before showing live occupancy. Repeated seeding creates additional records. See [handover](docs/handover.md) for the demonstration sequence.

### Stop

```bash
docker compose --env-file .env.docker -p campusflow-backend down
```

Named volumes persist. Do not add `-v` unless you intend to delete data. Do not commit `.env.docker`, demo state files or credentials. The backend is published on loopback only by default; remote integration needs deliberate networking, CORS and HTTPS configuration.

## Architecture and source organization

```mermaid
flowchart LR
    W[Web client] -->|REST / JWT| B[Spring Boot backend]
    M[Android client] -->|REST / JWT| B
    E[Embedded devices] <-->|BLE: integration pending| G[Gateway]
    G <-->|REST / device API key| B
    B <-->|JPA / SQL| D[(MariaDB)]
```

The application is a modular monolith, organized by feature under `src/main/java/com/campusflow/backend/`. Controllers handle HTTP, services implement use cases, repositories perform persistence and DTOs define API payloads. Flyway migrations are in `src/main/resources/db/migration/`; tests are in `src/test/java/`. Docker and Gradle configuration are at the repository root.

## Verify, document, release

Run `bash scripts/campusflow-docker.sh --verify` to execute the full test suite and local runtime smoke checks. GitHub Actions automatically builds and tests the independent backend on Java 21 and Java 25, performs Gitleaks security analysis, and publishes build artifacts and test reports. Version-tag pushes trigger automated GitHub Releases. The collaborative semester project retains its separate GitLab CI configuration. See [verification](docs/testing.md) for evidence and [release checklist](docs/release.md) for the remaining release gates.

## Documentation

| Guide | Purpose |
|---|---|
| [Architecture](docs/architecture.md) | Components, design decisions and data flow |
| [Database](docs/database.md) | Relational schema, constraints and migrations |
| [Testing](docs/testing.md) | Verification procedure and results |
| [Development](docs/development.md) | Contributions, tools, sources and limitations |
| [Release](docs/release.md) | Release gates and reproducible delivery |
| [Docker](docs/docker.md) · [CI](docs/ci.md) | Build, runtime and pipeline |
| [Auth](docs/auth-api.md) · [Telemetry](docs/telemetry-api.md) | Human and gateway contracts |
| [Commands and measurements](docs/commands-measurements-api.md) | Device communication |
| [Discovery](docs/discovery-api.md) · [Analytics](docs/analytics-api.md) | Client features |
| [OpenAPI](docs/openapi.md) · [Handover](docs/handover.md) | API reference and demonstration |

## Scope and limitations

This is a university prototype, not a production deployment. Predictions are averages of historical samples, not trained ML models. Device sequence numbers must survive restart; hardware and gateway behavior remain to be confirmed. Production HTTPS, rate limiting, credential recovery/rotation, backup/restore and real push notifications are outside the current implementation. See [development notes](docs/development.md).
