#!/usr/bin/env bash
set -Eeuo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:---setup}
case "$mode" in --setup|--generate-only|--verify|--run-local|--bootstrap-admin) ;; *) fail 'Usage: campusflow-docker.sh [--setup|--generate-only|--verify|--run-local|--bootstrap-admin]' ;; esac
[[ $# -le 1 ]] || fail 'Specify only one mode.'
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -f build.gradle && -f settings.gradle && -f gradlew && -f gradle/wrapper/gradle-wrapper.properties ]] || fail 'Place this script in backend/scripts/.'
grep -q TEST_DB_URL build.gradle || fail 'Missing isolated Gradle test configuration.'
grep -q springdoc-openapi build.gradle || fail 'Finish the OpenAPI batch first.'
[[ -f src/main/resources/db/migration/V9__create_notifications.sql ]] || fail 'Missing persistence migrations.'
command -v python3 >/dev/null || fail 'Python 3 is required for generating files and credentials.'
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
mkdir -p "$stage/docs"
cat > "$stage/Dockerfile" <<'EOF'
FROM eclipse-temurin:25-jdk-noble AS build
WORKDIR /workspace
COPY gradlew build.gradle settings.gradle ./
COPY gradle/ gradle/
RUN chmod +x gradlew
COPY src/ src/
# The test target runs the full suite against a separate Compose database.
FROM build AS tests
CMD ["./gradlew", "--no-daemon", "clean", "build"]
FROM build AS package
RUN ./gradlew --no-daemon bootJar && \
    mkdir -p /out && \
    set -- $(find build/libs -maxdepth 1 -type f -name '*.jar' ! -name '*-plain.jar') && \
    test "$#" -eq 1 && cp "$1" /out/app.jar
FROM eclipse-temurin:25-jre-noble AS runtime
RUN apt-get update && apt-get install -y --no-install-recommends curl && \
    rm -rf /var/lib/apt/lists/* && groupadd --system --gid 10001 campusflow && \
    useradd --system --uid 10001 --gid 10001 --home-dir /app --no-create-home campusflow
WORKDIR /app
COPY --from=package --chown=10001:10001 /out/app.jar /app/app.jar
USER 10001:10001
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "/app/app.jar"]
EOF
cat > "$stage/.dockerignore" <<'EOF'
# Allowlist: only the Gradle project and application source enter the build context.
**
!gradlew
!build.gradle
!settings.gradle
!gradle/
!gradle/**
!src/
!src/**
**/.env
**/.env.*
**/*.pem
**/*.key
**/*.p12
**/*.jks
**/application-local.yaml
**/application-local.yml
**/application-local.properties
EOF
cat > "$stage/compose.yaml" <<'EOF'
services:
  db:
    image: mariadb:11.8
    environment:
      MARIADB_DATABASE: campusflow
      MARIADB_USER: campusflow_app
      MARIADB_PASSWORD: ${CF_DOCKER_DB_PASSWORD:?Run the setup script first}
      MARIADB_ROOT_PASSWORD: ${CF_DOCKER_ROOT_PASSWORD:?Run the setup script first}
    volumes:
      - db-data:/var/lib/mysql
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 5s
      timeout: 5s
      retries: 30
      start_period: 20s
    restart: unless-stopped
  backend:
    build:
      context: .
      target: runtime
    depends_on:
      db:
        condition: service_healthy
    ports:
      - "127.0.0.1:${CF_DOCKER_PORT:-8080}:8080"
    environment:
      SERVER_ADDRESS: 0.0.0.0
      SERVER_PORT: 8080
      DB_URL: jdbc:mariadb://db:3306/campusflow
      DB_USERNAME: campusflow_app
      DB_PASSWORD: ${CF_DOCKER_DB_PASSWORD:?Run the setup script first}
      CAMPUSFLOW_JWT_SECRET: ${CF_DOCKER_JWT_SECRET:?Run the setup script first}
      CAMPUSFLOW_ADMIN_BOOTSTRAP: "false"
      CAMPUSFLOW_DOCS_ENABLED: ${CF_DOCKER_DOCS_ENABLED:-false}
      CAMPUSFLOW_CORS_ORIGINS: ${CF_DOCKER_CORS_ORIGINS:-http://localhost:5173,http://127.0.0.1:5173}
      SPRING_JPA_HIBERNATE_DDL_AUTO: validate
      SPRING_FLYWAY_ENABLED: "true"
      SPRING_FLYWAY_CLEAN_DISABLED: "true"
    healthcheck:
      test: ["CMD", "curl", "--fail", "--silent", "--show-error", "http://127.0.0.1:8080/actuator/health"]
      interval: 10s
      timeout: 5s
      retries: 18
      start_period: 30s
    restart: unless-stopped
    init: true
    cap_drop: [ALL]
    security_opt: ["no-new-privileges:true"]
  db-test:
    profiles: [test]
    image: mariadb:11.8
    environment:
      MARIADB_DATABASE: campusflow_test
      MARIADB_USER: campusflow_app
      MARIADB_PASSWORD: ${CF_DOCKER_TEST_PASSWORD:?Run the setup script first}
      MARIADB_ROOT_PASSWORD: ${CF_DOCKER_TEST_ROOT_PASSWORD:?Run the setup script first}
    volumes:
      - test-data:/var/lib/mysql
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 5s
      timeout: 5s
      retries: 30
      start_period: 20s
  tests:
    profiles: [test]
    build:
      context: .
      target: tests
    depends_on:
      db-test:
        condition: service_healthy
    environment:
      DB_URL: jdbc:mariadb://db-test:3306/campusflow_test
      TEST_DB_URL: jdbc:mariadb://db-test:3306/campusflow_test
      SPRING_DATASOURCE_URL: jdbc:mariadb://db-test:3306/campusflow_test
      SPRING_FLYWAY_URL: jdbc:mariadb://db-test:3306/campusflow_test
      SPRING_FLYWAY_USER: campusflow_app
      SPRING_FLYWAY_PASSWORD: ${CF_DOCKER_TEST_PASSWORD:?Run the setup script first}
      SPRING_DATASOURCE_USERNAME: campusflow_app
      SPRING_DATASOURCE_PASSWORD: ${CF_DOCKER_TEST_PASSWORD:?Run the setup script first}
      DB_USERNAME: campusflow_app
      DB_PASSWORD: ${CF_DOCKER_TEST_PASSWORD:?Run the setup script first}
      CAMPUSFLOW_ADMIN_BOOTSTRAP: "false"
      CAMPUSFLOW_DOCS_ENABLED: "false"
      SPRING_JPA_HIBERNATE_DDL_AUTO: validate
      SPRING_FLYWAY_ENABLED: "true"
      SPRING_FLYWAY_CLEAN_DISABLED: "true"
    volumes:
      - gradle-cache:/root/.gradle
volumes:
  db-data:
  test-data:
  gradle-cache:
EOF
cat > "$stage/docs/docker.md" <<'EOF'
# Run CampusFlow with Docker Compose

Requirements: Docker Engine (or Docker Desktop), Docker Compose v2 with `up --wait`, and Bash/Python 3 for the setup helper. Run from `backend/`. No host Java or MariaDB is required. Internet access is needed for base images and Gradle dependencies on the first build.

```bash
bash scripts/campusflow-docker.sh --verify
```

This generates local credentials, builds and runs the full Gradle suite against the separate `db-test` service, then builds/starts `backend` and `db` only after successful tests. Existing host MariaDB and its databases are not used. Stop a native `bootRun` first or edit `CF_DOCKER_PORT=8081` in `.env.docker` before startup.

Manual commands (from the backend directory):

```bash
docker compose --env-file .env.docker -p campusflow-backend ps
docker compose --env-file .env.docker -p campusflow-backend logs -f backend
docker compose --env-file .env.docker -p campusflow-backend stop
docker compose --env-file .env.docker -p campusflow-backend down
```

`down` preserves named database volumes. Do not use `down -v` unless you intend to delete container database data and the Gradle cache. Do not regenerate `.env.docker` while retaining initialized volumes: MariaDB initialization passwords apply only on first initialization. Back up the credential file securely alongside your data. Never commit it.

Create the first administrator in the **container** database:

```bash
bash scripts/campusflow-docker.sh --bootstrap-admin
```

Enter the email and password when prompted. Wait until the temporary application has started and completed its runner without errors, then press Ctrl+C. The regular backend does not keep bootstrap credentials. Verify the account through `/api/v1/auth/login`. Bootstrap does not reset an existing administrator's password. The new database is initially empty, except for schema metadata; host users and data are not copied.

Default health URL: http://127.0.0.1:8080/actuator/health. For local API documentation, set `CF_DOCKER_DOCS_ENABLED=true` in `.env.docker` and run `bash scripts/campusflow-docker.sh --run-local`. Swagger UI is at `/swagger-ui.html`. The host port is loopback-only; for LAN integration, configure a deliberate network binding, CORS and HTTPS before sharing credentials across a network.

The runtime image runs as a non-root user and MariaDB is not published to the host. Docker users can still inspect container environment variables; this setup is for local development and demonstration, not production secret management. Base images use Java 25 and MariaDB 11.8 series tags (not immutable digests).
EOF
# Preflight every generated file before copying any file.
python3 - "$stage" <<'PY'
import pathlib, sys, shutil
stage=pathlib.Path(sys.argv[1]); root=pathlib.Path('.')
files=sorted(p for p in stage.rglob('*') if p.is_file())
for src in files:
    dst=root/src.relative_to(stage)
    if dst.is_symlink() or (dst.exists() and (not dst.is_file() or dst.read_bytes()!=src.read_bytes())):
        sys.exit(f'Existing file differs: {dst}. No generated files changed; review manually.')
for src in files:
    dst=root/src.relative_to(stage)
    if not dst.exists():
        dst.parent.mkdir(parents=True,exist_ok=True); shutil.copyfile(src,dst); print('Created',dst)
    else: print('Kept   ',dst)
PY
# Only adjust Git exclusions inside a Git worktree. An exported archive
# already contains the repository's ignore rules and needs no Git changes.
if [[ "$(git rev-parse --is-inside-work-tree 2>/dev/null || true)" == true ]] &&
   ! git check-ignore -q -- .env.docker 2>/dev/null; then
    printf '\n# CampusFlow container credentials\n/.env.docker\n' >> .gitignore
fi
[[ "$mode" != --generate-only ]] || { echo 'Files ready. No Docker commands executed or credentials generated.'; exit 0; }
[[ ! -L .env.docker ]] || fail '.env.docker cannot be a symbolic link.'
if [[ ! -e .env.docker ]]; then
    (umask 077; python3 - <<'PY'
import secrets, base64
with open('.env.docker','x') as f:
    for key in ['CF_DOCKER_DB_PASSWORD','CF_DOCKER_ROOT_PASSWORD','CF_DOCKER_TEST_PASSWORD','CF_DOCKER_TEST_ROOT_PASSWORD']:
        f.write(key+'='+secrets.token_hex(32)+'\n')
    f.write('CF_DOCKER_JWT_SECRET='+base64.b64encode(secrets.token_bytes(32)).decode()+'\n')
    f.write('CF_DOCKER_PORT=8080\nCF_DOCKER_DOCS_ENABLED=false\n')
PY
    )
    echo 'Created private .env.docker (credentials not printed).'
fi
[[ -f .env.docker ]] || fail 'Expected a regular .env.docker file.'
chmod 600 .env.docker
# Do not let shell values silently override the local Compose credential file.
unset CF_DOCKER_DB_PASSWORD CF_DOCKER_ROOT_PASSWORD CF_DOCKER_TEST_PASSWORD CF_DOCKER_TEST_ROOT_PASSWORD CF_DOCKER_JWT_SECRET CF_DOCKER_PORT CF_DOCKER_DOCS_ENABLED CF_DOCKER_CORS_ORIGINS
command -v docker >/dev/null || fail 'Docker not found. Install Docker Engine and Compose v2.'
docker compose version >/dev/null || fail 'Docker Compose v2 not available.'
docker info >/dev/null 2>&1 || fail 'Cannot access Docker daemon. Check service and your Docker permissions.'
compose=(docker compose --env-file .env.docker -p campusflow-backend)
"${compose[@]}" --profile test config --quiet
if [[ "$mode" == --setup ]]; then echo 'Compose configuration valid. Run --verify to test and start.'; exit 0; fi
if [[ "$mode" == --bootstrap-admin ]]; then
    "${compose[@]}" up -d --wait db
    "${compose[@]}" build backend
    read -rp 'Administrator email: ' CAMPUSFLOW_ADMIN_EMAIL
    read -rsp 'Administrator password (12+ characters): ' CAMPUSFLOW_ADMIN_PASSWORD; echo
    [[ -n "$CAMPUSFLOW_ADMIN_EMAIL" && ${#CAMPUSFLOW_ADMIN_PASSWORD} -ge 12 ]] || fail 'Email and password required.'
    export CAMPUSFLOW_ADMIN_EMAIL CAMPUSFLOW_ADMIN_PASSWORD
    echo 'Starting a temporary bootstrap container. Wait for successful startup, then Ctrl+C; verify login.'
    "${compose[@]}" run --rm --no-deps -e CAMPUSFLOW_ADMIN_BOOTSTRAP=true -e CAMPUSFLOW_ADMIN_EMAIL -e CAMPUSFLOW_ADMIN_PASSWORD backend
    exit
fi
if [[ "$mode" == --verify ]]; then
    "${compose[@]}" --profile test build tests
    "${compose[@]}" --profile test up -d --wait db-test
    # Never start the application when container tests fail.
    if ! "${compose[@]}" --profile test run --rm --no-deps tests; then
        "${compose[@]}" --profile test stop db-test || true
        fail 'Container tests failed. Application startup not attempted.'
    fi
    "${compose[@]}" --profile test stop db-test
    echo 'Full container Gradle build passed.'
fi
"${compose[@]}" up -d --build --wait --wait-timeout 240 backend
"${compose[@]}" ps
# Use the container itself for the smoke test, without needing host curl.
"${compose[@]}" exec -T backend curl -fsS http://127.0.0.1:8080/actuator/health
echo
# Verify anonymous calls are rejected, not merely that the app started.
status=$("${compose[@]}" exec -T backend curl -sS -o /dev/null -w '%{http_code}' http://127.0.0.1:8080/api/v1/facilities)
[[ "$status" == 401 ]] || fail "Expected 401 for anonymous facility request, got $status."
echo 'Container smoke checks passed: health endpoint and anonymous access rejection.'
echo 'See docs/docker.md for administrator bootstrap and shutdown commands.'
