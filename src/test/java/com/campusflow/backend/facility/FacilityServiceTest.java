
package com.campusflow.backend.facility;

import com.campusflow.backend.facility.dto.FacilityRequest;
import com.campusflow.backend.facility.dto.FacilityResponse;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;

import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.Optional;

import static org.junit.jupiter.api.Assertions.*;
import static org.mockito.Mockito.*;

@ExtendWith(MockitoExtension.class)
class FacilityServiceTest {

    @Mock
    private FacilityRepository facilityRepository;

    @InjectMocks
    private FacilityService facilityService;

    private Facility facility;
    private FacilityRequest request;

    @BeforeEach
    void setUp() {
        facility = new Facility(
                "CROUS Trefilerie",
                "University restaurant",
                FacilityType.RESTAURANT,
                "Saint-Etienne",
                150
        );

        facility.onCreate();

        request = new FacilityRequest(
                "CROUS Trefilerie",
                "University restaurant",
                FacilityType.RESTAURANT,
                "Saint-Etienne",
                200
        );
    }

    @Test
    void shouldRetrieveAllActiveFacilities() {
        when(facilityRepository
                .findAllByActiveTrueOrderByIdAsc())
                .thenReturn(List.of(facility));

        List<FacilityResponse> result =
                facilityService.getAllFacilities();

        assertEquals(1, result.size());
        assertEquals("CROUS Trefilerie",
                result.getFirst().name());
        assertEquals(150, result.getFirst().capacity());
    }

    @Test
    void shouldRetrieveFacilityById() {
        when(facilityRepository.findByIdAndActiveTrue(1L))
                .thenReturn(Optional.of(facility));

        FacilityResponse result =
                facilityService.getFacilityById(1L);

        assertEquals("CROUS Trefilerie", result.name());
        assertEquals(150, result.capacity());
    }

    @Test
    void shouldThrowExceptionWhenFacilityDoesNotExist() {
        when(facilityRepository.findByIdAndActiveTrue(999L))
                .thenReturn(Optional.empty());

        assertThrows(
                FacilityNotFoundException.class,
                () -> facilityService.getFacilityById(999L)
        );
    }

    @Test
    void shouldCreateFacility() {
        when(facilityRepository.saveAndFlush(any(Facility.class)))
                .thenAnswer(invocation -> {
                    Facility saved = invocation.getArgument(0);
                    saved.onCreate();
                    return saved;
                });

        FacilityResponse result =
                facilityService.createFacility(request);

        assertEquals(200, result.capacity());
        assertTrue(result.active());

        verify(facilityRepository)
                .saveAndFlush(any(Facility.class));
    }

    @Test
    void shouldUpdateFacilityCapacity() {
        when(facilityRepository.findActiveByIdForUpdate(1L))
                .thenReturn(Optional.of(facility));

        FacilityResponse result =
                facilityService.updateFacility(1L, request);

        assertEquals(200, result.capacity());
        assertEquals(200, facility.getCapacity());

        verify(facilityRepository).flush();
    }

    @Test
    void shouldSoftDeleteFacility() {
        when(facilityRepository.findActiveByIdForUpdate(1L))
                .thenReturn(Optional.of(facility));

        facilityService.deleteFacility(1L);

        assertFalse(facility.isActive());

        verify(facilityRepository, never())
                .delete(any(Facility.class));

        verify(facilityRepository, never())
                .deleteById(anyLong());
    }

    @Test
    void shouldRejectNegativeCapacity() {
        assertThrows(
                IllegalArgumentException.class,
                () -> new Facility(
                        "Invalid facility",
                        null,
                        FacilityType.LIBRARY,
                        "Saint-Etienne",
                        -50
                )
        );
    }
}
