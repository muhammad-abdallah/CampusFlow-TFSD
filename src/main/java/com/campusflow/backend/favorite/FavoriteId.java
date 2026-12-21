package com.campusflow.backend.favorite;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;
import java.io.Serializable;
import java.util.Objects;

@Embeddable
public class FavoriteId implements Serializable {
    private static final long serialVersionUID = 1L;
    @Column(name = "user_id", nullable = false)
    private Long userId;
    @Column(name = "facility_id", nullable = false)
    private Long facilityId;

    protected FavoriteId() {}
    public FavoriteId(Long userId, Long facilityId) {
        this.userId = Objects.requireNonNull(userId);
        this.facilityId = Objects.requireNonNull(facilityId);
    }
    public Long getUserId() { return userId; }
    public Long getFacilityId() { return facilityId; }
    @Override public boolean equals(Object other) {
        if (this == other) return true;
        if (!(other instanceof FavoriteId id)) return false;
        return Objects.equals(userId, id.userId) && Objects.equals(facilityId, id.facilityId);
    }
    @Override public int hashCode() { return Objects.hash(userId, facilityId); }
}
