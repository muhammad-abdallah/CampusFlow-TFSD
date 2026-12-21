package com.campusflow.backend.occupancy;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.Optional;
import java.time.LocalDateTime;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
public interface OccupancyEventRepository extends JpaRepository<OccupancyEvent, Long> {
    Optional<OccupancyEvent> findByEventId(String eventId);
    Optional<OccupancyEvent> findByDevice_IdAndSequenceNumber(Long deviceId, long sequenceNumber);
    Page<OccupancyEvent> findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(
            Long facilityId, LocalDateTime from, LocalDateTime to, Pageable pageable);
}
