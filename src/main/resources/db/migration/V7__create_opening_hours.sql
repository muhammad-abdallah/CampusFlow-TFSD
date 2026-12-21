-- ISO weekdays: Monday=1, Sunday=7. A closing time earlier than opening
-- means the interval ends the following day. No row means closed that day.
CREATE TABLE opening_hours (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    facility_id BIGINT NOT NULL,
    day_of_week TINYINT NOT NULL,
    opening_time TIME NOT NULL,
    closing_time TIME NOT NULL,

    CONSTRAINT fk_hours_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    CONSTRAINT uk_hours_facility_day_start UNIQUE (facility_id, day_of_week, opening_time),
    CONSTRAINT chk_hours_day CHECK (day_of_week BETWEEN 1 AND 7),
    CONSTRAINT chk_hours_clock CHECK (
        TIME_TO_SEC(opening_time) BETWEEN 0 AND 86399 AND
        TIME_TO_SEC(closing_time) BETWEEN 0 AND 86399 AND
        opening_time <> closing_time
    )
) ENGINE=InnoDB;
