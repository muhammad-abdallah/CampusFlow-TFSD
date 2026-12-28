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
| Automated releases, artifacts, reports and changelog | 2 | In progress |
| Automated documentation publication | 1 | Pending |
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

Permanent release assets will be handled separately through
the automated release workflow.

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

Automatically create a GitHub Release when a version tag
is pushed, provided that the required build and test jobs
have completed successfully.

The release must include:

- Executable application build artifacts.
- Automated test reports.
- An automatically generated changelog.
- A reference to the corresponding Git version tag.

The changelog must be generated from Git history since
the previous version tag.

### 7.2 Implementation

Pending.

### 7.3 Verification

Pending.

### 7.4 Release evidence

To be added after successful implementation.

---

## 8. Automated documentation publication — 1 point

### 8.1 Objective

Automatically generate and publish the project's documentation
using GitHub Pages.

The publication workflow must execute only for the main branch.

### 8.2 Existing documentation

The project already contains documentation covering:

- Application architecture.
- Database configuration.
- Development procedures.
- Docker deployment.
- API specifications.
- Authentication.
- Device communication.
- Testing.
- Releases.
- Technical handover.

### 8.3 Implementation

Pending.

### 8.4 Published documentation URL

To be added.

### 8.5 Verification

Pending.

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

Access to the private GitHub repository is also required.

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
| Automated GitHub Release | Pending |
| Generated changelog | Pending |
| Published documentation | Pending |

The repository is currently private.

Repository access must be granted to the instructor before
the final assignment submission.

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

The remaining work consists of automated release publication,
changelog generation, documentation deployment and preparation
of the final demonstration evidence.

This document will be updated after each implementation
milestone.

---

