package com.campusflow.backend.facility.dto;

import com.campusflow.backend.facility.FacilityType;
import jakarta.validation.constraints.*;

public record FacilityRequest(

        @NotBlank
        @Size(max = 150)
        String name,

        String description,

        @NotNull
        FacilityType type,

        @NotBlank
        @Size(max = 255)
        String address,

        @NotNull
        @Positive
        Integer capacity

) {
}
