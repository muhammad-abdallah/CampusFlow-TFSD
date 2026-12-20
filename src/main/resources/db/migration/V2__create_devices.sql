
CREATE TABLE devices (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    device_identifier VARCHAR(100) NOT NULL,
    facility_id BIGINT NOT NULL,
    name VARCHAR(100) NOT NULL,
    api_key_hash VARCHAR(255) NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    last_seen_at DATETIME(6),
    created_at DATETIME(6) NOT NULL,

    CONSTRAINT uk_device_identifier
        UNIQUE (device_identifier),

    CONSTRAINT fk_device_facility
        FOREIGN KEY (facility_id)
        REFERENCES facilities(id),

    INDEX idx_device_facility (facility_id)
);
