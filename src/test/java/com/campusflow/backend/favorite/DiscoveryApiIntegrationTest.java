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
