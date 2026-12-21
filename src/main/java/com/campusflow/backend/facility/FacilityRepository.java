package com.campusflow.backend.facility;

import org.springframework.data.jpa.repository.JpaRepository;

import java.util.List;
import java.util.Optional;

public interface FacilityRepository extends JpaRepository<Facility, Long> {
    @org.springframework.data.jpa.repository.Query("""
            select f from Facility f where f.active = true
              and (:type is null or f.type = :type)
              and (:search = '' or locate(:search, lower(f.name)) > 0
                   or locate(:search, lower(coalesce(f.description, ''))) > 0
                   or locate(:search, lower(f.address)) > 0)
            order by f.id asc
            """)
    List<Facility> searchActive(
            @org.springframework.data.repository.query.Param("search") String search,
            @org.springframework.data.repository.query.Param("type") FacilityType type);

    List<Facility> findAllByActiveTrueOrderByIdAsc();

    Optional<Facility> findByIdAndActiveTrue(Long id);
}
