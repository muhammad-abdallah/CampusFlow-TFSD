package com.campusflow.backend.device;

import com.campusflow.backend.device.dto.*;
import com.campusflow.backend.facility.*;

import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.util.List;

@Service
@Transactional(readOnly = true)
public class DeviceService {

    private final DeviceRepository deviceRepository;
    private final FacilityRepository facilityRepository;
    private final long offlineAfterSeconds;

    public DeviceService(
            DeviceRepository deviceRepository,
            FacilityRepository facilityRepository,
            @Value("${campusflow.devices.offline-after-seconds:60}")
            long offlineAfterSeconds
    ) {
        this.deviceRepository = deviceRepository;
        this.facilityRepository = facilityRepository;
        this.offlineAfterSeconds = offlineAfterSeconds;
    }

    public List<DeviceResponse> getAllDevices() {
        return deviceRepository.findAllByOrderByIdAsc()
                .stream()
                .map(this::toResponse)
                .toList();
    }

    public DeviceResponse getDeviceById(Long id) {
        return toResponse(findDevice(id));
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public DeviceRegistrationResponse registerDevice(
            DeviceRequest request
    ) {
        String identifier = request.deviceIdentifier().strip();

        if (deviceRepository.existsByDeviceIdentifier(identifier)) {
            throw new DeviceConflictException(
                    "Device identifier already exists"
            );
        }

        Facility facility = facilityRepository
                .findActiveByIdForUpdate(request.facilityId())
                .orElseThrow(() ->
                        new FacilityNotFoundException(request.facilityId())
                );

        String apiKey = DeviceCredentials.generate();

        Device device = new Device(
                identifier,
                facility,
                request.name().strip(),
                DeviceCredentials.hash(apiKey)
        );

        try {
            Device saved = deviceRepository.saveAndFlush(device);

            return new DeviceRegistrationResponse(
                    toResponse(saved),
                    apiKey
            );
        } catch (DataIntegrityViolationException exception) {
            throw new DeviceConflictException(
                    "Device registration conflicts with existing data"
            );
        }
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public DeviceResponse updateDevice(
            Long id,
            DeviceUpdateRequest request
    ) {
        Device device = findDeviceForUpdate(id);

        if (!device.isActive() || !device.getFacility().isActive()) {
            throw new DeviceConflictException(
                    "Cannot update a disabled device"
            );
        }

        device.rename(request.name().strip());

        return toResponse(device);
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public void deleteDevice(Long id) {
        Device device = findDeviceForUpdate(id);
        device.deactivate();
    }

    private Device findDeviceForUpdate(Long id) {
        Long facilityId = deviceRepository.findFacilityId(id)
                .orElseThrow(() -> new DeviceNotFoundException(id));
        // Match DeviceAccess: lock the facility before locking any device.
        facilityRepository.findByIdForUpdate(facilityId)
                .orElseThrow(() -> new FacilityNotFoundException(facilityId));
        return deviceRepository.findByIdForUpdate(id)
                .orElseThrow(() -> new DeviceNotFoundException(id));
    }

    private Device findDevice(Long id) {
        return deviceRepository.findById(id)
                .orElseThrow(() -> new DeviceNotFoundException(id));
    }

    private DeviceStatus determineStatus(Device device) {

        if (!device.isActive() || !device.getFacility().isActive()) {
            return DeviceStatus.DISABLED;
        }

        if (device.getLastSeenAt() == null) {
            return DeviceStatus.NEVER_CONNECTED;
        }

        LocalDateTime now = LocalDateTime.now(ZoneOffset.UTC);

        if (now.isAfter(
                device.getLastSeenAt().plusSeconds(offlineAfterSeconds)
        )) {
            return DeviceStatus.OFFLINE;
        }

        return DeviceStatus.ONLINE;
    }

    private DeviceResponse toResponse(Device device) {
        return new DeviceResponse(
                device.getId(),
                device.getDeviceIdentifier(),
                device.getName(),
                device.getFacility().getId(),
                device.getFacility().getName(),
                device.isActive(),
                determineStatus(device),
                device.getLastSeenAt() == null
                        ? null
                        : device.getLastSeenAt().toInstant(ZoneOffset.UTC),
                device.getCreatedAt().toInstant(ZoneOffset.UTC)
        );
    }
}
