package com.campusflow.backend.notification;

import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.notification.dto.NotificationPreferencesRequest;
import com.campusflow.backend.user.CampusUser;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.web.server.ResponseStatusException;

import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.List;

@Service
@Transactional(readOnly = true)
public class NotificationService {
    private final NotificationRepository notifications;
    private final NotificationPreferenceRepository preferences;
    private final EntityManager em;

    public NotificationService(NotificationRepository notifications,
                               NotificationPreferenceRepository preferences,
                               EntityManager em) {
        this.notifications = notifications;
        this.preferences = preferences;
        this.em = em;
    }

    public record Preferences(boolean enabled, boolean crowdAlertsEnabled,
                              boolean availabilityAlertsEnabled, int crowdThresholdPercent) {}

    public record Entry(Long id, Long facilityId, String notificationType, String title,
                        String message, Instant createdAt, Instant readAt) {}

    public record Inbox(List<Entry> content, int page, int size, long totalElements,
                        int totalPages, long unreadCount) {}

    public Inbox list(Long id, int page, int size) {
        if (page < 0 || page > 1_000_000 || size < 1 || size > 100) {
            throw new IllegalArgumentException("Invalid page or size");
        }
        var result = notifications.findByUser_IdOrderByCreatedAtDescIdDesc(id, PageRequest.of(page, size));
        return new Inbox(result.getContent().stream().map(this::entry).toList(), page, size,
                result.getTotalElements(), result.getTotalPages(), notifications.countByUser_IdAndReadAtIsNull(id));
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public Entry read(Long userId, Long notificationId) {
        Notification notification = em.find(Notification.class, notificationId, LockModeType.PESSIMISTIC_WRITE);
        if (notification == null || !notification.getUser().getId().equals(userId)) {
            throw new ResponseStatusException(HttpStatus.NOT_FOUND, "Notification not found");
        }
        notification.markRead();
        return entry(notification);
    }

    public Preferences preferences(Long userId) {
        return preferences.findById(userId).map(this::view).orElse(defaults());
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public Preferences update(Long userId, NotificationPreferencesRequest request) {
        CampusUser user = em.find(CampusUser.class, userId, LockModeType.PESSIMISTIC_WRITE);
        if (user == null || !user.isActive()) {
            throw new ResponseStatusException(HttpStatus.FORBIDDEN, "Account disabled");
        }
        NotificationPreference preference = preferences.findById(userId).orElse(null);
        if (preference == null) {
            preference = new NotificationPreference(user);
            em.persist(preference);
        }
        preference.update(request.enabled(), request.crowdAlertsEnabled(), request.availabilityAlertsEnabled(),
                request.crowdThresholdPercent());
        return view(preference);
    }

    // Called only for a newly applied LIVE reading, inside the occupancy transaction.
    @Transactional(propagation = Propagation.MANDATORY)
    public void occupancyChanged(Facility facility, Integer previous, int current) {
        if (previous == null || previous == current) {
            return;
        }
        int capacity = facility.getCapacity();
        var users = em.createQuery("""
                select f.user from Favorite f
                where f.facility.id = :id and f.user.active = true
                order by f.user.id
                """, CampusUser.class).setParameter("id", facility.getId()).getResultList();
        for (CampusUser user : users) {
            Preferences preference = preferences(user.getId());
            if (!preference.enabled()) {
                continue;
            }
            if (preference.crowdAlertsEnabled() && NotificationRules.crossedCrowdThreshold(
                    previous, current, capacity, preference.crowdThresholdPercent())) {
                notifications.save(new Notification(user, facility, "CROWD_THRESHOLD", "Crowd alert",
                        facility.getName() + " reached your crowd threshold."));
            }
            if (preference.availabilityAlertsEnabled() && NotificationRules.becameAvailable(previous, current, capacity)) {
                notifications.save(new Notification(user, facility, "AVAILABILITY", "Places available",
                        facility.getName() + " has available places again."));
            }
        }
    }

    private Preferences defaults() {
        return new Preferences(true, true, true, 80);
    }

    private Preferences view(NotificationPreference preference) {
        return new Preferences(preference.isEnabled(), preference.isCrowdAlertsEnabled(),
                preference.isAvailabilityAlertsEnabled(), preference.getCrowdThresholdPercent());
    }

    private Entry entry(Notification notification) {
        return new Entry(notification.getId(), notification.getFacility() == null ? null : notification.getFacility().getId(),
                notification.getNotificationType(), notification.getTitle(), notification.getMessage(),
                instant(notification.getCreatedAt()), instant(notification.getReadAt()));
    }

    private static Instant instant(LocalDateTime time) {
        return time == null ? null : time.toInstant(ZoneOffset.UTC);
    }
}
