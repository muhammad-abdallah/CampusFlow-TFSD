package com.campusflow.backend.notification;

import jakarta.persistence.*;
import com.campusflow.backend.user.CampusUser;
import java.util.Objects;

@Entity
@Table(name = "notification_preferences")
public class NotificationPreference {

    @Id
    private Long userId;
    @MapsId
    @OneToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private CampusUser user;
    @Column(nullable = false)
    private boolean enabled = true;
    @Column(name = "crowd_alerts_enabled", nullable = false)
    private boolean crowdAlertsEnabled = true;
    @Column(name = "availability_alerts_enabled", nullable = false)
    private boolean availabilityAlertsEnabled = true;
    @Column(name = "crowd_threshold_percent", nullable = false)
    private int crowdThresholdPercent = 80;

    protected NotificationPreference() {}

    public NotificationPreference(CampusUser user) {
        this.user = Objects.requireNonNull(user);
    }

    public void update(boolean enabled, boolean crowdAlertsEnabled, boolean availabilityAlertsEnabled, int threshold) {
        if (threshold < 1 || threshold > 100) throw new IllegalArgumentException("Threshold must be between 1 and 100");
        this.enabled = enabled;
        this.crowdAlertsEnabled = crowdAlertsEnabled;
        this.availabilityAlertsEnabled = availabilityAlertsEnabled;
        this.crowdThresholdPercent = threshold;
    }

    public Long getUserId() { return userId; }
    public CampusUser getUser() { return user; }
    public boolean isEnabled() { return enabled; }
    public boolean isCrowdAlertsEnabled() { return crowdAlertsEnabled; }
    public boolean isAvailabilityAlertsEnabled() { return availabilityAlertsEnabled; }
    public int getCrowdThresholdPercent() { return crowdThresholdPercent; }
}
