# CampusFlow interactive API documentation

Swagger is disabled by default. Only enable it on a trusted local development server. Start the Docker stack first (see [Docker](docker.md)), then run:

```bash
CF_DOCKER_DOCS_ENABLED=true docker compose --env-file .env.docker \
  -p campusflow-backend up -d --wait backend
```

Open http://127.0.0.1:8080/swagger-ui.html. JSON: http://127.0.0.1:8080/v3/api-docs. YAML: http://127.0.0.1:8080/v3/api-docs.yaml.

1. Register a student with POST /api/v1/auth/register, or use a previously bootstrapped admin.
2. Call POST /api/v1/auth/login. Copy only the `accessToken` value (not the Bearer prefix).
3. Click Authorize and paste into `bearerAuth`. Execute student or admin endpoints as appropriate.
4. For gateway routes, log out of `bearerAuth` in the UI and authorize `deviceApiKey` using the key returned once by device registration. Do not mix the two mechanisms.
5. Never share credentials in screenshots, exported JSON, logs, or Git. Swagger does not persist authorization on reload.

The API description is generated from the real Spring controllers and DTOs. Role labels are maintained in OpenApiConfiguration and do not enforce permissions: Spring Security and DeviceAccess enforce them. Examples, full error schemas, and all edge-case responses are not exhaustive. See the other files under docs/ for detailed feature behavior.

Export the contract for frontend/mobile developers while the documentation is enabled:

```bash
curl --fail --silent --show-error http://127.0.0.1:8080/v3/api-docs -o /tmp/campusflow-openapi.json
python3 -m json.tool /tmp/campusflow-openapi.json > docs/openapi.json
```

Review before committing. Do not use real credentials in examples. Run `bash scripts/campusflow-docker.sh --verify` after contract changes.
