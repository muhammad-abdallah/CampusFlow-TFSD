#!/usr/bin/env bash
# CampusFlow batch 5: facility discovery, weekly schedules and private favorites.
set -euo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:-test}
[[ $# -le 1 ]] || fail 'Usage: campusflow-discovery.sh [--generate-only|--run-local]'
case "$mode" in test|--generate-only|--run-local) ;; -h|--help) echo 'Usage: campusflow-discovery.sh [--generate-only|--run-local]'; exit 0;; *) fail 'Unknown option';; esac
base=src/main/java/com/campusflow/backend
[[ -x gradlew && -f build.gradle && -f "$base/security/SecurityConfiguration.java" && -f "$base/command/CommandController.java" && -f "$base/schedule/OpeningHour.java" && -f "$base/favorite/Favorite.java" ]] || fail 'Run from backend/ after batch 4.'
grep -q TEST_DB_URL build.gradle || fail 'Expected isolated Gradle test database setup.'
grep -q CAMPUSFLOW_JWT_SECRET build.gradle || fail 'Expected test JWT configuration.'
command -v python3 >/dev/null || fail 'Python 3 required.'
stage=$(mktemp -d); trap 'rm -rf -- "$stage"' EXIT
j="$stage/$base"; t="$stage/src/test/java/com/campusflow/backend"
mkdir -p "$j/schedule/dto" "$j/favorite/dto" "$t/schedule" "$t/favorite" "$stage/docs"
cat > "$j/schedule/dto/OpeningHoursInterval.java" <<'JAVA'
package com.campusflow.backend.schedule.dto;
import jakarta.validation.constraints.NotNull;
import java.time.DayOfWeek;
import java.time.LocalTime;

public record OpeningHoursInterval(@NotNull DayOfWeek dayOfWeek,
                                   @NotNull LocalTime openingTime,
                                   @NotNull LocalTime closingTime) {}
JAVA
cat > "$j/schedule/dto/OpeningHoursRequest.java" <<'JAVA'
package com.campusflow.backend.schedule.dto;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;

public record OpeningHoursRequest(@NotNull @Size(max=70)
                                  List<@NotNull @Valid OpeningHoursInterval> hours) {}
JAVA
cat > "$j/schedule/dto/OpeningHoursResponse.java" <<'JAVA'
package com.campusflow.backend.schedule.dto;
import java.util.List;

public record OpeningHoursResponse(Long facilityId, String timeZone,
                                   boolean configured, Boolean openNow,
                                   List<OpeningHoursInterval> hours) {}
JAVA
cat > "$j/schedule/WeeklySchedule.java" <<'JAVA'
package com.campusflow.backend.schedule;

import com.campusflow.backend.schedule.dto.OpeningHoursInterval;
import java.time.*;
import java.util.*;

/** Half-open weekly intervals [opening, closing), including overnight and Sunday rollover. */
public final class WeeklySchedule {
    private static final int DAY=86400, WEEK=7*DAY;
    private WeeklySchedule() {}
    private record Range(int start, int end) {}

    private static List<Range> ranges(List<OpeningHoursInterval> hours) {
        List<Range> ranges=new ArrayList<>();
        for (var hour:hours) {
            if (hour==null || hour.dayOfWeek()==null || hour.openingTime()==null || hour.closingTime()==null)
                throw new IllegalArgumentException("Opening hours require weekday and both times");
            if (hour.openingTime().getNano()!=0 || hour.closingTime().getNano()!=0)
                throw new IllegalArgumentException("Opening hours support whole seconds only");
            int start=hour.openingTime().toSecondOfDay(), end=hour.closingTime().toSecondOfDay();
            if (start==end) throw new IllegalArgumentException("Opening and closing times must differ");
            int base=(hour.dayOfWeek().getValue()-1)*DAY;
            if (end<start) end+=DAY;
            int until=base+end;
            ranges.add(new Range(base+start,Math.min(until,WEEK)));
            if (until>WEEK) ranges.add(new Range(0,until-WEEK));
        }
        ranges.sort(Comparator.comparingInt(Range::start));
        return ranges;
    }
    public static void validate(List<OpeningHoursInterval> hours) {
        int previousEnd=-1;
        for (var r:ranges(hours)) {
            if (r.start()<previousEnd) throw new IllegalArgumentException("Opening intervals overlap");
            previousEnd=r.end();
        }
    }
    public static boolean isOpen(List<OpeningHoursInterval> hours, ZonedDateTime localTime) {
        int now=(localTime.getDayOfWeek().getValue()-1)*DAY+localTime.toLocalTime().toSecondOfDay();
        return ranges(hours).stream().anyMatch(r->r.start()<=now && now<r.end());
    }
}
JAVA
cat > "$j/schedule/OpeningHoursService.java" <<'JAVA'
package com.campusflow.backend.schedule;

import com.campusflow.backend.facility.*;
import com.campusflow.backend.schedule.dto.*;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import java.time.*;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class OpeningHoursService {
    private static final ZoneId CAMPUS_ZONE=ZoneId.of("Europe/Paris");
    private final FacilityRepository facilities;
    private final OpeningHourRepository hours;
    private final EntityManager em;
    public OpeningHoursService(FacilityRepository facilities, OpeningHourRepository hours, EntityManager em) {
        this.facilities=facilities; this.hours=hours; this.em=em;
    }
    public OpeningHoursResponse get(Long id) {
        facilities.findByIdAndActiveTrue(id).orElseThrow(()->new FacilityNotFoundException(id));
        return response(id, hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(id));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public OpeningHoursResponse replace(Long id, OpeningHoursRequest request) {
        WeeklySchedule.validate(request.hours());
        Facility f=em.find(Facility.class,id,LockModeType.PESSIMISTIC_WRITE);
        if(f==null || !f.isActive()) throw new FacilityNotFoundException(id);
        // Flush removals before inserts to avoid conflicting with the unique weekly start constraint.
        hours.deleteAll(hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(id));
        hours.flush();
        hours.saveAllAndFlush(request.hours().stream().map(h->new OpeningHour(f,h.dayOfWeek(),h.openingTime(),h.closingTime())).toList());
        return response(id,hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(id));
    }
    private OpeningHoursResponse response(Long id,List<OpeningHour> rows) {
        var intervals=rows.stream().map(h->new OpeningHoursInterval(h.weekday(),h.getOpeningTime(),h.getClosingTime())).toList();
        boolean configured=!intervals.isEmpty();
        return new OpeningHoursResponse(id,CAMPUS_ZONE.getId(),configured,
                configured ? WeeklySchedule.isOpen(intervals,ZonedDateTime.now(CAMPUS_ZONE)) : null,intervals);
    }
}
JAVA
cat > "$j/schedule/OpeningHoursController.java" <<'JAVA'
package com.campusflow.backend.schedule;
import com.campusflow.backend.schedule.dto.*;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/facilities/{id}/opening-hours")
public class OpeningHoursController {
    private final OpeningHoursService service;
    public OpeningHoursController(OpeningHoursService service) { this.service=service; }
    @GetMapping public OpeningHoursResponse get(@PathVariable("id") Long id) { return service.get(id); }
    @PutMapping public OpeningHoursResponse replace(@PathVariable("id") Long id,@Valid @RequestBody OpeningHoursRequest request) {
        return service.replace(id,request);
    }
}
JAVA
cat > "$j/favorite/dto/FavoriteResponse.java" <<'JAVA'
package com.campusflow.backend.favorite.dto;
import com.campusflow.backend.facility.FacilityType;
import java.time.Instant;

public record FavoriteResponse(Long facilityId,String name,FacilityType type,String address,int capacity,Instant createdAt) {}
JAVA
cat > "$j/favorite/FavoriteService.java" <<'JAVA'
package com.campusflow.backend.favorite;
import com.campusflow.backend.favorite.dto.FavoriteResponse;
import com.campusflow.backend.facility.*;
import com.campusflow.backend.user.CampusUser;
import jakarta.persistence.*;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import java.time.ZoneOffset;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class FavoriteService {
    private final FavoriteRepository favorites;
    private final EntityManager em;
    public FavoriteService(FavoriteRepository favorites,EntityManager em) { this.favorites=favorites; this.em=em; }
    public List<FavoriteResponse> list(Long userId) {
        return favorites.findById_UserIdOrderByCreatedAtDesc(userId).stream()
                .filter(f->f.getFacility().isActive()).map(this::response).toList();
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public FavoriteResponse add(Long userId,Long facilityId) {
        // Lock facility then account, consistently with telemetry writers. Serializes duplicate adds.
        Facility f=em.find(Facility.class,facilityId,LockModeType.PESSIMISTIC_WRITE);
        if(f==null || !f.isActive()) throw new FacilityNotFoundException(facilityId);
        CampusUser u=lockUser(userId);
        FavoriteId id=new FavoriteId(userId,facilityId);
        Favorite existing=favorites.findById(id).orElse(null);
        if(existing!=null) return response(existing);
        Favorite created=new Favorite(u,f);
        em.persist(created);
        em.flush();
        return response(created);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public void remove(Long userId,Long facilityId) {
        lockUser(userId);
        favorites.findById(new FavoriteId(userId,facilityId)).ifPresent(favorites::delete);
    }
    private CampusUser lockUser(Long id) {
        CampusUser user=em.find(CampusUser.class,id,LockModeType.PESSIMISTIC_WRITE);
        if(user==null || !user.isActive()) throw new ResponseStatusException(HttpStatus.FORBIDDEN,"Account disabled");
        return user;
    }
    private FavoriteResponse response(Favorite favorite) {
        Facility f=favorite.getFacility();
        return new FavoriteResponse(f.getId(),f.getName(),f.getType(),f.getAddress(),f.getCapacity(),favorite.getCreatedAt().toInstant(ZoneOffset.UTC));
    }
}
JAVA
cat > "$j/favorite/FavoriteController.java" <<'JAVA'
package com.campusflow.backend.favorite;
import com.campusflow.backend.favorite.dto.FavoriteResponse;
import org.springframework.http.ResponseEntity;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import java.util.List;

@RestController
@RequestMapping("/api/v1/favorites")
public class FavoriteController {
    private final FavoriteService service;
    public FavoriteController(FavoriteService service) { this.service=service; }
    private Long user(Jwt jwt) { return Long.valueOf(jwt.getSubject()); }
    @GetMapping public List<FavoriteResponse> list(@AuthenticationPrincipal Jwt jwt) { return service.list(user(jwt)); }
    @PutMapping("/{facilityId}") public FavoriteResponse add(@AuthenticationPrincipal Jwt jwt,@PathVariable("facilityId") Long id) {
        return service.add(user(jwt),id);
    }
    @DeleteMapping("/{facilityId}") public ResponseEntity<Void> remove(@AuthenticationPrincipal Jwt jwt,@PathVariable("facilityId") Long id) {
        service.remove(user(jwt),id); return ResponseEntity.noContent().build();
    }
}
JAVA
cat > "$t/schedule/WeeklyScheduleTest.java" <<'JAVA'
package com.campusflow.backend.schedule;
import com.campusflow.backend.schedule.dto.OpeningHoursInterval;
import org.junit.jupiter.api.Test;
import java.time.*;
import java.util.List;
import static org.junit.jupiter.api.Assertions.*;
class WeeklyScheduleTest {
    private OpeningHoursInterval h(DayOfWeek d,String start,String end) { return new OpeningHoursInterval(d,LocalTime.parse(start),LocalTime.parse(end)); }
    private ZonedDateTime at(String date) { return LocalDateTime.parse(date).atZone(ZoneId.of("Europe/Paris")); }
    @Test void openingInclusiveClosingExclusive() {
        var hours=List.of(h(DayOfWeek.MONDAY,"08:00","12:00"),h(DayOfWeek.MONDAY,"12:00","13:00"));
        assertDoesNotThrow(()->WeeklySchedule.validate(hours));
        assertTrue(WeeklySchedule.isOpen(hours,at("2026-12-21T08:00")));
        assertFalse(WeeklySchedule.isOpen(hours,at("2026-12-21T13:00")));
    }
    @Test void overnightAndWeekWrap() {
        var hours=List.of(h(DayOfWeek.SUNDAY,"22:00","02:00"));
        assertTrue(WeeklySchedule.isOpen(hours,at("2026-12-21T01:00")));
        assertFalse(WeeklySchedule.isOpen(hours,at("2026-12-21T02:00")));
    }
    @Test void rejectsOverlapAndAmbiguousIntervals() {
        assertThrows(IllegalArgumentException.class,()->WeeklySchedule.validate(List.of(h(DayOfWeek.SUNDAY,"22:00","02:00"),h(DayOfWeek.MONDAY,"01:00","04:00"))));
        assertThrows(IllegalArgumentException.class,()->WeeklySchedule.validate(List.of(h(DayOfWeek.MONDAY,"08:00","08:00"))));
        assertThrows(IllegalArgumentException.class,()->WeeklySchedule.validate(List.of(h(DayOfWeek.MONDAY,"08:00:00.1","09:00"))));
    }
}
JAVA
cat > "$t/favorite/DiscoveryApiIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.favorite;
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
class DiscoveryApiIntegrationTest {
    @Value("${local.server.port}") int port;
    @Autowired JdbcTemplate jdbc;
    @Autowired FacilityRepository facilities;
    @Autowired CampusUserRepository users;
    @Autowired JwtTokens tokens;
    @Autowired JsonMapper json;
    private final HttpClient http=HttpClient.newHttpClient();
    private Long firstId,secondId,adminId,studentId,otherId;
    private String admin,student,other,marker;
    private static final String HOURS="{\"hours\":[{\"dayOfWeek\":\"MONDAY\",\"openingTime\":\"08:00\",\"closingTime\":\"12:00\"}]}";
    private static final String OVERLAP="{\"hours\":[{\"dayOfWeek\":\"MONDAY\",\"openingTime\":\"08:00\",\"closingTime\":\"12:00\"},{\"dayOfWeek\":\"MONDAY\",\"openingTime\":\"11:00\",\"closingTime\":\"13:00\"}]}";
    @BeforeEach void setup() {
        assertEquals("campusflow_test",jdbc.queryForObject("SELECT DATABASE()",String.class));
        marker="Discovery"+UUID.randomUUID();
        firstId=facilities.saveAndFlush(new Facility(marker+" Library",null,FacilityType.LIBRARY,"Campus",100)).getId();
        secondId=facilities.saveAndFlush(new Facility(marker+" Restaurant",null,FacilityType.RESTAURANT,"Campus",100)).getId();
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
            jdbc.update("DELETE FROM favorites WHERE facility_id=?",id);
            jdbc.update("DELETE FROM opening_hours WHERE facility_id=?",id);
            jdbc.update("DELETE FROM facilities WHERE id=?",id);
        }
        for(Long id:new Long[]{adminId,studentId,otherId}) if(id!=null) users.deleteById(id);
    }
    private HttpResponse<String> send(String method,String path,String body,String jwt) throws Exception {
        var b=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/v1"+path)).timeout(Duration.ofSeconds(15));
        if(jwt!=null)b.header("Authorization","Bearer "+jwt);
        if(body!=null)b.header("Content-Type","application/json");
        return http.send(b.method(method,body==null?HttpRequest.BodyPublishers.noBody():HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());
    }
    private HttpResponse<String> expect(int code,HttpResponse<String> r) { assertEquals(code,r.statusCode(),r.body()); return r; }
    private String hours(){return "/facilities/"+firstId+"/opening-hours";}
    private String favorite(){return "/favorites/"+firstId;}
    @Test void facilitySearchAndTypeFilter() throws Exception {
        var all=json.readTree(expect(200,send("GET","/facilities?search="+marker.toUpperCase(java.util.Locale.ROOT),null,student)).body());
        assertEquals(2,all.size());
        var filtered=json.readTree(expect(200,send("GET","/facilities?search="+marker+"&type=LIBRARY",null,student)).body());
        assertEquals(1,filtered.size()); assertEquals(firstId.longValue(),filtered.get(0).get("id").asLong());
        expect(400,send("GET","/facilities?type=INVALID",null,student));
        expect(401,send("GET","/facilities?search="+marker,null,null));
    }
    @Test void openingHoursReplacementAndPermissions() throws Exception {
        var initial=json.readTree(expect(200,send("GET",hours(),null,student)).body());
        assertFalse(initial.get("configured").asBoolean());
        expect(403,send("PUT",hours(),HOURS,student));
        var result=json.readTree(expect(200,send("PUT",hours(),HOURS,admin)).body());
        assertTrue(result.get("configured").asBoolean()); assertEquals("Europe/Paris",result.get("timeZone").asText());
        assertEquals(1,result.get("hours").size());
        expect(200,send("PUT",hours(),HOURS,admin));
        assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM opening_hours WHERE facility_id=?",Integer.class,firstId));
        var read=json.readTree(expect(200,send("GET",hours(),null,student)).body());
        assertEquals("MONDAY",read.get("hours").get(0).get("dayOfWeek").asText());
        expect(200,send("PUT",hours(),"{\"hours\":[]}",admin));
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM opening_hours WHERE facility_id=?",Integer.class,firstId));
    }
    @Test void invalidScheduleDoesNotDestroyExistingHours() throws Exception {
        expect(200,send("PUT",hours(),HOURS,admin));
        expect(400,send("PUT",hours(),OVERLAP,admin));
        expect(400,send("PUT",hours(),"{\"hours\":[null]}",admin));
        assertEquals(1,jdbc.queryForObject("SELECT COUNT(*) FROM opening_hours WHERE facility_id=?",Integer.class,firstId));
    }
    @Test void favoritesArePrivateAndIdempotent() throws Exception {
        var added=json.readTree(expect(200,send("PUT",favorite(),null,student)).body());
        assertEquals(firstId.longValue(),added.get("facilityId").asLong());
        assertEquals(added,json.readTree(expect(200,send("PUT",favorite(),null,student)).body()));
        assertEquals(1,json.readTree(expect(200,send("GET","/favorites",null,student)).body()).size());
        assertEquals(0,json.readTree(expect(200,send("GET","/favorites",null,other)).body()).size());
        expect(204,send("DELETE",favorite(),null,other));
        assertEquals(1,json.readTree(expect(200,send("GET","/favorites",null,student)).body()).size());
        expect(204,send("DELETE",favorite(),null,student));
        expect(204,send("DELETE",favorite(),null,student));
        assertEquals(0,json.readTree(expect(200,send("GET","/favorites",null,student)).body()).size());
    }
    @Test void inactiveFacilitiesExcludedButFavoritesCanBeRemoved() throws Exception {
        expect(200,send("PUT",favorite(),null,student));
        expect(204,send("DELETE","/facilities/"+firstId,null,admin));
        assertEquals(1,json.readTree(expect(200,send("GET","/facilities?search="+marker,null,student)).body()).size());
        assertEquals(0,json.readTree(expect(200,send("GET","/favorites",null,student)).body()).size());
        expect(404,send("GET",hours(),null,student));
        expect(404,send("PUT",favorite(),null,student));
        expect(204,send("DELETE",favorite(),null,student));
        assertEquals(0,jdbc.queryForObject("SELECT COUNT(*) FROM favorites WHERE user_id=? AND facility_id=?",Integer.class,studentId,firstId));
    }
    @Test void unauthenticatedRequestsAreRejected() throws Exception {
        expect(401,send("GET","/favorites",null,null));
        expect(401,send("PUT",favorite(),null,null));
        expect(401,send("DELETE",favorite(),null,null));
        expect(401,send("GET",hours(),null,null));
        expect(401,send("PUT",hours(),HOURS,null));
    }
}
JAVA
cat > "$stage/docs/discovery-api.md" <<'DOC'
# Facility discovery API

Base path: `/api/v1`. All routes require `Authorization: Bearer <JWT>` from a STUDENT or ADMIN account, except schedule replacement which requires ADMIN. No new database migration.

## Search and filtering

`GET /facilities?search=library&type=LIBRARY`

Both parameters are optional and combined with AND. Search is a case-insensitive literal substring of name, description or address; whitespace is trimmed and the search text is limited to 150 characters. Type is the existing FacilityType enum. Inactive facilities are excluded. Response remains the existing JSON array of FacilityResponse; no pagination in this batch.

## Opening hours

`GET /facilities/{id}/opening-hours` returns `{facilityId, timeZone, configured, openNow, hours}`.

`PUT /facilities/{id}/opening-hours` (admin only) replaces the whole weekly schedule atomically. Example:

```json
{"hours":[{"dayOfWeek":"MONDAY","openingTime":"08:00","closingTime":"12:00"},{"dayOfWeek":"MONDAY","openingTime":"13:00","closingTime":"18:00"}]}
```

Use ISO weekday names and local times (whole-second precision). Closing before opening means overnight; Sunday can wrap into Monday. Opening is inclusive, closing exclusive. Equal endpoints, overlapping intervals and more than 70 intervals are rejected with 400. An empty list means no schedule configured, not known closed: `configured=false`, `openNow=null`. All local times use Europe/Paris including DST; no special holiday exceptions or explicit 24-hour intervals yet. Missing or inactive facility: 404.

## Favorites

`GET /favorites` returns the authenticated user's active favorite facilities (array of `{facilityId,name,type,address,capacity,createdAt}`).

`PUT /favorites/{facilityId}` adds a favorite or returns the existing one with HTTP 200. No request body or user ID. Inactive or missing facility: 404. `DELETE /favorites/{facilityId}` returns 204, including when not previously favorited. Inactive favorites are hidden but can be removed. The authenticated JWT subject defines ownership; administrators cannot use this endpoint to read another user's favorites. Repeated adds/deletes are safe.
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
patch(base/'facility/FacilityRepository.java','public interface FacilityRepository extends JpaRepository<Facility, Long> {','''public interface FacilityRepository extends JpaRepository<Facility, Long> {
    @org.springframework.data.jpa.repository.Query("""
            select f from Facility f where f.active = true
              and (:type is null or f.type = :type)
              and (:search = '' or locate(:search, lower(f.name)) > 0
                   or locate(:search, lower(coalesce(f.description, ''))) > 0
                   or locate(:search, lower(f.address)) > 0)
            order by f.id asc
            """)
    List<Facility> searchActive(
            @org.springframework.data.repository.query.Param("search") String search,
            @org.springframework.data.repository.query.Param("type") FacilityType type);''')
patch(base/'facility/FacilityService.java','    public FacilityResponse getFacilityById(Long id) {','''    public List<FacilityResponse> searchFacilities(String search, FacilityType type) {
        String term = search == null ? "" : search.strip().toLowerCase(java.util.Locale.ROOT);
        if (term.length() > 150) throw new IllegalArgumentException("Search text exceeds 150 characters");
        if (term.isEmpty() && type == null) return getAllFacilities();
        return facilityRepository.searchActive(term, type).stream().map(this::toResponse).toList();
    }

    public FacilityResponse getFacilityById(Long id) {''')
patch(base/'facility/FacilityController.java','''    public List<FacilityResponse> getAllFacilities() {
        return facilityService.getAllFacilities();
    }''','''    public List<FacilityResponse> getAllFacilities(
            @RequestParam(name = "search", required = false) String search,
            @RequestParam(name = "type", required = false) FacilityType type) {
        return facilityService.searchFacilities(search, type);
    }''')
patch(base/'security/SecurityConfiguration.java','                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities", "/api/v1/facilities/{id}",','''                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/opening-hours", "/api/v1/favorites").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.PUT, "/api/v1/facilities/{id}/opening-hours").hasRole("ADMIN")
                        .requestMatchers(HttpMethod.PUT, "/api/v1/favorites/{facilityId}").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.DELETE, "/api/v1/favorites/{facilityId}").hasAnyRole("STUDENT", "ADMIN")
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
printf '\nDiscovery files ready. No Flyway migrations modified.\n'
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
printf '\nRunning all tests on campusflow_test (expected at least 58 tests)...\n'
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
if totals['tests']<58 or any(totals[k] for k in keys[1:]): raise SystemExit('Expected at least 58 passing tests; inspect reports.')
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
    printf '\nAll tests passed. Development database untouched. See docs/discovery-api.md.\n'
fi
