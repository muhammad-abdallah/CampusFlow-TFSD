package com.campusflow.backend.device;

public class DeviceNotFoundException extends RuntimeException {

    public DeviceNotFoundException(Long id) {
        super("Device with ID " + id + " was not found");
    }
}
