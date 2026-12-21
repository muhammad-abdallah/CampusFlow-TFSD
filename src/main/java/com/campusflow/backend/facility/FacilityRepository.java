package com.campusflow.backend.facility;

import jakarta.persistence.LockModeType;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Lock;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;

import java.util.List;
import java.util.Optional;

public interface FacilityRepository extends JpaRepository<Facility, Long> {
    @Query("""
            select f from Facility f where f.active = true
              and (:type is null or f.type = :type)
              and (:search = '' or locate(:search, lower(f.name)) > 0
                   or locate(:search, lower(coalesce(f.description, ''))) > 0
                   or locate(:search, lower(f.address)) > 0)
            order by f.id asc
            """)
    List<Facility> searchActive(
            @Param("search") String search,
            @Param("type") FacilityType type);

    List<Facility> findAllByActiveTrueOrderByIdAsc();

    Optional<Facility> findByIdAndActiveTrue(Long id);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select f from Facility f where f.id = :id and f.active = true")
    Optional<Facility> findActiveByIdForUpdate(@Param("id") Long id);

    @Lock(LockModeType.PESSIMISTIC_WRITE)
    @Query("select f from Facility f where f.id = :id")
    Optional<Facility> findByIdForUpdate(@Param("id") Long id);
}
