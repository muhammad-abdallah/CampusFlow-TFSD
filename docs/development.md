# Development methodology and limitations

## Scope and contributions

CampusFlow is a team project. Muhammad Abdallah is responsible for the backend component. The web frontend, Android application and embedded devices are separate team components; their final contributions and integration status should be confirmed in the shared project documentation. Backend commits and source files record the implementation evolution; the initial database/schema work, telemetry, security, analytics, delivery configuration and hardening were developed in successive batches.

## Workflow

The backend uses Git for version control, Gradle Wrapper for builds, Flyway for schema evolution and isolated MariaDB databases for verification. Changes are checked with unit/integration tests before local Docker runtime checks. API contract changes are exported from the running application. GitHub Actions provides verified multi-version continuous integration, automated secret analysis and release publication for the independent backend. The collaborative semester project retains its separate GitLab CI configuration. Documentation accompanies the code and identifies unverified assumptions. Release steps are in [release.md](release.md).

Development used AI assistance (ChatGPT) for architecture discussion, substantial source and test generation, debugging, refactoring, scripts and documentation. Generated changes were applied to the local repository and verified through local builds and acceptance runs. This record distinguishes assistance from execution evidence; it does not claim independent authorship of generated material. Course-specific disclosure requirements should be confirmed before submission. One-time development generators are not required to run the delivered application; retain the development history and distinguish them from operational Docker/demo helpers.

## Technical references

These are relevant official references for the dependencies in the implementation, not a claim that every reference was consulted during coding. Exact dependency versions are recorded in the repository configuration.

- [Spring Boot reference](https://docs.spring.io/spring-boot/), [Spring Security reference](https://docs.spring.io/spring-security/reference/), [Spring Data JPA reference](https://docs.spring.io/spring-data/jpa/reference/).
- [Gradle user manual](https://docs.gradle.org/current/userguide/userguide.html), [JUnit user guide](https://junit.org/junit5/docs/current/user-guide/), [Mockito](https://site.mockito.org/).
- [MariaDB documentation](https://mariadb.com/docs/), [Flyway documentation](https://documentation.red-gate.com/flyway), [springdoc OpenAPI](https://springdoc.org/).
- [Docker Compose documentation](https://docs.docker.com/compose/), [GitLab CI documentation](https://docs.gitlab.com/ci/).

## Known limitations

| Area | Limitation |
|---|---|
| Device integration | Real BLE/gateway contract, persistence of sequences, replay behavior and physical command effects unverified. |
| Availability | Current state is based on one authoritative source; replacement requires disabling the old device and sending a fresh snapshot. |
| Predictions | Four-week same weekday/hour historical sample average; at least two comparable weeks; no holiday adjustment or validated forecast accuracy. |
| Security | No refresh tokens, password reset, rate limiting or production HTTPS/secret management. Local demonstration only by default. |
| Notifications | In-app only; repeated threshold crossings may create more notifications; no retention policy. |
| Operations | No verified backup/restore, production monitoring or automatic deployment. |
| Build and release | Backend clean-checkout acceptance and earlier shared GitLab pipelines passed; the independent TFSD CI and release workflows are verified. Final collaborative release acceptance and resolution of the original shared-runner networking issue remain separate. Base container tags are version-series tags rather than immutable digests. |
| UI integration | Web and Android behavior must be confirmed against the current API. |

## Maintenance

Keep API behavior in the source and OpenAPI export synchronized. Prefer targeted, tested fixes over adding features before the demonstration. Do not publish private credentials, demo state files or database volumes. Do not claim that simulated data represents actual campus occupancy.
