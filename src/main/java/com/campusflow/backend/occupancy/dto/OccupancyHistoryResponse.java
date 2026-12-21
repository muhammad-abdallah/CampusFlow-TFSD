package com.campusflow.backend.occupancy.dto;

import com.campusflow.backend.occupancy.OccupancyEventType;
import java.time.Instant;
import java.util.List;

public record OccupancyHistoryResponse(List<Entry> content, int page, int size,
        long totalElements, int totalPages) {
    public record Entry(String eventId, String deviceIdentifier, long sequenceNumber,
            OccupancyEventType eventType, int occupancy, Instant recordedAt, Instant receivedAt) {}
}
