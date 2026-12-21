package com.campusflow.backend.device.dto;

import jakarta.validation.constraints.*;

public record DeviceRequest(

        @NotBlank
        @Size(max = 100)
        String deviceIdentifier,

        @NotBlank
        @Size(max = 100)
        String name,

        @NotNull
        @Positive
        Long facilityId

) {
}
