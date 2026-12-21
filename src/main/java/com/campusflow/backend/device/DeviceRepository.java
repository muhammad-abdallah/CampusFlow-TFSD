package com.campusflow.backend.device;

import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface DeviceRepository extends JpaRepository<Device, Long> {

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select d from Device d where d.id = :id")
    Optional<Device> findByIdForUpdate(@Param("id") Long id);

    @Query("select d.facility.id from Device d where d.id = :id")
    Optional<Long> findFacilityId(@Param("id") Long id);

    Optional<Device> findByDeviceIdentifier(String deviceIdentifier);

    boolean existsByDeviceIdentifier(String deviceIdentifier);

    List<Device> findAllByOrderByIdAsc();

    List<Device> findAllByFacilityId(Long facilityId);
}
