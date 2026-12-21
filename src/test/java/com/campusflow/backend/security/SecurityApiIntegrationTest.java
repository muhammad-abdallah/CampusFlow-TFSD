package com.campusflow.backend.security;

import com.campusflow.backend.user.*;
import org.junit.jupiter.api.*;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.*;
import java.net.URI;
import java.net.http.*;
import java.time.*;
import java.util.*;
import java.util.regex.Pattern;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class SecurityApiIntegrationTest {
    @Value("${local.server.port}") int port;
    @Autowired JdbcTemplate jdbc;
    @Autowired CampusUserRepository users;
    @Autowired PasswordEncoder passwords;
    @Autowired JwtTokens tokens;
    @Autowired JwtEncoder encoder;
    private final HttpClient http = HttpClient.newHttpClient();
    private String email;
    private CampusUser student, admin;
    private final List<Long> created = new ArrayList<>();
    private static final String PASSWORD = "Integration-only-Pass-42";
    @BeforeEach void setup() {
        assertEquals("campusflow_test", jdbc.queryForObject("SELECT DATABASE()", String.class));
        email = UUID.randomUUID() + "@example.test";
    }
    @AfterEach void cleanup() {
        for (Long id : created) users.deleteById(id);
        users.findByEmailIgnoreCase(email).ifPresent(u -> users.deleteById(u.getId()));
    }
    private CampusUser fixture(UserRole role) {
        CampusUser u = new CampusUser("Test", "Account", UUID.randomUUID()+"@example.test", passwords.encode(PASSWORD));
        u.changeRole(role);
        u = users.saveAndFlush(u);
        created.add(u.getId());
        return u;
    }
    private String registration() {
        return """
                {"firstName":"Test","lastName":"Student","email":"%s","password":"%s","role":"ADMIN"}
                """.formatted(email, PASSWORD);
    }
    private String login(String e, String p) { return "{\"email\":\""+e+"\",\"password\":\""+p+"\"}"; }
    @Test void registrationHashesPasswordAndNeverGrantsAdmin() throws Exception {
        var r = send("POST", "/auth/register", registration(), null);
        status(201,r);
        var u = users.findByEmailIgnoreCase(email).orElseThrow();
        assertEquals(UserRole.STUDENT,u.getRole());
        assertNotEquals(PASSWORD,u.getPasswordHash());
        assertTrue(passwords.matches(PASSWORD,u.getPasswordHash()));
        assertFalse(r.body().contains(u.getPasswordHash()));
        assertFalse(r.body().contains(PASSWORD));
        status(409,send("POST","/auth/register",registration(),null));
    }
    @Test void loginIssuesUsableJwt() throws Exception {
        student=fixture(UserRole.STUDENT);
        var r=send("POST","/auth/login",login(student.getEmail(),PASSWORD),null);
        status(200,r);
        assertTrue(r.headers().firstValue("Cache-Control").orElse("").contains("no-store"));
        var matcher=Pattern.compile("\"accessToken\"\\s*:\\s*\"([^\"]+)\"").matcher(r.body());
        assertTrue(matcher.find());
        var profile=send("GET","/users/me",null,matcher.group(1));
        status(200,profile);
        assertTrue(profile.body().contains(student.getEmail()));
    }
    @Test void wrongPasswordAndUnknownAccountAreRejected() throws Exception {
        student=fixture(UserRole.STUDENT);
        status(401,send("POST","/auth/login",login(student.getEmail(),"Incorrect-password"),null));
        status(401,send("POST","/auth/login",login(email,PASSWORD),null));
        status(400,send("POST","/auth/register",registration().replace(PASSWORD,"short"),null));
    }
    @Test void anonymousAndStudentPermissionsAreEnforced() throws Exception {
        student=fixture(UserRole.STUDENT); String token=tokens.issue(student);
        status(401,send("GET","/facilities",null,null));
        status(200,send("GET","/facilities",null,token));
        status(403,send("GET","/devices",null,token));
        status(403,send("POST","/facilities","{}",token));
        status(403,send("GET","/users",null,token));
        status(403,send("PATCH","/users/"+student.getId()+"/role","{\"role\":\"ADMIN\"}",token));
        status(403,send("GET","/unconfigured",null,token));
    }
    @Test void adminAccessAndProfileUpdates() throws Exception {
        admin=fixture(UserRole.ADMIN); String token=tokens.issue(admin);
        status(200,send("GET","/devices",null,token));
        status(200,send("GET","/users",null,token));
        status(200,send("PUT","/users/me","{\"firstName\":\"Updated\",\"lastName\":\"Name\"}",token));
        assertEquals("Updated",users.findById(admin.getId()).orElseThrow().getFirstName());
    }
    @Test void roleChangesApplyToExistingTokenAndSelfChangeIsForbidden() throws Exception {
        admin=fixture(UserRole.ADMIN); student=fixture(UserRole.STUDENT);
        String a=tokens.issue(admin), s=tokens.issue(student);
        status(403,send("GET","/devices",null,s));
        status(200,send("PATCH","/users/"+student.getId()+"/role","{\"role\":\"ADMIN\"}",a));
        status(200,send("GET","/devices",null,s));
        status(403,send("PATCH","/users/"+admin.getId()+"/role","{\"role\":\"STUDENT\"}",a));
        status(200,send("PATCH","/users/"+student.getId()+"/role","{\"role\":\"STUDENT\"}",a));
        status(403,send("GET","/devices",null,s));
    }
    @Test void tamperedExpiredAndDisabledTokensAreRejected() throws Exception {
        student=fixture(UserRole.STUDENT);
        String good=tokens.issue(student); String[] parts=good.split("\\.");
        String signature=(parts[2].startsWith("A")?"B":"A")+parts[2].substring(1);
        status(401,send("GET","/users/me",null,parts[0]+"."+parts[1]+"."+signature));
        Instant now=Instant.now();
        var claims=JwtClaimsSet.builder().issuer(JwtTokens.ISSUER).audience(List.of(JwtTokens.AUDIENCE))
                .subject(student.getId().toString()).issuedAt(now.minusSeconds(1000)).expiresAt(now.minusSeconds(120)).build();
        String expired=encoder.encode(JwtEncoderParameters.from(JwsHeader.with(MacAlgorithm.HS256).build(),claims)).getTokenValue();
        status(401,send("GET","/users/me",null,expired));
        student.deactivate(); users.saveAndFlush(student);
        status(401,send("GET","/users/me",null,good));
    }
    @Test void jwtDoesNotReplaceDeviceCredential() throws Exception {
        admin=fixture(UserRole.ADMIN);
        status(401,send("POST","/devices/1/heartbeat",null,tokens.issue(admin)));
    }
    private HttpResponse<String> send(String method,String path,String body,String token) throws Exception {
        var builder=HttpRequest.newBuilder(URI.create("http://127.0.0.1:"+port+"/api/v1"+path)).timeout(Duration.ofSeconds(20));
        if(token!=null) builder.header("Authorization","Bearer "+token);
        if(body!=null) builder.header("Content-Type","application/json");
        return http.send(builder.method(method,body==null?HttpRequest.BodyPublishers.noBody():HttpRequest.BodyPublishers.ofString(body)).build(),HttpResponse.BodyHandlers.ofString());
    }
    private void status(int expected,HttpResponse<String> response) { assertEquals(expected,response.statusCode()); }
}
