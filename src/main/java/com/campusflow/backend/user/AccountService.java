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
