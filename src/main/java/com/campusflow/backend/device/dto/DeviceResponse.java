package com.campusflow.backend.device.dto;

import com.campusflow.backend.device.DeviceStatus;

import java.time.Instant;

public record DeviceResponse(
        Long id,
        String deviceIdentifier,
        String name,
        Long facilityId,
        String facilityName,
        boolean active,
        DeviceStatus status,
        Instant lastSeenAt,
        Instant createdAt
) {
}
