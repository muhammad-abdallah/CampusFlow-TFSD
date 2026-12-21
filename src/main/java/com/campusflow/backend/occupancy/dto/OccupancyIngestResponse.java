package com.campusflow.backend.occupancy.dto;

import java.util.UUID;

public record OccupancyIngestResponse(UUID eventId, Outcome outcome, OccupancyResponse current) {
    public enum Outcome { APPLIED, HISTORICAL, DUPLICATE }
}
