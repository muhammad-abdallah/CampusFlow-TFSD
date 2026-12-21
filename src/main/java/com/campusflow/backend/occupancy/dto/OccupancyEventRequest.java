package com.campusflow.backend.occupancy.dto;

import com.campusflow.backend.occupancy.OccupancyEventType;
import jakarta.validation.constraints.*;
import java.time.Instant;
import java.util.UUID;

public record OccupancyEventRequest(
        @NotNull UUID eventId,
        @NotBlank @Size(max = 100) String deviceId,
        @NotNull @PositiveOrZero Long sequenceNumber,
        @NotNull OccupancyEventType eventType,
        @NotNull @PositiveOrZero Integer occupancy,
        @NotNull Instant timestamp) {}
