package com.campusflow.backend.device;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface DeviceRepository extends JpaRepository<Device, Long> {

    @org.springframework.data.jpa.repository.Lock(jakarta.persistence.LockModeType.PESSIMISTIC_WRITE)
    @org.springframework.data.jpa.repository.Query("select d from Device d where d.id = :id")
    Optional<Device> findByIdForUpdate(@org.springframework.data.repository.query.Param("id") Long id);

    Optional<Device> findByDeviceIdentifier(String deviceIdentifier);

    boolean existsByDeviceIdentifier(String deviceIdentifier);

    List<Device> findAllByOrderByIdAsc();

    List<Device> findAllByFacilityId(Long facilityId);
}
