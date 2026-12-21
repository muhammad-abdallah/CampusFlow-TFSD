package com.campusflow.backend.measurement;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class MeasurementTypeTest {
    @Test
    void validatesTemperatureAndHumidityBoundaries() {
        assertTrue(MeasurementType.TEMPERATURE.accepts(-100));
        assertTrue(MeasurementType.TEMPERATURE.accepts(150));
        assertFalse(MeasurementType.TEMPERATURE.accepts(150.1));
        assertTrue(MeasurementType.HUMIDITY.accepts(0));
        assertTrue(MeasurementType.HUMIDITY.accepts(100));
        assertFalse(MeasurementType.HUMIDITY.accepts(100.1));
        assertFalse(MeasurementType.HUMIDITY.accepts(-0.1));
    }

    @Test
    void rejectsNonFiniteAndNegativeLightReadings() {
        for (MeasurementType type : MeasurementType.values()) {
            assertFalse(type.accepts(Double.NaN));
            assertFalse(type.accepts(Double.POSITIVE_INFINITY));
            assertFalse(type.accepts(Double.NEGATIVE_INFINITY));
        }
        assertFalse(MeasurementType.LIGHT_RAW.accepts(-1));
        assertFalse(MeasurementType.LIGHT_LUX.accepts(-1));
        assertEquals("lux", MeasurementType.LIGHT_LUX.unit());
    }
}
