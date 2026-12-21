#!/usr/bin/env bash
# CampusFlow batch 3: account management, JWT and Spring Security.
set -euo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode=${1:-test}
[[ $# -le 1 ]] || fail 'Usage: campusflow-security.sh [--generate-only|--run-local]'
case "$mode" in test|--generate-only|--run-local) ;; --help|-h) echo 'Usage: campusflow-security.sh [--generate-only|--run-local]'; exit 0;; *) fail 'Unknown option';; esac
base=src/main/java/com/campusflow/backend
[[ -x gradlew && -f build.gradle && -f "$base/user/CampusUser.java" && -f "$base/device/DeviceAccess.java" && -f "$base/occupancy/OccupancyController.java" && -f src/test/java/com/campusflow/backend/occupancy/OccupancyApiIntegrationTest.java ]] || fail 'Run from backend/ after completing the occupancy batch.'
grep -q TEST_DB_URL build.gradle || fail 'Expected isolated Gradle test database setup.'
command -v python3 >/dev/null || fail 'Python 3 required.'
stage=$(mktemp -d); trap 'rm -rf -- "$stage"' EXIT
j="$stage/$base"; t="$stage/src/test/java/com/campusflow/backend/security"
mkdir -p "$j/security" "$j/user/dto" "$t" "$stage/docs"
cat > "$j/security/JwtTokens.java" <<'JAVA'
package com.campusflow.backend.security;

import com.campusflow.backend.user.CampusUser;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.stereotype.Component;
import java.time.Instant;
import java.util.UUID;
import java.util.List;

@Component
public class JwtTokens {
    public static final String ISSUER = "campusflow";
    public static final String AUDIENCE = "campusflow-api";
    public static final long TTL_SECONDS = 900;
    private final JwtEncoder encoder;

    public JwtTokens(JwtEncoder encoder) { this.encoder = encoder; }

    public String issue(CampusUser user) {
        Instant now = Instant.now();
        JwtClaimsSet claims = JwtClaimsSet.builder()
                .issuer(ISSUER).audience(List.of(AUDIENCE))
                .subject(user.getId().toString()).issuedAt(now)
                .expiresAt(now.plusSeconds(TTL_SECONDS))
                .id(UUID.randomUUID().toString()).build();
        return encoder.encode(JwtEncoderParameters.from(
                JwsHeader.with(MacAlgorithm.HS256).build(), claims)).getTokenValue();
    }
}
JAVA
cat > "$j/security/SecurityConfiguration.java" <<'JAVA'
package com.campusflow.backend.security;

import com.campusflow.backend.user.CampusUserRepository;
import com.nimbusds.jose.jwk.source.ImmutableSecret;
import com.nimbusds.jose.proc.SecurityContext;
import jakarta.servlet.DispatcherType;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.core.convert.converter.Converter;
import org.springframework.http.HttpMethod;
import org.springframework.security.authentication.AbstractAuthenticationToken;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.config.annotation.web.configurers.AbstractHttpConfigurer;
import org.springframework.security.config.http.SessionCreationPolicy;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.security.oauth2.core.*;
import org.springframework.security.oauth2.jose.jws.MacAlgorithm;
import org.springframework.security.oauth2.jwt.*;
import org.springframework.security.oauth2.server.resource.authentication.JwtAuthenticationToken;
import org.springframework.security.oauth2.server.resource.web.BearerTokenAuthenticationEntryPoint;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.web.cors.*;
import javax.crypto.SecretKey;
import javax.crypto.spec.SecretKeySpec;
import java.util.*;

@Configuration
public class SecurityConfiguration {
    @Bean
    PasswordEncoder passwordEncoder() { return new BCryptPasswordEncoder(12); }

    @Bean
    SecretKey jwtSigningKey(@Value("${CAMPUSFLOW_JWT_SECRET}") String secret) {
        byte[] raw;
        try { raw = Base64.getDecoder().decode(secret); }
        catch (IllegalArgumentException ex) { throw new IllegalStateException("JWT secret must be base64"); }
        if (raw.length < 32) throw new IllegalStateException("JWT secret must have at least 32 random bytes");
        return new SecretKeySpec(raw, "HmacSHA256");
    }

    @Bean
    JwtEncoder jwtEncoder(SecretKey key) {
        return new NimbusJwtEncoder(new ImmutableSecret<SecurityContext>(key));
    }

    @Bean
    JwtDecoder jwtDecoder(SecretKey key) {
        NimbusJwtDecoder decoder = NimbusJwtDecoder.withSecretKey(key)
                .macAlgorithm(MacAlgorithm.HS256).build();
        OAuth2TokenValidator<Jwt> required = jwt -> {
            if (jwt.getExpiresAt() != null && jwt.getIssuedAt() != null
                    && jwt.getSubject() != null && jwt.getAudience() != null
                    && jwt.getAudience().contains(JwtTokens.AUDIENCE)) {
                return OAuth2TokenValidatorResult.success();
            }
            return OAuth2TokenValidatorResult.failure(new OAuth2Error("invalid_token", "Missing required claims", null));
        };
        decoder.setJwtValidator(new DelegatingOAuth2TokenValidator<>(
                JwtValidators.createDefaultWithIssuer(JwtTokens.ISSUER), required));
        return decoder;
    }

    private Converter<Jwt, AbstractAuthenticationToken> accountConverter(CampusUserRepository users) {
        return jwt -> {
            long id;
            try { id = Long.parseLong(jwt.getSubject()); }
            catch (RuntimeException ex) { throw invalidToken(); }
            var user = users.findById(id).filter(u -> u.isActive()).orElseThrow(this::invalidToken);
            // Re-read the current role on every request; do not trust a stale role in a JWT.
            return new JwtAuthenticationToken(jwt,
                    List.of(new SimpleGrantedAuthority("ROLE_" + user.getRole().name())), user.getEmail());
        };
    }
    private OAuth2AuthenticationException invalidToken() {
        return new OAuth2AuthenticationException(new OAuth2Error("invalid_token"));
    }

    @Bean
    SecurityFilterChain apiSecurity(HttpSecurity http, CampusUserRepository users) throws Exception {
        return http
                .csrf(AbstractHttpConfigurer::disable) // No cookie/session authentication.
                .cors(cors -> {})
                .sessionManagement(session -> session.sessionCreationPolicy(SessionCreationPolicy.STATELESS))
                .requestCache(AbstractHttpConfigurer::disable)
                .formLogin(AbstractHttpConfigurer::disable)
                .httpBasic(AbstractHttpConfigurer::disable)
                .logout(AbstractHttpConfigurer::disable)
                .exceptionHandling(errors -> errors.authenticationEntryPoint(new BearerTokenAuthenticationEntryPoint()))
                .authorizeHttpRequests(auth -> auth
                        .dispatcherTypeMatchers(DispatcherType.ERROR).permitAll()
                        .requestMatchers(HttpMethod.GET, "/actuator/health").permitAll()
                        .requestMatchers(HttpMethod.POST, "/api/v1/auth/register", "/api/v1/auth/login").permitAll()
                        // These two endpoints authenticate X-API-Key inside DeviceAccess.
                        .requestMatchers(HttpMethod.POST, "/api/v1/occupancy/events", "/api/v1/devices/{id}/heartbeat").permitAll()
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities", "/api/v1/facilities/{id}",
                                "/api/v1/facilities/{id}/occupancy", "/api/v1/facilities/{id}/history").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/users/me").authenticated()
                        .requestMatchers(HttpMethod.PUT, "/api/v1/users/me").authenticated()
                        .requestMatchers("/api/v1/facilities", "/api/v1/facilities/{id}",
                                "/api/v1/devices", "/api/v1/devices/{id}", "/api/v1/users", "/api/v1/users/{id}/role").hasRole("ADMIN")
                        .anyRequest().denyAll())
                .oauth2ResourceServer(oauth -> oauth.jwt(jwt -> jwt.jwtAuthenticationConverter(accountConverter(users))))
                .build();
    }

    @Bean
    CorsConfigurationSource corsConfigurationSource(
            @Value("${CAMPUSFLOW_CORS_ORIGINS:http://localhost:5173,http://127.0.0.1:5173}") String origins) {
        CorsConfiguration cors = new CorsConfiguration();
        List<String> allowed = Arrays.stream(origins.split(",")).map(String::strip).filter(s -> !s.isEmpty()).toList();
        if (allowed.contains("*")) throw new IllegalStateException("Explicit CORS origins required");
        cors.setAllowedOrigins(allowed);
        cors.setAllowedMethods(List.of("GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"));
        cors.setAllowedHeaders(List.of("Authorization", "Content-Type", "X-API-Key"));
        cors.setExposedHeaders(List.of("Location"));
        cors.setAllowCredentials(false);
        cors.setMaxAge(600L);
        UrlBasedCorsConfigurationSource source = new UrlBasedCorsConfigurationSource();
        source.registerCorsConfiguration("/api/**", cors);
        return source;
    }
}
JAVA
cat > "$j/user/dto/RegisterRequest.java" <<'JAVA'
package com.campusflow.backend.user.dto;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.validation.constraints.*;
@JsonIgnoreProperties({"role"}) // Self-registration can never request a privileged role.
public record RegisterRequest(
    @NotBlank @Size(max=100) String firstName,
    @NotBlank @Size(max=100) String lastName,
    @NotBlank @Email @Size(max=254) String email,
    @NotBlank @Size(min=12,max=72) String password) {}
JAVA
cat > "$j/user/dto/LoginRequest.java" <<'JAVA'
package com.campusflow.backend.user.dto;
import jakarta.validation.constraints.*;
public record LoginRequest(@NotBlank @Email @Size(max=254) String email,
    @NotBlank @Size(max=72) String password) {}
JAVA
cat > "$j/user/dto/ProfileRequest.java" <<'JAVA'
package com.campusflow.backend.user.dto;
import jakarta.validation.constraints.*;
public record ProfileRequest(@NotBlank @Size(max=100) String firstName,
    @NotBlank @Size(max=100) String lastName) {}
JAVA
cat > "$j/user/dto/RoleRequest.java" <<'JAVA'
package com.campusflow.backend.user.dto;
import com.campusflow.backend.user.UserRole;
import jakarta.validation.constraints.NotNull;
public record RoleRequest(@NotNull UserRole role) {}
JAVA
cat > "$j/user/dto/UserResponse.java" <<'JAVA'
package com.campusflow.backend.user.dto;
import com.campusflow.backend.user.UserRole;
public record UserResponse(Long id, String firstName, String lastName, String email, UserRole role, boolean active) {}
JAVA
cat > "$j/user/dto/AuthResponse.java" <<'JAVA'
package com.campusflow.backend.user.dto;
public record AuthResponse(String accessToken, String tokenType, long expiresIn, UserResponse user) {}
JAVA
cat > "$j/user/AccountException.java" <<'JAVA'
package com.campusflow.backend.user;
import org.springframework.http.HttpStatus;
public class AccountException extends RuntimeException {
    private final HttpStatus status;
    public AccountException(HttpStatus status, String message) { super(message); this.status = status; }
    public HttpStatus status() { return status; }
}
JAVA
cat > "$j/user/AccountService.java" <<'JAVA'
package com.campusflow.backend.user;

import com.campusflow.backend.security.JwtTokens;
import com.campusflow.backend.user.dto.*;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Sort;
import java.nio.charset.StandardCharsets;
import java.util.*;

@Service
@Transactional(readOnly = true)
public class AccountService {
    private final CampusUserRepository users;
    private final PasswordEncoder passwords;
    private final JwtTokens tokens;
    private final EntityManager em;
    private final String dummyHash;
    public AccountService(CampusUserRepository users, PasswordEncoder passwords, JwtTokens tokens, EntityManager em) {
        this.users = users; this.passwords = passwords; this.tokens = tokens; this.em = em;
        dummyHash = passwords.encode(UUID.randomUUID().toString());
    }

    @Transactional
    public UserResponse register(RegisterRequest request) {
        validatePassword(request.password());
        String email = request.email().strip().toLowerCase(Locale.ROOT);
        if (users.existsByEmailIgnoreCase(email)) throw duplicate();
        try {
            var user = new CampusUser(request.firstName().strip(), request.lastName().strip(), email,
                    passwords.encode(request.password()));
            return response(users.saveAndFlush(user));
        } catch (DataIntegrityViolationException ex) { throw duplicate(); }
    }

    public AuthResponse login(LoginRequest request) {
        if (request.password().getBytes(StandardCharsets.UTF_8).length > 72) throw badLogin();
        var user = users.findByEmailIgnoreCase(request.email().strip()).orElse(null);
        boolean valid = passwords.matches(request.password(), user == null ? dummyHash : user.getPasswordHash());
        if (user == null || !valid || !user.isActive()) throw badLogin();
        return new AuthResponse(tokens.issue(user), "Bearer", JwtTokens.TTL_SECONDS, response(user));
    }

    public UserResponse me(Long id) { return response(findActive(id)); }

    @Transactional
    public UserResponse updateProfile(Long id, ProfileRequest request) {
        // Lock the account so a concurrent admin role update cannot be overwritten.
        var user = em.find(CampusUser.class, id, LockModeType.PESSIMISTIC_WRITE);
        if (user == null || !user.isActive()) throw notFound();
        user.updateProfile(request.firstName().strip(), request.lastName().strip());
        return response(user);
    }

    public List<UserResponse> list(int page, int size) {
        if (page < 0 || size < 1 || size > 100) throw new AccountException(HttpStatus.BAD_REQUEST, "Invalid pagination");
        return users.findAll(PageRequest.of(page, size, Sort.by("id"))).map(this::response).getContent();
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public UserResponse changeRole(Long actorId, Long targetId, UserRole role) {
        // Serialize changes to admin membership; the current actor must still be admin.
        em.createQuery("select u from CampusUser u where u.role = :role order by u.id", CampusUser.class)
                .setParameter("role", UserRole.ADMIN).setLockMode(LockModeType.PESSIMISTIC_WRITE).getResultList();
        var actor = em.find(CampusUser.class, actorId, LockModeType.PESSIMISTIC_WRITE);
        if (actor == null || !actor.isActive() || actor.getRole() != UserRole.ADMIN)
            throw new AccountException(HttpStatus.FORBIDDEN, "Administrator required");
        if (actorId.equals(targetId)) throw new AccountException(HttpStatus.FORBIDDEN, "Cannot change your own role");
        var target = em.find(CampusUser.class, targetId, LockModeType.PESSIMISTIC_WRITE);
        if (target == null || !target.isActive()) throw notFound();
        target.changeRole(role);
        return response(target);
    }

    @Transactional
    public void bootstrapAdmin(String email, String password) {
        validatePassword(password);
        String normalized = email.strip().toLowerCase(Locale.ROOT);
        if (normalized.length() > 254 || !normalized.matches("[^\\s@]+@[^\\s@]+\\.[^\\s@]+"))
            throw new IllegalStateException("Invalid bootstrap admin email");
        var existing = users.findByEmailIgnoreCase(normalized);
        if (existing.isPresent()) {
            if (existing.get().isActive() && existing.get().getRole() == UserRole.ADMIN) return;
            throw new IllegalStateException("Bootstrap email already exists as a non-admin or disabled account");
        }
        var admin = new CampusUser("CampusFlow", "Administrator", normalized, passwords.encode(password));
        admin.changeRole(UserRole.ADMIN);
        users.saveAndFlush(admin);
    }

    private CampusUser findActive(Long id) { return users.findById(id).filter(CampusUser::isActive).orElseThrow(this::notFound); }
    private UserResponse response(CampusUser u) { return new UserResponse(u.getId(), u.getFirstName(), u.getLastName(), u.getEmail(), u.getRole(), u.isActive()); }
    private void validatePassword(String password) {
        if (password == null || password.isBlank() || password.length() < 12 || password.getBytes(StandardCharsets.UTF_8).length > 72)
            throw new AccountException(HttpStatus.BAD_REQUEST, "Password must be at least 12 characters and at most 72 UTF-8 bytes");
    }
    private AccountException duplicate() { return new AccountException(HttpStatus.CONFLICT, "Email already registered"); }
    private AccountException notFound() { return new AccountException(HttpStatus.NOT_FOUND, "User not found"); }
    private AccountException badLogin() { return new AccountException(HttpStatus.UNAUTHORIZED, "Invalid email or password"); }
}
JAVA
cat > "$j/user/AuthController.java" <<'JAVA'
package com.campusflow.backend.user;
import com.campusflow.backend.user.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/auth")
public class AuthController {
    private final AccountService accounts;
    public AuthController(AccountService accounts) { this.accounts = accounts; }
    @PostMapping("/register")
    public ResponseEntity<UserResponse> register(@Valid @RequestBody RegisterRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).cacheControl(CacheControl.noStore()).body(accounts.register(request));
    }
    @PostMapping("/login")
    public ResponseEntity<AuthResponse> login(@Valid @RequestBody LoginRequest request) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(accounts.login(request));
    }
}
JAVA
cat > "$j/user/UserController.java" <<'JAVA'
package com.campusflow.backend.user;
import com.campusflow.backend.user.dto.*;
import jakarta.validation.Valid;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import java.util.List;

@RestController
@RequestMapping("/api/v1/users")
public class UserController {
    private final AccountService accounts;
    public UserController(AccountService accounts) { this.accounts = accounts; }
    @GetMapping("/me")
    public UserResponse me(@AuthenticationPrincipal Jwt jwt) { return accounts.me(Long.valueOf(jwt.getSubject())); }
    @PutMapping("/me")
    public UserResponse update(@AuthenticationPrincipal Jwt jwt, @Valid @RequestBody ProfileRequest request) {
        return accounts.updateProfile(Long.valueOf(jwt.getSubject()), request);
    }
    @GetMapping
    public List<UserResponse> list(@RequestParam(name="page",defaultValue="0") int page,
                                   @RequestParam(name="size",defaultValue="50") int size) { return accounts.list(page,size); }
    @PatchMapping("/{id}/role")
    public UserResponse role(@AuthenticationPrincipal Jwt jwt, @PathVariable("id") Long id, @Valid @RequestBody RoleRequest request) {
        return accounts.changeRole(Long.valueOf(jwt.getSubject()), id, request.role());
    }
}
JAVA
cat > "$j/user/AccountExceptionHandler.java" <<'JAVA'
package com.campusflow.backend.user;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.*;
@RestControllerAdvice(assignableTypes={AuthController.class, UserController.class})
public class AccountExceptionHandler {
    @ExceptionHandler(AccountException.class)
    public ProblemDetail handle(AccountException e) { return ProblemDetail.forStatusAndDetail(e.status(), e.getMessage()); }
}
JAVA
cat > "$j/security/AdminBootstrap.java" <<'JAVA'
package com.campusflow.backend.security;
import com.campusflow.backend.user.AccountService;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.boot.ApplicationRunner;
import org.springframework.boot.autoconfigure.condition.ConditionalOnProperty;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
@Configuration
public class AdminBootstrap {
    @Bean
    @ConditionalOnProperty(name="campusflow.admin.bootstrap", havingValue="true")
    ApplicationRunner bootstrapAdmin(AccountService accounts,
        @Value("${CAMPUSFLOW_ADMIN_EMAIL}") String email,
        @Value("${CAMPUSFLOW_ADMIN_PASSWORD}") String password) {
        return args -> accounts.bootstrapAdmin(email, password);
    }
}
JAVA
cat > "$t/SecurityApiIntegrationTest.java" <<'JAVA'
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
JAVA
cat > "$stage/docs/auth-api.md" <<'DOC'
# CampusFlow authentication API

Local base URL: http://127.0.0.1:8080/api/v1. Use HTTPS for all non-local traffic.
Human clients use `Authorization: Bearer <accessToken>`. Gateways continue to use
`X-API-Key` on the two telemetry endpoints; JWT is not a substitute for a device key.

| Method | Path | Access |
|---|---|---|
| POST | /auth/register | Public; always STUDENT |
| POST | /auth/login | Public |
| GET | /users/me | Signed-in user |
| PUT | /users/me | Signed-in user; firstName, lastName only |
| GET | /users?page=0&size=50 | ADMIN |
| PATCH | /users/{id}/role | ADMIN; cannot change own role |
| GET | /facilities, /facilities/{id}, /facilities/{id}/occupancy, /facilities/{id}/history | STUDENT or ADMIN |
| POST/PUT/DELETE | /facilities, /facilities/{id} | ADMIN (implemented methods only) |
| GET/POST/PUT/DELETE | /devices, /devices/{id} | ADMIN (implemented methods only) |
| POST | /devices/{id}/heartbeat, /occupancy/events | Device API key |

Register body: `{"firstName":"Example","lastName":"Student","email":"student@example.test","password":"choose-a-long-password"}`.
Login body: `{"email":"student@example.test","password":"choose-a-long-password"}`.
Login returns `accessToken`, `tokenType` (Bearer), `expiresIn` (900 seconds) and `user`.
Password policy: minimum 12 characters, maximum 72 UTF-8 bytes (BCrypt limit).
401 means missing/invalid credentials; 403 means authenticated but insufficient permissions
(or a disabled device). User roles are looked up on each JWT-authenticated request.
No refresh tokens yet: sign in again after expiration. Logout is client-side token removal,
not server-side JWT revocation. An inactive account is rejected immediately on new requests.

## Local administrator setup

No default admin account or password. Bootstrap explicitly from the terminal:

```bash
export CAMPUSFLOW_ADMIN_BOOTSTRAP=true
read -rp 'Admin email: ' CAMPUSFLOW_ADMIN_EMAIL
read -rsp 'Admin password (12+ characters): ' CAMPUSFLOW_ADMIN_PASSWORD; echo
export CAMPUSFLOW_ADMIN_EMAIL CAMPUSFLOW_ADMIN_PASSWORD
./scripts/campusflow-security.sh --run-local
# After stopping the app, remove bootstrap variables from the shell:
unset CAMPUSFLOW_ADMIN_BOOTSTRAP CAMPUSFLOW_ADMIN_EMAIL CAMPUSFLOW_ADMIN_PASSWORD
```

Only creates a new administrator or leaves an existing active administrator unchanged;
never upgrades an existing student or resets an existing admin password. Keep bootstrap off
for ordinary startup. The script creates a signing secret in ~/.config/campusflow/jwt-secret
(0600), unless CAMPUSFLOW_JWT_SECRET is already exported. To start manually afterward,
export CAMPUSFLOW_JWT_SECRET="$(cat ~/.config/campusflow/jwt-secret)" and DB_PASSWORD first.
Keep this key outside Git; rotating it invalidates issued JWTs. Tests use an unrelated fixed
fixture key. Do not deploy the test signing key.

CORS defaults to localhost/127.0.0.1 port 5173. Configure CAMPUSFLOW_CORS_ORIGINS as an
explicit comma-separated list when integrating the frontend. No wildcard origins or cookies.
Future endpoints are denied until explicitly authorized. Login rate limiting, email
verification, password reset and production HTTPS setup remain outstanding.
DOC
python3 - "$stage" <<'PY'
import sys, re
from pathlib import Path
stage=Path(sys.argv[1]); base=Path('src/main/java/com/campusflow/backend'); patches={}
def read(p):
    if not p.is_file() or p.is_symlink(): raise SystemExit(f'Expected regular file: {p}')
    return p.read_text()
def replace(p, old, new):
    p=Path(p); data=patches.get(p,read(p))
    if new in data: return
    if data.count(old)!=1: raise SystemExit(f'Unexpected existing code in {p}: {old[:80]}')
    patches[p]=data.replace(old,new,1)
p=base/'user/CampusUser.java'
replace(p,'    public void deactivate() { active = false; }','''    public void deactivate() { active = false; }
    public void updateProfile(String firstName, String lastName) {
        this.firstName = Objects.requireNonNull(firstName);
        this.lastName = Objects.requireNonNull(lastName);
    }''')
p=Path('build.gradle'); data=read(p)
block='''
// CampusFlow security batch: versions managed by Spring Boot.
dependencies {
    implementation 'org.springframework.boot:spring-boot-starter-security'
    implementation 'org.springframework.security:spring-security-oauth2-resource-server'
    implementation 'org.springframework.security:spring-security-oauth2-jose'
}
tasks.named('test') {
    // Public, test-only key: never used for application startup.
    environment 'CAMPUSFLOW_JWT_SECRET', 'dGVzdC1vbmx5LWNhbXB1c2Zsb3ctand0LWZpeHR1cmUta2V5LTAx'
    environment 'CAMPUSFLOW_ADMIN_BOOTSTRAP', 'false'
    environment 'CAMPUSFLOW_ADMIN_EMAIL', ''
    environment 'CAMPUSFLOW_ADMIN_PASSWORD', ''
}
'''
if block not in data:
    if '// CampusFlow security batch:' in data: raise SystemExit('Existing security Gradle block differs')
    patches[p]=data.rstrip()+'\n'+block
p=Path('src/test/java/com/campusflow/backend/occupancy/OccupancyApiIntegrationTest.java')
replace(p,'    @Autowired OccupancyStateRepository states;','''    @Autowired OccupancyStateRepository states;
    @Autowired com.campusflow.backend.user.CampusUserRepository securityUsers;
    @Autowired com.campusflow.backend.security.JwtTokens securityTokens;
    @Autowired org.springframework.security.crypto.password.PasswordEncoder securityPasswords;
    private Long securityAdminId;
    private String securityAdminToken;''')
replace(p,'        facilityId = facilities.saveAndFlush(new Facility("Telemetry integration fixture", null,','''        var admin = new com.campusflow.backend.user.CampusUser("Telemetry", "Admin",
                UUID.randomUUID()+"@example.test", securityPasswords.encode(UUID.randomUUID().toString()));
        admin.changeRole(com.campusflow.backend.user.UserRole.ADMIN);
        admin = securityUsers.saveAndFlush(admin);
        securityAdminId = admin.getId();
        securityAdminToken = securityTokens.issue(admin);
        facilityId = facilities.saveAndFlush(new Facility("Telemetry integration fixture", null,''')
replace(p,'        if (facilityId == null) return;','''        if (securityAdminId != null) securityUsers.deleteById(securityAdminId);
        if (facilityId == null) return;''')
replace(p,'        if (credential != null) builder.header("X-API-Key", credential);','''        if (!path.equals("/occupancy/events") && !path.endsWith("/heartbeat"))
            builder.header("Authorization", "Bearer " + securityAdminToken);
        if (credential != null) builder.header("X-API-Key", credential);''')
p=Path('docs/telemetry-api.md')
if p.is_file():
    replace(p,'Do not expose these endpoints on a public network yet: human-user JWT and\nadministrator authorization are not implemented. Use HTTPS for remote traffic.',
        'Human-user JWT and administrator authorization are enforced; see auth-api.md.\nUse HTTPS for remote traffic; keep the local demo private until deployment is secured.')
    replace(p,'| None for local development | 200 |','| Human JWT | 200 |')
    replace(p,'| None for local development | 200, paginated |','| Human JWT | 200, paginated |')
    replace(p,'Public reads of missing/disabled facilities return 404.','Authenticated reads of missing/disabled facilities return 404.')
    replace(p,'1. Create an active facility with `POST /facilities`.','1. Sign in as an administrator and use a Bearer JWT to create an active facility with `POST /facilities`.')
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
printf '\nSecurity files ready. No Flyway migrations modified.\n'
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
printf '\nRunning all tests on campusflow_test (expected 42 tests)...\n'
./gradlew clean build
python3 - <<'PY'
from pathlib import Path
import xml.etree.ElementTree as ET
files=list(Path('build/test-results/test').glob('TEST-*.xml'))
keys=['tests','failures','errors','skipped']; totals={k:0 for k in keys}
for f in sorted(files):
    r=ET.parse(f).getroot(); counts={k:int(r.get(k,0)) for k in keys}
    for k in keys: totals[k]+=counts[k]
    print(r.get('name').split('.')[-1],counts)
print('TOTAL:',totals)
if totals['tests']<42 or any(totals[k] for k in keys[1:]): raise SystemExit('Expected at least 42 passing tests; inspect reports.')
PY
if [[ "$mode" == --run-local ]]; then
    if [[ -z "${CAMPUSFLOW_JWT_SECRET:-}" ]]; then
        keyfile="$HOME/.config/campusflow/jwt-secret"
        (umask 077; mkdir -p "$(dirname "$keyfile")"; if [[ ! -e "$keyfile" ]]; then python3 -c 'import secrets,base64; print(base64.b64encode(secrets.token_bytes(32)).decode())' > "$keyfile"; fi)
        [[ -f "$keyfile" && ! -L "$keyfile" ]] || fail 'Invalid local JWT key file'
        chmod 600 "$keyfile"
        CAMPUSFLOW_JWT_SECRET=$(cat "$keyfile")
    fi
    [[ "$CAMPUSFLOW_JWT_SECRET" != 'dGVzdC1vbmx5LWNhbXB1c2Zsb3ctand0LWZpeHR1cmUta2V5LTAx' ]] || fail 'The test-only JWT signing key must not be used for development startup.'
    export CAMPUSFLOW_JWT_SECRET
    export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow
    export SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
    printf '\nStarting CampusFlow on localhost. Ctrl+C to stop.\n'
    ./gradlew bootRun --args='--server.address=127.0.0.1'
else
    printf '\nAll tests passed. Development database untouched. See docs/auth-api.md for admin setup.\n'
fi
