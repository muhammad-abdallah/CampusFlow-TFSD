package com.campusflow.backend.schedule.dto;
import java.util.List;

public record OpeningHoursResponse(Long facilityId, String timeZone,
                                   boolean configured, Boolean openNow,
                                   List<OpeningHoursInterval> hours) {}
