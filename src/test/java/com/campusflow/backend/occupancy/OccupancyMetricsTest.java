package com.campusflow.backend.occupancy;

import org.junit.jupiter.api.Test;
import static com.campusflow.backend.occupancy.dto.OccupancyResponse.CrowdLevel.*;
import static org.junit.jupiter.api.Assertions.*;

class OccupancyMetricsTest {
    @Test
    void exactThresholdsDefineCrowdLevels() {
        assertEquals(QUIET, OccupancyMetrics.calculate(49, 100).crowdLevel());
        assertEquals(MODERATE, OccupancyMetrics.calculate(50, 100).crowdLevel());
        assertEquals(MODERATE, OccupancyMetrics.calculate(79, 100).crowdLevel());
        assertEquals(BUSY, OccupancyMetrics.calculate(80, 100).crowdLevel());
        assertEquals(BUSY, OccupancyMetrics.calculate(99, 100).crowdLevel());
        assertEquals(FULL, OccupancyMetrics.calculate(100, 100).crowdLevel());
        assertEquals(OVERCROWDED, OccupancyMetrics.calculate(101, 100).crowdLevel());
    }

    @Test
    void availabilityClampsAndPercentageRoundsWithoutOverflow() {
        assertEquals(0, OccupancyMetrics.calculate(120, 100).availableCapacity());
        assertEquals(120.0, OccupancyMetrics.calculate(120, 100).percentage());
        assertEquals(33.33, OccupancyMetrics.calculate(1, 3).percentage(), 0.00001);
        assertEquals(100.0, OccupancyMetrics.calculate(Integer.MAX_VALUE, Integer.MAX_VALUE).percentage());
    }

    @Test
    void rejectsImpossibleInputs() {
        assertThrows(IllegalArgumentException.class, () -> OccupancyMetrics.calculate(-1, 100));
        assertThrows(IllegalArgumentException.class, () -> OccupancyMetrics.calculate(1, 0));
    }
}
