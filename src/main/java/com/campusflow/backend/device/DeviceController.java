package com.campusflow.backend.device;

import com.campusflow.backend.device.dto.*;

import jakarta.validation.Valid;

import org.springframework.http.CacheControl;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.net.URI;
import java.util.List;

@RestController
@RequestMapping("/api/v1/devices")
public class DeviceController {

    private final DeviceService deviceService;

    public DeviceController(DeviceService deviceService) {
        this.deviceService = deviceService;
    }

    @GetMapping
    public List<DeviceResponse> getAllDevices() {
        return deviceService.getAllDevices();
    }

    @GetMapping("/{id}")
    public DeviceResponse getDeviceById(@PathVariable Long id) {
        return deviceService.getDeviceById(id);
    }

    @PostMapping
    public ResponseEntity<DeviceRegistrationResponse> registerDevice(
            @Valid @RequestBody DeviceRequest request
    ) {
        DeviceRegistrationResponse registered =
                deviceService.registerDevice(request);

        URI location = URI.create(
                "/api/v1/devices/" + registered.device().id()
        );

        return ResponseEntity.created(location)
                .cacheControl(CacheControl.noStore())
                .body(registered);
    }

    @PutMapping("/{id}")
    public DeviceResponse updateDevice(
            @PathVariable Long id,
            @Valid @RequestBody DeviceUpdateRequest request
    ) {
        return deviceService.updateDevice(id, request);
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> deleteDevice(@PathVariable Long id) {
        deviceService.deleteDevice(id);

        return ResponseEntity.noContent().build();
    }
}
