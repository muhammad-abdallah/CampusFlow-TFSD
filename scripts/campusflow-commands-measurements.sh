#!/usr/bin/env bash
# CampusFlow batch 4. Run from backend/ after security batch.
set -euo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:-test}
[[ $# -le 1 ]] || fail 'Usage: campusflow-commands-measurements.sh [--generate-only|--run-local]'
case "$mode" in test|--generate-only|--run-local) ;; -h|--help) echo 'Usage: campusflow-commands-measurements.sh [--generate-only|--run-local]'; exit 0;; *) fail 'Unknown option';; esac
base=src/main/java/com/campusflow/backend
[[ -x gradlew && -f build.gradle && -f "$base/security/SecurityConfiguration.java" && -f "$base/device/DeviceAccess.java" && -f "$base/command/DeviceCommand.java" && -f "$base/measurement/SensorMeasurement.java" ]] || fail 'Run from backend/ after the security and occupancy batches.'
grep -q TEST_DB_URL build.gradle || fail 'Expected isolated Gradle test database setup.'
grep -q CAMPUSFLOW_JWT_SECRET build.gradle || fail 'Expected test JWT configuration.'
command -v python3 >/dev/null || fail 'Python 3 required.'
stage=$(mktemp -d); trap 'rm -rf -- "$stage"' EXIT
j="$stage/$base"; t="$stage/src/test/java/com/campusflow/backend/command"
mkdir -p "$j/command/dto" "$j/measurement/dto" "$t" "$stage/docs"
cat > "$j/command/CommandType.java" <<'JAVA'
package com.campusflow.backend.command;

/** Extend only when the gateway/firmware implements the corresponding operation. */
public enum CommandType { SET_OCCUPANCY }
JAVA
cat > "$j/command/dto/CommandRequest.java" <<'JAVA'
package com.campusflow.backend.command.dto;
import com.campusflow.backend.command.CommandType;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

public record CommandRequest(@NotNull CommandType commandType, @NotNull @Valid Payload payload) {
    public record Payload(@NotNull @PositiveOrZero Integer occupancy) {}
}
JAVA
cat > "$j/command/dto/CommandAcknowledgment.java" <<'JAVA'
package com.campusflow.backend.command.dto;
import com.campusflow.backend.command.CommandStatus;
import jakarta.validation.constraints.*;

public record CommandAcknowledgment(@NotNull CommandStatus status, @Size(max=500) String errorMessage) {}
JAVA
cat > "$j/command/dto/CommandResponse.java" <<'JAVA'
package com.campusflow.backend.command.dto;
import com.campusflow.backend.command.CommandStatus;
import tools.jackson.databind.JsonNode;
import java.time.Instant;

public record CommandResponse(Long id, Long deviceId, Long requestedBy, String commandType,
        JsonNode payload, CommandStatus status, Instant createdAt, Instant completedAt, String errorMessage) {}
JAVA
cat > "$j/command/CommandService.java" <<'JAVA'
package com.campusflow.backend.command;

import com.campusflow.backend.command.dto.*;
import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.device.*;
import com.campusflow.backend.user.*;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import tools.jackson.databind.json.JsonMapper;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.Instant;
import java.util.*;
import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.*;

@Service
@Transactional(readOnly = true)
public class CommandService {
    private final DeviceCommandRepository commands;
    private final DeviceRepository devices;
    private final CampusUserRepository users;
    private final DeviceAccess access;
    private final EntityManager em;
    private final JsonMapper json;

    public CommandService(DeviceCommandRepository commands, DeviceRepository devices,
                          CampusUserRepository users, DeviceAccess access, EntityManager em, JsonMapper json) {
        this.commands=commands; this.devices=devices; this.users=users;
        this.access=access; this.em=em; this.json=json;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    public CommandResponse create(Long deviceId, Long userId, CommandRequest request) {
        // Facility-before-device lock order matches DeviceAccess. Facility disable and
        // device disable cannot race with a command creation transaction.
        List<Long> ids=em.createQuery("select d.facility.id from Device d where d.id=:id", Long.class)
                .setParameter("id", deviceId).getResultList();
        if (ids.isEmpty()) throw notFound("Device not found");
        var facility=em.find(com.campusflow.backend.facility.Facility.class, ids.getFirst(), LockModeType.PESSIMISTIC_WRITE);
        var device=em.find(Device.class, deviceId, LockModeType.PESSIMISTIC_WRITE);
        if (device==null || facility==null) throw notFound("Device not found");
        if (!device.isActive() || !facility.isActive()) throw new TelemetryException(CONFLICT,"Device or facility is disabled");
        var user=users.findById(userId).filter(u -> u.isActive() && u.getRole()==UserRole.ADMIN)
                .orElseThrow(() -> new TelemetryException(FORBIDDEN,"Administrator required"));
        if (commands.existsByDevice_IdAndStatus(deviceId, CommandStatus.PENDING))
            throw new TelemetryException(CONFLICT,"A command is already pending for this device");
        String payload=json.writeValueAsString(request.payload());
        return response(commands.saveAndFlush(new DeviceCommand(device,user,request.commandType().name(),payload)));
    }

    public List<CommandResponse> list(Long deviceId, int page, int size) {
        requirePage(page,size);
        if (!devices.existsById(deviceId)) throw notFound("Device not found");
        return commands.findByDevice_IdOrderByCreatedAtDescIdDesc(deviceId,PageRequest.of(page,size))
                .stream().map(this::response).toList();
    }

    public CommandResponse get(Long deviceId, Long commandId) { return response(find(deviceId,commandId)); }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    public List<CommandResponse> pending(Long deviceId, String key) {
        var device=access.authenticateById(deviceId,key);
        device.markSeen();
        return commands.findByDevice_IdAndStatusOrderByCreatedAtAscIdAsc(deviceId,CommandStatus.PENDING)
                .stream().map(this::response).toList();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    public CommandResponse acknowledge(Long deviceId, Long commandId, String key, CommandAcknowledgment request) {
        var device=access.authenticateById(deviceId,key);
        var command=find(deviceId,commandId);
        String message=request.errorMessage()==null ? null : request.errorMessage().strip();
        if (request.status()==CommandStatus.PENDING ||
            (request.status()==CommandStatus.FAILED && (message==null || message.isBlank())) ||
            (request.status()==CommandStatus.SUCCESS && message!=null && !message.isBlank()))
            throw new TelemetryException(INVALID,"Use SUCCESS without an error, or FAILED with an error");
        if (request.status()==CommandStatus.SUCCESS) message=null;
        if (command.getStatus()!=CommandStatus.PENDING) {
            if (command.getStatus()!=request.status() || !Objects.equals(command.getErrorMessage(),message))
                throw new TelemetryException(CONFLICT,"Command already has a different result");
        } else if (request.status()==CommandStatus.SUCCESS) command.completeSuccessfully();
        else command.fail(message);
        device.markSeen();
        // An ACK is not a measurement; the gateway must send a fresh occupancy event.
        return response(command);
    }

    private DeviceCommand find(Long deviceId,Long commandId) {
        return commands.findByIdAndDevice_Id(commandId,deviceId).orElseThrow(() -> notFound("Command not found"));
    }
    private ResponseStatusException notFound(String message) { return new ResponseStatusException(HttpStatus.NOT_FOUND,message); }
    private void requirePage(int page,int size) {
        if (page<0 || page>100000 || size<1 || size>100) throw new TelemetryException(INVALID,"Invalid pagination");
    }
    private Instant utc(LocalDateTime value) { return value==null?null:value.toInstant(ZoneOffset.UTC); }
    private CommandResponse response(DeviceCommand c) {
        return new CommandResponse(c.getId(),c.getDevice().getId(),c.getRequestedBy().getId(),c.getCommandType(),
                json.readTree(c.getPayload()),c.getStatus(),utc(c.getCreatedAt()),utc(c.getCompletedAt()),c.getErrorMessage());
    }
}
JAVA
cat > "$j/command/CommandController.java" <<'JAVA'
package com.campusflow.backend.command;
import com.campusflow.backend.command.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.*;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import java.net.URI;
import java.util.List;

@RestController
@RequestMapping("/api/v1/devices/{id}/commands")
public class CommandController {
    private final CommandService service;
    public CommandController(CommandService service) { this.service=service; }
    @PostMapping
    public ResponseEntity<CommandResponse> create(@PathVariable("id") Long id,
            @AuthenticationPrincipal Jwt jwt,@Valid @RequestBody CommandRequest request) {
        var result=service.create(id,Long.valueOf(jwt.getSubject()),request);
        return ResponseEntity.created(URI.create("/api/v1/devices/"+id+"/commands/"+result.id())).body(result);
    }
    @GetMapping
    public List<CommandResponse> list(@PathVariable("id") Long id,
            @RequestParam(name="page",defaultValue="0") int page,@RequestParam(name="size",defaultValue="50") int size) {
        return service.list(id,page,size);
    }
    @GetMapping("/{commandId}")
    public CommandResponse get(@PathVariable("id") Long id,@PathVariable("commandId") Long commandId) {
        return service.get(id,commandId);
    }
    @GetMapping("/pending")
    public ResponseEntity<List<CommandResponse>> pending(@PathVariable("id") Long id,
            @RequestHeader(name="X-API-Key",required=false) String key) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.pending(id,key));
    }
    @PatchMapping("/{commandId}")
    public CommandResponse acknowledge(@PathVariable("id") Long id,@PathVariable("commandId") Long commandId,
            @RequestHeader(name="X-API-Key",required=false) String key,@Valid @RequestBody CommandAcknowledgment request) {
        return service.acknowledge(id,commandId,key,request);
    }
}
JAVA
cat > "$j/measurement/MeasurementType.java" <<'JAVA'
package com.campusflow.backend.measurement;

/** Canonical units for the gateway contract; LIGHT_LUX requires a calibrated sensor. */
public enum MeasurementType {
    TEMPERATURE("C",-100,150), HUMIDITY("%",0,100), LIGHT_LUX("lux",0,Double.MAX_VALUE),
    LIGHT_RAW("raw",0,Double.MAX_VALUE);
    private final String unit;
    private final double minimum,maximum;
    MeasurementType(String unit,double minimum,double maximum) {
        this.unit=unit; this.minimum=minimum; this.maximum=maximum;
    }
    public String unit(){ return unit; }
    public boolean accepts(double value){ return Double.isFinite(value) && value>=minimum && value<=maximum; }
}
JAVA
cat > "$j/measurement/dto/MeasurementRequest.java" <<'JAVA'
package com.campusflow.backend.measurement.dto;
import com.campusflow.backend.measurement.MeasurementType;
import jakarta.validation.constraints.*;
import java.time.Instant;
public record MeasurementRequest(@NotNull MeasurementType measurementType, @NotNull Double value,
        @NotBlank @Size(max=30) String unit, @NotNull Instant timestamp) {}
JAVA
cat > "$j/measurement/dto/MeasurementResponse.java" <<'JAVA'
package com.campusflow.backend.measurement.dto;
import java.time.Instant;
public record MeasurementResponse(Long id,Long deviceId,Long facilityId,String measurementType,
        double value,String unit,Instant timestamp) {}
JAVA
cat > "$j/measurement/dto/MeasurementHistory.java" <<'JAVA'
package com.campusflow.backend.measurement.dto;
import java.util.List;
public record MeasurementHistory(List<MeasurementResponse> content,int page,int size,long totalElements,int totalPages) {}
JAVA
cat > "$j/measurement/MeasurementService.java" <<'JAVA'
package com.campusflow.backend.measurement;
import com.campusflow.backend.measurement.dto.*;
import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.device.DeviceAccess;
import com.campusflow.backend.facility.*;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import java.time.*;
import java.time.temporal.ChronoUnit;
import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.INVALID;

@Service
@Transactional(readOnly=true)
public class MeasurementService {
    private final DeviceAccess access;
    private final SensorMeasurementRepository measurements;
    private final FacilityRepository facilities;
    public MeasurementService(DeviceAccess access,SensorMeasurementRepository measurements,FacilityRepository facilities) {
        this.access=access; this.measurements=measurements; this.facilities=facilities;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public MeasurementResponse record(Long id,String key,MeasurementRequest request) {
        var device=access.authenticateById(id,key);
        var type=request.measurementType();
        if (!type.unit().equals(request.unit()) || !type.accepts(request.value()))
            throw new TelemetryException(INVALID,"Invalid measurement value or unit for "+type);
        Instant now=Instant.now();
        if (request.timestamp().isAfter(now.plusSeconds(30)) || request.timestamp().isBefore(Instant.parse("2000-01-01T00:00:00Z")))
            throw new TelemetryException(INVALID,"Invalid measurement timestamp");
        var reading=measurements.saveAndFlush(new SensorMeasurement(device,type.name(),request.value(),type.unit(),utc(request.timestamp())));
        device.markSeen();
        return response(reading);
    }
    public MeasurementHistory history(Long facilityId,Instant from,Instant to,int page,int size) {
        if (facilities.findByIdAndActiveTrue(facilityId).isEmpty()) throw new FacilityNotFoundException(facilityId);
        if (page<0 || page>100000 || size<1 || size>100) throw new TelemetryException(INVALID,"Invalid pagination");
        Instant end=to==null?Instant.now():to;
        if (end.isBefore(Instant.parse("2000-02-01T00:00:00Z")) || end.isAfter(Instant.now().plusSeconds(30)))
            throw new TelemetryException(INVALID,"Invalid end timestamp");
        Instant start=from==null?end.minus(1,ChronoUnit.DAYS):from;
        if (start.isBefore(Instant.parse("2000-01-01T00:00:00Z")) || start.isAfter(end) || Duration.between(start,end).compareTo(Duration.ofDays(31))>0)
            throw new TelemetryException(INVALID,"Invalid date range (maximum 31 days)");
        var results=measurements.findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(facilityId,utc(start),utc(end),PageRequest.of(page,size));
        return new MeasurementHistory(results.stream().map(this::response).toList(),page,size,results.getTotalElements(),results.getTotalPages());
    }
    private LocalDateTime utc(Instant time){ return LocalDateTime.ofInstant(time,ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    private MeasurementResponse response(SensorMeasurement m){
        return new MeasurementResponse(m.getId(),m.getDevice().getId(),m.getFacility().getId(),m.getMeasurementType(),m.getMeasurementValue(),m.getUnit(),m.getRecordedAt().toInstant(ZoneOffset.UTC));
    }
}
JAVA
cat > "$j/measurement/MeasurementController.java" <<'JAVA'
package com.campusflow.backend.measurement;
import com.campusflow.backend.measurement.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import java.time.Instant;

@RestController
@RequestMapping("/api/v1")
public class MeasurementController {
    private final MeasurementService service;
    public MeasurementController(MeasurementService service){ this.service=service; }
    @PostMapping("/devices/{id}/measurements")
    public ResponseEntity<MeasurementResponse> record(@PathVariable("id") Long id,
            @RequestHeader(name="X-API-Key",required=false) String key,@Valid @RequestBody MeasurementRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(service.record(id,key,request));
    }
    @GetMapping("/facilities/{id}/measurements")
    public MeasurementHistory history(@PathVariable("id") Long id,
            @RequestParam(name="from",required=false) Instant from,@RequestParam(name="to",required=false) Instant to,
            @RequestParam(name="page",defaultValue="0") int page,@RequestParam(name="size",defaultValue="50") int size) {
        return service.history(id,from,to,page,size);
    }
}
JAVA
cat > "$t/CommandsMeasurementsApiIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.command;

import com.campusflow.backend.device.*;
import com.campusflow.backend.device.dto.*;
import com.campusflow.backend.facility.*;
import com.campusflow.backend.security.JwtTokens;
import com.campusflow.backend.user.*;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import tools.jackson.databind.json.JsonMapper;
import java.net.URI;
import java.net.http.*;
import java.time.*;
import java.util.*;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class CommandsMeasurementsApiIntegrationTest {
    @Value("${local.server.port}") int port;
    @Autowired JdbcTemplate jdbc;
    @Autowired FacilityRepository facilities;
    @Autowired DeviceService devices;
    @Autowired CampusUserRepository users;
    @Autowired PasswordEncoder passwords;
    @Autowired JwtTokens tokens;
    @Autowired JsonMapper json;
    private final HttpClient http=HttpClient.newHttpClient();
    private Long facilityId,adminId,studentId;
    private DeviceRegistrationResponse first, second;
    private String admin,student;
    private static final String COMMAND="{\"commandType\":\"SET_OCCUPANCY\",\"payload\":{\"occupancy\":42}}";
    private static final String SUCCESS="{\"status\":\"SUCCESS\"}";
    @BeforeEach void setup(){
        assertEquals("campusflow_test",jdbc.queryForObject("SELECT DATABASE()",String.class));
        facilityId=facilities.saveAndFlush(new Facility("Command test",null,FacilityType.LIBRARY,"Test",100)).getId();
        first=devices.registerDevice(new DeviceRequest(UUID.randomUUID().toString(),"First",facilityId));
        second=devices.registerDevice(new DeviceRequest(UUID.randomUUID().toString(),"Second",facilityId));
        CampusUser a=account(UserRole.ADMIN); adminId=a.getId(); admin=tokens.issue(a);
        CampusUser s=account(UserRole.STUDENT); studentId=s.getId(); student=tokens.issue(s);
    }
    private CampusUser account(UserRole role){
        var u=new CampusUser("Test","Account",UUID.randomUUID()+"@example.test",passwords.encode("Integration-only-Pass-42"));
        u.changeRole(role); return users.saveAndFlush(u);
    }
    @AfterEach void cleanup(){
        if(facilityId!=null){
            jdbc.update("DELETE FROM device_commands WHERE device_id IN (SELECT id FROM devices WHERE facility_id=?)",facilityId);
            jdbc.update("DELETE FROM sensor_measurements WHERE facility_id=?",facilityId);
            jdbc.update("DELETE FROM devices WHERE facility_id=?",facilityId);
            jdbc.update("DELETE FROM facilities WHERE id=?",facilityId);
        }
        if(adminId!=null) users.deleteById(adminId);
        if(studentId!=null) users.deleteById(studentId);
    }
    private long deviceId(){return first.device().id();}
    private String commands(){return "/devices/"+deviceId()+"/commands";}
    private String measurements(){return "/devices/"+deviceId()+"/measurements";}
    private String history(){return "/facilities/"+facilityId+"/measurements";}
    private HttpResponse<String> send(String method,String path,String body,String jwt,String key) throws Exception {
        var b=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/v1"+path)).timeout(Duration.ofSeconds(15));
        if(jwt!=null)b.header("Authorization","Bearer "+jwt);
        if(key!=null)b.header("X-API-Key",key);
        if(body!=null)b.header("Content-Type","application/json");
        return http.send(b.method(method,body==null?HttpRequest.BodyPublishers.noBody():HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());
    }
    private HttpResponse<String> expect(int code,HttpResponse<String> r){assertEquals(code,r.statusCode(),r.body());return r;}
    private long create() throws Exception {
        var r=expect(201,send("POST",commands(),COMMAND,admin,null));
        assertTrue(r.headers().firstValue("Location").isPresent());
        return json.readTree(r.body()).get("id").asLong();
    }
    private String reading(String type,double value,String unit,Instant time){
        return "{\"measurementType\":\""+type+"\",\"value\":"+value+",\"unit\":\""+unit+"\",\"timestamp\":\""+time+"\"}";
    }
    @Test void commandRoundTripAndIdempotentAck() throws Exception {
        long id=create();
        var poll=expect(200,send("GET",commands()+"/pending",null,null,first.apiKey()));
        var item=json.readTree(poll.body()).get(0);
        assertEquals(id,item.get("id").asLong());
        assertEquals(42,item.get("payload").get("occupancy").asInt());
        assertEquals("PENDING",item.get("status").asText());
        var done=expect(200,send("PATCH",commands()+"/"+id,SUCCESS,null,first.apiKey()));
        assertEquals("SUCCESS",json.readTree(done.body()).get("status").asText());
        var retry=expect(200,send("PATCH",commands()+"/"+id,SUCCESS,null,first.apiKey()));
        assertEquals(json.readTree(done.body()),json.readTree(retry.body()));
        assertEquals(0,json.readTree(expect(200,send("GET",commands()+"/pending",null,null,first.apiKey())).body()).size());
        expect(200,send("GET",commands()+"/"+id,null,admin,null));
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM occupancy_events WHERE facility_id=?",Integer.class,facilityId));
    }
    @Test void commandAuthorizationAndDeviceIsolation() throws Exception {
        long id=create();
        expect(403,send("POST",commands(),COMMAND,student,null));
        expect(401,send("POST",commands(),COMMAND,null,null));
        expect(401,send("GET",commands()+"/pending",null,admin,null));
        expect(401,send("PATCH",commands()+"/"+id,SUCCESS,null,second.apiKey()));
        expect(404,send("PATCH","/devices/"+second.device().id()+"/commands/"+id,SUCCESS,null,second.apiKey()));
        expect(403,send("GET",commands(),null,student,null));
    }
    @Test void onePendingCommandAndTerminalFailure() throws Exception {
        long id=create(); expect(409,send("POST",commands(),COMMAND,admin,null));
        expect(400,send("PATCH",commands()+"/"+id,"{\"status\":\"FAILED\"}",null,first.apiKey()));
        String failed="{\"status\":\"FAILED\",\"errorMessage\":\"Sensor unavailable\"}";
        expect(200,send("PATCH",commands()+"/"+id,failed,null,first.apiKey()));
        expect(200,send("PATCH",commands()+"/"+id,failed,null,first.apiKey()));
        expect(409,send("PATCH",commands()+"/"+id,SUCCESS,null,first.apiKey()));
        create();
        assertEquals(2,json.readTree(expect(200,send("GET",commands(),null,admin,null)).body()).size());
    }
    @Test void invalidCommandAndDisabledDevice() throws Exception {
        expect(400,send("POST",commands(),COMMAND.replace("42","-1"),admin,null));
        expect(400,send("POST",commands(),COMMAND.replace("SET_OCCUPANCY","UNKNOWN"),admin,null));
        long id=create(); devices.deleteDevice(deviceId());
        expect(403,send("GET",commands()+"/pending",null,null,first.apiKey()));
        expect(403,send("PATCH",commands()+"/"+id,SUCCESS,null,first.apiKey()));
        expect(409,send("POST",commands(),COMMAND,admin,null));
    }
    @Test void measurementsPersistAndPaginate() throws Exception {
        Instant now=Instant.now().minusSeconds(1);
        expect(201,send("POST",measurements(),reading("TEMPERATURE",22.5,"C",now),null,first.apiKey()));
        expect(201,send("POST",measurements(),reading("HUMIDITY",55,"%",now.minusSeconds(1)),null,first.apiKey()));
        var r=json.readTree(expect(200,send("GET",history()+"?size=1",null,student,null)).body());
        assertEquals(2,r.get("totalElements").asInt());
        assertEquals(2,r.get("totalPages").asInt());
        var item=r.get("content").get(0);
        assertEquals(facilityId.longValue(),item.get("facilityId").asLong());
        assertEquals(22.5,item.get("value").asDouble(),0.0001);
        assertEquals("TEMPERATURE",item.get("measurementType").asText());
        assertNotNull(jdbc.queryForObject("SELECT last_seen_at FROM devices WHERE id=?",java.sql.Timestamp.class,deviceId()));
    }
    @Test void measurementValidation() throws Exception {
        Instant now=Instant.now();
        expect(400,send("POST",measurements(),reading("HUMIDITY",101,"%",now),null,first.apiKey()));
        expect(400,send("POST",measurements(),reading("TEMPERATURE",22,"F",now),null,first.apiKey()));
        expect(400,send("POST",measurements(),reading("LIGHT_LUX",-1,"lux",now),null,first.apiKey()));
        expect(400,send("POST",measurements(),reading("TEMPERATURE",22,"C",now.plusSeconds(600)),null,first.apiKey()));
        expect(400,send("GET",history()+"?size=101",null,student,null));
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM sensor_measurements WHERE facility_id=?",Integer.class,facilityId));
    }
    @Test void measurementAuthenticationAndDisabledFacility() throws Exception {
        String data=reading("LIGHT_RAW",50,"raw",Instant.now());
        expect(401,send("POST",measurements(),data,null,second.apiKey()));
        expect(401,send("POST",measurements(),data,admin,null));
        expect(401,send("GET",history(),null,null,first.apiKey()));
        jdbc.update("UPDATE facilities SET active=false WHERE id=?",facilityId);
        expect(403,send("POST",measurements(),data,null,first.apiKey()));
        expect(404,send("GET",history(),null,student,null));
    }
}
JAVA
cat > "$stage/docs/commands-measurements-api.md" <<'DOC'
# CampusFlow: device commands and sensor measurements

Base path: `/api/v1`. Device routes use the numeric device ID from registration,
not the external device identifier. Human routes require a Bearer JWT.
Never send real credentials over unencrypted remote connections.

| Method | Path | Credential | Success |
|---|---|---|---|
| POST | `/devices/{id}/commands` | Admin JWT | 201 |
| GET | `/devices/{id}/commands?page=0&size=50` | Admin JWT | 200 |
| GET | `/devices/{id}/commands/{commandId}` | Admin JWT | 200 |
| GET | `/devices/{id}/commands/pending` | X-API-Key | 200 |
| PATCH | `/devices/{id}/commands/{commandId}` | X-API-Key | 200 |
| POST | `/devices/{id}/measurements` | X-API-Key | 201 |
| GET | `/facilities/{id}/measurements` | Student/Admin JWT | 200 |

## Commands

Administrator request body:

```json
{"commandType":"SET_OCCUPANCY","payload":{"occupancy":42}}
```

Only SET_OCCUPANCY is currently supported. Count must be a nonnegative integer;
counts may exceed capacity. At most one command is pending per device. A second
creation while one is pending returns 409. Commands stay PENDING until ACK;
no automatic expiration or cancellation is implemented. Polling returns a JSON
array, empty if none pending. The gateway must persist processed command IDs and
avoid repeating physical effects on retry, then acknowledge:

```json
{"status":"SUCCESS"}
```

or `{"status":"FAILED","errorMessage":"Sensor unavailable"}`. An identical
terminal ACK is idempotent; a conflicting ACK returns 409. The device must be
active and belong to an active facility. ACK does not change current occupancy:
send a new authenticated absolute-count occupancy event after changing the
embedded count. Firmware behavior and polling interval must be agreed with PCD.
Admin list is bounded by page/size (0-based, max 100 per page).

## Measurements

```json
{"measurementType":"TEMPERATURE","value":22.5,"unit":"C","timestamp":"2026-12-21T02:30:00Z"}
```

Replace timestamp with actual measurement time. Supported types: TEMPERATURE (C,
-100 to 150), HUMIDITY (% relative, 0 to 100), LIGHT_LUX (lux, nonnegative,
calibrated sensor only), LIGHT_RAW (raw, nonnegative). Nonfinite values are
rejected. Facility is inferred from authenticated device, not caller input.
Timestamp must be UTC-compatible ISO-8601, no more than 30s in the future.
Each submission is a separate sample; retransmissions are NOT deduplicated
(no unique measurement identifier in V6). This is separate from occupancy events.

History is paginated, newest first. Optional `from`/`to` UTC instants (default
last 24 hours, max 31 days), `page` (0), `size` (50, max 100). Returns content,
page, size, totalElements, totalPages. Valid communication updates lastSeenAt;
it does not refresh occupancy measurement freshness. Invalid credentials 401,
forbidden operations 403, missing resource 404, conflicts 409, invalid input 400.
DOC
# Preflight narrow source edits and generated files, then write.
python3 - "$stage" <<'PY'
import sys
from pathlib import Path
stage=Path(sys.argv[1]); base=Path('src/main/java/com/campusflow/backend'); patches={}
def patch(path, before, after):
    if not path.is_file() or path.is_symlink(): raise SystemExit(f'Expected regular file: {path}')
    old=patches.get(path,path.read_text())
    if old.count(after)==1: return
    if old.count(before)!=1: raise SystemExit(f'Unexpected code in {path}; no files generated.')
    patches[path]=old.replace(before,after)
patch(base/'command/DeviceCommandRepository.java', 'public interface DeviceCommandRepository extends JpaRepository<DeviceCommand, Long> {', '''public interface DeviceCommandRepository extends JpaRepository<DeviceCommand, Long> {
    boolean existsByDevice_IdAndStatus(Long deviceId, CommandStatus status);
    java.util.Optional<DeviceCommand> findByIdAndDevice_Id(Long id, Long deviceId);
    org.springframework.data.domain.Page<DeviceCommand> findByDevice_IdOrderByCreatedAtDescIdDesc(
            Long deviceId, org.springframework.data.domain.Pageable pageable);''')
patch(base/'common/telemetry/TelemetryExceptionHandler.java', '@RestControllerAdvice(assignableTypes = {DeviceHeartbeatController.class, OccupancyController.class})', '''@RestControllerAdvice(assignableTypes = {DeviceHeartbeatController.class, OccupancyController.class,
        com.campusflow.backend.command.CommandController.class,
        com.campusflow.backend.measurement.MeasurementController.class})''')
patch(base/'security/SecurityConfiguration.java', '                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities", "/api/v1/facilities/{id}",', '''                        // Device routes authenticate inside DeviceAccess (no human JWT required).
                        .requestMatchers(HttpMethod.GET, "/api/v1/devices/{id}/commands/pending").permitAll()
                        .requestMatchers(HttpMethod.PATCH, "/api/v1/devices/{id}/commands/{commandId}").permitAll()
                        .requestMatchers(HttpMethod.POST, "/api/v1/devices/{id}/measurements").permitAll()
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/measurements").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.POST, "/api/v1/devices/{id}/commands").hasRole("ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/devices/{id}/commands", "/api/v1/devices/{id}/commands/{commandId}").hasRole("ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities", "/api/v1/facilities/{id}",''')
outputs=[]
for src in sorted(stage.rglob('*')):
    if not src.is_file(): continue
    dest=src.relative_to(stage)
    if dest.is_symlink() or (dest.exists() and (not dest.is_file() or dest.read_bytes()!=src.read_bytes())):
        raise SystemExit(f'Existing file differs: {dest}; no generated files changed.')
    outputs.append((src,dest))
for src,dest in outputs:
    if dest.exists(): print('Kept   ',dest); continue
    dest.parent.mkdir(parents=True,exist_ok=True)
    with dest.open('xb') as f: f.write(src.read_bytes())
    print('Created',dest)
for p,data in patches.items(): p.write_text(data); print('Patched',p)
PY
printf '\nCommand and measurement files ready. No Flyway migrations modified.\n'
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
unset SPRING_APPLICATION_JSON JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS
printf '\nRunning all tests on campusflow_test (expected at least 49 tests)...\n'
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
if totals['tests']<49 or any(totals[k] for k in keys[1:]): raise SystemExit('Expected at least 49 passing tests; inspect reports.')
PY
if [[ "$mode" == --run-local ]]; then
    if [[ -z "${CAMPUSFLOW_JWT_SECRET:-}" ]]; then
        keyfile="$HOME/.config/campusflow/jwt-secret"
        [[ -f "$keyfile" && ! -L "$keyfile" ]] || fail 'Run security batch local setup first or export CAMPUSFLOW_JWT_SECRET.'
        CAMPUSFLOW_JWT_SECRET=$(cat "$keyfile")
    fi
    [[ "$CAMPUSFLOW_JWT_SECRET" != 'dGVzdC1vbmx5LWNhbXB1c2Zsb3ctand0LWZpeHR1cmUta2V5LTAx' ]] || fail 'Test JWT key cannot be used for development.'
    export CAMPUSFLOW_JWT_SECRET
    export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow
    export SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
    printf '\nStarting CampusFlow on localhost. Ctrl+C to stop.\n'
    ./gradlew bootRun --args='--server.address=127.0.0.1'
else
    printf '\nAll tests passed. Development database untouched. See docs/commands-measurements-api.md.\n'
fi
