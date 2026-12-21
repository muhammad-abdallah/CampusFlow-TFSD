package com.campusflow.backend.measurement;

import jakarta.persistence.*;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.device.Device;
import java.time.LocalDateTime;
import java.util.Objects;

@Entity
@Table(name = "sensor_measurements")
public class SensorMeasurement {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "device_id", nullable = false)
    private Device device;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false)
    private Facility facility;
    @Column(name = "measurement_type", nullable = false, length = 50)
    private String measurementType;
    @Column(name = "measurement_value", nullable = false)
    private double measurementValue;
    @Column(nullable = false, length = 30)
    private String unit;
    @Column(name = "recorded_at", nullable = false)
    private LocalDateTime recordedAt;

    protected SensorMeasurement() {}

    public SensorMeasurement(Device device, String measurementType, double measurementValue, String unit, LocalDateTime recordedAt) {
        if (!Double.isFinite(measurementValue)) throw new IllegalArgumentException("Measurement must be finite");
        this.device = Objects.requireNonNull(device);
        this.facility = device.getFacility();
        this.measurementType = Objects.requireNonNull(measurementType);
        this.measurementValue = measurementValue;
        this.unit = Objects.requireNonNull(unit);
        this.recordedAt = Objects.requireNonNull(recordedAt);
    }



    public Long getId() { return id; }
    public Device getDevice() { return device; }
    public Facility getFacility() { return facility; }
    public String getMeasurementType() { return measurementType; }
    public double getMeasurementValue() { return measurementValue; }
    public String getUnit() { return unit; }
    public LocalDateTime getRecordedAt() { return recordedAt; }
}
