package com.campusflow.backend.occupancy;

import com.campusflow.backend.occupancy.dto.OccupancyResponse.CrowdLevel;

import static com.campusflow.backend.occupancy.dto.OccupancyResponse.CrowdLevel.*;

record OccupancyMetrics(int availableCapacity, double percentage, CrowdLevel crowdLevel) {
    static OccupancyMetrics calculate(int count, int capacity) {
        if (count < 0 || capacity <= 0) {
            throw new IllegalArgumentException("Invalid count or capacity");
        }
        long scaled = 100L * count;
        CrowdLevel level = scaled < 50L * capacity ? QUIET
                : scaled < 80L * capacity ? MODERATE
                : count < capacity ? BUSY : count == capacity ? FULL : OVERCROWDED;
        double percentage = Math.round(100.0 * scaled / capacity) / 100.0;
        return new OccupancyMetrics(Math.max(0, capacity - count), percentage, level);
    }
}
