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
