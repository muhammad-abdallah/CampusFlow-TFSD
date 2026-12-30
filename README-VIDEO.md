# TFSD — TODO 6: Docker Demonstration

- **Student:** Muhammad Abdallah
- **Programme:** Master 1 — CPS2 (AI & IoT), Université Jean Monnet / Mines Saint-Étienne
- **Course:** Technological Foundations of Software Development (TFSD)
- **Academic year:** 2026–2027
- **Project:** CampusFlow — backend module

## 1. Video and related material

- **Video:** [Docker-Demo.mp4](Docker-Demo.mp4)
- **Duration:** 7 min 21 s (441.042 seconds)
- **Format:** MP4, H.264, 924 × 1040, without audio
- **Repository:** <https://github.com/muhammad-abdallah/CampusFlow-TFSD>
- **Assessment documentation:** [README-TFSD.md](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/README-TFSD.md)
- **Published technical documentation:** <https://muhammad-abdallah.github.io/CampusFlow-TFSD/>

The video contains ten chapters with embedded navigation markers. It is a silent screen recording of actual commands and their results, edited to remove some redundant footage without accelerating the demonstrations. This README provides the technical commentary accompanying the recording.

## 2. Scope and objective

This demonstration addresses the Docker knowledge and skills component of TODO 6 using my independently maintained CampusFlow backend module. CampusFlow is a shared semester project; the frontend and embedded modules are outside the scope of this recording.

The deployed application consists of a Spring Boot backend and a MariaDB database. A separate Compose test profile provides an isolated test database and a Gradle test container. The demonstration covers image acquisition, image construction, standalone container execution, multi-container orchestration, secure configuration, networking, persistent storage, container inspection and containerized testing.

The TFSD deployment uses the Compose project name `campusflow-tfsd-final`, its own credentials, network and volumes, and host port `18080`. It is independent of the existing CampusFlow deployment on port `8080`. All container removal and persistence experiments in the recording concern the TFSD deployment only.

## 3. Chapter index

The timestamps below are taken from the final MP4 chapter metadata, with millisecond precision. They refer specifically to **Docker-Demo.mp4**.

| Chapter | Start (mm:ss.sss) | End (mm:ss.sss) | Demonstration |
| --- | ---: | ---: | --- |
| 01 | 00:00.000 | 00:18.542 | Repository structure |
| 02 | 00:18.542 | 00:33.375 | Multi-stage Dockerfile |
| 03 | 00:33.375 | 01:23.625 | Docker Compose |
| 04 | 01:23.625 | 01:57.667 | Secure credentials |
| 05 | 01:57.667 | 03:08.584 | Live deployment |
| 06 | 03:08.584 | 03:55.042 | Networking and runtime security |
| 07 | 03:55.042 | 05:19.709 | Database persistence |
| 08 | 05:19.709 | 06:04.709 | Docker CLI skills |
| 09 | 06:04.709 | 06:32.667 | Containerized testing |
| 10 | 06:32.667 | 07:21.042 | Native Docker lifecycle and image build |

## 4. Technical commentary

### Chapter 01 — Repository structure (00:00)

**Demonstration.** The terminal displays the repository location, Git status and project files, including the Dockerfile, Compose configuration, Gradle wrapper, setup scripts and technical documentation.

```bash
pwd
git status
ls -l
ls -l scripts/
ls -l docs/
```

**Result and significance.** The working tree is clean. Containerization is part of the version-controlled project, rather than a collection of manually configured containers. Build and deployment definitions are maintained alongside the application source. Generated outputs and local configuration are separate from the tracked source files.

### Chapter 02 — Multi-stage Dockerfile (00:18)

**Demonstration.** The recording displays the Dockerfile and `.dockerignore`.

The Dockerfile contains four stages:

| Stage | Responsibility |
| --- | --- |
| `build` | Establish the Java 25 JDK build environment, Gradle wrapper and application source. |
| `tests` | Run the Gradle build and test suite against a separate Compose database. |
| `package` | Produce the executable Spring Boot JAR. |
| `runtime` | Copy the packaged application into a Java 25 JRE image and run it as a non-root user. |

**Result and significance.** Multi-stage construction separates compilation, testing, packaging and execution. The runtime does not need the JDK, Gradle build environment or full source tree. The final image uses UID/GID `10001`, launches the application with `java -jar`, and exposes container port `8080`. The `.dockerignore` restricts the build context to required source/build files and excludes local secrets and unrelated files.

The test stage is used separately by the Compose test profile; a cached runtime image build is not, by itself, proof that tests were rerun. Chapter 09 provides separate test evidence.

### Chapter 03 — Docker Compose (00:33)

**Demonstration.** The recording displays both sections of `compose.yaml`, then validates the configuration and lists the defined services and volumes.

```bash
cf --profile test config --quiet
cf --profile test config --services
cf --profile test config --volumes
```

| Service | Purpose |
| --- | --- |
| `db` | MariaDB 11.8 application database. |
| `backend` | Spring Boot application. |
| `db-test` | Separate database for automated tests. |
| `tests` | Gradle build and test execution. |

Named volumes: `db-data` (application data), `test-data` (test data), and `gradle-cache` (Gradle dependencies/cache).

**Result and significance.** Compose configuration validation passes. The runtime and testing services are defined declaratively, with health checks and dependency conditions. The backend communicates with MariaDB over the project network. The test profile keeps testing resources distinct from normal application execution.

### Chapter 04 — Secure credentials (01:23)

**Demonstration.** The following commands inspect file permissions, Git exclusion rules and the credential-generation logic without printing actual credentials.

```bash
stat -c '%a %n' .env.docker.tfsd-final
git check-ignore .env.docker.tfsd-final
tail -25 .gitignore
sed -n '212,226p' scripts/campusflow-docker.sh
```

**Result and significance.** The isolated environment file has permissions `600` and is ignored by Git. The setup script shown generates random database passwords and a JWT secret using Python's `secrets` module. This is the project's standard credential-generation mechanism; the separately generated TFSD environment file is used for this recording.

The recording does not intentionally reveal secret values. Credentials are supplied at runtime instead of being embedded in the Docker image or tracked configuration. The permission and ignore checks reduce accidental local access and publication risks; they do not replace a production secret manager.

### Chapter 05 — Live deployment (01:57)

**Demonstration.** The runtime containers are initially stopped. Compose starts the existing images and waits for the application dependencies to become healthy.

```bash
cf ps -a
cf up -d --no-build --wait --wait-timeout 240 backend
cf ps
curl -fsS http://127.0.0.1:18080/actuator/health
curl -fsS http://127.0.0.1:8080/actuator/health
```

**Recorded result.** MariaDB and the backend reach healthy status. The TFSD application on port `18080` reports `UP`, and the original deployment on port `8080` also reports `UP`.

**Significance.** The service can be deployed from its Compose definition using existing images, with startup coordinated through health checks rather than manual delays. Separate project names and host ports allow two independent deployments to coexist.

The orphan-container warning concerns the retained test container from the earlier successful test run, which is not part of the active runtime profile. It does not prevent deployment. That container is deliberately retained for Chapter 09.

### Chapter 06 — Networking and runtime security (03:08)

**Demonstration.** Commands executed inside the backend container verify the execution identity, internal DNS and runtime privilege restrictions. An HTTP request verifies access control, and Compose is queried for the database port mapping.

```bash
cf exec -T backend id
cf exec -T backend getent hosts db
cf exec -T backend grep -E '^(CapEff|CapBnd|NoNewPrivs):' /proc/1/status
curl -s -o /dev/null -w '%{http_code}\n' http://127.0.0.1:18080/api/v1/facilities
cf port db 3306
```

| Check | Recorded result |
| --- | --- |
| Container user and group | UID/GID `10001` (non-root) |
| Internal service discovery | `db` resolves to `172.20.0.2` in this deployment |
| Effective and bounding capabilities of PID 1 | All zero |
| No new privileges for PID 1 | `1` |
| Anonymous request to protected API | HTTP `401` |
| Database host port | No assigned host port (`:0` in the Compose output) |

**Significance.** The backend can discover the database by service name, without hard-coding its IP address. MariaDB is accessible through the internal Compose network, not through a published host port. Non-root execution, dropped capabilities and the no-new-privileges restriction reduce container privileges. HTTP `401` additionally demonstrates application-level authentication enforcement on the tested endpoint.

The IP address is assigned dynamically and is not a fixed configuration requirement. The PID 1 checks describe the container's initial process (the init process when Compose `init: true` is enabled).

### Chapter 07 — Database persistence (03:55)

**Demonstration.** A temporary table named `volume_demo` is created in the isolated TFSD database. The login uses existing container environment variables so that the database password is not printed or passed as a literal in the recorded command.

```bash
cf exec db sh -c 'MYSQL_PWD="$MARIADB_PASSWORD" mariadb -u "$MARIADB_USER" "$MARIADB_DATABASE"'
```

```sql
CREATE TABLE volume_demo (id INT PRIMARY KEY, message VARCHAR(100));
INSERT INTO volume_demo VALUES (1, 'Persistent data');
SELECT * FROM volume_demo;
```

After leaving the MariaDB client, the recording shows the existing container IDs, stops and removes the runtime containers, lists the remaining volumes and recreates the services.

```bash
cf ps -q backend db
cf stop backend db
cf rm -f backend db
docker volume ls
cf up -d --no-build --wait backend
cf ps -q backend db
```

The database client is opened again and the same query is executed:

```sql
SELECT * FROM volume_demo;
```

**Recorded result.** The replacement containers have different IDs, the services become healthy, and the original record is recovered:

```text
+----+-----------------+
| id | message         |
+----+-----------------+
|  1 | Persistent data |
+----+-----------------+
```

**Significance.** The record survives destruction and recreation of the containers because MariaDB's data is stored in the project's named volume, not solely in the container's writable layer. No volume is removed in this experiment. This verifies persistence across container replacement, not resilience to volume deletion or disk failure.

The temporary table is solely for this demonstration; it is not part of the application's Flyway schema.

### Chapter 08 — Docker CLI skills (05:19)

**Demonstration.** Native Docker commands inspect running containers, local images, image history and the Compose network. The recording also displays the shell helper used throughout the demonstration and queries the runtime services directly with Docker Compose.

```bash
docker ps
docker image ls
docker history campusflow-tfsd-final-backend
docker network inspect campusflow-tfsd-final_default
type cf
docker compose --env-file .env.docker.tfsd-final -p campusflow-tfsd-final ps
```

**Significance.** The Docker CLI provides visibility into actual container state, image layers and network membership. The `cf` function is not a separate container-management tool: it invokes `docker compose`, supplying the isolated environment file and project name consistently. It also clears potentially conflicting shell overrides before invoking Compose.

The function used throughout the demonstration is:

```bash
cf() (
    unset CF_DOCKER_DB_PASSWORD \
          CF_DOCKER_ROOT_PASSWORD \
          CF_DOCKER_TEST_PASSWORD \
          CF_DOCKER_TEST_ROOT_PASSWORD \
          CF_DOCKER_JWT_SECRET \
          CF_DOCKER_PORT \
          CF_DOCKER_DOCS_ENABLED \
          CF_DOCKER_CORS_ORIGINS

    docker compose \
        --env-file .env.docker.tfsd-final \
        --project-name campusflow-tfsd-final "$@"
)
```

The subshell confines the environment changes to the execution of the helper. The `"$@"` expression forwards the supplied arguments to Docker Compose without changing their boundaries.

For example, `cf up -d --no-build --wait backend` corresponds to the following direct invocation when no conflicting environment overrides are set:

```bash
docker compose --env-file .env.docker.tfsd-final \
  -p campusflow-tfsd-final up -d --no-build --wait backend
```

The explicit `docker compose ... ps` commands in Chapters 08 and 10 show healthy runtime services and confirm that both forms address the same project.

### Chapter 09 — Containerized testing (06:04)

**Demonstration.** The completed test container is inspected using a restricted output format, and the HTML report exported from its Gradle build is displayed in a browser.

```bash
docker inspect --format 'ExitCode={{.State.ExitCode}} OOMKilled={{.State.OOMKilled}}' campusflow-tfsd-final-tests-run
```

| Evidence | Recorded result |
| --- | ---: |
| Test container exit code | `0` |
| OOMKilled | `false` |
| Tests | 82 |
| Failures | 0 |
| Skipped | 0 |
| Success rate calculated from the report | 100% |
| Reported test duration | 21.734 s |

**Significance.** The existing container exit status and exported test report together document a successful containerized Gradle test run using the separate MariaDB test service. The test suite is not rerun in this chapter; the evidence is from the previously completed run. The report's duration is test execution time, not the complete build duration.

A browser-launch diagnostic mentioning a broken pipe is visible during `xdg-open`. The HTML report opens successfully; the diagnostic is unrelated to the recorded test results.

### Chapter 10 — Native Docker lifecycle and image build (06:32)

**Demonstration.** The final chapter complements the application deployment with a standalone container example, an explicit Compose status query and a backend image build.

```bash
docker pull alpine:latest
docker run --name tfsd-demo alpine:latest echo "Hello Docker"
docker ps -a --filter name=tfsd-demo
docker compose --env-file .env.docker.tfsd-final -p campusflow-tfsd-final ps
cf build backend
```

**Recorded result.** Docker downloads the Alpine image, executes a standalone container that prints `Hello Docker`, and lists it in the exited state with exit code `0`. The explicit Compose query shows healthy runtime services. The backend image build completes successfully using cached layers.

**Significance.** This chapter demonstrates the distinction between an image and a container, image retrieval from a registry, standalone container execution, inspection of exited containers, and image construction from a Dockerfile. The cached build demonstrates layer reuse; it is not presented as a fresh no-cache build or another test run.

The minor shell typo before the build command is corrected in the recording. Standalone container removal is not shown in this chapter; actual runtime container removal is demonstrated in Chapter 07. The Alpine `latest` tag is used only for the illustrative CLI example, not as the CampusFlow runtime image.

## 5. Conclusion and reproduction

The recording demonstrates Docker Engine and Docker Compose skills in the context of a real backend application: image retrieval and execution, multi-stage image construction, declarative multi-container deployment, isolated test services, credential handling, internal networking, non-root execution, volume persistence and successful automated testing.

The commands are evidence of the recorded environment, not a requirement to reuse my local paths, private environment file or existing containers. A fresh setup and complete verification procedure are provided in [README-TFSD.md](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/README-TFSD.md) and the [Docker deployment documentation](https://muhammad-abdallah.github.io/CampusFlow-TFSD/docker/).

The separate CI/CD requirements of TODO 6, including the Java build matrix, secret analysis, automated releases and Pages deployment, are documented in the assessment README and repository workflows rather than duplicated in this video.
