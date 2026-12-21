#!/usr/bin/env bash
# CampusFlow batch 2: authenticated device telemetry and occupancy HTTP API.
# Run from backend/. No new SQL migrations; existing Java files are patched narrowly.
set -euo pipefail
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:-test}
[[ $# -le 1 ]] || fail 'Usage: campusflow-occupancy.sh [--generate-only|--run-local]'
case "$mode" in
  --help|-h) echo 'Usage: campusflow-occupancy.sh [--generate-only|--run-local]'; exit 0;;
  test|--generate-only|--run-local|--apply-dev) ;;
  *) fail 'Unknown option';;
esac
base=src/main/java/com/campusflow/backend
[[ -x gradlew && -f build.gradle && -f "$base/occupancy/OccupancyState.java" && -f "$base/device/DeviceService.java" && -f src/main/resources/db/migration/V9__create_notifications.sql ]] || fail 'Run from the existing CampusFlow backend directory after the persistence batch.'
command -v python3 >/dev/null || fail 'Python 3 is required for safe file generation.'
if [[ "$mode" != --generate-only ]]; then
  grep -q TEST_DB_URL build.gradle || fail 'Expected isolated TEST_DB_URL configuration in build.gradle.'
fi
stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT
j="$stage/$base"
t="$stage/src/test/java/com/campusflow/backend/occupancy"
mkdir -p "$j/device" "$j/occupancy/dto" "$j/common/telemetry" "$t" "$stage/docs"

cat > "$j/common/telemetry/TelemetryException.java" <<'JAVA'
package com.campusflow.backend.common.telemetry;

public class TelemetryException extends RuntimeException {
    public enum Kind { UNAUTHENTICATED, FORBIDDEN, CONFLICT, INVALID }
    private final Kind kind;

    public TelemetryException(Kind kind, String message) {
        super(message);
        this.kind = kind;
    }

    public Kind getKind() { return kind; }
}
JAVA

cat > "$j/device/DeviceAccess.java" <<'JAVA'
package com.campusflow.backend.device;

import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.facility.Facility;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.*;

/** Authentication and consistent facility-then-device locking for telemetry writes. */
@Component
@Transactional(propagation = Propagation.MANDATORY)
public class DeviceAccess {
    private final EntityManager em;

    public DeviceAccess(EntityManager em) { this.em = em; }

    public Device authenticateByIdentifier(String identifier, String apiKey) {
        requireKey(apiKey);
        List<Object[]> rows = em.createQuery(
                "select d.id, d.facility.id from Device d where d.deviceIdentifier = :identifier",
                Object[].class).setParameter("identifier", identifier).getResultList();
        return authenticate(rows, apiKey);
    }

    public Device authenticateById(Long id, String apiKey) {
        requireKey(apiKey);
        List<Object[]> rows = em.createQuery(
                "select d.id, d.facility.id from Device d where d.id = :id",
                Object[].class).setParameter("id", id).getResultList();
        return authenticate(rows, apiKey);
    }

    private Device authenticate(List<Object[]> rows, String key) {
        if (rows.isEmpty()) throw invalidCredentials();
        Object[] row = rows.getFirst();
        // Lock even before a current occupancy row exists: one writer per facility.
        Facility facility = em.find(Facility.class, (Long) row[1], LockModeType.PESSIMISTIC_WRITE);
        Device device = em.find(Device.class, (Long) row[0], LockModeType.PESSIMISTIC_WRITE);
        if (facility == null || device == null || !DeviceCredentials.matches(key, device.getApiKeyHash())) {
            throw invalidCredentials();
        }
        if (!device.isActive() || !facility.isActive()) {
            throw new TelemetryException(FORBIDDEN, "Device or facility is disabled");
        }
        return device;
    }

    private void requireKey(String key) {
        // Generated keys are exactly 43 URL-safe base64 characters.
        if (key == null || !key.matches("[A-Za-z0-9_-]{43}")) throw invalidCredentials();
    }

    private TelemetryException invalidCredentials() {
        return new TelemetryException(UNAUTHENTICATED, "Invalid or missing device credentials");
    }
}
JAVA

cat > "$j/device/DeviceHeartbeatService.java" <<'JAVA'
package com.campusflow.backend.device;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

@Service
public class DeviceHeartbeatService {
    private final DeviceAccess access;

    public DeviceHeartbeatService(DeviceAccess access) { this.access = access; }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public void heartbeat(Long id, String apiKey) {
        access.authenticateById(id, apiKey).markSeen();
    }
}
JAVA

cat > "$j/device/DeviceHeartbeatController.java" <<'JAVA'
package com.campusflow.backend.device;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/devices")
public class DeviceHeartbeatController {
    private final DeviceHeartbeatService service;

    public DeviceHeartbeatController(DeviceHeartbeatService service) { this.service = service; }

    @PostMapping("/{id}/heartbeat")
    public ResponseEntity<Void> heartbeat(@PathVariable("id") Long id,
            @RequestHeader(name = "X-API-Key", required = false) String apiKey) {
        service.heartbeat(id, apiKey);
        return ResponseEntity.noContent().build();
    }
}
JAVA

cat > "$j/occupancy/dto/OccupancyEventRequest.java" <<'JAVA'
package com.campusflow.backend.occupancy.dto;

import com.campusflow.backend.occupancy.OccupancyEventType;
import jakarta.validation.constraints.*;
import java.time.Instant;
import java.util.UUID;

public record OccupancyEventRequest(
        @NotNull UUID eventId,
        @NotBlank @Size(max = 100) String deviceId,
        @NotNull @PositiveOrZero Long sequenceNumber,
        @NotNull OccupancyEventType eventType,
        @NotNull @PositiveOrZero Integer occupancy,
        @NotNull Instant timestamp) {}
JAVA

cat > "$j/occupancy/dto/OccupancyResponse.java" <<'JAVA'
package com.campusflow.backend.occupancy.dto;

import java.time.Instant;

public record OccupancyResponse(
        Long facilityId,
        int capacity,
        Integer currentOccupancy,
        Integer availableCapacity,
        Double occupancyPercentage,
        CrowdLevel crowdLevel,
        Status status,
        Instant measuredAt,
        String sourceDeviceIdentifier) {
    public enum CrowdLevel { QUIET, MODERATE, BUSY, FULL, OVERCROWDED }
    public enum Status { UNKNOWN, LIVE, STALE }
}
JAVA

cat > "$j/occupancy/dto/OccupancyIngestResponse.java" <<'JAVA'
package com.campusflow.backend.occupancy.dto;

import java.util.UUID;

public record OccupancyIngestResponse(UUID eventId, Outcome outcome, OccupancyResponse current) {
    public enum Outcome { APPLIED, HISTORICAL, DUPLICATE }
}
JAVA

cat > "$j/occupancy/dto/OccupancyHistoryResponse.java" <<'JAVA'
package com.campusflow.backend.occupancy.dto;

import com.campusflow.backend.occupancy.OccupancyEventType;
import java.time.Instant;
import java.util.List;

public record OccupancyHistoryResponse(List<Entry> content, int page, int size,
        long totalElements, int totalPages) {
    public record Entry(String eventId, String deviceIdentifier, long sequenceNumber,
            OccupancyEventType eventType, int occupancy, Instant recordedAt, Instant receivedAt) {}
}
JAVA

cat > "$j/occupancy/OccupancyService.java" <<'JAVA'
package com.campusflow.backend.occupancy;

import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.device.Device;
import com.campusflow.backend.device.DeviceAccess;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.facility.FacilityNotFoundException;
import com.campusflow.backend.facility.FacilityRepository;
import com.campusflow.backend.occupancy.dto.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.*;
import static com.campusflow.backend.occupancy.dto.OccupancyIngestResponse.Outcome.*;
import static com.campusflow.backend.occupancy.dto.OccupancyResponse.CrowdLevel.*;
import static com.campusflow.backend.occupancy.dto.OccupancyResponse.Status.*;

@Service
public class OccupancyService {
    private static final Instant EARLIEST = Instant.parse("2000-01-01T00:00:00Z");
    private final DeviceAccess access;
    private final FacilityRepository facilities;
    private final OccupancyEventRepository events;
    private final OccupancyStateRepository states;
    private final long staleSeconds;
    private final long offlineSeconds;

    public OccupancyService(DeviceAccess access, FacilityRepository facilities,
            OccupancyEventRepository events, OccupancyStateRepository states,
            @Value("${campusflow.occupancy.stale-after-seconds:120}") long staleSeconds,
            @Value("${campusflow.devices.offline-after-seconds:60}") long offlineSeconds) {
        if (staleSeconds <= 0 || offlineSeconds <= 0) throw new IllegalArgumentException("Timeouts must be positive");
        this.access = access;
        this.facilities = facilities;
        this.events = events;
        this.states = states;
        this.staleSeconds = staleSeconds;
        this.offlineSeconds = offlineSeconds;
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public OccupancyIngestResponse ingest(OccupancyEventRequest request, String apiKey) {
        Device device = access.authenticateByIdentifier(request.deviceId(), apiKey);
        Facility facility = device.getFacility();
        Instant now = Instant.now();
        if (request.timestamp().isBefore(EARLIEST) || request.timestamp().isAfter(now.plusSeconds(30))) {
            throw new TelemetryException(INVALID, "Timestamp must be after 2000-01-01 and at most 30 seconds in the future");
        }
        LocalDateTime recorded = utc(request.timestamp());
        OccupancyState state = states.findById(facility.getId()).orElse(null);
        if (state != null && !Objects.equals(state.getSourceDevice().getId(), device.getId())) {
            throw new TelemetryException(CONFLICT, "Facility already has an authoritative occupancy device");
        }

        OccupancyEvent existing = events.findByEventId(request.eventId().toString()).orElse(null);
        if (existing != null) {
            boolean same = Objects.equals(existing.getDevice().getId(), device.getId())
                    && existing.getSequenceNumber() == request.sequenceNumber()
                    && existing.getEventType() == request.eventType()
                    && existing.getOccupancy() == request.occupancy()
                    && existing.getRecordedAt().equals(recorded);
            if (!same) throw new TelemetryException(CONFLICT, "Event ID already belongs to different data");
            device.markSeen();
            return new OccupancyIngestResponse(request.eventId(), DUPLICATE, response(facility, state));
        }
        if (events.findByDevice_IdAndSequenceNumber(device.getId(), request.sequenceNumber()).isPresent()) {
            throw new TelemetryException(CONFLICT, "Sequence number already belongs to a different event ID");
        }
        // Absolute count is authoritative, not the ENTER/EXIT delta.
        try {
            events.saveAndFlush(new OccupancyEvent(request.eventId(), device, request.sequenceNumber(),
                    request.eventType(), request.occupancy(), recorded));
        } catch (DataIntegrityViolationException ex) {
            // A globally unique UUID may have been used concurrently at another facility.
            throw new TelemetryException(CONFLICT, "Occupancy event conflicts with existing data");
        }
        device.markSeen();
        boolean newer = state == null || request.sequenceNumber() > state.getLastSequenceNumber();
        if (state == null) {
            state = states.saveAndFlush(new OccupancyState(device, request.occupancy(), request.sequenceNumber(), recorded));
        } else if (newer) {
            state.updateReading(request.occupancy(), request.sequenceNumber(), recorded);
        }
        return new OccupancyIngestResponse(request.eventId(), newer ? APPLIED : HISTORICAL, response(facility, state));
    }

    @Transactional(readOnly = true)
    public OccupancyResponse current(Long facilityId) {
        Facility facility = activeFacility(facilityId);
        return response(facility, states.findById(facilityId).orElse(null));
    }

    @Transactional(readOnly = true)
    public OccupancyHistoryResponse history(Long facilityId, Instant from, Instant to, int page, int size) {
        activeFacility(facilityId);
        Instant end = to == null ? Instant.now() : to;
        if (end.isBefore(EARLIEST) || end.isAfter(Instant.now().plusSeconds(30))) {
            throw new TelemetryException(INVALID, "Invalid history end timestamp");
        }
        Instant start = from == null ? end.minus(1, ChronoUnit.DAYS) : from;
        if (page < 0 || page > 1_000_000 || size < 1 || size > 100 || start.isAfter(end)
                || start.isBefore(EARLIEST) || Duration.between(start, end).compareTo(Duration.ofDays(31)) > 0) {
            throw new TelemetryException(INVALID, "Invalid history range or page (maximum 31 days and 100 entries per page)");
        }
        var result = events.findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(
                facilityId, utc(start), utc(end), PageRequest.of(page, size));
        var entries = result.getContent().stream().map(event -> new OccupancyHistoryResponse.Entry(
                event.getEventId(), event.getDevice().getDeviceIdentifier(), event.getSequenceNumber(),
                event.getEventType(), event.getOccupancy(), instant(event.getRecordedAt()), instant(event.getReceivedAt()))).toList();
        return new OccupancyHistoryResponse(entries, result.getNumber(), result.getSize(), result.getTotalElements(), result.getTotalPages());
    }

    private Facility activeFacility(Long id) {
        return facilities.findByIdAndActiveTrue(id).orElseThrow(() -> new FacilityNotFoundException(id));
    }

    private OccupancyResponse response(Facility facility, OccupancyState state) {
        int capacity = facility.getCapacity();
        if (state == null) return new OccupancyResponse(facility.getId(), capacity, null, null, null, null, UNKNOWN, null, null);
        int count = state.getCurrentOccupancy();
        long scaled = 100L * count;
        OccupancyResponse.CrowdLevel level = scaled < 50L * capacity ? QUIET
                : scaled < 80L * capacity ? MODERATE
                : count < capacity ? BUSY : count == capacity ? FULL : OVERCROWDED;
        Device source = state.getSourceDevice();
        Instant now = Instant.now();
        Instant measured = instant(state.getMeasuredAt());
        Instant seen = source.getLastSeenAt() == null ? null : instant(source.getLastSeenAt());
        boolean stale = !source.isActive() || seen == null || seen.isBefore(now.minusSeconds(offlineSeconds))
                || measured.isBefore(now.minusSeconds(staleSeconds));
        return new OccupancyResponse(facility.getId(), capacity, count, Math.max(0, capacity - count),
                Math.round(100.0 * scaled / capacity) / 100.0, level, stale ? STALE : LIVE,
                measured, source.getDeviceIdentifier());
    }

    private static LocalDateTime utc(Instant time) {
        return LocalDateTime.ofInstant(time, ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS);
    }
    private static Instant instant(LocalDateTime time) { return time.toInstant(ZoneOffset.UTC); }
}
JAVA

cat > "$j/occupancy/OccupancyController.java" <<'JAVA'
package com.campusflow.backend.occupancy;

import com.campusflow.backend.occupancy.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import java.time.Instant;

@RestController
@RequestMapping("/api/v1")
public class OccupancyController {
    private final OccupancyService service;

    public OccupancyController(OccupancyService service) { this.service = service; }

    @PostMapping("/occupancy/events")
    public ResponseEntity<OccupancyIngestResponse> ingest(@Valid @RequestBody OccupancyEventRequest request,
            @RequestHeader(name = "X-API-Key", required = false) String apiKey) {
        var result = service.ingest(request, apiKey);
        return ResponseEntity.status(result.outcome() == OccupancyIngestResponse.Outcome.DUPLICATE
                ? HttpStatus.OK : HttpStatus.CREATED).body(result);
    }

    @GetMapping("/facilities/{id}/occupancy")
    public OccupancyResponse current(@PathVariable("id") Long id) { return service.current(id); }

    @GetMapping("/facilities/{id}/history")
    public OccupancyHistoryResponse history(@PathVariable("id") Long id,
            @RequestParam(name = "from", required = false) Instant from,
            @RequestParam(name = "to", required = false) Instant to,
            @RequestParam(name = "page", defaultValue = "0") int page,
            @RequestParam(name = "size", defaultValue = "50") int size) {
        return service.history(id, from, to, page, size);
    }
}
JAVA

cat > "$j/common/telemetry/TelemetryExceptionHandler.java" <<'JAVA'
package com.campusflow.backend.common.telemetry;

import com.campusflow.backend.device.DeviceHeartbeatController;
import com.campusflow.backend.occupancy.OccupancyController;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

@RestControllerAdvice(assignableTypes = {DeviceHeartbeatController.class, OccupancyController.class})
public class TelemetryExceptionHandler {
    @ExceptionHandler(TelemetryException.class)
    public ProblemDetail handle(TelemetryException exception) {
        HttpStatus status = switch (exception.getKind()) {
            case UNAUTHENTICATED -> HttpStatus.UNAUTHORIZED;
            case FORBIDDEN -> HttpStatus.FORBIDDEN;
            case CONFLICT -> HttpStatus.CONFLICT;
            case INVALID -> HttpStatus.BAD_REQUEST;
        };
        ProblemDetail problem = ProblemDetail.forStatusAndDetail(status, exception.getMessage());
        problem.setTitle(status.getReasonPhrase());
        return problem;
    }
}
JAVA

cat > "$t/OccupancyApiIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.occupancy;

import com.campusflow.backend.device.*;
import com.campusflow.backend.device.dto.DeviceRequest;
import com.campusflow.backend.device.dto.DeviceRegistrationResponse;
import com.campusflow.backend.facility.*;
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
    private final HttpClient http = HttpClient.newHttpClient();
    private Long facilityId;
    private DeviceRegistrationResponse registered;
    private String identifier;
    private String key;
    private Long deviceId;

    @BeforeEach
    void setup() {
        assertEquals("campusflow_test", jdbc.queryForObject("SELECT DATABASE()", String.class));
        facilityId = facilities.saveAndFlush(new Facility("Telemetry integration fixture", null,
                FacilityType.LIBRARY, "Test address", 100)).getId();
        identifier = UUID.randomUUID().toString();
        registered = devices.registerDevice(new DeviceRequest(identifier, "Fixture counter", facilityId));
        key = registered.apiKey();
        deviceId = registered.device().id();
    }

    @AfterEach
    void cleanup() {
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
JAVA

cat > "$stage/docs/telemetry-api.md" <<'DOC'
# CampusFlow telemetry API — provisional gateway contract

Base URL during local development: `http://127.0.0.1:8080/api/v1`.
Do not expose these endpoints on a public network yet: human-user JWT and
administrator authorization are not implemented. Use HTTPS for remote traffic.

## Device setup

1. Create an active facility with `POST /facilities`.
2. Register a device with `POST /devices` and JSON fields `deviceIdentifier`,
   `name`, `facilityId` (numeric facility ID).
3. Provision the one-time returned `apiKey` to the gateway securely; never commit
   it to Git or embed it in public frontend/mobile code. MariaDB stores only its hash.
4. Store the returned numeric `device.id` for heartbeat requests and the chosen
   `deviceIdentifier` for event requests.

## Endpoints

| Method | Path | Credential | Result |
|---|---|---|---|
| POST | `/devices/{id}/heartbeat` | `X-API-Key` | 204 |
| POST | `/occupancy/events` | `X-API-Key` | 201 new; 200 exact retry |
| GET | `/facilities/{id}/occupancy` | None for local development | 200 |
| GET | `/facilities/{id}/history` | None for local development | 200, paginated |

Example event (replace sample ID and timestamp with actual values):

```json
{
  "eventId": "e2392672-7ac1-4c93-854b-c5c34949ba39",
  "deviceId": "DEVICE-001",
  "sequenceNumber": 42,
  "eventType": "SNAPSHOT",
  "occupancy": 73,
  "timestamp": "2026-12-21T02:30:00Z"
}
```

Send `Content-Type: application/json` and `X-API-Key` on the event request.
The device identifier is a string, not the numeric database ID. The count is
absolute, not a delta. Event types: `ENTER`, `EXIT`, `SNAPSHOT`. Event IDs are
UUIDs. Sequence numbers start at any nonnegative value and must increase and
persist through restarts. On retry, resend the exact same event ID, sequence,
count, event type and timestamp. Timestamp is UTC ISO-8601, stored to microseconds;
measurements more than 30 seconds in the future are rejected. The backend accepts
older valid events for history but does not let them replace newer sequence numbers.

The first accepted occupancy device becomes the authoritative source for its
facility. A different device's events are rejected, even if it is registered at
the same facility. Explicit source reassignment is not implemented yet.

Outcomes: `APPLIED` (current count updated), `HISTORICAL` (history only), and
`DUPLICATE` (exact retry). Conflicting event IDs or sequence numbers return 409.
Missing/invalid credentials return 401; disabled devices/facilities return 403.
Invalid payloads return 400. Public reads of missing/disabled facilities return 404.

## Current reading

Includes facility ID, capacity, current occupancy, available capacity, percentage,
crowd level, status, measurement time and source device identifier. No measurement
means `UNKNOWN` with null occupancy, not zero. Count may exceed capacity; available
capacity is clamped to zero. Crowd levels: QUIET below 50%, MODERATE below 80%, BUSY
below 100%, FULL at 100%, OVERCROWDED above 100%. A stale reading retains its values
but is labeled `STALE`; heartbeat alone cannot make a stale measurement fresh.
Default device timeout is 60 seconds; measurement timeout is 120 seconds. Suggested
initial gateway heartbeat interval: 20 seconds; snapshot interval: 30 seconds.
These are proposed defaults to agree with the embedded team.

History accepts `from`, `to` (ISO UTC instants), `page` (zero-based), `size` (1–100).
Defaults to the last 24 hours, page 0, size 50. Maximum requested range is 31 days.
History is sorted by recorded time then database ID, both descending.
DOC

# Safe, narrow patches for the existing Device and DeviceService. No migrations changed.
# Preflight all generated files and patches before changing any project file.
python3 - "$stage" <<'PY'
import os, sys
from pathlib import Path
stage = Path(sys.argv[1])
base = Path('src/main/java/com/campusflow/backend/device')
patches = {}

def patch(path, replacements):
    if not path.is_file() or path.is_symlink():
        raise SystemExit(f'Expected regular existing Java file: {path}')
    old = path.read_text()
    new = old
    for before, after, count in replacements:
        if new.count(after) == count:
            continue
        if new.count(before) != count or after in new:
            raise SystemExit(f'Unexpected local edits in {path}; no files generated. Review the patch manually.')
        new = new.replace(before, after)
    if new != old:
        patches[path] = new

patch(base / 'Device.java', [
    ('@Entity\n@Table', '@Entity\n@org.hibernate.annotations.DynamicUpdate\n@Table', 1),
])
patch(base / 'DeviceRepository.java', [
    ('public interface DeviceRepository extends JpaRepository<Device, Long> {',
     '''public interface DeviceRepository extends JpaRepository<Device, Long> {

    @org.springframework.data.jpa.repository.Lock(jakarta.persistence.LockModeType.PESSIMISTIC_WRITE)
    @org.springframework.data.jpa.repository.Query("select d from Device d where d.id = :id")
    Optional<Device> findByIdForUpdate(@org.springframework.data.repository.query.Param("id") Long id);''', 1),
])
patch(base / 'DeviceService.java', [
    ('Device device = findDevice(id);', '''Device device = deviceRepository.findByIdForUpdate(id)
                .orElseThrow(() -> new DeviceNotFoundException(id));''', 2),
])

outputs = []
for src in sorted(stage.rglob('*')):
    if not src.is_file():
        continue
    dest = src.relative_to(stage)
    if dest.is_symlink() or (dest.exists() and not dest.is_file()):
        raise SystemExit(f'Unexpected path: {dest}')
    if dest.exists() and dest.read_bytes() != src.read_bytes():
        raise SystemExit(f'Existing file differs: {dest}; no files generated. Preserve local changes.')
    outputs.append((src, dest))
for src, dest in outputs:
    if dest.exists():
        print(f'Kept    {dest}')
    else:
        dest.parent.mkdir(parents=True, exist_ok=True)
        with dest.open('xb') as f:
            f.write(src.read_bytes())
        print(f'Created {dest}')
for dest, contents in patches.items():
    # Only the preflighted narrow replacements are written; git retains the baseline.
    dest.write_text(contents)
    print(f'Patched {dest}')
PY

printf '\nTelemetry files generated. No Flyway migrations modified.\n'
[[ "$mode" != --generate-only ]] || exit 0

if [[ -z "${DB_PASSWORD:-}" ]]; then
    [[ -t 0 ]] || fail 'Export DB_PASSWORD before a non-interactive run.'
    read -rsp 'MariaDB campusflow_app password: ' DB_PASSWORD; printf '\n'
    [[ -n "$DB_PASSWORD" ]] || fail 'Empty password.'
fi
export DB_PASSWORD DB_USERNAME=campusflow_app
export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow_test
export TEST_DB_URL="$DB_URL" SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
export SPRING_DATASOURCE_USERNAME="$DB_USERNAME" SPRING_DATASOURCE_PASSWORD="$DB_PASSWORD"
export SPRING_FLYWAY_USER="$DB_USERNAME" SPRING_FLYWAY_PASSWORD="$DB_PASSWORD"
export SPRING_JPA_HIBERNATE_DDL_AUTO=validate SPRING_FLYWAY_ENABLED=true SPRING_FLYWAY_CLEAN_DISABLED=true
export SERVER_ADDRESS=127.0.0.1
unset SPRING_APPLICATION_JSON JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS
printf '\nRunning all tests on campusflow_test (expected 34 tests if the original 23 are present)...\n'
./gradlew clean build
printf '\nBuild passed. Test report: build/reports/tests/test/index.html\n'
python3 - <<'PY'
import xml.etree.ElementTree as ET
from pathlib import Path
files=sorted(Path('build/test-results/test').glob('TEST-*.xml'))
if not files: raise SystemExit('No Gradle test reports found')
totals=dict(tests=0, failures=0, errors=0, skipped=0)
for file in files:
    root=ET.parse(file).getroot()
    counts={k:int(root.get(k,0)) for k in totals}
    for key in totals: totals[key]+=counts[key]
    print(f"{root.get('name').split('.')[-1]}: {counts['tests']-counts['failures']-counts['errors']-counts['skipped']}/{counts['tests']} passed")
print('TOTAL:', totals)
if totals['failures'] or totals['errors'] or totals['skipped'] or totals['tests']<34:
    raise SystemExit('Expected at least 34 executed, passing tests; inspect reports before proceeding.')
PY
if [[ "$mode" == --run-local || "$mode" == --apply-dev ]]; then
    export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow
    export SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
    printf '\nStarting CampusFlow on localhost only. Ctrl+C to stop.\n'
    ./gradlew bootRun --args='--server.address=127.0.0.1'
else
    printf '\nDevelopment database untouched. Use --run-local to start after tests.\n'
fi
