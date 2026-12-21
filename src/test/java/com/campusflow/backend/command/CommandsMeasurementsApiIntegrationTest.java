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
