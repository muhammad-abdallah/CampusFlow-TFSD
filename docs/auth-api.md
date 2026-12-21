# CampusFlow authentication API

Local base URL: http://127.0.0.1:8080/api/v1. Use HTTPS for all non-local traffic.
Human clients use `Authorization: Bearer <accessToken>`. Gateways continue to use
`X-API-Key` on authenticated device telemetry, command and measurement endpoints; JWT is not a substitute for a device key.

| Method | Path | Access |
|---|---|---|
| POST | /auth/register | Public; always STUDENT |
| POST | /auth/login | Public |
| GET | /users/me | Signed-in user |
| PUT | /users/me | Signed-in user; firstName, lastName only |
| GET | /users?page=0&size=50 | ADMIN |
| PATCH | /users/{id}/role | ADMIN; cannot change own role |
| GET | /facilities, /facilities/{id}, /facilities/{id}/occupancy, /facilities/{id}/history | STUDENT or ADMIN |
| POST/PUT/DELETE | /facilities, /facilities/{id} | ADMIN (implemented methods only) |
| GET/POST/PUT/DELETE | /devices, /devices/{id} | ADMIN (implemented methods only) |
| POST | /devices/{id}/heartbeat, /occupancy/events | Device API key |

Register body: `{"firstName":"Example","lastName":"Student","email":"student@example.test","password":"choose-a-long-password"}`.
Login body: `{"email":"student@example.test","password":"choose-a-long-password"}`.
Login returns `accessToken`, `tokenType` (Bearer), `expiresIn` (900 seconds) and `user`.
Password policy: minimum 12 characters, maximum 72 UTF-8 bytes (BCrypt limit).
401 means missing/invalid credentials; 403 means authenticated but insufficient permissions
(or a disabled device). User roles are looked up on each JWT-authenticated request.
No refresh tokens yet: sign in again after expiration. Logout is client-side token removal,
not server-side JWT revocation. An inactive account is rejected immediately on new requests.

## Local administrator setup

No default admin account or password. With the local Docker stack running, bootstrap explicitly:

```bash
bash scripts/campusflow-docker.sh --bootstrap-admin
```

Enter private credentials when prompted and stop the temporary process with Ctrl+C after startup. Only creates a new administrator or leaves an existing active administrator unchanged; never upgrades an existing student or resets an existing admin password. Keep bootstrap off for ordinary startup. The setup helper creates a private JWT signing secret in `.env.docker`. Keep it outside Git; rotating it invalidates issued JWTs. Tests use an unrelated fixed fixture key. Do not deploy the test signing key. See [Docker](docker.md).

CORS defaults to localhost/127.0.0.1 port 5173. Configure CAMPUSFLOW_CORS_ORIGINS as an
explicit comma-separated list when integrating the frontend. No wildcard origins or cookies.
Future endpoints are denied until explicitly authorized. Login rate limiting, email
verification, password reset and production HTTPS setup remain outstanding.
