package com.campusflow.backend.occupancy;

import jakarta.persistence.*;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.device.Device;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;
import java.util.Objects;
import java.util.UUID;

@Entity
@Table(name = "occupancy_events")
public class OccupancyEvent {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @JdbcTypeCode(SqlTypes.CHAR)
    @Column(name = "event_id", nullable = false, length = 36, unique = true, updatable = false)
    private String eventId;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "device_id", nullable = false)
    private Device device;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false)
    private Facility facility;
    @Column(name = "sequence_number", nullable = false)
    private long sequenceNumber;
    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.VARCHAR)
    @Column(name = "event_type", nullable = false, length = 20)
    private OccupancyEventType eventType;
    @Column(nullable = false)
    private int occupancy;
    @Column(name = "recorded_at", nullable = false)
    private LocalDateTime recordedAt;
    @Column(name = "received_at", nullable = false, updatable = false)
    private LocalDateTime receivedAt;

    protected OccupancyEvent() {}

    public OccupancyEvent(UUID eventId, Device device, long sequenceNumber, OccupancyEventType eventType, int occupancy, LocalDateTime recordedAt) {
        if (sequenceNumber < 0 || occupancy < 0) throw new IllegalArgumentException("Negative sequence or occupancy");
        this.eventId = Objects.requireNonNull(eventId).toString();
        this.device = Objects.requireNonNull(device);
        this.facility = device.getFacility();
        this.sequenceNumber = sequenceNumber;
        this.eventType = Objects.requireNonNull(eventType);
        this.occupancy = occupancy;
        this.recordedAt = Objects.requireNonNull(recordedAt).truncatedTo(ChronoUnit.MICROS);
    }

    @PrePersist
    protected void onCreate() { receivedAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public Long getId() { return id; }
    public String getEventId() { return eventId; }
    public Device getDevice() { return device; }
    public Facility getFacility() { return facility; }
    public long getSequenceNumber() { return sequenceNumber; }
    public OccupancyEventType getEventType() { return eventType; }
    public int getOccupancy() { return occupancy; }
    public LocalDateTime getRecordedAt() { return recordedAt; }
    public LocalDateTime getReceivedAt() { return receivedAt; }
}
