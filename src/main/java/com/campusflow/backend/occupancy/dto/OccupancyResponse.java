package com.campusflow.backend.occupancy.dto;

import java.time.Instant;

public record OccupancyResponse(
        Long facilityId,
        int capacity,
        Integer currentOccupancy,
        Integer availableCapacity,
        Double occupancyPercentage,
        CrowdLevel crowdLevel,
        Status status,
        Instant measuredAt,
        String sourceDeviceIdentifier) {
    public enum CrowdLevel { QUIET, MODERATE, BUSY, FULL, OVERCROWDED }
    public enum Status { UNKNOWN, LIVE, STALE }
}
