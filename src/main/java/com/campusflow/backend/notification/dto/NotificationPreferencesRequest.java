package com.campusflow.backend.notification.dto;
import jakarta.validation.constraints.*;
public record NotificationPreferencesRequest(@NotNull Boolean enabled,@NotNull Boolean crowdAlertsEnabled,
        @NotNull Boolean availabilityAlertsEnabled,@NotNull @Min(1) @Max(100) Integer crowdThresholdPercent) {}
