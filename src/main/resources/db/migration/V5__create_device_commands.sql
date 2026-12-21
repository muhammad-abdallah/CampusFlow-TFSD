CREATE TABLE device_commands (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    device_id BIGINT NOT NULL,
    requested_by BIGINT NOT NULL,
    command_type VARCHAR(50) NOT NULL,
    payload JSON NOT NULL,
    status VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL DEFAULT 'PENDING',
    created_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),
    completed_at DATETIME(6),
    error_message VARCHAR(500),

    CONSTRAINT fk_command_device FOREIGN KEY (device_id) REFERENCES devices(id),
    CONSTRAINT fk_command_user FOREIGN KEY (requested_by) REFERENCES users(id),
    CONSTRAINT chk_command_status CHECK (status IN ('PENDING', 'SUCCESS', 'FAILED')),
    CONSTRAINT chk_command_completion CHECK (
        (status = 'PENDING' AND completed_at IS NULL) OR
        (status IN ('SUCCESS', 'FAILED') AND completed_at IS NOT NULL)
    ),
    INDEX idx_command_device_status (device_id, status, created_at, id)
) ENGINE=InnoDB;
