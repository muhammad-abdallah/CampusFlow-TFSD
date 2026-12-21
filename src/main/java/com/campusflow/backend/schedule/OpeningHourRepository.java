package com.campusflow.backend.schedule;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface OpeningHourRepository extends JpaRepository<OpeningHour, Long> {
    List<OpeningHour> findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(Long facilityId);
}
