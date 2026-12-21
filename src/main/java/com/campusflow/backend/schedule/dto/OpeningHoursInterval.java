package com.campusflow.backend.schedule.dto;
import jakarta.validation.constraints.NotNull;
import java.time.DayOfWeek;
import java.time.LocalTime;

public record OpeningHoursInterval(@NotNull DayOfWeek dayOfWeek,
                                   @NotNull LocalTime openingTime,
                                   @NotNull LocalTime closingTime) {}
