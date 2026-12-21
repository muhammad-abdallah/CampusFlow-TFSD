package com.campusflow.backend.device.dto;

import jakarta.validation.constraints.*;

public record DeviceUpdateRequest(

        @NotBlank
        @Size(max = 100)
        String name

) {
}
