#!/usr/bin/env bash
# CampusFlow batch 7: opt-in Swagger/OpenAPI and API contract tests.
set -euo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:-test}
[[ $# -le 1 ]] || fail 'Usage: campusflow-openapi.sh [--generate-only|--run-local]'
case "$mode" in test|--generate-only|--run-local) ;; -h|--help) echo 'Usage: campusflow-openapi.sh [--generate-only|--run-local]'; exit 0;; *) fail 'Unknown option';; esac
base=src/main/java/com/campusflow/backend
[[ -x gradlew && -f build.gradle && -f "$base/security/SecurityConfiguration.java" && -f "$base/analytics/AnalyticsController.java" && -f "$base/notification/NotificationController.java" ]] || fail 'Run from backend/ after batch 6.'
grep -q TEST_DB_URL build.gradle || fail 'Expected isolated Gradle test database setup.'
grep -q CAMPUSFLOW_JWT_SECRET build.gradle || fail 'Expected test JWT configuration.'
command -v python3 >/dev/null || fail 'Python 3 required.'
stage=$(mktemp -d); trap 'rm -rf -- "$stage"' EXIT
j="$stage/$base"; t="$stage/src/test/java/com/campusflow/backend/docs"
mkdir -p "$j/docs" "$t" "$stage/docs"
cat > "$j/docs/OpenApiConfiguration.java" <<'JAVA'
package com.campusflow.backend.docs;

import io.swagger.v3.oas.models.Components;
import io.swagger.v3.oas.models.OpenAPI;
import io.swagger.v3.oas.models.Operation;
import io.swagger.v3.oas.models.info.Info;
import io.swagger.v3.oas.models.responses.ApiResponse;
import io.swagger.v3.oas.models.responses.ApiResponses;
import io.swagger.v3.oas.models.security.SecurityRequirement;
import io.swagger.v3.oas.models.security.SecurityScheme;
import io.swagger.v3.oas.models.servers.Server;
import org.springdoc.core.customizers.OpenApiCustomizer;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import java.util.List;
import java.util.Map;

@Configuration
public class OpenApiConfiguration {
    enum Access { PUBLIC, USER, ADMIN, DEVICE }
    record Rule(Access access, String success) {}
    private static final Map<String, Rule> RULES = Map.ofEntries(
        Map.entry("POST /api/v1/auth/register", new Rule(Access.PUBLIC, "201")),
        Map.entry("POST /api/v1/auth/login", new Rule(Access.PUBLIC, "200")),
        Map.entry("GET /api/v1/users/me", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/users/me", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/users", new Rule(Access.ADMIN, "200")),
        Map.entry("PATCH /api/v1/users/{id}/role", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/facilities", new Rule(Access.USER, "200")),
        Map.entry("POST /api/v1/facilities", new Rule(Access.ADMIN, "201")),
        Map.entry("GET /api/v1/facilities/{id}", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/facilities/{id}", new Rule(Access.ADMIN, "200")),
        Map.entry("DELETE /api/v1/facilities/{id}", new Rule(Access.ADMIN, "204")),
        Map.entry("GET /api/v1/devices", new Rule(Access.ADMIN, "200")),
        Map.entry("POST /api/v1/devices", new Rule(Access.ADMIN, "201")),
        Map.entry("GET /api/v1/devices/{id}", new Rule(Access.ADMIN, "200")),
        Map.entry("PUT /api/v1/devices/{id}", new Rule(Access.ADMIN, "200")),
        Map.entry("DELETE /api/v1/devices/{id}", new Rule(Access.ADMIN, "204")),
        Map.entry("POST /api/v1/devices/{id}/heartbeat", new Rule(Access.DEVICE, "204")),
        Map.entry("POST /api/v1/occupancy/events", new Rule(Access.DEVICE, "201")),
        Map.entry("GET /api/v1/facilities/{id}/occupancy", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/facilities/{id}/history", new Rule(Access.USER, "200")),
        Map.entry("POST /api/v1/devices/{id}/commands", new Rule(Access.ADMIN, "201")),
        Map.entry("GET /api/v1/devices/{id}/commands", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/devices/{id}/commands/{commandId}", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/devices/{id}/commands/pending", new Rule(Access.DEVICE, "200")),
        Map.entry("PATCH /api/v1/devices/{id}/commands/{commandId}", new Rule(Access.DEVICE, "200")),
        Map.entry("POST /api/v1/devices/{id}/measurements", new Rule(Access.DEVICE, "201")),
        Map.entry("GET /api/v1/facilities/{id}/measurements", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/facilities/{id}/opening-hours", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/facilities/{id}/opening-hours", new Rule(Access.ADMIN, "200")),
        Map.entry("GET /api/v1/favorites", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/favorites/{facilityId}", new Rule(Access.USER, "200")),
        Map.entry("DELETE /api/v1/favorites/{facilityId}", new Rule(Access.USER, "204")),
        Map.entry("GET /api/v1/facilities/{id}/statistics", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/facilities/{id}/predictions", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/notifications", new Rule(Access.USER, "200")),
        Map.entry("PATCH /api/v1/notifications/{id}/read", new Rule(Access.USER, "200")),
        Map.entry("GET /api/v1/users/me/notification-preferences", new Rule(Access.USER, "200")),
        Map.entry("PUT /api/v1/users/me/notification-preferences", new Rule(Access.USER, "200"))
    );
    @Bean
    OpenAPI campusflowOpenAPI() {
        return new OpenAPI()
                .info(new Info().title("CampusFlow API").version("1.0")
                        .description("Campus occupancy, facility discovery and embedded device management. See docs/ for integration contracts."))
                .servers(List.of(new Server().url("/").description("Current backend")))
                .components(new Components()
                        .addSecuritySchemes("bearerAuth", new SecurityScheme().type(SecurityScheme.Type.HTTP)
                                .scheme("bearer").bearerFormat("JWT").description("Access token from POST /api/v1/auth/login"))
                        .addSecuritySchemes("deviceApiKey", new SecurityScheme().type(SecurityScheme.Type.APIKEY)
                                .in(SecurityScheme.In.HEADER).name("X-API-Key").description("Gateway key returned once during device registration")));
    }
    @Bean
    OpenApiCustomizer campusflowOperationSecurity() {
        return api -> {
            if (api.getPaths() == null) return;
            api.getPaths().forEach((path,item) -> item.readOperationsMap().forEach((method,op) -> {
                String key=method.name()+" "+path;
                Rule rule=RULES.get(key);
                if (rule==null) throw new IllegalStateException("Undocumented CampusFlow access rule: "+key);
                customize(key,op,rule);
            }));
        };
    }
    private static void customize(String key, Operation op, Rule rule) {
        String accessDescription = switch (rule.access()) {
            case PUBLIC -> "Public endpoint; no credential required.";
            case USER -> "Requires a STUDENT or ADMIN JWT.";
            case ADMIN -> "Requires an ADMIN JWT.";
            case DEVICE -> "Requires the API key of the associated device; do not send a user JWT.";
        };
        op.setDescription((op.getDescription()==null?"":op.getDescription()+"\n\n")+accessDescription);
        op.setSecurity(switch(rule.access()) {
            case PUBLIC -> List.of();
            case DEVICE -> List.of(new SecurityRequirement().addList("deviceApiKey"));
            case USER,ADMIN -> List.of(new SecurityRequirement().addList("bearerAuth"));
        });
        // Swagger's Authorize dialog supplies the header; do not display a duplicate input.
        if (op.getParameters()!=null) op.setParameters(op.getParameters().stream()
                .filter(p -> !("header".equalsIgnoreCase(p.getIn()) && "X-API-Key".equalsIgnoreCase(p.getName())))
                .toList());
        ApiResponses responses=op.getResponses();
        if(responses==null) {responses=new ApiResponses(); op.setResponses(responses);}
        String success=rule.success();
        boolean duplicate=key.equals("POST /api/v1/occupancy/events");
        if(!success.equals("200")) {
            ApiResponse original=responses.get("200");
            if(!responses.containsKey(success)) responses.addApiResponse(success,original==null?new ApiResponse():original);
            if(!duplicate) responses.remove("200");
            if(duplicate && original!=null && original==responses.get(success)) {
                responses.addApiResponse("200",new ApiResponse().description("Duplicate event accepted without changing occupancy").content(original.getContent()));
            }
        }
        ApiResponse primary=responses.get(success);
        if(primary==null) {primary=new ApiResponse();responses.addApiResponse(success,primary);}
        primary.setDescription(switch(success){case "201" -> "Created";case "204" -> "No Content";default -> "OK";});
        if(success.equals("204")) primary.setContent(null);
        if(duplicate && !responses.containsKey("200")) responses.addApiResponse("200",new ApiResponse().description("Duplicate event accepted").content(primary.getContent()));
        if(rule.access()!=Access.PUBLIC) responses.putIfAbsent("401",new ApiResponse().description("Missing or invalid credentials"));
        if(rule.access()==Access.ADMIN || rule.access()==Access.DEVICE) responses.putIfAbsent("403",new ApiResponse().description("Insufficient permissions"));
    }
}
JAVA
cat > "$t/OpenApiIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.docs;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import tools.jackson.databind.JsonNode;
import tools.jackson.databind.json.JsonMapper;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties="CAMPUSFLOW_DOCS_ENABLED=true")
class OpenApiIntegrationTest {
    @Value("${local.server.port}") int port;
    @Autowired JsonMapper json;
    private final HttpClient http=HttpClient.newHttpClient();
    private HttpResponse<String> get(String path) throws Exception {
        return http.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+path))
                .timeout(Duration.ofSeconds(30)).GET().build(),HttpResponse.BodyHandlers.ofString());
    }
    private JsonNode spec() throws Exception {
        var r=get("/v3/api-docs");assertEquals(200,r.statusCode(),r.body());return json.readTree(r.body());
    }
    @Test void documentAndSecuritySchemes() throws Exception {
        var doc=spec();assertEquals("CampusFlow API",doc.path("info").path("title").asText());
        assertTrue(doc.path("openapi").asText().startsWith("3."));
        var schemes=doc.path("components").path("securitySchemes");
        assertEquals("bearer",schemes.path("bearerAuth").path("scheme").asText());
        assertEquals("X-API-Key",schemes.path("deviceApiKey").path("name").asText());
        assertEquals("header",schemes.path("deviceApiKey").path("in").asText());
        assertFalse(doc.path("paths").has("/actuator/health"));
    }
    @Test void everyPlannedOperationHasCorrectSecurityAndSuccessStatus() throws Exception {
        var paths=spec().path("paths");
        check(paths, "post", "/api/v1/auth/register", "", "201");
        check(paths, "post", "/api/v1/auth/login", "", "200");
        check(paths, "get", "/api/v1/users/me", "bearerAuth", "200");
        check(paths, "put", "/api/v1/users/me", "bearerAuth", "200");
        check(paths, "get", "/api/v1/users", "bearerAuth", "200");
        check(paths, "patch", "/api/v1/users/{id}/role", "bearerAuth", "200");
        check(paths, "get", "/api/v1/facilities", "bearerAuth", "200");
        check(paths, "post", "/api/v1/facilities", "bearerAuth", "201");
        check(paths, "get", "/api/v1/facilities/{id}", "bearerAuth", "200");
        check(paths, "put", "/api/v1/facilities/{id}", "bearerAuth", "200");
        check(paths, "delete", "/api/v1/facilities/{id}", "bearerAuth", "204");
        check(paths, "get", "/api/v1/devices", "bearerAuth", "200");
        check(paths, "post", "/api/v1/devices", "bearerAuth", "201");
        check(paths, "get", "/api/v1/devices/{id}", "bearerAuth", "200");
        check(paths, "put", "/api/v1/devices/{id}", "bearerAuth", "200");
        check(paths, "delete", "/api/v1/devices/{id}", "bearerAuth", "204");
        check(paths, "post", "/api/v1/devices/{id}/heartbeat", "deviceApiKey", "204");
        check(paths, "post", "/api/v1/occupancy/events", "deviceApiKey", "201");
        check(paths, "get", "/api/v1/facilities/{id}/occupancy", "bearerAuth", "200");
        check(paths, "get", "/api/v1/facilities/{id}/history", "bearerAuth", "200");
        check(paths, "post", "/api/v1/devices/{id}/commands", "bearerAuth", "201");
        check(paths, "get", "/api/v1/devices/{id}/commands", "bearerAuth", "200");
        check(paths, "get", "/api/v1/devices/{id}/commands/{commandId}", "bearerAuth", "200");
        check(paths, "get", "/api/v1/devices/{id}/commands/pending", "deviceApiKey", "200");
        check(paths, "patch", "/api/v1/devices/{id}/commands/{commandId}", "deviceApiKey", "200");
        check(paths, "post", "/api/v1/devices/{id}/measurements", "deviceApiKey", "201");
        check(paths, "get", "/api/v1/facilities/{id}/measurements", "bearerAuth", "200");
        check(paths, "get", "/api/v1/facilities/{id}/opening-hours", "bearerAuth", "200");
        check(paths, "put", "/api/v1/facilities/{id}/opening-hours", "bearerAuth", "200");
        check(paths, "get", "/api/v1/favorites", "bearerAuth", "200");
        check(paths, "put", "/api/v1/favorites/{facilityId}", "bearerAuth", "200");
        check(paths, "delete", "/api/v1/favorites/{facilityId}", "bearerAuth", "204");
        check(paths, "get", "/api/v1/facilities/{id}/statistics", "bearerAuth", "200");
        check(paths, "get", "/api/v1/facilities/{id}/predictions", "bearerAuth", "200");
        check(paths, "get", "/api/v1/notifications", "bearerAuth", "200");
        check(paths, "patch", "/api/v1/notifications/{id}/read", "bearerAuth", "200");
        check(paths, "get", "/api/v1/users/me/notification-preferences", "bearerAuth", "200");
        check(paths, "put", "/api/v1/users/me/notification-preferences", "bearerAuth", "200");
        assertTrue(paths.path("/api/v1/occupancy/events").path("post").path("responses").has("200"));
        assertTrue(paths.path("/api/v1/auth/login").path("post").path("requestBody").has("content"));
    }
    private void check(JsonNode paths,String method,String path,String scheme,String status) {
        var op=paths.path(path).path(method);String label=method+" "+path;
        assertFalse(op.isMissingNode(),label);
        var security=op.path("security");
        if(scheme.isEmpty()) assertEquals(0,security.size(),label);
        else {assertEquals(1,security.size(),label);assertTrue(security.get(0).has(scheme),label);}
        assertTrue(op.path("responses").has(status),label+" success status");
        for(var p:op.path("parameters")) {
            assertNotEquals("X-API-Key",p.path("name").asText(),label+" duplicate key header");
        }
    }
    @Test void swaggerUiAndYamlAvailableButBusinessRoutesRemainProtected() throws Exception {
        var ui=get("/swagger-ui/index.html"); assertEquals(200,ui.statusCode(),ui.body());
        assertTrue(ui.body().toLowerCase(java.util.Locale.ROOT).contains("swagger ui"));
        assertEquals(200,get("/v3/api-docs/swagger-config").statusCode());
        assertEquals(200,get("/v3/api-docs.yaml").statusCode());
        assertEquals(401,get("/api/v1/facilities").statusCode());
    }
}
JAVA
cat > "$t/OpenApiDisabledIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.docs;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import static org.junit.jupiter.api.Assertions.*;
@SpringBootTest(webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT,
        properties="CAMPUSFLOW_DOCS_ENABLED=false")
class OpenApiDisabledIntegrationTest {
    @Value("${local.server.port}") int port;
    @Test void documentationNotPublicWhenDisabled() throws Exception {
        var http=HttpClient.newHttpClient();
        for(String path:new String[]{"/v3/api-docs","/v3/api-docs.yaml","/swagger-ui/index.html","/swagger-ui.html"}) {
            var r=http.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+path))
                    .timeout(Duration.ofSeconds(15)).GET().build(),HttpResponse.BodyHandlers.ofString());
            assertTrue(r.statusCode()==401||r.statusCode()==403||r.statusCode()==404,path+": "+r.statusCode());
        }
    }
}
JAVA
cat > "$stage/docs/openapi.md" <<'DOC'
# CampusFlow interactive API documentation

Swagger is disabled by default. Only enable it on a trusted local development server.

```bash
./scripts/campusflow-openapi.sh --run-local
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

Review before committing. Do not use real credentials in examples. Run `./gradlew clean build` after contract changes.
DOC
python3 - "$stage" <<'PYTHON'
import sys,re
from pathlib import Path
stage=Path(sys.argv[1]); base=Path('src/main/java/com/campusflow/backend'); patches={}
def read(p):
    if not p.is_file() or p.is_symlink(): raise SystemExit(f'Expected regular file: {p}')
    return patches.get(p,p.read_text())
def replace(p,old,new):
    text=read(p)
    if text.count(new)==1:return
    if text.count(old)!=1:raise SystemExit(f'Unexpected code in {p}; no files generated.')
    patches[p]=text.replace(old,new,1)
p=Path('build.gradle'); text=read(p)
block='''
// CampusFlow OpenAPI batch (Spring Boot 4.2 compatibility).
dependencies {
    implementation 'org.springdoc:springdoc-openapi-starter-webmvc-ui:3.2.1'
}
tasks.withType(JavaCompile).configureEach {
    options.compilerArgs += ['-parameters']
}
'''
if block not in text:
    if 'springdoc-openapi' in text or '// CampusFlow OpenAPI batch' in text: raise SystemExit('Existing OpenAPI dependency/configuration differs; inspect build.gradle.')
    patches[p]=text.rstrip()+'\n'+block
p=Path('src/main/resources/application.yaml'); text=read(p)
block='''
# Interactive documentation is opt-in.
springdoc:
  api-docs:
    enabled: ${CAMPUSFLOW_DOCS_ENABLED:false}
  swagger-ui:
    enabled: ${CAMPUSFLOW_DOCS_ENABLED:false}
    persist-authorization: false
    disable-swagger-default-url: true
  paths-to-match: /api/v1/**
'''
if block not in text:
    if re.search(r'(?m)^springdoc\s*:',text):raise SystemExit('Existing springdoc configuration; inspect application.yaml.')
    patches[p]=text.rstrip()+'\n'+block
p=base/'security/SecurityConfiguration.java'
replace(p,'SecurityFilterChain apiSecurity(HttpSecurity http, CampusUserRepository users) throws Exception {', '''SecurityFilterChain apiSecurity(HttpSecurity http, CampusUserRepository users,
            @Value("${CAMPUSFLOW_DOCS_ENABLED:false}") boolean docsEnabled) throws Exception {''')
replace(p,'                        .requestMatchers(HttpMethod.GET, "/actuator/health").permitAll()', '''                        .requestMatchers(HttpMethod.GET, "/v3/api-docs", "/v3/api-docs/**", "/v3/api-docs.yaml",
                                "/swagger-ui.html", "/swagger-ui/**")
                        .access((authentication, context) -> new org.springframework.security.authorization.AuthorizationDecision(docsEnabled))
                        .requestMatchers(HttpMethod.GET, "/actuator/health").permitAll()''')
outputs=[]
for src in sorted(stage.rglob('*')):
    if not src.is_file():continue
    dest=src.relative_to(stage)
    if dest.is_symlink() or (dest.exists() and (not dest.is_file() or dest.read_bytes()!=src.read_bytes())):
        raise SystemExit(f'Existing file differs: {dest}; no generated files changed.')
    outputs.append((src,dest))
for src,dest in outputs:
    if dest.exists():print('Kept   ',dest);continue
    dest.parent.mkdir(parents=True,exist_ok=True)
    with dest.open('xb') as f:f.write(src.read_bytes())
    print('Created',dest)
for p,data in patches.items():p.write_text(data);print('Patched',p)
PYTHON
printf '\nOpenAPI files ready. No Flyway migrations modified.\n'
[[ "$mode" != --generate-only ]] || exit 0
if [[ -z "${DB_PASSWORD:-}" ]]; then
    [[ -t 0 ]] || fail 'Export DB_PASSWORD first.'
    read -rsp 'MariaDB password: ' DB_PASSWORD; echo
    [[ -n "$DB_PASSWORD" ]] || fail 'Empty password.'
fi
export DB_PASSWORD DB_USERNAME=campusflow_app
export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow_test TEST_DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow_test
export SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
export SPRING_DATASOURCE_USERNAME="$DB_USERNAME" SPRING_DATASOURCE_PASSWORD="$DB_PASSWORD"
export SPRING_FLYWAY_USER="$DB_USERNAME" SPRING_FLYWAY_PASSWORD="$DB_PASSWORD"
export SPRING_JPA_HIBERNATE_DDL_AUTO=validate SPRING_FLYWAY_ENABLED=true SPRING_FLYWAY_CLEAN_DISABLED=true
export SERVER_ADDRESS=127.0.0.1
export CAMPUSFLOW_DOCS_ENABLED=false
unset SPRING_APPLICATION_JSON JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS
printf '\nRunning all tests on campusflow_test (expected at least 68 tests)...\n'
./gradlew clean build
python3 - <<'PY'
from pathlib import Path
import xml.etree.ElementTree as ET
keys=['tests','failures','errors','skipped']; totals={k:0 for k in keys}
for f in sorted(Path('build/test-results/test').glob('TEST-*.xml')):
    r=ET.parse(f).getroot(); counts={k:int(r.get(k,0)) for k in keys}
    for k in keys: totals[k]+=counts[k]
    print(r.get('name').split('.')[-1],counts)
print('TOTAL:',totals)
if totals['tests']<68 or any(totals[k] for k in keys[1:]): raise SystemExit('Expected at least 68 passing tests; inspect reports.')
PY
if [[ "$mode" == --run-local ]]; then
    if [[ -z "${CAMPUSFLOW_JWT_SECRET:-}" ]]; then
        keyfile="$HOME/.config/campusflow/jwt-secret"
        [[ -f "$keyfile" && ! -L "$keyfile" ]] || fail 'Run security batch local setup first or export CAMPUSFLOW_JWT_SECRET.'
        CAMPUSFLOW_JWT_SECRET=$(cat "$keyfile")
    fi
    [[ "$CAMPUSFLOW_JWT_SECRET" != 'dGVzdC1vbmx5LWNhbXB1c2Zsb3ctand0LWZpeHR1cmUta2V5LTAx' ]] || fail 'Test JWT key cannot be used for development.'
    export CAMPUSFLOW_JWT_SECRET CAMPUSFLOW_DOCS_ENABLED=true
    export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow
    export SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
    printf '\nStarting CampusFlow with Swagger enabled on localhost. Ctrl+C to stop.\n'
    ./gradlew bootRun --args='--server.address=127.0.0.1'
else
    printf '\nAll tests passed. Development database untouched. See docs/openapi.md.\n'
fi
