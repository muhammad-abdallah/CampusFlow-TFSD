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
    SecurityFilterChain apiSecurity(HttpSecurity http, CampusUserRepository users,
            @Value("${CAMPUSFLOW_DOCS_ENABLED:false}") boolean docsEnabled,
            @Value("${CAMPUSFLOW_METRICS_ENABLED:false}") boolean metricsEnabled) throws Exception {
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
                        .requestMatchers(HttpMethod.GET, "/v3/api-docs", "/v3/api-docs/**", "/v3/api-docs.yaml",
                                "/swagger-ui.html", "/swagger-ui/**")
                        .access((authentication, context) -> new org.springframework.security.authorization.AuthorizationDecision(docsEnabled))
                        .requestMatchers(HttpMethod.GET, "/actuator/health").permitAll()
                        .requestMatchers(HttpMethod.GET, "/metrics")
                        .access((authentication, context) ->
                                new org.springframework.security.authorization.AuthorizationDecision(metricsEnabled))
                        .requestMatchers(HttpMethod.POST, "/api/v1/auth/register", "/api/v1/auth/login").permitAll()
                        // These two endpoints authenticate X-API-Key inside DeviceAccess.
                        .requestMatchers(HttpMethod.POST, "/api/v1/occupancy/events", "/api/v1/devices/{id}/heartbeat").permitAll()
                        // Device routes authenticate inside DeviceAccess (no human JWT required).
                        .requestMatchers(HttpMethod.GET, "/api/v1/devices/{id}/commands/pending").permitAll()
                        .requestMatchers(HttpMethod.PATCH, "/api/v1/devices/{id}/commands/{commandId}").permitAll()
                        .requestMatchers(HttpMethod.POST, "/api/v1/devices/{id}/measurements").permitAll()
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/measurements").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.POST, "/api/v1/devices/{id}/commands").hasRole("ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/devices/{id}/commands", "/api/v1/devices/{id}/commands/{commandId}").hasRole("ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/statistics", "/api/v1/facilities/{id}/predictions", "/api/v1/notifications", "/api/v1/users/me/notification-preferences").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.PATCH, "/api/v1/notifications/{id}/read").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.PUT, "/api/v1/users/me/notification-preferences").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.GET, "/api/v1/facilities/{id}/opening-hours", "/api/v1/favorites").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.PUT, "/api/v1/facilities/{id}/opening-hours").hasRole("ADMIN")
                        .requestMatchers(HttpMethod.PUT, "/api/v1/favorites/{facilityId}").hasAnyRole("STUDENT", "ADMIN")
                        .requestMatchers(HttpMethod.DELETE, "/api/v1/favorites/{facilityId}").hasAnyRole("STUDENT", "ADMIN")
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
