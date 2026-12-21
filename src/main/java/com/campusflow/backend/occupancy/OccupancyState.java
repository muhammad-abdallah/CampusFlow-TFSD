package com.campusflow.backend.occupancy;

import jakarta.persistence.*;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.device.Device;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

@Entity
@Table(name = "occupancy_states")
public class OccupancyState {

    @Id
    private Long facilityId;
    @MapsId
    @OneToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false)
    private Facility facility;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "source_device_id", nullable = false)
    private Device sourceDevice;
    @Column(name = "current_occupancy", nullable = false)
    private int currentOccupancy;
    @Column(name = "last_sequence_number", nullable = false)
    private long lastSequenceNumber;
    @Column(name = "measured_at", nullable = false)
    private LocalDateTime measuredAt;
    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt;

    protected OccupancyState() {}

    public OccupancyState(Device sourceDevice, int currentOccupancy, long lastSequenceNumber, LocalDateTime measuredAt) {
        this.facility = Objects.requireNonNull(sourceDevice).getFacility();
        this.sourceDevice = sourceDevice;
        updateReading(currentOccupancy, lastSequenceNumber, measuredAt);
    }

    public void updateReading(int occupancy, long sequenceNumber, LocalDateTime measuredAt) {
        if (occupancy < 0 || sequenceNumber < 0) throw new IllegalArgumentException("Negative sequence or occupancy");
        this.currentOccupancy = occupancy;
        this.lastSequenceNumber = sequenceNumber;
        this.measuredAt = Objects.requireNonNull(measuredAt).truncatedTo(ChronoUnit.MICROS);
        this.updatedAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS);
    }
    void replaceSource(Device replacement, int occupancy, long sequenceNumber, LocalDateTime measuredAt) {
        Objects.requireNonNull(replacement);
        if (sourceDevice.isActive() || !replacement.isActive()
                || !Objects.equals(facility.getId(), replacement.getFacility().getId())) {
            throw new IllegalArgumentException("Invalid occupancy source replacement");
        }
        this.sourceDevice = replacement;
        updateReading(occupancy, sequenceNumber, measuredAt);
    }

    // Sequence ordering, authoritative-device checks and concurrency belong in the occupancy service.

    public Long getFacilityId() { return facilityId; }
    public Facility getFacility() { return facility; }
    public Device getSourceDevice() { return sourceDevice; }
    public int getCurrentOccupancy() { return currentOccupancy; }
    public long getLastSequenceNumber() { return lastSequenceNumber; }
    public LocalDateTime getMeasuredAt() { return measuredAt; }
    public LocalDateTime getUpdatedAt() { return updatedAt; }
}
