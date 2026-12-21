#!/usr/bin/env bash
# CampusFlow batch 6: occupancy analytics and personal notifications.
set -euo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:-test}
[[ $# -le 1 ]] || fail 'Usage: campusflow-analytics.sh [--generate-only|--run-local]'
case "$mode" in test|--generate-only|--run-local) ;; -h|--help) echo 'Usage: campusflow-analytics.sh [--generate-only|--run-local]'; exit 0;; *) fail 'Unknown option';; esac
base=src/main/java/com/campusflow/backend
[[ -x gradlew && -f build.gradle && -f "$base/security/SecurityConfiguration.java" && -f "${base}/favorite/FavoriteController.java" && -f "$base/schedule/OpeningHour.java" && -f "$base/favorite/Favorite.java" ]] || fail 'Run from backend/ after batch 5.'
grep -q TEST_DB_URL build.gradle || fail 'Expected isolated Gradle test database setup.'
grep -q CAMPUSFLOW_JWT_SECRET build.gradle || fail 'Expected test JWT configuration.'
command -v python3 >/dev/null || fail 'Python 3 required.'
stage=$(mktemp -d); trap 'rm -rf -- "$stage"' EXIT
j="$stage/$base"; t="$stage/src/test/java/com/campusflow/backend"
mkdir -p "$j/analytics" "$j/notification/dto" "$t/analytics" "$stage/docs"
cat > "$j/analytics/AnalyticsService.java" <<'JAVA'
package com.campusflow.backend.analytics;

import com.campusflow.backend.facility.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import java.time.*;
import java.util.ArrayList;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class AnalyticsService {
    private static final ZoneId CAMPUS_ZONE=ZoneId.of("Europe/Paris");
    private final FacilityRepository facilities;
    private final JdbcTemplate jdbc;
    public AnalyticsService(FacilityRepository facilities,JdbcTemplate jdbc) {
        this.facilities=facilities; this.jdbc=jdbc;
    }
    public record Summary(long sampleCount, Double averageOccupancy, Integer minimumOccupancy, Integer maximumOccupancy) {}
    public record Statistics(Long facilityId, Instant from, Instant to, int capacity, Summary summary) {}
    public record HistoricalSlot(Instant from, Instant to, long sampleCount, Double averageOccupancy) {}
    public record Prediction(Long facilityId, Instant target, String timeZone, String status,
                             int comparableWeeks, long sampleCount, Double predictedOccupancy,
                             Double predictedPercentage, List<HistoricalSlot> historicalSlots) {}
    public Statistics statistics(Long id,Instant from,Instant to) {
        Facility f=active(id);
        Instant now=Instant.now();
        Instant end=to==null?now:to;
        Instant start=from==null?end.minus(Duration.ofDays(7)):from;
        if(start.isBefore(Instant.parse("2000-01-01T00:00:00Z")) || !start.isBefore(end)
                || end.isAfter(now.plusSeconds(30)) || Duration.between(start,end).compareTo(Duration.ofDays(31))>0)
            throw new IllegalArgumentException("Statistics require a valid interval of at most 31 days");
        return new Statistics(id,start,end,f.getCapacity(),summarize(id,start,end));
    }
    public Prediction prediction(Long id,Instant target) {
        Facility f=active(id);
        Instant now=Instant.now();
        Instant requested=target==null?now:target;
        if(requested.isBefore(now.minusSeconds(60)) || requested.isAfter(now.plus(Duration.ofDays(7))))
            throw new IllegalArgumentException("Prediction target must be within the next seven days");
        ZonedDateTime slot=requested.atZone(CAMPUS_ZONE).withMinute(0).withSecond(0).withNano(0);
        List<HistoricalSlot> history=new ArrayList<>();
        double sum=0; int weeks=0; long samples=0;
        for(int i=1;i<=4;i++) {
            // Same local weekday and hour, with each historical week's mean weighted equally.
            ZonedDateTime previous=slot.minusWeeks(i);
            Instant start=previous.toInstant(),end=previous.plusHours(1).toInstant();
            if(end.isAfter(now)) continue;
            Summary summary=summarize(id,start,end);
            history.add(new HistoricalSlot(start,end,summary.sampleCount(),summary.averageOccupancy()));
            if(summary.sampleCount()>0) { weeks++; samples+=summary.sampleCount(); sum+=summary.averageOccupancy(); }
        }
        Double estimate=weeks>=2?round(sum/weeks):null;
        return new Prediction(id,requested,CAMPUS_ZONE.getId(),estimate==null?"INSUFFICIENT_DATA":"AVAILABLE",
                weeks,samples,estimate,estimate==null?null:round(100.0*estimate/f.getCapacity()),List.copyOf(history));
    }
    private Facility active(Long id) {
        return facilities.findByIdAndActiveTrue(id).orElseThrow(()->new FacilityNotFoundException(id));
    }
    private Summary summarize(Long id,Instant from,Instant to) {
        return jdbc.queryForObject("""
                SELECT COUNT(*) AS n, AVG(occupancy) AS avg_count, MIN(occupancy) AS min_count, MAX(occupancy) AS max_count
                FROM occupancy_events WHERE facility_id=? AND recorded_at>=? AND recorded_at<?
                """,(rs,row)->{
            long n=rs.getLong("n");
            return n==0?new Summary(0,null,null,null):new Summary(n,round(rs.getDouble("avg_count")),rs.getInt("min_count"),rs.getInt("max_count"));
        },id,LocalDateTime.ofInstant(from,ZoneOffset.UTC),LocalDateTime.ofInstant(to,ZoneOffset.UTC));
    }
    private static double round(double n){return Math.round(n*100.0)/100.0;}
}
JAVA
cat > "$j/analytics/AnalyticsController.java" <<'JAVA'
package com.campusflow.backend.analytics;
import org.springframework.web.bind.annotation.*;
import java.time.Instant;

@RestController
@RequestMapping("/api/v1/facilities/{id}")
public class AnalyticsController {
    private final AnalyticsService service;
    public AnalyticsController(AnalyticsService service){this.service=service;}
    @GetMapping("/statistics")
    public AnalyticsService.Statistics statistics(@PathVariable("id") Long id,
            @RequestParam(name="from",required=false) Instant from,@RequestParam(name="to",required=false) Instant to){
        return service.statistics(id,from,to);
    }
    @GetMapping("/predictions")
    public AnalyticsService.Prediction prediction(@PathVariable("id") Long id,@RequestParam(name="target",required=false) Instant target){
        return service.prediction(id,target);
    }
}
JAVA
cat > "$j/notification/dto/NotificationPreferencesRequest.java" <<'JAVA'
package com.campusflow.backend.notification.dto;
import jakarta.validation.constraints.*;
public record NotificationPreferencesRequest(@NotNull Boolean enabled,@NotNull Boolean crowdAlertsEnabled,
        @NotNull Boolean availabilityAlertsEnabled,@NotNull @Min(1) @Max(100) Integer crowdThresholdPercent) {}
JAVA
cat > "$j/notification/NotificationService.java" <<'JAVA'
package com.campusflow.backend.notification;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.user.CampusUser;
import com.campusflow.backend.notification.dto.NotificationPreferencesRequest;
import jakarta.persistence.*;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import java.time.*;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class NotificationService {
    private final NotificationRepository notifications;
    private final NotificationPreferenceRepository preferences;
    private final EntityManager em;
    public NotificationService(NotificationRepository notifications,NotificationPreferenceRepository preferences,EntityManager em){
        this.notifications=notifications;this.preferences=preferences;this.em=em;
    }
    public record Preferences(boolean enabled,boolean crowdAlertsEnabled,boolean availabilityAlertsEnabled,int crowdThresholdPercent) {}
    public record Entry(Long id,Long facilityId,String notificationType,String title,String message,Instant createdAt,Instant readAt) {}
    public record Inbox(List<Entry> content,int page,int size,long totalElements,int totalPages,long unreadCount) {}
    public Inbox list(Long id,int page,int size){
        if(page<0||page>1000000||size<1||size>100) throw new IllegalArgumentException("Invalid page or size");
        var result=notifications.findByUser_IdOrderByCreatedAtDescIdDesc(id,PageRequest.of(page,size));
        return new Inbox(result.getContent().stream().map(this::entry).toList(),page,size,result.getTotalElements(),result.getTotalPages(),notifications.countByUser_IdAndReadAtIsNull(id));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Entry read(Long userId,Long notificationId){
        Notification n=em.find(Notification.class,notificationId,LockModeType.PESSIMISTIC_WRITE);
        if(n==null||!n.getUser().getId().equals(userId)) throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Notification not found");
        n.markRead(); return entry(n);
    }
    public Preferences preferences(Long userId){return preferences.findById(userId).map(this::view).orElse(defaults());}
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Preferences update(Long userId,NotificationPreferencesRequest request){
        CampusUser user=em.find(CampusUser.class,userId,LockModeType.PESSIMISTIC_WRITE);
        if(user==null||!user.isActive()) throw new ResponseStatusException(HttpStatus.FORBIDDEN,"Account disabled");
        NotificationPreference p=preferences.findById(userId).orElse(null);
        if(p==null){p=new NotificationPreference(user);em.persist(p);}
        p.update(request.enabled(),request.crowdAlertsEnabled(),request.availabilityAlertsEnabled(),request.crowdThresholdPercent());
        return view(p);
    }
    // Called only for a newly applied LIVE reading, inside the occupancy transaction.
    @Transactional(propagation=Propagation.MANDATORY)
    public void occupancyChanged(Facility facility,Integer previous,int current){
        if(previous==null||previous==current)return;
        int capacity=facility.getCapacity();
        var users=em.createQuery("select f.user from Favorite f where f.facility.id=:id and f.user.active=true order by f.user.id",CampusUser.class)
                .setParameter("id",facility.getId()).getResultList();
        for(CampusUser user:users){
            Preferences p=preferences(user.getId());
            if(!p.enabled())continue;
            long limit=(long)p.crowdThresholdPercent()*capacity;
            if(p.crowdAlertsEnabled()&&100L*previous<limit&&100L*current>=limit)
                notifications.save(new Notification(user,facility,"CROWD_THRESHOLD","Crowd alert",facility.getName()+" reached your crowd threshold."));
            if(p.availabilityAlertsEnabled()&&previous>=capacity&&current<capacity)
                notifications.save(new Notification(user,facility,"AVAILABILITY","Places available",facility.getName()+" has available places again."));
        }
    }
    private Preferences defaults(){return new Preferences(true,true,true,80);}
    private Preferences view(NotificationPreference p){return new Preferences(p.isEnabled(),p.isCrowdAlertsEnabled(),p.isAvailabilityAlertsEnabled(),p.getCrowdThresholdPercent());}
    private Entry entry(Notification n){return new Entry(n.getId(),n.getFacility()==null?null:n.getFacility().getId(),n.getNotificationType(),n.getTitle(),n.getMessage(),instant(n.getCreatedAt()),instant(n.getReadAt()));}
    private static Instant instant(LocalDateTime t){return t==null?null:t.toInstant(ZoneOffset.UTC);}
}
JAVA
cat > "$j/notification/NotificationController.java" <<'JAVA'
package com.campusflow.backend.notification;
import com.campusflow.backend.notification.dto.NotificationPreferencesRequest;
import jakarta.validation.Valid;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1")
public class NotificationController {
    private final NotificationService service;
    public NotificationController(NotificationService service){this.service=service;}
    private Long user(Jwt jwt){return Long.valueOf(jwt.getSubject());}
    @GetMapping("/notifications")
    public NotificationService.Inbox list(@AuthenticationPrincipal Jwt jwt,@RequestParam(name="page",defaultValue="0") int page,
            @RequestParam(name="size",defaultValue="20") int size){return service.list(user(jwt),page,size);}
    @PatchMapping("/notifications/{id}/read")
    public NotificationService.Entry read(@AuthenticationPrincipal Jwt jwt,@PathVariable("id") Long id){return service.read(user(jwt),id);}
    @GetMapping("/users/me/notification-preferences")
    public NotificationService.Preferences preferences(@AuthenticationPrincipal Jwt jwt){return service.preferences(user(jwt));}
    @PutMapping("/users/me/notification-preferences")
    public NotificationService.Preferences update(@AuthenticationPrincipal Jwt jwt,@Valid @RequestBody NotificationPreferencesRequest request){return service.update(user(jwt),request);}
}
JAVA
cat > "$t/analytics/AnalyticsApiIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.analytics;
import com.campusflow.backend.device.*;
import java.time.*;
import com.campusflow.backend.facility.*;
import com.campusflow.backend.security.JwtTokens;
import com.campusflow.backend.user.*;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.*;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import tools.jackson.databind.json.JsonMapper;
import java.net.URI;
import java.net.http.*;
import java.time.Duration;
import java.util.UUID;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment=SpringBootTest.WebEnvironment.RANDOM_PORT)
class AnalyticsApiIntegrationTest {
    @Value("${local.server.port}") int port;
    @Autowired JdbcTemplate jdbc;
    @Autowired FacilityRepository facilities;
    @Autowired DeviceRepository devices;
    @Autowired CampusUserRepository users;
    @Autowired JwtTokens tokens;
    @Autowired JsonMapper json;
    private final HttpClient http=HttpClient.newHttpClient();
    private Long firstId,secondId,adminId,studentId,otherId;
    private String admin,student,other,marker,key,identifier;
    private Long deviceId;
    @BeforeEach void setup() {
        assertEquals("campusflow_test",jdbc.queryForObject("SELECT DATABASE()",String.class));
        marker="Analytics"+UUID.randomUUID();
        firstId=facilities.saveAndFlush(new Facility(marker+" Library",null,FacilityType.LIBRARY,"Campus",100)).getId();
        secondId=facilities.saveAndFlush(new Facility(marker+" Restaurant",null,FacilityType.RESTAURANT,"Campus",100)).getId();
        key=DeviceCredentials.generate(); identifier=UUID.randomUUID().toString();
        deviceId=devices.saveAndFlush(new Device(identifier,facilities.findById(firstId).orElseThrow(),"Fixture",DeviceCredentials.hash(key))).getId();
        CampusUser a=account(UserRole.ADMIN); adminId=a.getId(); admin=tokens.issue(a);
        CampusUser s=account(UserRole.STUDENT); studentId=s.getId(); student=tokens.issue(s);
        CampusUser o=account(UserRole.STUDENT); otherId=o.getId(); other=tokens.issue(o);
    }
    private CampusUser account(UserRole role) {
        // Tests issue JWTs directly; this deliberately unusable password is not a real credential.
        CampusUser u=new CampusUser("Test","Account",UUID.randomUUID()+"@example.test","unused-test-password-hash");
        u.changeRole(role); return users.saveAndFlush(u);
    }
    @AfterEach void cleanup() {
        for(Long id:new Long[]{firstId,secondId}) if(id!=null) {
            jdbc.update("DELETE FROM notifications WHERE facility_id=?",id);
            jdbc.update("DELETE FROM occupancy_states WHERE facility_id=?",id);
            jdbc.update("DELETE FROM occupancy_events WHERE facility_id=?",id);
            jdbc.update("DELETE FROM devices WHERE facility_id=?",id);
            jdbc.update("DELETE FROM favorites WHERE facility_id=?",id);
            jdbc.update("DELETE FROM opening_hours WHERE facility_id=?",id);
            jdbc.update("DELETE FROM facilities WHERE id=?",id);
        }
        for(Long id:new Long[]{adminId,studentId,otherId}) if(id!=null) { jdbc.update("DELETE FROM notification_preferences WHERE user_id=?",id); users.deleteById(id); }
    }
    private HttpResponse<String> send(String method,String path,String body,String jwt) throws Exception {
        var b=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/v1"+path)).timeout(Duration.ofSeconds(15));
        if(jwt!=null)b.header("Authorization","Bearer "+jwt);
        if(body!=null)b.header("Content-Type","application/json");
        return http.send(b.method(method,body==null?HttpRequest.BodyPublishers.noBody():HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());
    }
    private HttpResponse<String> expect(int code,HttpResponse<String> r) { assertEquals(code,r.statusCode(),r.body()); return r; }

    private String stats(){return "/facilities/"+firstId+"/statistics";}
    private String predict(){return "/facilities/"+firstId+"/predictions";}
    private String prefs(){return "/users/me/notification-preferences";}
    private void sample(long sequence,int count,Instant at){
        jdbc.update("INSERT INTO occupancy_events(event_id,device_id,facility_id,sequence_number,event_type,occupancy,recorded_at) VALUES (?,?,?,?,?,?,?)",
                UUID.randomUUID().toString(),deviceId,firstId,sequence,"SNAPSHOT",count,LocalDateTime.ofInstant(at,ZoneOffset.UTC));
    }
    private HttpResponse<String> report(long sequence,int count,UUID eventId,Instant timestamp) throws Exception {
        String body="{\"eventId\":\""+eventId+"\",\"deviceId\":\""+identifier+"\",\"sequenceNumber\":"+sequence+",\"eventType\":\"SNAPSHOT\",\"occupancy\":"+count+",\"timestamp\":\""+timestamp+"\"}";
        return http.send(HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/v1/occupancy/events"))
                .header("Content-Type","application/json").header("X-API-Key",key).timeout(Duration.ofSeconds(15))
                .POST(HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());
    }
    private void applied(long sequence,int count) throws Exception {expect(201,report(sequence,count,UUID.randomUUID(),Instant.now()));}
    private long total(String token) throws Exception {return json.readTree(expect(200,send("GET","/notifications",null,token)).body()).get("totalElements").asLong();}
    @Test void statisticsEmptyAndHistoricalSamples() throws Exception {
        var empty=json.readTree(expect(200,send("GET",stats(),null,student)).body()).get("summary");
        assertEquals(0,empty.get("sampleCount").asLong());assertTrue(empty.get("averageOccupancy").isNull());
        sample(1,20,Instant.now().minusSeconds(3600));sample(2,80,Instant.now().minusSeconds(1800));
        var result=json.readTree(expect(200,send("GET",stats(),null,student)).body()).get("summary");
        assertEquals(2,result.get("sampleCount").asLong());assertEquals(50.0,result.get("averageOccupancy").asDouble(),0.001);
        assertEquals(20,result.get("minimumOccupancy").asInt());assertEquals(80,result.get("maximumOccupancy").asInt());
    }
    @Test void predictionNeedsTwoComparableWeeksAndWeightsWeeksEqually() throws Exception {
        Instant target=Instant.now().plusSeconds(120);
        var slot=target.atZone(ZoneId.of("Europe/Paris")).withMinute(0).withSecond(0).withNano(0);
        String path=predict()+"?target="+target;
        sample(1,20,slot.minusWeeks(1).plusMinutes(10).toInstant());
        assertEquals("INSUFFICIENT_DATA",json.readTree(expect(200,send("GET",path,null,student)).body()).get("status").asText());
        sample(2,40,slot.minusWeeks(1).plusMinutes(20).toInstant());sample(3,90,slot.minusWeeks(2).plusMinutes(10).toInstant());
        var predicted=json.readTree(expect(200,send("GET",path,null,student)).body());
        assertEquals("AVAILABLE",predicted.get("status").asText());assertEquals(60.0,predicted.get("predictedOccupancy").asDouble(),0.001);
    }
    @Test void analyticsAuthorizationAndBounds() throws Exception {
        expect(401,send("GET",stats(),null,null));expect(401,send("GET",predict(),null,null));
        expect(400,send("GET",stats()+"?from=2020-01-01T00:00:00Z",null,student));
        expect(400,send("GET",predict()+"?target=2020-01-01T00:00:00Z",null,student));
        expect(204,send("DELETE","/facilities/"+secondId,null,admin));
        expect(404,send("GET","/facilities/"+secondId+"/statistics",null,student));
    }
    @Test void preferencesArePrivateValidatedAndPersisted() throws Exception {
        assertEquals(80,json.readTree(expect(200,send("GET",prefs(),null,student)).body()).get("crowdThresholdPercent").asInt());
        String body="{\"enabled\":false,\"crowdAlertsEnabled\":true,\"availabilityAlertsEnabled\":true,\"crowdThresholdPercent\":65}";
        expect(200,send("PUT",prefs(),body,student));
        assertFalse(json.readTree(expect(200,send("GET",prefs(),null,student)).body()).get("enabled").asBoolean());
        assertTrue(json.readTree(expect(200,send("GET",prefs(),null,other)).body()).get("enabled").asBoolean());
        expect(400,send("PUT",prefs(),body.replace("65","101"),student));
        expect(401,send("GET",prefs(),null,null));expect(401,send("GET","/notifications",null,null));
    }
    @Test void alertsCrossThresholdOnceAndStayPrivate() throws Exception {
        expect(200,send("PUT","/favorites/"+firstId,null,student));
        applied(1,20);UUID event=UUID.randomUUID();Instant timestamp=Instant.now();expect(201,report(2,85,event,timestamp));
        expect(200,report(2,85,event,timestamp));applied(3,90);
        assertEquals(1,total(student));assertEquals(0,total(other));
        var inbox=json.readTree(expect(200,send("GET","/notifications",null,student)).body());
        long notificationId=inbox.get("content").get(0).get("id").asLong();
        String path="/notifications/"+notificationId+"/read";
        expect(404,send("PATCH",path,null,other));expect(200,send("PATCH",path,null,student));expect(200,send("PATCH",path,null,student));
        assertEquals(0,json.readTree(expect(200,send("GET","/notifications",null,student)).body()).get("unreadCount").asLong());
    }
    @Test void availabilityAlertsAndDisabledPreferences() throws Exception {
        expect(200,send("PUT","/favorites/"+firstId,null,student));expect(200,send("PUT","/favorites/"+firstId,null,other));
        expect(200,send("PUT",prefs(),"{\"enabled\":false,\"crowdAlertsEnabled\":true,\"availabilityAlertsEnabled\":true,\"crowdThresholdPercent\":80}",other));
        applied(1,100);applied(2,70);
        assertEquals(1,total(student));assertEquals(0,total(other));
        assertEquals("AVAILABILITY",json.readTree(expect(200,send("GET","/notifications",null,student)).body()).get("content").get(0).get("notificationType").asText());
    }
}
JAVA
cat > "$stage/docs/analytics-api.md" <<'DOC'
# Analytics and personal notifications
All endpoints require a student or admin JWT. Prefix `/api/v1`.

- `GET /facilities/{id}/statistics?from=<UTC instant>&to=<UTC instant>`: defaults to last seven days; maximum 31 days; half-open interval. Returns capacity and summary (sampleCount, averageOccupancy, minimumOccupancy, maximumOccupancy). Empty summary values are null, not zero. Samples include historical accepted events; duplicate events are excluded by the ingestion rules. This is a sample mean, not a time-weighted occupancy average.
- `GET /facilities/{id}/predictions?target=<UTC instant>`: defaults to now; target up to seven days ahead. Uses the same local weekday/hour (Europe/Paris) over previous four weeks, omitting incomplete future windows. At least two weeks with samples are required. Each week's sample mean is weighted equally; response includes historicalSlots, comparableWeeks, sampleCount, predictedOccupancy and predictedPercentage, or null estimates with INSUFFICIENT_DATA. This baseline is not a guaranteed forecast. No historical capacity tracking or special holiday effects.
- `GET /notifications?page=0&size=20`: own inbox, latest first, with unreadCount and pagination metadata.
- `PATCH /notifications/{id}/read`: mark own notification read (idempotent); unknown or other user's ID returns 404.
- `GET /users/me/notification-preferences`: defaults enabled, both alert types enabled, threshold 80.
- `PUT /users/me/notification-preferences`: replace settings with `{ "enabled": true, "crowdAlertsEnabled": true, "availabilityAlertsEnabled": true, "crowdThresholdPercent": 80 }` (threshold 1–100).

Alerts are persisted in the same transaction as a newly applied LIVE occupancy update. Only active accounts that favorited the facility are eligible. Crowd alerts fire on crossing upward through each user's threshold; availability alerts fire when a full/overcrowded facility becomes non-full. No alert for initial, stale, duplicate or out-of-order readings. Notifications are in-app only, not push messages. Repeated crossings may generate repeated notifications. No automatic expiration/retention. No SQL migration required.
DOC
python3 - "$stage" <<'PY'
import sys,re
from pathlib import Path
stage=Path(sys.argv[1]); base=Path('src/main/java/com/campusflow/backend'); patches={}
def patch(path,before,after):
    if not path.is_file() or path.is_symlink(): raise SystemExit(f'Expected regular file: {path}')
    old=patches.get(path,path.read_text())
    if old.count(after)==1: return
    if old.count(before)==1:
        patches[path]=old.replace(before,after,1)
        return
    # Accept equivalent whitespace in the three existing Facility declarations.
    # Do not relax the security route check or replace any unrelated code.
    patterns={
        'FacilityRepository.java': r'\bpublic\s+interface\s+FacilityRepository\s+extends\s+JpaRepository\s*<\s*Facility\s*,\s*Long\s*>\s*\{',
        'FacilityService.java': r'(?m)^[ \t]*public\s+FacilityResponse\s+getFacilityById\s*\(\s*Long\s+id\s*\)\s*\{',
        'FacilityController.java': r'(?m)^[ \t]*public\s+List\s*<\s*FacilityResponse\s*>\s+getAllFacilities\s*\(\s*\)\s*\{\s*return\s+facilityService\s*\.\s*getAllFacilities\s*\(\s*\)\s*;\s*\}',
    }
    pattern=patterns.get(path.name)
    matches=list(re.finditer(pattern,old)) if pattern else []
    if len(matches)!=1:
        raise SystemExit(f'Unexpected code in {path}; no files generated. Inspect the existing file before patching.')
    m=matches[0]
    patches[path]=old[:m.start()]+after+old[m.end():]
patch(base/'occupancy/OccupancyService.java','    private final long staleSeconds;','''    private final com.campusflow.backend.notification.NotificationService notifications;
    private final long staleSeconds;''')
patch(base/'occupancy/OccupancyService.java','            @Value("${campusflow.occupancy.stale-after-seconds:120}") long staleSeconds,','''            com.campusflow.backend.notification.NotificationService notifications,
            @Value("${campusflow.occupancy.stale-after-seconds:120}") long staleSeconds,''')
patch(base/'occupancy/OccupancyService.java','        this.staleSeconds = staleSeconds;','''        this.notifications = notifications;
        this.staleSeconds = staleSeconds;''')
patch(base/'occupancy/OccupancyService.java','        boolean newer = state == null || request.sequenceNumber() > state.getLastSequenceNumber();','''        Integer previous = state == null ? null : state.getCurrentOccupancy();
        boolean newer = state == null || request.sequenceNumber() > state.getLastSequenceNumber();''')
patch(base/'occupancy/OccupancyService.java','        return new OccupancyIngestResponse(request.eventId(), newer ? APPLIED : HISTORICAL, response(facility, state));','''        OccupancyResponse current = response(facility, state);
        if (newer && current.status() == LIVE) notifications.occupancyChanged(facility, previous, request.occupancy());
        return new OccupancyIngestResponse(request.eventId(), newer ? APPLIED : HISTORICAL, current);''')
patch(base/'security/SecurityConfiguration.java','                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/opening-hours", "/api/v1/favorites").hasAnyRole("STUDENT", "ADMIN")','''                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/statistics", "/api/v1/facilities/{id}/predictions", "/api/v1/notifications", "/api/v1/users/me/notification-preferences").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.PATCH, "/api/v1/notifications/{id}/read").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.PUT, "/api/v1/users/me/notification-preferences").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/opening-hours", "/api/v1/favorites").hasAnyRole("STUDENT", "ADMIN")''')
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
printf '\nAnalytics files ready. No Flyway migrations modified.\n'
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
printf '\nRunning all tests on campusflow_test (expected at least 64 tests)...\n'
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
if totals['tests']<64 or any(totals[k] for k in keys[1:]): raise SystemExit('Expected at least 64 passing tests; inspect reports.')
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
    printf '\nAll tests passed. Development database untouched. See docs/analytics-api.md.\n'
fi
