
package com.campusflow.backend.facility;

import com.campusflow.backend.facility.dto.FacilityRequest;
import com.campusflow.backend.facility.dto.FacilityResponse;

import jakarta.persistence.EntityManager;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.annotation.Transactional;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
@Transactional
class FacilityIntegrationTest {

    @Autowired
    private FacilityService facilityService;

    @Autowired
    private FacilityRepository facilityRepository;

    @Autowired
    private EntityManager entityManager;

    @Test
    void shouldPersistUpdateAndSoftDeleteFacility() {

        FacilityRequest request = new FacilityRequest(
                "Test Library",
                "Integration test facility",
                FacilityType.LIBRARY,
                "Saint-Etienne",
                100
        );

        // Create
        FacilityResponse created =
                facilityService.createFacility(request);

        Long id = created.id();

        assertNotNull(id);
        assertEquals(100, created.capacity());

        entityManager.flush();
        entityManager.clear();

        // Retrieve
        FacilityResponse retrieved =
                facilityService.getFacilityById(id);

        assertEquals("Test Library", retrieved.name());

        // Update
        FacilityRequest updatedRequest = new FacilityRequest(
                "Test Library",
                "Updated description",
                FacilityType.LIBRARY,
                "Saint-Etienne",
                200
        );

        facilityService.updateFacility(id, updatedRequest);

        entityManager.flush();
        entityManager.clear();

        FacilityResponse updated =
                facilityService.getFacilityById(id);

        assertEquals(200, updated.capacity());

        // Soft delete
        facilityService.deleteFacility(id);

        entityManager.flush();
        entityManager.clear();

        Facility deleted = facilityRepository
                .findById(id)
                .orElseThrow();

        assertFalse(deleted.isActive());

        assertTrue(facilityRepository
                .findByIdAndActiveTrue(id)
                .isEmpty());
    }
}
