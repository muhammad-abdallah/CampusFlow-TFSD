package com.campusflow.backend.device;

import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.facility.Facility;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.stereotype.Component;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;

import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.*;

/** Authentication and consistent facility-then-device locking for telemetry writes. */
@Component
@Transactional(propagation = Propagation.MANDATORY)
public class DeviceAccess {
    private final EntityManager em;

    public DeviceAccess(EntityManager em) { this.em = em; }

    public Device authenticateByIdentifier(String identifier, String apiKey) {
        requireKey(apiKey);
        List<Object[]> rows = em.createQuery(
                "select d.id, d.facility.id from Device d where d.deviceIdentifier = :identifier",
                Object[].class).setParameter("identifier", identifier).getResultList();
        return authenticate(rows, apiKey);
    }

    public Device authenticateById(Long id, String apiKey) {
        requireKey(apiKey);
        List<Object[]> rows = em.createQuery(
                "select d.id, d.facility.id from Device d where d.id = :id",
                Object[].class).setParameter("id", id).getResultList();
        return authenticate(rows, apiKey);
    }

    private Device authenticate(List<Object[]> rows, String key) {
        if (rows.isEmpty()) throw invalidCredentials();
        Object[] row = rows.getFirst();
        // Lock even before a current occupancy row exists: one writer per facility.
        Facility facility = em.find(Facility.class, (Long) row[1], LockModeType.PESSIMISTIC_WRITE);
        Device device = em.find(Device.class, (Long) row[0], LockModeType.PESSIMISTIC_WRITE);
        if (facility == null || device == null || !DeviceCredentials.matches(key, device.getApiKeyHash())) {
            throw invalidCredentials();
        }
        if (!device.isActive() || !facility.isActive()) {
            throw new TelemetryException(FORBIDDEN, "Device or facility is disabled");
        }
        return device;
    }

    private void requireKey(String key) {
        // Generated keys are exactly 43 URL-safe base64 characters.
        if (key == null || !key.matches("[A-Za-z0-9_-]{43}")) throw invalidCredentials();
    }

    private TelemetryException invalidCredentials() {
        return new TelemetryException(UNAUTHENTICATED, "Invalid or missing device credentials");
    }
}
