package com.campusflow.backend.analytics;

import org.junit.jupiter.api.Test;
import java.util.Arrays;
import java.util.List;
import static org.junit.jupiter.api.Assertions.*;

class PredictionModelTest {
    @Test
    void needsAtLeastTwoComparableWeeks() {
        assertNull(PredictionModel.estimateFromWeeklyMeans(List.of()));
        assertNull(PredictionModel.estimateFromWeeklyMeans(Arrays.asList(10.0, null, null)));
    }

    @Test
    void equallyWeightsWeeksAndDoesNotTreatMissingWeekAsZero() {
        assertEquals(50.0, PredictionModel.estimateFromWeeklyMeans(Arrays.asList(20.0, null, 80.0)), 0.00001);
        assertEquals(0.0, PredictionModel.estimateFromWeeklyMeans(List.of(0.0, 0.0)), 0.00001);
        assertEquals(1.67, PredictionModel.estimateFromWeeklyMeans(List.of(1.0, 2.0, 2.0)), 0.00001);
    }
}
