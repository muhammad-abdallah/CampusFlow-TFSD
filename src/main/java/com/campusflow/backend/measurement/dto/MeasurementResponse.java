package com.campusflow.backend.measurement.dto;
import java.time.Instant;
public record MeasurementResponse(Long id,Long deviceId,Long facilityId,String measurementType,
        double value,String unit,Instant timestamp) {}
