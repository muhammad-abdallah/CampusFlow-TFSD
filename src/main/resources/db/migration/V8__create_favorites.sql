CREATE TABLE favorites (
    user_id BIGINT NOT NULL,
    facility_id BIGINT NOT NULL,
    created_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),

    PRIMARY KEY (user_id, facility_id),
    CONSTRAINT fk_favorite_user FOREIGN KEY (user_id) REFERENCES users(id),
    CONSTRAINT fk_favorite_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    INDEX idx_favorite_facility (facility_id)
) ENGINE=InnoDB;
