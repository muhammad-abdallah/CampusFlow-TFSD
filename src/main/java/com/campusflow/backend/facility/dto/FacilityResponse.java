package com.campusflow.backend.facility.dto;

import com.campusflow.backend.facility.FacilityType;

import java.time.Instant;

public record FacilityResponse(
        Long id,
        String name,
        String description,
        FacilityType type,
        String address,
        int capacity,
        boolean active,
        Instant createdAt,
        Instant updatedAt
) {
}
