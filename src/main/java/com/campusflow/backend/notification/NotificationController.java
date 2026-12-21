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
