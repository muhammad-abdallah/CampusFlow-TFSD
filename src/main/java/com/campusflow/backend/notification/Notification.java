package com.campusflow.backend.notification;

import jakarta.persistence.*;
import com.campusflow.backend.user.CampusUser;
import com.campusflow.backend.facility.Facility;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

@Entity
@Table(name = "notifications")
public class Notification {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private CampusUser user;
    @ManyToOne(fetch = FetchType.LAZY, optional = true)
    @JoinColumn(name = "facility_id", nullable = true)
    private Facility facility;
    @Column(name = "notification_type", nullable = false, length = 50)
    private String notificationType;
    @Column(nullable = false, length = 150)
    private String title;
    @Column(nullable = false, length = 1000)
    private String message;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;
    @Column(name = "read_at")
    private LocalDateTime readAt;

    protected Notification() {}

    public Notification(CampusUser user, Facility facility, String notificationType, String title, String message) {
        this.user = Objects.requireNonNull(user);
        this.facility = facility;
        this.notificationType = Objects.requireNonNull(notificationType);
        this.title = Objects.requireNonNull(title);
        this.message = Objects.requireNonNull(message);
    }

    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    public void markRead() { if (readAt == null) readAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public Long getId() { return id; }
    public CampusUser getUser() { return user; }
    public Facility getFacility() { return facility; }
    public String getNotificationType() { return notificationType; }
    public String getTitle() { return title; }
    public String getMessage() { return message; }
    public LocalDateTime getCreatedAt() { return createdAt; }
    public LocalDateTime getReadAt() { return readAt; }
}
