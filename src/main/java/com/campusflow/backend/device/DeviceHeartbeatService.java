package com.campusflow.backend.device;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

@Service
public class DeviceHeartbeatService {
    private final DeviceAccess access;

    public DeviceHeartbeatService(DeviceAccess access) { this.access = access; }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public void heartbeat(Long id, String apiKey) {
        access.authenticateById(id, apiKey).markSeen();
    }
}
