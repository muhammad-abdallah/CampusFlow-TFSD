package com.campusflow.backend.measurement;

import org.springframework.data.jpa.repository.JpaRepository;
import java.time.LocalDateTime;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
public interface SensorMeasurementRepository extends JpaRepository<SensorMeasurement, Long> {
    Page<SensorMeasurement> findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(Long facilityId, LocalDateTime from, LocalDateTime to, Pageable pageable);
}
