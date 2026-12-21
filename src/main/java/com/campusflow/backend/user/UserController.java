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
