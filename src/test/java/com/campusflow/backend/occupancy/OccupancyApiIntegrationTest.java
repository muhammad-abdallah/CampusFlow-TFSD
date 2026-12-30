package com.campusflow.backend.occupancy;

import com.campusflow.backend.device.*;
import com.campusflow.backend.device.dto.DeviceRequest;
import com.campusflow.backend.device.dto.DeviceRegistrationResponse;
import com.campusflow.backend.facility.*;
import com.campusflow.backend.occupancy.dto.OccupancyEventRequest;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.support.TransactionTemplate;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;

import java.net.URI;
import java.net.http.*;
import java.time.*;
import java.util.UUID;
import java.util.concurrent.TimeUnit;
import java.util.regex.Pattern;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class OccupancyApiIntegrationTest {
    @Value("${local.server.port}") int port;
    @Autowired JdbcTemplate jdbc;
    @Autowired FacilityRepository facilities;
    @Autowired DeviceService devices;
    @Autowired DeviceRepository deviceRepository;
    @Autowired OccupancyStateRepository states;
    @Autowired OccupancyService occupancyService;
    @Autowired MeterRegistry meterRegistry;
    @Autowired PlatformTransactionManager transactionManager;
    @Autowired com.campusflow.backend.user.CampusUserRepository securityUsers;
    @Autowired com.campusflow.backend.security.JwtTokens securityTokens;
    @Autowired org.springframework.security.crypto.password.PasswordEncoder securityPasswords;
    private Long securityAdminId;
    private String securityAdminToken;
    private final HttpClient http = HttpClient.newHttpClient();
    private Long facilityId;
    private DeviceRegistrationResponse registered;
    private String identifier;
    private String key;
    private Long deviceId;

    @BeforeEach
    void setup() {
        assertEquals("campusflow_test", jdbc.queryForObject("SELECT DATABASE()", String.class));
        var admin = new com.campusflow.backend.user.CampusUser("Telemetry", "Admin",
                UUID.randomUUID()+"@example.test", securityPasswords.encode(UUID.randomUUID().toString()));
        admin.changeRole(com.campusflow.backend.user.UserRole.ADMIN);
        admin = securityUsers.saveAndFlush(admin);
        securityAdminId = admin.getId();
        securityAdminToken = securityTokens.issue(admin);
        facilityId = facilities.saveAndFlush(new Facility("Telemetry integration fixture", null,
                FacilityType.LIBRARY, "Test address", 100)).getId();
        identifier = UUID.randomUUID().toString();
        registered = devices.registerDevice(new DeviceRequest(identifier, "Fixture counter", facilityId));
        key = registered.apiKey();
        deviceId = registered.device().id();
    }

    @AfterEach
    void cleanup() {
        if (securityAdminId != null) securityUsers.deleteById(securityAdminId);
        if (facilityId == null) return;
        jdbc.update("DELETE FROM occupancy_states WHERE facility_id = ?", facilityId);
        jdbc.update("DELETE FROM occupancy_events WHERE facility_id = ?", facilityId);
        jdbc.update("DELETE FROM devices WHERE facility_id = ?", facilityId);
        jdbc.update("DELETE FROM facilities WHERE id = ?", facilityId);
    }

    @Test
    void registrationProtectsKeyAndAdminCrudWorks() throws Exception {
        assertEquals(43, key.length());
        assertEquals(DeviceCredentials.hash(key), deviceRepository.findById(deviceId).orElseThrow().getApiKeyHash());
        assertEquals(DeviceStatus.NEVER_CONNECTED, registered.device().status());
        var get = send("GET", "/devices/" + deviceId, null, null);
        status(200, get);
        assertFalse(get.body().contains(key));
        assertFalse(get.body().contains(DeviceCredentials.hash(key)));
        assertFalse(get.body().contains("apiKey"));
        var list = send("GET", "/devices", null, null);
        status(200, list);
        assertTrue(list.body().contains(identifier));
        String otherIdentifier = UUID.randomUUID().toString();
        String registration = """
                {"deviceIdentifier":"%s","name":"Second test counter","facilityId":%d}
                """.formatted(otherIdentifier, facilityId);
        var created = send("POST", "/devices", registration, null);
        status(201, created);
        assertTrue(created.headers().firstValue("Cache-Control").orElse("").contains("no-store"));
        var matcher = Pattern.compile("\"apiKey\"\\s*:\\s*\"([A-Za-z0-9_-]{43})\"").matcher(created.body());
        assertTrue(matcher.find(), "Registration must return a generated key");
        String newKey = matcher.group(1);
        Device second = deviceRepository.findByDeviceIdentifier(otherIdentifier).orElseThrow();
        assertEquals(DeviceCredentials.hash(newKey), second.getApiKeyHash());
        status(409, send("POST", "/devices", registration, null));
        status(200, send("PUT", "/devices/" + deviceId, "{\"name\":\"Renamed\"}", null));
        assertEquals("Renamed", deviceRepository.findById(deviceId).orElseThrow().getName());
        status(204, send("DELETE", "/devices/" + deviceId, null, null));
        assertFalse(deviceRepository.findById(deviceId).orElseThrow().isActive());
        status(403, heartbeat(key));
    }

    @Test
    void heartbeatRequiresCredentialAndPersistsLastSeen() throws Exception {
        status(401, heartbeat(null));
        status(401, heartbeat(DeviceCredentials.generate()));
        assertNull(deviceRepository.findById(deviceId).orElseThrow().getLastSeenAt());
        status(204, heartbeat(key));
        assertNotNull(deviceRepository.findById(deviceId).orElseThrow().getLastSeenAt());
        field(send("GET", "/devices/" + deviceId, null, null), "status", "ONLINE");
    }

    @Test
    void noReadingIsUnknownNotZero() throws Exception {
        var current = current();
        status(200, current);
        field(current, "status", "UNKNOWN");
        assertNullField(current, "currentOccupancy");
        status(404, send("GET", "/facilities/9223372036854775807/occupancy", null, null));
    }

    @Test
    void acceptsAbsoluteCountAndReportsOvercrowdingAndHistory() throws Exception {
        var response = event(UUID.randomUUID(), identifier, 1, 120, Instant.now(), key);
        status(201, response);
        field(response, "outcome", "APPLIED");
        var current = current();
        status(200, current);
        field(current, "crowdLevel", "OVERCROWDED");
        field(current, "status", "LIVE");
        number(current, "currentOccupancy", 120);
        number(current, "availableCapacity", 0);
        var history = send("GET", "/facilities/" + facilityId + "/history?size=1", null, null);
        status(200, history);
        number(history, "totalElements", 1);
        number(history, "occupancy", 120);
        status(400, send("GET", "/facilities/" + facilityId + "/history?size=101", null, null));
    }

    @Test
    void duplicateIsIdempotentButConflictingIdentifiersAreRejected() throws Exception {
        UUID uuid = UUID.randomUUID();
        Instant time = Instant.now();
        status(201, event(uuid, identifier, 3, 70, time, key));
        var repeat = event(uuid, identifier, 3, 70, time, key);
        status(200, repeat);
        field(repeat, "outcome", "DUPLICATE");
        status(409, event(uuid, identifier, 3, 71, time, key));
        status(409, event(UUID.randomUUID(), identifier, 3, 70, time, key));
        assertEquals(1L, eventCount());
        number(current(), "currentOccupancy", 70);
    }

    @Test
    void olderSequenceIsStoredButCannotReplaceNewestCount() throws Exception {
        Instant now = Instant.now();
        status(201, event(UUID.randomUUID(), identifier, 9, 80, now, key));
        var late = event(UUID.randomUUID(), identifier, 8, 25, now.minusSeconds(1), key);
        status(201, late);
        field(late, "outcome", "HISTORICAL");
        number(current(), "currentOccupancy", 80);
        field(current(), "crowdLevel", "BUSY");
        assertEquals(2L, eventCount());
    }

    @Test
    void anotherDeviceCannotReplaceAuthoritativeSource() throws Exception {
        status(201, event(UUID.randomUUID(), identifier, 1, 35, Instant.now(), key));
        String secondId = UUID.randomUUID().toString();
        var second = devices.registerDevice(new DeviceRequest(secondId, "Other counter", facilityId));
        status(409, event(UUID.randomUUID(), secondId, 100, 99, Instant.now(), second.apiKey()));
        number(current(), "currentOccupancy", 35);
        assertEquals(1L, eventCount());
    }

    @Test
    void disabledCounterCanBeReplacedByFreshSnapshot() throws Exception {
        status(201, event(UUID.randomUUID(), identifier, 100, 35, Instant.now(), key));
        String replacementId = UUID.randomUUID().toString();
        var replacement = devices.registerDevice(new DeviceRequest(replacementId, "Replacement", facilityId));
        status(204, send("DELETE", "/devices/" + deviceId, null, null));
        field(current(), "status", "STALE");
        status(409, event(UUID.randomUUID(), replacementId, 0, 99,
                Instant.now().minusSeconds(300), replacement.apiKey()));
        String enter = payload(UUID.randomUUID(), replacementId, 0, 99, Instant.now())
                .replace("SNAPSHOT", "ENTER");
        status(409, send("POST", "/occupancy/events", enter, replacement.apiKey()));
        assertEquals(1L, eventCount());
        UUID firstId = UUID.randomUUID();
        Instant time = Instant.now();
        var accepted = event(firstId, replacementId, 0, 12, time, replacement.apiKey());
        status(201, accepted);
        field(accepted, "outcome", "APPLIED");
        field(current(), "sourceDeviceIdentifier", replacementId);
        number(current(), "currentOccupancy", 12);
        status(200, event(firstId, replacementId, 0, 12, time, replacement.apiKey()));
        status(403, event(UUID.randomUUID(), identifier, 101, 88, Instant.now(), key));
        assertEquals(2L, eventCount());
        status(201, event(UUID.randomUUID(), replacementId, 1, 13, Instant.now(), replacement.apiKey()));
        number(current(), "currentOccupancy", 13);
        assertEquals(3L, eventCount());
    }

    @Test
    void excessiveFacilityDescriptionIsRejected() throws Exception {
        String body = """
                {"name":"Invalid","description":"%s","type":"LIBRARY","address":"Test","capacity":100}
                """.formatted("a".repeat(4001));
        status(400, send("PUT", "/facilities/" + facilityId, body, null));
        assertEquals("Telemetry integration fixture", facilities.findById(facilityId).orElseThrow().getName());
    }

    @Test
    void invalidCredentialsAndInvalidDataCannotWriteReadings() throws Exception {
        status(401, event(UUID.randomUUID(), identifier, 1, 10, Instant.now(), null));
        status(401, event(UUID.randomUUID(), identifier, 1, 10, Instant.now(), DeviceCredentials.generate()));
        status(401, event(UUID.randomUUID(), UUID.randomUUID().toString(), 1, 10, Instant.now(), key));
        status(400, event(UUID.randomUUID(), identifier, 1, -1, Instant.now(), key));
        status(400, event(UUID.randomUUID(), identifier, -1, 1, Instant.now(), key));
        status(400, event(UUID.randomUUID(), identifier, 1, 10, Instant.now().plusSeconds(120), key));
        assertEquals(0L, eventCount());
        assertTrue(states.findById(facilityId).isEmpty());
    }

    @Test
    void simultaneousReportsKeepHighestSequence() throws Exception {
        Instant now = Instant.now();
        var first = http.sendAsync(request("POST", "/occupancy/events",
                payload(UUID.randomUUID(), identifier, 1, 10, now), key), HttpResponse.BodyHandlers.ofString());
        var second = http.sendAsync(request("POST", "/occupancy/events",
                payload(UUID.randomUUID(), identifier, 2, 20, now.plusSeconds(1)), key), HttpResponse.BodyHandlers.ofString());
        status(201, first.get(20, TimeUnit.SECONDS));
        status(201, second.get(20, TimeUnit.SECONDS));
        number(current(), "currentOccupancy", 20);
        assertEquals(2L, eventCount());
    }

    @Test
    void heartbeatDoesNotMakeAnOldMeasurementFresh() throws Exception {
        status(201, event(UUID.randomUUID(), identifier, 1, 40, Instant.now().minusSeconds(300), key));
        status(204, heartbeat(key));
        field(current(), "status", "STALE");
        number(current(), "currentOccupancy", 40);
        field(send("GET", "/devices/" + deviceId, null, null), "status", "ONLINE");
    }

    @Test
    void disabledFacilityRejectsTelemetry() throws Exception {
        status(204, send("DELETE", "/facilities/" + facilityId, null, null));
        status(403, heartbeat(key));
        status(403, event(UUID.randomUUID(), identifier, 1, 20, Instant.now(), key));
        status(404, current());
        assertEquals(0L, eventCount());
    }

    @Test
    void metricsCountOnlyNewSuccessfullyCommittedEvents() throws Exception {
        double appliedBefore = committedEvents("applied");
        double historicalBefore = committedEvents("historical");

        UUID eventId = UUID.randomUUID();
        Instant now = Instant.now();

        // New event updates the current occupancy.
        status(201, event(eventId, identifier, 9, 80, now, key));
        assertEquals(appliedBefore + 1, committedEvents("applied"), 0.0);
        assertEquals(historicalBefore, committedEvents("historical"), 0.0);

        // Replaying the same event must not increment either counter.
        status(200, event(eventId, identifier, 9, 80, now, key));
        assertEquals(appliedBefore + 1, committedEvents("applied"), 0.0);
        assertEquals(historicalBefore, committedEvents("historical"), 0.0);

        // A conflicting event must not increment either counter.
        status(409, event(eventId, identifier, 9, 81, now, key));

        // Invalid credentials and invalid data must not be counted.
        status(401, event(UUID.randomUUID(), identifier, 10, 81, now, null));
        status(400, event(UUID.randomUUID(), identifier, 10, -1, now, key));

        assertEquals(appliedBefore + 1, committedEvents("applied"), 0.0);
        assertEquals(historicalBefore, committedEvents("historical"), 0.0);

        // An older event is persisted without changing current occupancy.
        var late = event(UUID.randomUUID(), identifier, 8, 25,
                now.minusSeconds(1), key);

        status(201, late);
        field(late, "outcome", "HISTORICAL");

        assertEquals(appliedBefore + 1, committedEvents("applied"), 0.0);
        assertEquals(historicalBefore + 1, committedEvents("historical"), 0.0);
        assertEquals(2L, eventCount());
    }

    @Test
    void rolledBackOccupancyEventDoesNotIncrementMetrics() {
        double appliedBefore = committedEvents("applied");
        double historicalBefore = committedEvents("historical");

        TransactionTemplate transaction =
                new TransactionTemplate(transactionManager);

        transaction.setIsolationLevel(
                TransactionDefinition.ISOLATION_READ_COMMITTED);

        transaction.executeWithoutResult(status -> {
            var request = new OccupancyEventRequest(
                    UUID.randomUUID(),
                    identifier,
                    1L,
                    OccupancyEventType.SNAPSHOT,
                    40,
                    Instant.now()
            );

            var result = occupancyService.ingest(request, key);

            assertEquals(
                    com.campusflow.backend.occupancy.dto
                            .OccupancyIngestResponse.Outcome.APPLIED,
                    result.outcome()
            );

            // Persistence has occurred, but the transaction has not committed.
            assertEquals(appliedBefore, committedEvents("applied"), 0.0);

            status.setRollbackOnly();
        });

        assertEquals(0L, eventCount());
        assertTrue(states.findById(facilityId).isEmpty());

        assertEquals(appliedBefore, committedEvents("applied"), 0.0);
        assertEquals(historicalBefore, committedEvents("historical"), 0.0);
    }

    private double committedEvents(String outcome) {
        return meterRegistry.get("campusflow.occupancy.events")
                .tag("outcome", outcome)
                .counter()
                .count();
    }

    private long eventCount() {
        return jdbc.queryForObject("SELECT COUNT(*) FROM occupancy_events WHERE facility_id = ?", Long.class, facilityId);
    }
    private HttpResponse<String> current() throws Exception {
        return send("GET", "/facilities/" + facilityId + "/occupancy", null, null);
    }
    private HttpResponse<String> heartbeat(String credential) throws Exception {
        return send("POST", "/devices/" + deviceId + "/heartbeat", null, credential);
    }
    private HttpResponse<String> event(UUID uuid, String id, long seq, int count, Instant time, String credential) throws Exception {
        return send("POST", "/occupancy/events", payload(uuid, id, seq, count, time), credential);
    }
    private String payload(UUID uuid, String id, long seq, int count, Instant time) {
        return """
                {"eventId":"%s","deviceId":"%s","sequenceNumber":%d,"eventType":"SNAPSHOT","occupancy":%d,"timestamp":"%s"}
                """.formatted(uuid, id, seq, count, time);
    }
    private HttpRequest request(String method, String path, String body, String credential) {
        var builder = HttpRequest.newBuilder(URI.create("http://127.0.0.1:" + port + "/api/v1" + path))
                .timeout(Duration.ofSeconds(15));
        if (!path.equals("/occupancy/events") && !path.endsWith("/heartbeat"))
            builder.header("Authorization", "Bearer " + securityAdminToken);
        if (credential != null) builder.header("X-API-Key", credential);
        if (body != null) builder.header("Content-Type", "application/json");
        return builder.method(method, body == null ? HttpRequest.BodyPublishers.noBody() : HttpRequest.BodyPublishers.ofString(body)).build();
    }
    private HttpResponse<String> send(String method, String path, String body, String credential) throws Exception {
        return http.send(request(method, path, body, credential), HttpResponse.BodyHandlers.ofString());
    }
    private void status(int expected, HttpResponse<String> actual) {
        // Do not dump registration responses into test logs: they contain a credential.
        assertEquals(expected, actual.statusCode());
    }
    private void field(HttpResponse<String> response, String name, String value) {
        assertTrue(Pattern.compile("\"" + name + "\"\\s*:\\s*\"" + value + "\"").matcher(response.body()).find(), "Expected field: " + name + "=" + value);
    }
    private void number(HttpResponse<String> response, String name, long value) {
        assertTrue(Pattern.compile("\"" + name + "\"\\s*:\\s*" + value + "(?=\\s*[,}])").matcher(response.body()).find(), "Expected number: " + name + "=" + value);
    }
    private void assertNullField(HttpResponse<String> response, String name) {
        assertTrue(Pattern.compile("\"" + name + "\"\\s*:\\s*null").matcher(response.body()).find(), "Expected null field: " + name);
    }
}
