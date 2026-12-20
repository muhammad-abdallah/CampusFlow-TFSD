
package com.campusflow.backend.facility;

public class FacilityNotFoundException extends RuntimeException {

    public FacilityNotFoundException(Long id) {
        super("Facility with ID " + id + " was not found");
    }
}
