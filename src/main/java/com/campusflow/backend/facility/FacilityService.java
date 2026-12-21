
package com.campusflow.backend.facility;

import com.campusflow.backend.facility.dto.FacilityRequest;
import com.campusflow.backend.facility.dto.FacilityResponse;

import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.ZoneOffset;
import java.util.List;

@Service
@Transactional(readOnly = true)
public class FacilityService {

    private final FacilityRepository facilityRepository;

    public FacilityService(FacilityRepository facilityRepository) {
        this.facilityRepository = facilityRepository;
    }

    public List<FacilityResponse> getAllFacilities() {
        return facilityRepository
                .findAllByActiveTrueOrderByIdAsc()
                .stream()
                .map(this::toResponse)
                .toList();
    }

    public List<FacilityResponse> searchFacilities(String search, FacilityType type) {
        String term = search == null ? "" : search.strip().toLowerCase(java.util.Locale.ROOT);
        if (term.length() > 150) throw new IllegalArgumentException("Search text exceeds 150 characters");
        if (term.isEmpty() && type == null) return getAllFacilities();
        return facilityRepository.searchActive(term, type).stream().map(this::toResponse).toList();
    }

    public FacilityResponse getFacilityById(Long id) {
        return toResponse(findActiveFacility(id));
    }

    @Transactional
    public FacilityResponse createFacility(FacilityRequest request) {

        Facility facility = new Facility(
                request.name(),
                request.description(),
                request.type(),
                request.address(),
                request.capacity()
        );

        Facility savedFacility =
                facilityRepository.saveAndFlush(facility);

        return toResponse(savedFacility);
    }

    @Transactional
    public FacilityResponse updateFacility(
            Long id,
            FacilityRequest request
    ) {
        Facility facility = findActiveFacilityForUpdate(id);

        facility.updateDetails(
                request.name(),
                request.description(),
                request.type(),
                request.address(),
                request.capacity()
        );

        facilityRepository.flush();

        return toResponse(facility);
    }

    @Transactional
    public void deleteFacility(Long id) {
        Facility facility = findActiveFacilityForUpdate(id);
        facility.deactivate();
    }

    private Facility findActiveFacilityForUpdate(Long id) {
        return facilityRepository.findActiveByIdForUpdate(id)
                .orElseThrow(() -> new FacilityNotFoundException(id));
    }

    private Facility findActiveFacility(Long id) {
        return facilityRepository
                .findByIdAndActiveTrue(id)
                .orElseThrow(
                    () -> new FacilityNotFoundException(id)
                );
    }

    private FacilityResponse toResponse(Facility facility) {
        return new FacilityResponse(
                facility.getId(),
                facility.getName(),
                facility.getDescription(),
                facility.getType(),
                facility.getAddress(),
                facility.getCapacity(),
                facility.isActive(),
                facility.getCreatedAt().toInstant(ZoneOffset.UTC),
                facility.getUpdatedAt().toInstant(ZoneOffset.UTC)
        );
    }
}
