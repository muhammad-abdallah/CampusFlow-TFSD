# Verification and testing

The verification strategy separates pure business-rule tests, Spring/MariaDB integration tests and deployment acceptance checks. A successful build is necessary but does not prove complete coverage, physical sensor correctness or production readiness.

## Automated tests

- Unit tests cover facility services, occupancy calculation boundaries, credentials, measurement validation, notification rules and prediction calculation.
- Integration tests cover schema and JPA mappings, authenticated REST requests, permissions, duplicates and out-of-order telemetry, device commands, measurements, schedules, favorites, notifications, analytics, OpenAPI and facility concurrency/replacement recovery.
- Runtime smoke checks verify application health and rejection of anonymous facility access. The demo seeder additionally exercises authenticated APIs with synthetic data.

Run from the backend directory:

```bash
bash scripts/campusflow-docker.sh --verify
```

This runs `./gradlew --no-daemon clean build` in the Java 25 test image with a separate MariaDB service, then launches the normal backend only after successful tests. Host application data is not used for tests. The Gradle HTML and XML reports are produced inside the test container; the default helper removes that container afterward. GitHub Actions retains reports as artifacts and publishes release reports; the collaborative GitLab pipeline also retains test reports.

To inspect individual suite counts locally without retaining a container, after setup:

```bash
docker compose --env-file .env.docker -p campusflow-backend --profile test build tests
docker compose --env-file .env.docker -p campusflow-backend --profile test up -d --wait db-test
docker compose --env-file .env.docker -p campusflow-backend --profile test run --rm --no-deps tests \
  bash -c './gradlew --no-daemon clean build && grep -h "<testsuite " build/test-results/test/TEST-*.xml'
docker compose --env-file .env.docker -p campusflow-backend --profile test stop db-test
```

Read the `tests`, `failures`, `errors` and `skipped` attributes. Do not claim a particular total from `BUILD SUCCESSFUL` alone. Stop `db-test` even if a test fails. For the shared runner, see [CI](ci.md).

## Recorded verification

| Evidence | Result |
|---|---|
| Earlier native/Docker regression baseline | 68 tests at the pre-hardening baseline |
| Demo seed and refresh, 21 Dec 2026 | Passed; synthetic facilities, devices, student and simulated commands/alerts |
| Isolated clean checkout at `99cc298`, 21 Dec 2026 | Passed: fresh build, health, anonymous rejection, 38 OpenAPI operations, 9 migrations, 12 tables including Flyway metadata, account persistence and login after restart; temporary volumes removed |
| Hardening build, committed as `0fffe9e`, 21 Dec 2026 | Full Docker Gradle build and runtime smoke checks passed; 14 additional tests expected, 82 total expected (individual XML totals not captured in supplied console log) |
| OpenAPI export at `973b270` | Exported from running updated application |
| Shared GitLab backend pipeline | Earlier team verification passed (pipeline #23052 and subsequent branch pipelines #23055–#23058); see [CI](ci.md). |
| Independent TFSD Docker test run | 82/82 passed; 19 XML reports; 0 failures, errors or skipped tests. |
| Independent GitHub Actions matrix and release | Java 21 and 25 each passed 82/82 tests; see [CI](ci.md) and [release](release.md). |
| Final clean checkout at `13e5163b`, 21 Dec 2026 | Passed: 82 tests, 82 passed, 0 failures, 0 errors, 0 skipped; 19 JUnit reports. All runtime acceptance checks passed. |
| Real web/mobile/gateway and embedded integration | Pending |

The clean-checkout acceptance procedure uses a separate clone, fresh credentials, isolated Docker project/volumes and a separate loopback port. It runs the build and validates startup, schema, security, API metadata and persistence. The private development acceptance helper is not required for normal installation. Reproduce the key checks with the commands above, [Docker](docker.md) and [handover](handover.md) on a fresh checkout. Preserve console results and the exact tested commit for the release.

## Manual integration acceptance

| Scenario | Expected result |
|---|---|
| Register and login as student | JWT issued; own profile readable |
| Student attempts administrator mutation | 403; data unchanged |
| Gateway sends fresh snapshot | Current count and available places reflect it |
| Retry exact event; submit older event | No duplicate state change; history rules preserved |
| Stop gateway, then reconnect | Stale/offline state indicated; new valid snapshot restores live state |
| Disable original counter, register replacement | Fresh replacement snapshot accepted; history retained |
| Administrator sends correction | Gateway executes once, acknowledges, reports actual count |
| Web and Android read same facility | Consistent count and freshness |
| Restart application and database without deleting volumes | Existing account and data remain accessible |

Run the last integration scenarios with actual hardware before claiming end-to-end success. Record actual observed results and failures, rather than marking this table as passed in advance.
