CREATE TABLE notifications (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    user_id BIGINT NOT NULL,
    facility_id BIGINT,
    notification_type VARCHAR(50) NOT NULL,
    title VARCHAR(150) NOT NULL,
    message VARCHAR(1000) NOT NULL,
    created_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),
    read_at DATETIME(6),

    CONSTRAINT fk_notification_user FOREIGN KEY (user_id) REFERENCES users(id),
    CONSTRAINT fk_notification_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    INDEX idx_notification_user_time (user_id, created_at, id),
    INDEX idx_notification_user_unread (user_id, read_at)
) ENGINE=InnoDB;

CREATE TABLE notification_preferences (
    user_id BIGINT PRIMARY KEY,
    enabled BOOLEAN NOT NULL DEFAULT TRUE,
    crowd_alerts_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    availability_alerts_enabled BOOLEAN NOT NULL DEFAULT TRUE,
    crowd_threshold_percent INT NOT NULL DEFAULT 80,

    CONSTRAINT fk_preferences_user FOREIGN KEY (user_id) REFERENCES users(id),
    CONSTRAINT chk_preferences_threshold CHECK (crowd_threshold_percent BETWEEN 1 AND 100)
) ENGINE=InnoDB;
