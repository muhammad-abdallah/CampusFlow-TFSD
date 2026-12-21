
package com.campusflow.backend.facility;

import com.campusflow.backend.facility.dto.FacilityRequest;
import com.campusflow.backend.facility.dto.FacilityResponse;

import jakarta.validation.Valid;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.net.URI;
import java.util.List;

@RestController
@RequestMapping("/api/v1/facilities")
public class FacilityController {

    private final FacilityService facilityService;

    public FacilityController(FacilityService facilityService) {
        this.facilityService = facilityService;
    }

    @GetMapping
    public List<FacilityResponse> getAllFacilities(
            @RequestParam(name = "search", required = false) String search,
            @RequestParam(name = "type", required = false) FacilityType type) {
        return facilityService.searchFacilities(search, type);
    }

    @GetMapping("/{id}")
    public FacilityResponse getFacilityById(
            @PathVariable Long id
    ) {
        return facilityService.getFacilityById(id);
    }

    @PostMapping
    public ResponseEntity<FacilityResponse> createFacility(
            @Valid @RequestBody FacilityRequest request
    ) {
        FacilityResponse created =
                facilityService.createFacility(request);

        URI location = URI.create(
                "/api/v1/facilities/" + created.id()
        );

        return ResponseEntity
                .created(location)
                .body(created);
    }

    @PutMapping("/{id}")
    public FacilityResponse updateFacility(
            @PathVariable Long id,
            @Valid @RequestBody FacilityRequest request
    ) {
        return facilityService.updateFacility(id, request);
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> deleteFacility(
            @PathVariable Long id
    ) {
        facilityService.deleteFacility(id);

        return ResponseEntity.noContent().build();
    }
}
