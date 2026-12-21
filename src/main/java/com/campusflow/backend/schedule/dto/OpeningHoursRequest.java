package com.campusflow.backend.schedule.dto;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;
import java.util.List;

public record OpeningHoursRequest(@NotNull @Size(max=70)
                                  List<@NotNull @Valid OpeningHoursInterval> hours) {}
