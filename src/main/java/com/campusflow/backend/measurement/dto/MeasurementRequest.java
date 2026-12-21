package com.campusflow.backend.measurement.dto;
import com.campusflow.backend.measurement.MeasurementType;
import jakarta.validation.constraints.*;
import java.time.Instant;
public record MeasurementRequest(@NotNull MeasurementType measurementType, @NotNull Double value,
        @NotBlank @Size(max=30) String unit, @NotNull Instant timestamp) {}
