CREATE TABLE sensor_measurements (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    device_id BIGINT NOT NULL,
    facility_id BIGINT NOT NULL,
    measurement_type VARCHAR(50) NOT NULL,
    measurement_value DOUBLE NOT NULL,
    unit VARCHAR(30) NOT NULL,
    recorded_at DATETIME(6) NOT NULL,

    CONSTRAINT fk_measurement_device_facility FOREIGN KEY (device_id, facility_id)
        REFERENCES devices(id, facility_id),
    CONSTRAINT fk_measurement_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    INDEX idx_measurement_facility_time (facility_id, recorded_at, id),
    INDEX idx_measurement_device_type_time (device_id, measurement_type, recorded_at)
) ENGINE=InnoDB;
