-- A composite foreign key ensures that a device belongs to the event's facility.
ALTER TABLE devices
    ADD CONSTRAINT uk_device_id_facility UNIQUE (id, facility_id);

CREATE TABLE occupancy_events (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    event_id CHAR(36) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    device_id BIGINT NOT NULL,
    facility_id BIGINT NOT NULL,
    sequence_number BIGINT NOT NULL,
    event_type VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL,
    occupancy INT NOT NULL,
    recorded_at DATETIME(6) NOT NULL,
    received_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),

    CONSTRAINT uk_occupancy_event_id UNIQUE (event_id),
    CONSTRAINT uk_occupancy_device_sequence UNIQUE (device_id, sequence_number),
    CONSTRAINT fk_event_device_facility FOREIGN KEY (device_id, facility_id)
        REFERENCES devices(id, facility_id),
    CONSTRAINT fk_event_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    CONSTRAINT chk_event_sequence CHECK (sequence_number >= 0),
    CONSTRAINT chk_event_occupancy CHECK (occupancy >= 0),
    CONSTRAINT chk_event_type CHECK (event_type IN ('ENTER', 'EXIT', 'SNAPSHOT')),
    INDEX idx_event_facility_time (facility_id, recorded_at, id)
) ENGINE=InnoDB;

-- No state row means UNKNOWN, not zero. One current state per facility.
CREATE TABLE occupancy_states (
    facility_id BIGINT PRIMARY KEY,
    source_device_id BIGINT NOT NULL,
    current_occupancy INT NOT NULL,
    last_sequence_number BIGINT NOT NULL,
    measured_at DATETIME(6) NOT NULL,
    updated_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),

    CONSTRAINT fk_state_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    CONSTRAINT fk_state_device_facility FOREIGN KEY (source_device_id, facility_id)
        REFERENCES devices(id, facility_id),
    CONSTRAINT chk_state_occupancy CHECK (current_occupancy >= 0),
    CONSTRAINT chk_state_sequence CHECK (last_sequence_number >= 0)
) ENGINE=InnoDB;
