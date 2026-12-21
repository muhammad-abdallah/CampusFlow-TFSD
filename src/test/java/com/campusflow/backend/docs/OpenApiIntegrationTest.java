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
