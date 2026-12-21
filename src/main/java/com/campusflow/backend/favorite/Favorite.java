package com.campusflow.backend.favorite;

import jakarta.persistence.*;
import com.campusflow.backend.user.CampusUser;
import com.campusflow.backend.facility.Facility;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

@Entity
@Table(name = "favorites")
public class Favorite {

    @EmbeddedId
    private FavoriteId id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false, insertable = false, updatable = false)
    private CampusUser user;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false, insertable = false, updatable = false)
    private Facility facility;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;

    protected Favorite() {}

    public Favorite(CampusUser user, Facility facility) {
        this.user = Objects.requireNonNull(user);
        this.facility = Objects.requireNonNull(facility);
        this.id = new FavoriteId(user.getId(), facility.getId());
    }

    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public FavoriteId getId() { return id; }
    public CampusUser getUser() { return user; }
    public Facility getFacility() { return facility; }
    public LocalDateTime getCreatedAt() { return createdAt; }
}
