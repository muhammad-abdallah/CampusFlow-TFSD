package com.campusflow.backend.facility;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface FacilityRepository
        extends JpaRepository<Facility, Long> {

    List<Facility> findAllByActiveTrueOrderByIdAsc();

    Optional<Facility> findByIdAndActiveTrue(Long id);
}
