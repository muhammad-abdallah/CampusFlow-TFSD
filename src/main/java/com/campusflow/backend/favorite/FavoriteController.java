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
