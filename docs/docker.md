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
