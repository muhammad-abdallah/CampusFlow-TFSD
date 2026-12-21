package com.campusflow.backend.device.dto;

public record DeviceRegistrationResponse(
        DeviceResponse device,
        String apiKey
) {
}
