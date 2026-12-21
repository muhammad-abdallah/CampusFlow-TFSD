package com.campusflow.backend.device;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/devices")
public class DeviceHeartbeatController {
    private final DeviceHeartbeatService service;

    public DeviceHeartbeatController(DeviceHeartbeatService service) { this.service = service; }

    @PostMapping("/{id}/heartbeat")
    public ResponseEntity<Void> heartbeat(@PathVariable("id") Long id,
            @RequestHeader(name = "X-API-Key", required = false) String apiKey) {
        service.heartbeat(id, apiKey);
        return ResponseEntity.noContent().build();
    }
}
