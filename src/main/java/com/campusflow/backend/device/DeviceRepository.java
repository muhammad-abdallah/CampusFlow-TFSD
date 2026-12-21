package com.campusflow.backend.device;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface DeviceRepository extends JpaRepository<Device, Long> {

    Optional<Device> findByDeviceIdentifier(String deviceIdentifier);

    boolean existsByDeviceIdentifier(String deviceIdentifier);

    List<Device> findAllByOrderByIdAsc();

    List<Device> findAllByFacilityId(Long facilityId);
}
