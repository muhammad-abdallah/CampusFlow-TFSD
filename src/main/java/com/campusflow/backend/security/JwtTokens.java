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
