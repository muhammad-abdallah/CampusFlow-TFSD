# Technological Foundations of Software Development

## TODO 6 — Docker and CI/CD

**Student:** Muhammad Abdallah  
**Programme:** M1 Cyber Physical and Social Systems (CPS2)  
**Institution:** Mines Saint-Étienne / Université Jean Monnet  
**Academic year:** 2026–2027  
**Instructor:** Maxime Lefrançois  
**Project:** CampusFlow Backend  
**Submission deadline:** 9 January 2027, 01:00  

**Repository:**  
https://github.com/muhammad-abdallah/CampusFlow-TFSD

**Course instructions:**  
https://ci.mines-stetienne.fr/courses/tfsd/course-6.html

---

## Table of contents

1. Project presentation
2. Project scope and individual contribution
3. Assessment requirements
4. Docker and Docker Compose
5. Continuous integration: Java build and test matrix
6. Automated security analysis
7. Automated releases and changelog generation
8. Documentation publication
9. Development history
10. Reproduction instructions
11. Demonstration and supporting evidence
12. Conclusion

---

## 1. Project presentation

CampusFlow is an application designed to monitor facility
occupancy and availability in real time.

The complete application is a multi-component academic project
comprising:

- A Spring Boot backend.
- A web frontend.
- A mobile application.
- Embedded devices responsible for collecting measurements.

The backend provides the central application logic, persistence,
authentication, authorization and communication interfaces used
by the other components.

Its main responsibilities include:

- Facility management.
- Occupancy tracking.
- Facility discovery and availability.
- Device registration and management.
- Telemetry and environmental measurements.
- Device commands.
- User authentication and authorization.
- Occupancy analytics.
- Notifications.

The backend exposes REST APIs and uses MariaDB for persistent
storage.

### 1.1 Technology stack

| Technology | Purpose |
|---|---|
| Java 25 | Default application development platform |
| Java 21 | Additional CI compatibility target |
| Spring Boot 4.2.1 | Application framework |
| Spring Security | Authentication and authorization |
| Spring Data JPA | Persistence |
| MariaDB 11.8 | Relational database |
| Flyway | Database schema migrations |
| Gradle 9.9.4 | Build and dependency management |
| JUnit | Automated testing |
| SpringDoc OpenAPI | API documentation |
| Docker | Application containerization |
| Docker Compose | Multi-container orchestration |
| GitHub Actions | Continuous integration and delivery |
| Gitleaks | Automated secret detection |

---

## 2. Project scope and individual contribution

CampusFlow is originally developed as a collaborative semester
project.

My individual responsibility concerns the backend module.

For this assignment, I created an independent GitHub repository
containing my backend implementation and its original individual
Git development history.

This decision allows me to implement and experiment with CI/CD
infrastructure without modifying the shared semester project
or interfering with the work of other team members.

The original Git history contains 14 development commits,
including the application implementation, database integration,
security, tests, Docker configuration and documentation.

The initial backend baseline is represented by commit:

`0298894` — chore: prepare backend version 0.1.0

Subsequent commits in this repository document the additional
work performed for the TFSD assignment.

The assignment concerns my individual backend module, not
the implementation of the frontend, mobile application or
embedded devices developed by other team members.

The backend itself is a multi-container application consisting
of a Spring Boot application and a MariaDB database.

The frontend is not included in the Docker deployment
demonstrated in this repository. This scope follows my
individual contribution to the multi-component project.

---

## 3. Assessment requirements

The following table reproduces the structure of the TODO 6
assessment requirements.

| Requirement | Points | Status |
|---|---:|---|
| Docker multi-container deployment and demonstration | 5 | Technical verification performed; final demonstration pending |
| Automated build and test matrix | 1 | Implemented and verified |
| Automated analysis on commits | 1 | Implemented and verified |
| Automated releases, artifacts, reports and changelog | 2 | Implemented and verified |
| Automated documentation publication | 1 | Implemented and verified |
| **Total** | **10** | |

The statuses describe implementation progress and do not
represent awarded marks.

---

## 4. Docker and Docker Compose — 5 points

### 4.1 Objective

The objective is to package the backend application and its
dependencies into containers and provide a reproducible local
deployment using Docker Compose.

The deployment does not require Java, Gradle or MariaDB to be
installed directly on the host computer.

Docker provides the application runtime, while Docker Compose
coordinates the backend and database services.

### 4.2 Relevant files

| File | Responsibility |
|---|---|
| `Dockerfile` | Application image construction |
| `compose.yaml` | Runtime and testing services |
| `.dockerignore` | Docker build-context exclusions |
| `.gitignore` | Git exclusions |
| `scripts/campusflow-docker.sh` | Configuration and deployment automation |
| `docs/docker.md` | Detailed Docker instructions |

### 4.3 Multi-stage Docker image

The Dockerfile contains four named stages:

1. `build`: provides the Java JDK, Gradle Wrapper and source code.
2. `tests`: executes the complete Gradle build and test suite.
3. `package`: produces the executable Spring Boot JAR.
4. `runtime`: provides the Java runtime and executable application.

The production runtime image uses a JRE rather than a full JDK.

Compilation tools and development dependencies are not
required in the final runtime image.

The application runs as an unprivileged user with UID and
GID 10001.

The default Docker runtime uses Java 25.

### 4.4 Docker Compose architecture

The runtime deployment contains two services:

```text
Host machine
    |
    | HTTP
    v
Spring Boot backend
    |
    | JDBC / Docker internal network
    v
MariaDB database
    |
    v
Persistent Docker volume
```

The backend communicates with MariaDB through Docker's
internal service discovery using the database service name.

The database port is not published to the host machine.

The backend HTTP port is bound to the host loopback interface
for local development and demonstration.

### 4.5 Service descriptions

| Service | Purpose |
|---|---|
| `backend` | Spring Boot REST application |
| `db` | Application MariaDB database |
| `tests` | Containerized Gradle build and test execution |
| `db-test` | Independent MariaDB test database |

The testing services are enabled through the Docker Compose
`test` profile.

The application and test databases are independent.

### 4.6 Persistent storage

Docker Compose defines three named volumes:

| Volume | Purpose |
|---|---|
| `db-data` | Persistent application database |
| `test-data` | Independent test database |
| `gradle-cache` | Cached Gradle dependencies |

Database contents are stored independently of the lifecycle
of the database container.

Removing containers with `docker compose down` preserves
the named volumes unless volume removal is explicitly requested.

### 4.7 Health checks and service dependencies

MariaDB provides a health check that verifies connectivity
and InnoDB initialization.

The backend depends on the database becoming healthy before
starting.

The backend exposes the Spring Boot Actuator health endpoint:

`/actuator/health`

Docker periodically checks this endpoint to determine whether
the application is healthy.

This avoids relying solely on whether a container process
is running.

### 4.8 Security configuration

The Docker implementation includes:

- A non-root application runtime user.
- Removal of unnecessary Linux capabilities.
- Prevention of privilege escalation.
- No published MariaDB port.
- Locally generated database credentials.
- A separately generated JWT signing secret.
- Restricted permissions on the local credential file.
- Exclusion of local credentials from Git.
- Exclusion of sensitive files from the Docker build context.

Database passwords are generated using Python's
cryptographically secure `secrets` module.

The JWT signing key is generated from 32 random bytes.

The generated `.env.docker` file uses permission mode `600`
and must not be committed to Git.

This is a local development and demonstration configuration.
Docker administrators can inspect container environment
variables, so it is not presented as a complete production
secret-management solution.

### 4.9 Deployment automation

The provided Bash script supports the following modes:

| Mode | Purpose |
|---|---|
| `--setup` | Prepare configuration and credentials |
| `--generate-only` | Prepare or verify generated configuration files |
| `--verify` | Execute tests and deploy the application |
| `--run-local` | Build and deploy the application |
| `--bootstrap-admin` | Initialize the first administrator |

The verification workflow includes:

1. Configuration preparation.
2. Credential generation.
3. Docker availability checks.
4. Docker Compose configuration validation.
5. Initialization of an independent test database.
6. Execution of the Gradle build and test suite.
7. Application image construction.
8. Application deployment.
9. Health verification.
10. Verification that anonymous access to a protected API
    endpoint is rejected.

The helper script uses the default Compose project name
`campusflow-backend`.

For isolated TFSD demonstrations, the manual Compose commands
in Section 10 use a separate project name and host port.

This prevents interference with other local CampusFlow
deployments.

### 4.10 Experimental verification

The existing Docker implementation was
audited using a clean Git worktree of the team backend baseline
at commit `e450f8d`.

An independent Compose project, database volume, network,
credential file and host port were used.

The following results were obtained:

| Experiment | Observed result |
|---|---|
| Clean-checkout configuration | Successful |
| Credential generation | Successful |
| Credential permissions | 600 |
| Git credential exclusion | Confirmed |
| Docker Compose validation | Successful |
| Containerized Gradle build | BUILD SUCCESSFUL |
| Containerized build duration | 1 minute 50 seconds |
| Runtime image build | Successful |
| MariaDB initialization | Healthy |
| Backend initialization | Healthy |
| Application health endpoint | UP |
| Anonymous protected API access | HTTP 401 |
| Runtime user | UID 10001 |
| Runtime group | GID 10001 |
| Dropped capabilities | ALL |
| Privileged execution | false |
| Database host port publication | None |
| Named database volume | Correctly mounted |

The runtime image build reused cached Docker layers.

The clean checkout, independent database initialization and
runtime deployment were verified, but a completely uncached
runtime image build was not performed during this experiment.

### 4.11 Database persistence experiment

The persistence experiment consisted of:

1. Creating a temporary table in the isolated audit database.
2. Inserting a record with ID 1.
3. Removing the application and database containers.
4. Removing their Docker network.
5. Recreating the services without deleting the database volume.
6. Querying the database again.

The inserted record was:

```text
id    message
1     TFSD6 persistence verified
```

After recreating the containers, the same record was recovered.

This experimentally confirms that the named Docker volume
preserves database data independently of container lifecycles.

Both recreated services also returned to a healthy state.

### 4.12 Isolation from the semester project

The existing CampusFlow deployment on port 8080
was verified healthy after the isolated Docker audit.

The independent audit deployment used port 18080.

The original deployment returned:

```json
{"groups":["liveness","readiness"],"status":"UP"}
```

The audit confirmed that independent Compose projects can run
simultaneously without sharing database volumes or host ports.

The final Docker demonstration will be performed directly
from this independent GitHub repository to confirm that the
same deployment properties remain reproducible here.

### 4.13 Demonstration video

**Status:** Pending.

The final video will demonstrate:

- Repository structure.
- Dockerfile stages.
- Docker Compose services.
- Secure configuration generation.
- Application deployment.
- Container health checks.
- REST API accessibility.
- Non-root execution.
- Database persistence.
- Containerized tests.

Video link or submitted filename: To be added.

---

## 5. Continuous integration: Java build and test matrix — 1 point

### 5.1 Objective

Automatically build and test the application on two Java
versions whenever changes are pushed to the repository.

The selected versions are:

- Java 21 LTS.
- Java 25 LTS.

Java 25 remains the default development and Docker version.

Java 21 provides an additional compatibility target.

### 5.2 Configurable Java toolchain

Originally, the Gradle build configuration required Java 25
unconditionally.

The toolchain was modified to accept a Gradle property named
`javaVersion`, while preserving Java 25 as the default.

```groovy
java {
    toolchain {
        languageVersion = JavaLanguageVersion.of(
            providers.gradleProperty('javaVersion')
                .getOrElse('25')
                .toInteger()
        )
    }
}
```

The application can therefore be compiled using either
version:

```bash
./gradlew -PjavaVersion=21 clean build
./gradlew -PjavaVersion=25 clean build
```

Without the property, Gradle continues to select Java 25.

No application Java source changes were required to support
both versions.

### 5.3 Local compatibility verification

Before implementing the CI matrix, both application and test
sources were compiled locally.

| Java version | Compilation result | Duration |
|---|---|---|
| Java 21 | BUILD SUCCESSFUL | 9 seconds |
| Java 25 | BUILD SUCCESSFUL | 7 seconds |

The compilation generated non-blocking deprecated API
warnings in test sources.

Both builds completed successfully.

### 5.4 GitHub Actions workflow

The CI workflow is defined in:

`.github/workflows/ci.yml`

It is triggered by:

- Git pushes.
- Pull requests.
- Manual workflow execution.

The workflow uses a matrix strategy:

```yaml
strategy:
  fail-fast: false
  matrix:
    java: ['21', '25']
```

Each Java version is executed in an independent
GitHub-hosted Ubuntu runner.

Each job performs:

1. Source-code checkout.
2. Java installation and configuration.
3. Gradle dependency-cache preparation.
4. MariaDB service initialization.
5. Application compilation.
6. Unit and integration test execution.
7. Executable JAR generation.
8. Test-report publication.
9. Build-artifact publication.

The `fail-fast: false` configuration allows both matrix jobs
to complete independently if one encounters a failure.

### 5.5 Continuous integration database

Each matrix job receives an independent MariaDB service
container.

The database is configured with disposable CI-only credentials.

The database port is dynamically assigned by the runner.

Database health checks ensure that MariaDB is ready before
the application tests execute.

The test database is not connected to any production or
local CampusFlow database.

### 5.6 First successful pipeline

The first GitHub Actions pipeline was triggered automatically
following commit:

`c219b29` — feat(ci): build and test CampusFlow on Java 21 and 25

**Pipeline URL:**

https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52257198423


**Overall result:** Success

**Total duration:** 2 minutes 19 seconds

| Job | Status | Duration |
|---|---|---|
| Java 21 | Success | 1 minute 59 seconds |
| Java 25 | Success | 2 minutes 15 seconds |

### 5.7 Verified test results

JUnit XML reports were downloaded from GitHub Actions and
parsed to verify the exact test results.

| Metric | Java 21 | Java 25 | Total |
|---|---:|---:|---:|
| XML reports | 19 | 19 | 38 |
| Tests executed | 82 | 82 | 164 |
| Passed | 82 | 82 | 164 |
| Failures | 0 | 0 | 0 |
| Errors | 0 | 0 | 0 |
| Skipped | 0 | 0 | 0 |

All 164 test executions passed.

This demonstrates that the application builds and executes
its automated test suite successfully on both Java versions.

### 5.8 Published CI artifacts

The pipeline successfully generated four artifacts:

- `test-reports-java-21`
- `test-reports-java-25`
- `build-artifacts-java-21`
- `build-artifacts-java-25`

The reports include JUnit XML results and HTML test reports.

The build artifacts contain the executable Spring Boot JAR.

Artifacts are retained for 14 days.

The automated release workflow publishes persistent build
artifacts and test reports, as described in Section 7.

### 5.9 Requirement status

Implemented and experimentally verified.

Both matrix jobs successfully compiled, tested and packaged
the application following a Git push.

---

## 6. Automated security analysis — 1 point

### 6.1 Objective

Automatically analyze committed source code and Git history
to detect accidentally exposed credentials and secrets.

Gitleaks was selected because the assessment explicitly
accepts automated analysis for the presence of secrets
in commits.

### 6.2 Selected analysis tool

Gitleaks is an automated secret-detection tool.

Official project:

https://github.com/gitleaks/gitleaks

It analyzes Git history for potentially sensitive values,
including credentials, tokens and API keys.

### 6.3 Initial security audit

Before publishing the repository on GitHub, the complete
reachable Git history was inspected.

An initial filename inspection found no historical files
matching the checked sensitive-file patterns.

A Gitleaks scan subsequently reported:

- 13 commits scanned, as reported by Gitleaks.
- Approximately 743.15 KB analyzed.
- Two potential secret findings.

Both findings originated from commit:

`2271894e008473cf225c821d69cef132799075dd`

The affected files were:

| File | Line | Detection rule |
|---|---:|---|
| `build.gradle` | 50 | generic-api-key |
| `scripts/campusflow-security.sh` | 628 | generic-api-key |

### 6.4 Investigation of findings

Both detected values were independently compared against
the known public test-only JWT fixture.

The verification established that:

- Both findings contain the same value.
- Both values match the intentionally public test fixture.
- The current Gradle configuration supplies this fixture
  to automated tests.
- Docker requires a separately supplied JWT secret.
- The application does not provide the public fixture as
  its normal runtime fallback.
- The obsolete security-generation script is no longer
  present in the current repository.

The findings were consequently classified as historical
false positives for the purpose of secret detection.

### 6.5 False-positive management

The file `.gitleaksignore` contains the exact fingerprints
of the two investigated historical findings.

The exceptions are limited to the specific commit,
file, detection rule and line number.

No complete detection rule has been disabled.

Future secret findings remain subject to automated detection.

The original Git development history was preserved without
rewriting commits.

The configuration was introduced in commit:

`c57bdc6` — chore(security): document verified historical Gitleaks false positives

### 6.6 Reproducible scanner configuration

The Gitleaks Docker image is pinned to the following digest:

```text
sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f
```

Pinning the scanner image prevents its version from changing
silently between executions.

Additional security measures include:

- Read-only repository mounting.
- Disabled container network access.
- Complete secret redaction.
- Full reachable Git history inspection.
- Explicit false-positive configuration.

### 6.7 Local reproduction

From the repository root:

```bash
docker run --rm \
  --network none \
  -v "$PWD:/repo:ro" \
  ghcr.io/gitleaks/gitleaks@sha256:c00b6bd0aeb3071cbcb79009cb16a60dd9e0a7c60e2be9ab65d25e6bc8abbb7f \
  git /repo \
  --redact=100 \
  --verbose \
  --no-color \
  --gitleaks-ignore-path /repo/.gitleaksignore \
  --log-opts="--all --root"
```

After investigating and documenting the two exceptions,
the local scan completed successfully:

```text
INF no leaks found
```

This result means that the scanner reported no remaining
unignored findings. It is not a guarantee that every
possible secret can be detected.

### 6.8 Automated GitHub Actions integration

The existing CI workflow was extended with an independent job:

`secret-analysis`

This job performs:

1. Checkout of the complete Git history.
2. Execution of the pinned Gitleaks Docker image.
3. Application of the documented historical exceptions.
4. Secret redaction in diagnostic output.
5. Failure of the analysis job if unignored secrets are found.

The job executes automatically alongside the two Java
build and test jobs.

### 6.9 First automated analysis result


**Pipeline URL:**

https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52258608010

**Job:** Secret analysis - Gitleaks

**Result:** Success

**Duration:** 9 seconds

The complete pipeline finished successfully.

| Job | Result | Duration |
|---|---|---|
| Secret analysis - Gitleaks | Success | 9 seconds |
| Build and test - Java 21 | Success | 1 minute 35 seconds |
| Build and test - Java 25 | Success | 1 minute 30 seconds |

All three jobs passed, and the four expected build and
test-report artifacts were published successfully.

This confirms that automated security analysis operates
alongside the existing Java build and test matrix without
disrupting the application verification process.

### 6.10 Requirement status

Automated security analysis has been implemented and
successfully executed following a Git push.

---

## 7. Automated releases and changelog generation — 2 points

### 7.1 Objective

Automatically publish a GitHub Release when a version tag
is pushed, provided that all required build, test and
security analysis jobs complete successfully.

Each release includes:

- Executable application artifacts for Java 21 and Java 25.
- HTML and XML automated test reports.
- A changelog generated from Git history.
- A reference to the corresponding CI execution.

### 7.2 Versioning strategy

The project uses version numbers in the form MAJOR.MINOR.PATCH.

Annotated Git tags identify individual application versions.

| Tag | Purpose |
|---|---|
| `v0.1.0` | Original verified backend baseline |
| `v0.1.1` | First automatically published release |

The original baseline tag points to commit `0298894`.

The first automated release points to commit `fd68506`.

The application version declared in `build.gradle` must match
the version represented by the Git tag.

The workflow validates this correspondence before publishing
a release.

### 7.3 Workflow architecture

Release automation is implemented as an additional job in:

`.github/workflows/ci.yml`

The release job depends on the existing Java build and test
matrix and the Gitleaks security analysis job.

```mermaid
flowchart TD
    A[Git push] --> B[Build and test Java 21]
    A --> C[Build and test Java 25]
    A --> D[Gitleaks security analysis]
    B --> E{All required jobs passed?}
    C --> E
    D --> E
    E -->|No| F[Release blocked]
    E -->|Yes| G{Version tag push?}
    G -->|No| H[CI completed without release]
    G -->|Yes| I[Download verified CI artifacts]
    I --> J[Package release assets]
    J --> K[Generate changelog]
    K --> L[Publish GitHub Release]
```

The dependency configuration is:

```yaml
needs:
  - build-and-test
  - secret-analysis
```

The release condition is:

```yaml
if: github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')
```

The release job additionally validates that the tag follows
the expected version format.

Normal branch pushes and pull requests continue to execute
continuous integration without publishing a release.

### 7.4 Release permissions and security

The general workflow uses read-only repository permissions.

Only the release job receives:

```yaml
permissions:
  contents: write
```

The release is published using GitHub CLI and the temporary
GitHub Actions workflow token.

No personal access token or permanent release credential
is stored in the repository.

Git checkout credentials are not persisted.

The `--verify-tag` option prevents GitHub CLI from silently
creating a missing release tag.

### 7.5 Artifact collection

The release job downloads artifacts produced by the preceding
build and test jobs in the same workflow execution.

This avoids rebuilding the application after verification.

For each Java version, the release job verifies that:

- The expected build-artifact directory exists.
- Exactly one non-plain JAR is present.
- The corresponding test-report directory exists.
- JUnit XML reports are present.

The executable JARs are renamed to include the application
version and Java version.

The test reports are packaged into separate ZIP archives.

### 7.6 Automatic changelog generation

The complete Git history is retrieved using a checkout
with `fetch-depth: 0`.

The previous version tag is selected from the first-parent
history preceding the tagged commit:

```bash
git describe --tags --first-parent --abbrev=0 --match 'v[0-9]*' HEAD^
```

The changelog is generated from the commits between the
previous tag and the current release commit.

For the first automated release, the corresponding range is:

```bash
git log --format='- %s (%h)' v0.1.0..v0.1.1
```

The generated changelog contains:

- Current release version.
- Previous version tag.
- Commit messages and abbreviated commit hashes.
- Build and test verification results.
- Security analysis result.
- Link to the corresponding GitHub Actions execution.

The same generated Markdown file is used both as the
GitHub Release description and as a downloadable asset.

A previous version tag is required by this implementation.
The initial baseline tag was therefore established before
activating automated release publication.

### 7.7 Verification: normal branch push

The workflow was first tested using a normal push to `main`.

Pipeline:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52676502946

| Job | Result | Duration |
|---|---|---|
| Java 21 build and tests | Success | 2m 7s |
| Java 25 build and tests | Success | 2m 31s |
| Gitleaks security analysis | Success | 11s |
| Publish GitHub Release | Skipped | 0s |

Total workflow duration: 2 minutes 34 seconds.

All four expected CI artifacts were published.

The GitHub CLI command `gh release list` confirmed that
no release had been created.

This verifies that release publication does not occur
during an ordinary branch push.

### 7.8 Verification: version-tag push

The first automated release was triggered using:

```bash
git tag -a v0.1.1 fd68506 -m "CampusFlow backend v0.1.1 - automated CI/CD release"
git push origin v0.1.1
```

These commands describe the completed experiment and
should not be repeated for the existing tag.

The resulting workflow execution is available at:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52677101647

All required build, test and security analysis jobs passed.

The release was automatically published by
`github-actions[bot]`.

Published release:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases/tag/v0.1.1

The release is published as a regular release, not a draft
or prerelease.

### 7.9 Published release assets

| Asset | Purpose | Size |
|---|---|---:|
| `campusflow-v0.1.1-java21.jar` | Java 21 executable application | 61.89 MiB |
| `campusflow-v0.1.1-java25.jar` | Java 25 executable application | 61.89 MiB |
| `test-reports-java21.zip` | Java 21 test reports | 161.75 KiB |
| `test-reports-java25.zip` | Java 25 test reports | 161.76 KiB |
| `CHANGELOG.md` | Automatically generated changelog | 668 bytes |

GitHub also provides source-code archives automatically.

Unlike the temporary CI artifacts, the release assets
remain available with the published release unless
explicitly removed.

### 7.10 Independent release asset verification

All five release assets were downloaded into an isolated
directory outside the source repository.

```bash
RELEASE_DIR=$(mktemp -d)
gh release download v0.1.1 --dir "$RELEASE_DIR"
```

The downloaded files were independently inspected using
Python's ZIP, XML and binary-data processing libraries.

The verification examined archive integrity, executable
JAR manifests, application bytecode, test results and
changelog contents.

| Verification | Java 21 | Java 25 |
|---|---|---|
| JAR archive integrity | PASS | PASS |
| Application classes | 117 | 117 |
| Class-file major version | 65 | 69 |
| Expected bytecode version | PASS | PASS |
| Spring Boot executable manifest | PASS | PASS |
| Implementation version | 0.1.1 | 0.1.1 |
| Spring Boot version | 4.2.1 | 4.2.1 |
| Test-report ZIP integrity | PASS | PASS |
| XML test reports | 19 | 19 |
| Tests executed | 82 | 82 |
| Tests passed | 82 | 82 |
| Failures | 0 | 0 |
| Errors | 0 | 0 |
| Skipped | 0 | 0 |
| HTML report index | Present | Present |

The executable JAR manifests contain:

```text
Main-Class: org.springframework.boot.loader.launch.JarLauncher
Start-Class: com.campusflow.backend.CampusflowBackendApplication
Spring-Boot-Version: 4.2.1
Implementation-Version: 0.1.1
```

The inspected application classes use different class-file
major versions appropriate to their respective Java targets.

This confirms that the two published artifacts were
compiled for their intended Java versions.

The downloaded reports contain a total of 164 successful
test executions, with no failures, errors or skipped tests.

The downloaded JARs were inspected but were not separately
launched during this asset verification experiment.

### 7.11 Changelog accuracy verification

The downloaded `CHANGELOG.md` was compared programmatically
against the actual Git history between `v0.1.0` and `v0.1.1`.

| Metric | Result |
|---|---|
| Expected commits | 5 |
| Published commits | 5 |
| Missing commits | 0 |
| Unexpected commits | 0 |
| Exact changelog comparison | PASS |

The generated changelog includes precisely the commits
introduced after the original baseline.

No manual editing of the generated release description
was required.

### 7.12 Reproducing future releases

For a subsequent release:

1. Select an unused version number.
2. Update the version in `build.gradle`.
3. Commit and push the changes.
4. Verify that the normal CI workflow passes.
5. Create an annotated tag matching the application version.
6. Push the tag.
7. Monitor the automatically triggered workflow.
8. Inspect the published release and its assets.

Existing version tags must not be overwritten merely to
repeat a release demonstration.

Published releases can be inspected using:

```bash
gh release list
gh release view v0.1.1
```

### 7.13 Failure handling and limitations

The release job depends on the successful completion of
both the Java matrix and the security analysis.

A failed required job prevents the release job from running.

Version mismatches, missing build artifacts, missing test
reports or changelog generation failures also prevent
the publication command from being reached.

A deliberately failing test was not introduced during
the verification experiments.

The release dependency mechanism is configured, while the
successful publication and normal-push exclusion scenarios
have been experimentally verified.

### 7.14 Requirement status

Implemented and experimentally verified.

The application has been automatically released with two
executable build artifacts, two complete test-report archives
and an accurate changelog generated from Git history.

All independent release asset inspections passed.

---

## 8. Automated documentation publication — 1 point

### 8.1 Objective

Automatically generate and publish the project's technical
documentation using GitHub Pages.

The publication workflow executes exclusively on pushes
to the main branch.

### 8.2 Documentation scope

The published website contains 15 documentation pages
covering:

- Project overview.
- Application architecture.
- Database schema and migrations.
- Development procedures.
- Docker deployment.
- OpenAPI specifications.
- Authentication and authorization.
- Facility discovery.
- Device telemetry.
- Commands and sensor measurements.
- Analytics.
- Automated testing.
- Continuous integration.
- Release procedures.
- Technical handover.

The website also provides the machine-readable OpenAPI
JSON contract and a searchable documentation index.

### 8.3 Documentation technology

Material for MkDocs converts the existing Markdown
documentation into a static website.

| Component | Configuration |
|---|---|
| MkDocs | 1.6.1 |
| Material for MkDocs | 9.7.6 |
| Python | 3.14 |
| Documentation sources | docs/ |
| Generated website | site/ |
| Configuration | mkdocs.yml |
| Dependencies | requirements-docs.txt |
| Deployment platform | GitHub Pages |
| Automation | GitHub Actions |

The direct documentation dependencies are explicitly
versioned.

The website provides:

- Structured navigation.
- Full-text search.
- Light and dark themes.
- Syntax-highlighted code examples.
- Code-copy controls.
- Mermaid architecture and workflow diagrams.
- Database entity-relationship diagrams.
- Links to source files and assessment evidence.
- Downloadable OpenAPI specification.

The generated website and local Python virtual environment
are excluded from version control through `.gitignore`.

### 8.4 Workflow implementation

The deployment workflow is defined in
[.github/workflows/docs.yml](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/.github/workflows/docs.yml).

It is independent of the application build, test,
security-analysis and release workflow.

Its trigger is:

```yaml
on:
  push:
    branches:
      - main
```

The deployment job additionally checks:

```yaml
if: github.ref == 'refs/heads/main'
```

Consequently, pushes to other branches, pull-request events
and version-tag pushes do not trigger this workflow.

### 8.5 Workflow architecture

```mermaid
flowchart TD
    A[Push to main] --> B[Checkout repository]
    B --> C[Configure GitHub Pages]
    C --> D[Set up Python 3.14]
    D --> E[Install documentation dependencies]
    E --> F[Validate dependencies]
    F --> G[Build MkDocs in strict mode]
    G --> H{Build and file checks passed?}
    H -->|No| I[Deployment blocked]
    H -->|Yes| J[Upload website artifact]
    J --> K[Deploy to GitHub Pages]
    K --> L[Public HTTPS documentation]
```

The workflow contains two jobs.

#### Build documentation

1. Checkout the repository without persistent Git credentials.
2. Configure GitHub Pages.
3. Install Python and the documentation dependencies.
4. Validate the installed dependencies using pip check.
5. Generate the website using MkDocs strict mode.
6. Verify that the homepage, search index and OpenAPI
   specification exist and are non-empty.
7. Upload the generated website as a Pages artifact.

#### Deploy documentation

1. Require successful completion of the build job.
2. Verify that the Git reference is the main branch.
3. Authenticate using GitHub Actions deployment permissions.
4. Deploy the website artifact to GitHub Pages.
5. Expose the published URL through the github-pages
   deployment environment.

### 8.6 Permissions and deployment isolation

The workflow uses limited permissions.

| Scope | Permissions |
|---|---|
| Workflow default | contents: read |
| Build job | contents: read, pages: read |
| Deployment job | pages: write, id-token: write |

No personal access token or manually configured deployment
secret is required.

A dedicated concurrency group prevents simultaneous
documentation deployments.

Only the generated static website is published by this
workflow. It does not deploy the Spring Boot application,
MariaDB or the Docker runtime environment.

### 8.7 Local reproduction

From the repository root:

```bash
python3 -m venv .venv-docs
.venv-docs/bin/python -m pip install -r requirements-docs.txt
.venv-docs/bin/python -m pip check
.venv-docs/bin/python -m mkdocs build --strict
```

To preview the documentation locally:

```bash
.venv-docs/bin/python -m mkdocs serve --dev-addr 127.0.0.1:8000
```

Local preview URL:

http://127.0.0.1:8000/CampusFlow-TFSD/

The documentation build does not require Java, MariaDB or
a running CampusFlow backend.

### 8.8 Published documentation

The repository is publicly accessible and GitHub Pages is
configured to use GitHub Actions as its deployment source.

Published website:

https://muhammad-abdallah.github.io/CampusFlow-TFSD/

HTTPS enforcement is enabled.

### 8.9 Local build verification

| Verification | Observed result |
|---|---|
| Python dependency validation | Passed |
| MkDocs strict build | Passed |
| Documentation pages | 15 |
| Custom error page | 1 |
| Generated HTML files | 16 |
| Generated website size | Approximately 3.4 MB |
| Observed local build duration | Approximately 0.30 seconds |
| Homepage | Generated |
| Search index | Generated |
| OpenAPI JSON specification | Generated |
| Git whitespace validation | Passed |

The initial strict build identified three relative links
pointing outside the documentation directory.

These links, together with the database migration link,
were replaced with appropriate GitHub source URLs.

Strict validation remained enabled.

### 8.10 Public accessibility verification

The initial deployment was verified using HTTP requests
against the published website.

| Resource category | Requests | HTTP 200 responses |
|---|---:|---:|
| Documentation pages | 15 | 15 |
| Search index | 1 | 1 |
| OpenAPI JSON specification | 1 | 1 |
| Total | 17 | 17 |

All 17 requested resources were accessible over HTTPS.

### 8.11 Diagram correction and automatic redeployment

Browser inspection identified rendering errors in two
Mermaid sequence diagrams despite a successful strict build.

Semicolons inside sequence-diagram message labels were
replaced with equivalent wording without changing their
technical meaning.

The corrected documentation passed another strict local
build.

The correction was committed as `f7d571d`.

Pushing this correction to the main branch automatically
triggered another documentation build and deployment,
which completed successfully.

This demonstrates automatic publication following
documentation changes without manually uploading HTML files.

### 8.12 Main-only deployment experiment

A controlled experiment was performed using the same commit
on two different branches.

Commit under test:

`f7d571df1c762c7396c41c5549cbeccba6443b75`

The temporary branch was created without modifying files
or creating an additional commit:

```bash
git push origin HEAD:refs/heads/test/tfsd-pages-restriction
```

Observed results:

| Branch | Application CI | Documentation workflow |
|---|---|---|
| main | Success | Success |
| test/tfsd-pages-restriction | Success | Not triggered |

The GitHub CLI query for documentation workflow executions
on the temporary branch returned an empty JSON array:

```json
[]
```

The identical commit was therefore processed differently
according to its branch, as intended.

The temporary branch was deleted after verification.
No experimental source-code changes were introduced.

### 8.13 Execution evidence

| Verification | Result | Evidence |
|---|---|---|
| Initial documentation deployment | Success | [Workflow 52681847506](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52681847506) |
| Automatic redeployment | Success | [Workflow 52683556642](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52683556642) |
| Application CI on temporary branch | Success | [Workflow 52683853167](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52683853167) |
| Documentation workflow on temporary branch | No execution | Empty GitHub CLI result |
| Published website | Accessible | [CampusFlow documentation](https://muhammad-abdallah.github.io/CampusFlow-TFSD/) |

Implementation commit: `80144e9`.

Diagram correction commit: `f7d571d`.

### 8.14 Verification boundaries

MkDocs strict mode detects documentation build warnings
and supported internal-link problems, but does not guarantee
correct client-side diagram rendering.

Browser inspection complements automated build validation.

The non-main branch exclusion was experimentally verified.
Tag-push and pull-request exclusion follow from the workflow
trigger configuration and were not separately exercised
as part of this documentation experiment.

The published website documents the backend module.
It does not represent a production deployment of the
complete CampusFlow application.

### 8.15 Conclusion

Automated documentation publication has been implemented
and successfully verified using GitHub Actions and
GitHub Pages.

The documentation is publicly accessible, reproducibly
generated from version-controlled Markdown sources and
automatically deployed following pushes to the main branch.

The main-only publication restriction has also been
confirmed through a controlled branch experiment.

**Status: Implemented and verified.**

---

## 9. Development history

This repository preserves the original individual development
history of the CampusFlow backend.

The TFSD-specific contributions are documented in the
corresponding assessment sections of this document.

The complete commit history is available at:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/commits/main/

---

## 10. Reproduction instructions

### 10.1 Prerequisites

For the Docker deployment:

- Git.
- Docker Engine or Docker Desktop.
- Docker Compose v2 with support for `up --wait`.
- Bash.
- Python 3.
- Internet access for the initial image build.

The GitHub repository is publicly accessible.

### 10.2 Clone the repository

```bash
git clone https://github.com/muhammad-abdallah/CampusFlow-TFSD.git
cd CampusFlow-TFSD
```

### 10.3 Generate local configuration

```bash
bash scripts/campusflow-docker.sh --setup
```

This prepares the local credential file and validates
the Docker Compose configuration.

The generated credentials must remain private.

### 10.4 Deploy the application using Docker Compose

For an isolated TFSD deployment, use the Compose project
name `campusflow-tfsd` and host port 18080.

First ensure that the selected port and project name
are not already in use.

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd \
  up -d --build --wait --wait-timeout 240 backend
```

Docker Compose builds the backend image and starts the
backend together with its database dependency.

### 10.5 Inspect running containers

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd ps
```

### 10.6 Verify application health

```bash
curl -fsS http://127.0.0.1:18080/actuator/health
```

Expected response:

```json
{"groups":["liveness","readiness"],"status":"UP"}
```

### 10.7 Verify protected API access

```bash
curl -sS -o /dev/null \
  -w 'HTTP status: %{http_code}\n' \
  http://127.0.0.1:18080/api/v1/facilities
```

Expected response:

```text
HTTP status: 401
```

### 10.8 Execute containerized tests

Build the test image:

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd \
  --profile test build tests
```

Start the independent test database:

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd \
  --profile test up -d --wait db-test
```

Execute the tests:

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd \
  --profile test run --rm --no-deps tests
```

Expected result:

```text
BUILD SUCCESSFUL
```

Stop the test database:

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd \
  --profile test stop db-test
```

### 10.9 Stop the application

```bash
CF_DOCKER_PORT=18080 docker compose \
  --env-file .env.docker \
  -p campusflow-tfsd \
  --profile test down
```

The database volumes are preserved.

Do not append `-v` unless permanent deletion of the
database contents is intended.

Do not regenerate the credential file while retaining
previously initialized database volumes.

### 10.10 Inspect GitHub Actions

Open:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions

The workflow interface provides access to:

- Job execution status.
- Detailed build logs.
- Java matrix results.
- Secret-analysis results.
- Test reports.
- Build artifacts.

---

## 11. Demonstration and supporting evidence

| Evidence | Reference |
|---|---|
| Source repository | GitHub repository |
| Original backend baseline | Commit 0298894 |
| Historical secret exceptions | Commit c57bdc6 |
| Java matrix implementation | Commit c219b29 |
| Successful Java matrix | Actions run 52257198423 |
| Automated security analysis | Actions run 52258608010 |
| Java 21 test results | 82/82 passed |
| Java 25 test results | 82/82 passed |
| Docker demonstration video | Pending |
| Automated GitHub Release | [CampusFlow v0.1.1](https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases/tag/v0.1.1) |
| Generated changelog | 5/5 commits verified against Git history |
| Release skipped on normal push | Actions run 52676502946 |
| Successful automated release | Actions run 52677101647 |
| Release asset verification | 5/5 assets verified |
| Release Java 21 tests | 82/82 passed |
| Release Java 25 tests | 82/82 passed |
| Published documentation | [CampusFlow documentation](https://muhammad-abdallah.github.io/CampusFlow-TFSD/) |

The repository is publicly accessible. Source code, commit
history, CI workflows, releases and assessment documentation
can be inspected without a collaborator invitation.

Any temporary pipeline artifacts needed for grading should
also be preserved in the final submission or release assets.

---

## 12. Conclusion

The work performed for TODO 6 applies Docker and CI/CD
principles to a functional Spring Boot backend rather than
an isolated tutorial application.

The existing multi-container implementation has been audited
through practical deployment, security and database
persistence experiments.

The Java build and test process has been automated using
GitHub Actions, with 82 successful tests on each of two
Java versions.

Automated secret analysis has also been introduced,
including the investigation and precise documentation of
historical false positives.

The independent TFSD repository preserves the original
backend development history while separating experimentation
with CI/CD from the collaborative semester project.

Automated release publication has been implemented and
verified through a successful tagged release, independent
inspection of the downloadable artifacts and exact comparison
of the generated changelog against Git history.

Automated documentation publication has been implemented
using Material for MkDocs, GitHub Actions and GitHub Pages.

The public documentation website contains 15 documentation
pages, a search index and an OpenAPI JSON specification.
All 17 requested resources returned successful HTTP responses.

Automatic redeployment and the main-only publication
restriction have been verified through successful workflow
executions and a controlled branch experiment.

All four CI/CD requirements of TODO 6 have therefore been
implemented and technically verified.

The remaining work consists of final Docker verification,
recording the demonstration video and preparing the
assignment submission.

---

