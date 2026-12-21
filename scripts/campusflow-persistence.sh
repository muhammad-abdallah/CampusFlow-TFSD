#!/usr/bin/env bash
# CampusFlow: generate V2–V9, JPA mappings, repositories, and database tests.
# Run from the backend directory. Never rewrites existing migration files.
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: bash campusflow-persistence.sh [--generate-only | --apply-dev]
  (default)        Generate migrations and persistence classes; run ./gradlew clean build on campusflow_test.
  --generate-only  Generate SQL and Java files without running Gradle or connecting to MariaDB.
  --apply-dev      Generate, test, then start Spring Boot on localhost:8080
                   to apply the verified migrations to campusflow. Ctrl+C to stop.
Run from ~/Universite/CPS2/Semestre-1/CampusFlow/backend.
Requires existing V1, working Gradle wrapper, and (except generate-only) local
MariaDB databases campusflow and campusflow_test with campusflow_app access.
EOF
}
fail() { printf 'ERROR: %s\n' "$*" >&2; exit 1; }
mode="${1:-test}"
[[ $# -le 1 ]] || { usage; exit 1; }
case "$mode" in
    -h|--help) usage; exit 0 ;;
    test|--generate-only|--apply-dev) ;;
    *) usage; exit 1 ;;
esac

migration_dir=src/main/resources/db/migration
test_dir=src/test/java/com/campusflow/backend/database
[[ -f build.gradle && -x gradlew && -f "$migration_dir/V1__create_facilities.sql" ]] \
    || fail 'Run this script from the CampusFlow backend directory containing V1 and gradlew.'

# The existing Gradle test task overrides DB_URL with TEST_DB_URL.
# Require that setup before executing any tests; do not silently alter build.gradle.
if [[ "$mode" != --generate-only ]]; then
    grep -q 'TEST_DB_URL' build.gradle || fail 'Expected TEST_DB_URL in build.gradle (the isolated test database setup).'
fi

stage=$(mktemp -d)
trap 'rm -rf -- "$stage"' EXIT

cat > "$stage/V2__create_devices.sql" <<'SQL'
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
SQL

cat > "$stage/V3__create_occupancy.sql" <<'SQL'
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
SQL

cat > "$stage/V4__create_users.sql" <<'SQL'
CREATE TABLE users (
    id BIGINT AUTO_INCREMENT PRIMARY KEY,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NOT NULL,
    email VARCHAR(254) COLLATE utf8mb4_unicode_ci NOT NULL,
    password_hash VARCHAR(255) NOT NULL,
    role VARCHAR(20) CHARACTER SET ascii COLLATE ascii_bin NOT NULL DEFAULT 'STUDENT',
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),
    updated_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),

    CONSTRAINT uk_user_email UNIQUE (email),
    CONSTRAINT chk_user_role CHECK (role IN ('STUDENT', 'ADMIN'))
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4 COLLATE=utf8mb4_unicode_ci;
SQL

cat > "$stage/V5__create_device_commands.sql" <<'SQL'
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
SQL

cat > "$stage/V6__create_sensor_measurements.sql" <<'SQL'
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
SQL

cat > "$stage/V7__create_opening_hours.sql" <<'SQL'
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
SQL

cat > "$stage/V8__create_favorites.sql" <<'SQL'
CREATE TABLE favorites (
    user_id BIGINT NOT NULL,
    facility_id BIGINT NOT NULL,
    created_at DATETIME(6) NOT NULL DEFAULT (UTC_TIMESTAMP(6)),

    PRIMARY KEY (user_id, facility_id),
    CONSTRAINT fk_favorite_user FOREIGN KEY (user_id) REFERENCES users(id),
    CONSTRAINT fk_favorite_facility FOREIGN KEY (facility_id) REFERENCES facilities(id),
    INDEX idx_favorite_facility (facility_id)
) ENGINE=InnoDB;
SQL

cat > "$stage/V9__create_notifications.sql" <<'SQL'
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
SQL

cat > "$stage/DatabaseSchemaIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.database;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.annotation.Transactional;

import java.util.List;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
@Transactional
class DatabaseSchemaIntegrationTest {

    @Autowired
    private JdbcTemplate jdbc;

    private long facility;
    private long otherFacility;
    private long device;
    private long user;
    private String email;

    @BeforeEach
    void setUp() {
        // Never insert fixtures into the development database.
        assertEquals("campusflow_test", jdbc.queryForObject("SELECT DATABASE()", String.class));
        facility = createFacility("Database test facility");
        otherFacility = createFacility("Other test facility");
        jdbc.update("""
                INSERT INTO devices (device_identifier, facility_id, name, api_key_hash, created_at)
                VALUES (?, ?, 'Test device', ?, UTC_TIMESTAMP(6))
                """, UUID.randomUUID().toString(), facility, "0".repeat(64));
        device = lastId();
        email = UUID.randomUUID() + "@example.invalid";
        jdbc.update("""
                INSERT INTO users (first_name, last_name, email, password_hash, role)
                VALUES ('Test', 'User', ?, 'fixture-not-a-real-password', 'ADMIN')
                """, email);
        user = lastId();
    }

    @Test
    void shouldApplyAllMigrationsAndCreateAllTables() {
        List<String> tables = jdbc.queryForList("""
                SELECT table_name FROM information_schema.tables
                WHERE table_schema = DATABASE()
                """, String.class);
        assertTrue(tables.containsAll(List.of(
                "facilities", "devices", "occupancy_events", "occupancy_states", "users",
                "device_commands", "sensor_measurements", "opening_hours", "favorites",
                "notifications", "notification_preferences", "flyway_schema_history")), tables.toString());
        List<String> versions = jdbc.queryForList("""
                SELECT version FROM flyway_schema_history WHERE success = 1
                """, String.class);
        assertTrue(versions.containsAll(List.of("1", "2", "3", "4", "5", "6", "7", "8", "9")),
                versions.toString());
    }

    @Test
    void shouldEnforceFacilityAndDeviceIntegrity() {
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO facilities (name, type, address, capacity, created_at, updated_at)
                VALUES ('Invalid', 'LIBRARY', 'Test', 0, UTC_TIMESTAMP(6), UTC_TIMESTAMP(6))
                """));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO devices (device_identifier, facility_id, name, api_key_hash, created_at)
                SELECT device_identifier, facility_id, name, api_key_hash, UTC_TIMESTAMP(6)
                FROM devices WHERE id = ?
                """, device));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO devices (device_identifier, facility_id, name, api_key_hash, created_at)
                VALUES (?, -1, 'Orphan', 'fixture', UTC_TIMESTAMP(6))
                """, UUID.randomUUID().toString()));
    }

    @Test
    void shouldPersistOccupancyAndRejectDuplicateOrInvalidEvents() {
        String eventId = UUID.randomUUID().toString();
        // Occupancy may exceed capacity; we must not discard overcrowding data.
        insertEvent(eventId, facility, 1, 150);
        assertEquals(150, jdbc.queryForObject(
                "SELECT occupancy FROM occupancy_events WHERE event_id = ?", Integer.class, eventId));
        assertThrows(DataIntegrityViolationException.class, () -> insertEvent(eventId, facility, 2, 10));
        assertThrows(DataIntegrityViolationException.class, () -> insertEvent(UUID.randomUUID().toString(), facility, 1, 10));
        assertThrows(DataIntegrityViolationException.class, () -> insertEvent(UUID.randomUUID().toString(), facility, 3, -1));
        assertThrows(DataIntegrityViolationException.class, () -> insertEvent(UUID.randomUUID().toString(), facility, -1, 10));
        assertThrows(DataIntegrityViolationException.class, () -> insertEvent(UUID.randomUUID().toString(), otherFacility, 4, 10));
    }

    @Test
    void shouldAllowOnlyOneCurrentStatePerFacilityAndRequireMatchingDevice() {
        assertEquals(0, jdbc.queryForObject(
                "SELECT COUNT(*) FROM occupancy_states WHERE facility_id = ?", Integer.class, facility));
        insertState(facility, 20);
        assertEquals(20, jdbc.queryForObject(
                "SELECT current_occupancy FROM occupancy_states WHERE facility_id = ?", Integer.class, facility));
        assertThrows(DataIntegrityViolationException.class, () -> insertState(facility, 21));
        assertThrows(DataIntegrityViolationException.class, () -> insertState(otherFacility, 20));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "UPDATE occupancy_states SET current_occupancy = -1 WHERE facility_id = ?", facility));
    }

    @Test
    void shouldEnforceUniqueEmailAndAllowedRoles() {
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO users (first_name, last_name, email, password_hash)
                VALUES ('Test', 'Duplicate', ?, 'fixture')
                """, email.toUpperCase(java.util.Locale.ROOT)));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "UPDATE users SET role = 'SUPERUSER' WHERE id = ?", user));
        assertEquals("ADMIN", jdbc.queryForObject("SELECT role FROM users WHERE id = ?", String.class, user));
    }

    @Test
    void shouldPersistCommandsAndEnforceJsonAndCompletionRules() {
        jdbc.update("""
                INSERT INTO device_commands (device_id, requested_by, command_type, payload)
                VALUES (?, ?, 'SET_OCCUPANCY', '{"occupancy": 20}')
                """, device, user);
        long command = lastId();
        assertEquals("PENDING", jdbc.queryForObject(
                "SELECT status FROM device_commands WHERE id = ?", String.class, command));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "UPDATE device_commands SET status = 'SUCCESS' WHERE id = ?", command));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "UPDATE device_commands SET payload = 'invalid-json' WHERE id = ?", command));
        jdbc.update("UPDATE device_commands SET status = 'SUCCESS', completed_at = UTC_TIMESTAMP(6) WHERE id = ?", command);
        assertEquals("SUCCESS", jdbc.queryForObject(
                "SELECT status FROM device_commands WHERE id = ?", String.class, command));
    }

    @Test
    void shouldPersistSensorMeasurementsAndRejectWrongFacility() {
        insertMeasurement(facility);
        assertEquals(22.5, jdbc.queryForObject("""
                SELECT measurement_value FROM sensor_measurements WHERE id = ?
                """, Double.class, lastId()), 0.0001);
        assertThrows(DataIntegrityViolationException.class, () -> insertMeasurement(otherFacility));
    }

    @Test
    void shouldPersistOpeningHoursAndRejectInvalidWeekdaysAndIntervals() {
        jdbc.update("""
                INSERT INTO opening_hours (facility_id, day_of_week, opening_time, closing_time)
                VALUES (?, 1, '09:00:00', '18:00:00'), (?, 7, '22:00:00', '02:00:00')
                """, facility, facility);
        assertEquals(2, jdbc.queryForObject(
                "SELECT COUNT(*) FROM opening_hours WHERE facility_id = ?", Integer.class, facility));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO opening_hours (facility_id, day_of_week, opening_time, closing_time)
                VALUES (?, 8, '09:00:00', '18:00:00')
                """, facility));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO opening_hours (facility_id, day_of_week, opening_time, closing_time)
                VALUES (?, 2, '09:00:00', '09:00:00')
                """, facility));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update("""
                INSERT INTO opening_hours (facility_id, day_of_week, opening_time, closing_time)
                VALUES (?, 1, '09:00:00', '19:00:00')
                """, facility));
    }

    @Test
    void shouldPreventDuplicateFavoritesAndPreserveSoftDeletedFacility() {
        jdbc.update("INSERT INTO favorites (user_id, facility_id) VALUES (?, ?)", user, facility);
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "INSERT INTO favorites (user_id, facility_id) VALUES (?, ?)", user, facility));
        jdbc.update("UPDATE facilities SET active = FALSE WHERE id = ?", facility);
        assertEquals(1, jdbc.queryForObject("""
                SELECT COUNT(*) FROM favorites WHERE user_id = ? AND facility_id = ?
                """, Integer.class, user, facility));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "DELETE FROM facilities WHERE id = ?", facility));
    }

    @Test
    void shouldPersistNotificationsAndValidatePreferences() {
        jdbc.update("""
                INSERT INTO notifications (user_id, facility_id, notification_type, title, message)
                VALUES (?, ?, 'CROWD_THRESHOLD', 'Crowd alert', 'Test message')
                """, user, facility);
        long notification = lastId();
        assertEquals(1, jdbc.queryForObject("""
                SELECT COUNT(*) FROM notifications WHERE id = ? AND read_at IS NULL
                """, Integer.class, notification));
        jdbc.update("UPDATE notifications SET read_at = UTC_TIMESTAMP(6) WHERE id = ?", notification);
        assertEquals(1, jdbc.queryForObject("""
                SELECT COUNT(*) FROM notifications WHERE id = ? AND read_at IS NOT NULL
                """, Integer.class, notification));
        jdbc.update("INSERT INTO notification_preferences (user_id) VALUES (?)", user);
        assertEquals(80, jdbc.queryForObject("""
                SELECT crowd_threshold_percent FROM notification_preferences WHERE user_id = ?
                """, Integer.class, user));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "UPDATE notification_preferences SET crowd_threshold_percent = 101 WHERE user_id = ?", user));
        assertThrows(DataIntegrityViolationException.class, () -> jdbc.update(
                "INSERT INTO notification_preferences (user_id) VALUES (?)", user));
    }

    private long createFacility(String name) {
        jdbc.update("""
                INSERT INTO facilities (name, type, address, capacity, created_at, updated_at)
                VALUES (?, 'LIBRARY', 'Test address', 100, UTC_TIMESTAMP(6), UTC_TIMESTAMP(6))
                """, name);
        return lastId();
    }

    private long lastId() {
        return jdbc.queryForObject("SELECT LAST_INSERT_ID()", Long.class);
    }

    private void insertEvent(String eventId, long facilityId, long sequence, int occupancy) {
        jdbc.update("""
                INSERT INTO occupancy_events (event_id, device_id, facility_id, sequence_number,
                                              event_type, occupancy, recorded_at)
                VALUES (?, ?, ?, ?, 'SNAPSHOT', ?, UTC_TIMESTAMP(6))
                """, eventId, device, facilityId, sequence, occupancy);
    }

    private void insertState(long facilityId, int occupancy) {
        jdbc.update("""
                INSERT INTO occupancy_states (facility_id, source_device_id, current_occupancy,
                                              last_sequence_number, measured_at)
                VALUES (?, ?, ?, 1, UTC_TIMESTAMP(6))
                """, facilityId, device, occupancy);
    }

    private void insertMeasurement(long facilityId) {
        jdbc.update("""
                INSERT INTO sensor_measurements (device_id, facility_id, measurement_type,
                                                 measurement_value, unit, recorded_at)
                VALUES (?, ?, 'TEMPERATURE', 22.5, 'C', UTC_TIMESTAMP(6))
                """, device, facilityId);
    }
}
JAVA


# Stage Java persistence sources before any project files are written.
mkdir -p "$stage/java"
mkdir -p "$stage/java/src/main/java/com/campusflow/backend/facility"
cat > "$stage/java/src/main/java/com/campusflow/backend/facility/FacilityType.java" <<'JAVA'
package com.campusflow.backend.facility;

public enum FacilityType {
    RESTAURANT, LIBRARY, STUDY_ROOM, CAFETERIA, GYM, OTHER
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/facility"
cat > "$stage/java/src/main/java/com/campusflow/backend/facility/Facility.java" <<'JAVA'
package com.campusflow.backend.facility;

import jakarta.persistence.*;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;

@Entity
@Table(name = "facilities")
public class Facility {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @Column(nullable = false, length = 150)
    private String name;
    @Column(columnDefinition = "TEXT")
    private String description;
    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.VARCHAR)
    @Column(nullable = false, length = 30)
    private FacilityType type;
    @Column(nullable = false, length = 255)
    private String address;
    @Column(nullable = false)
    private int capacity;
    @Column(nullable = false)
    private boolean active = true;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;
    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt;

    protected Facility() {}

    public Facility(String name, String description, FacilityType type, String address, int capacity) {
        updateDetails(name, description, type, address, capacity);
    }

    public void updateDetails(String name, String description, FacilityType type, String address, int capacity) {
        if (capacity <= 0) throw new IllegalArgumentException("Facility capacity must be greater than zero");
        this.name = name;
        this.description = description;
        this.type = type;
        this.address = address;
        this.capacity = capacity;
    }
    public void deactivate() { active = false; }
    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); updatedAt = createdAt; }
    @PreUpdate
    protected void onUpdate() { updatedAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public Long getId() { return id; }
    public String getName() { return name; }
    public String getDescription() { return description; }
    public FacilityType getType() { return type; }
    public String getAddress() { return address; }
    public int getCapacity() { return capacity; }
    public boolean isActive() { return active; }
    public LocalDateTime getCreatedAt() { return createdAt; }
    public LocalDateTime getUpdatedAt() { return updatedAt; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/facility"
cat > "$stage/java/src/main/java/com/campusflow/backend/facility/FacilityRepository.java" <<'JAVA'
package com.campusflow.backend.facility;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
import java.util.Optional;
public interface FacilityRepository extends JpaRepository<Facility, Long> {
    List<Facility> findAllByActiveTrueOrderByIdAsc();
    Optional<Facility> findByIdAndActiveTrue(Long id);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/device"
cat > "$stage/java/src/main/java/com/campusflow/backend/device/Device.java" <<'JAVA'
package com.campusflow.backend.device;

import jakarta.persistence.*;
import com.campusflow.backend.facility.Facility;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;

@Entity
@Table(name = "devices")
public class Device {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @Column(name = "device_identifier", nullable = false, length = 100, unique = true)
    private String deviceIdentifier;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false)
    private Facility facility;
    @Column(nullable = false, length = 100)
    private String name;
    @Column(name = "api_key_hash", nullable = false, length = 255)
    private String apiKeyHash;
    @Column(nullable = false)
    private boolean active = true;
    @Column(name = "last_seen_at")
    private LocalDateTime lastSeenAt;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;

    protected Device() {}

    public Device(String deviceIdentifier, Facility facility, String name, String apiKeyHash) {
        this.deviceIdentifier = deviceIdentifier;
        this.facility = facility;
        this.name = name;
        this.apiKeyHash = apiKeyHash;
    }

    public void rename(String name) { this.name = name; }
    public void markSeen() { lastSeenAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    public void deactivate() { active = false; }
    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public Long getId() { return id; }
    public String getDeviceIdentifier() { return deviceIdentifier; }
    public Facility getFacility() { return facility; }
    public String getName() { return name; }
    public String getApiKeyHash() { return apiKeyHash; }
    public boolean isActive() { return active; }
    public LocalDateTime getLastSeenAt() { return lastSeenAt; }
    public LocalDateTime getCreatedAt() { return createdAt; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/device"
cat > "$stage/java/src/main/java/com/campusflow/backend/device/DeviceRepository.java" <<'JAVA'
package com.campusflow.backend.device;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
import java.util.Optional;
public interface DeviceRepository extends JpaRepository<Device, Long> {
    Optional<Device> findByDeviceIdentifier(String deviceIdentifier);
    boolean existsByDeviceIdentifier(String deviceIdentifier);
    List<Device> findAllByOrderByIdAsc();
    List<Device> findAllByFacilityId(Long facilityId);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/occupancy"
cat > "$stage/java/src/main/java/com/campusflow/backend/occupancy/OccupancyEventType.java" <<'JAVA'
package com.campusflow.backend.occupancy;

public enum OccupancyEventType {
    ENTER, EXIT, SNAPSHOT
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/occupancy"
cat > "$stage/java/src/main/java/com/campusflow/backend/occupancy/OccupancyEvent.java" <<'JAVA'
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
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/occupancy"
cat > "$stage/java/src/main/java/com/campusflow/backend/occupancy/OccupancyEventRepository.java" <<'JAVA'
package com.campusflow.backend.occupancy;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.Optional;
import java.time.LocalDateTime;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
public interface OccupancyEventRepository extends JpaRepository<OccupancyEvent, Long> {
    Optional<OccupancyEvent> findByEventId(String eventId);
    Optional<OccupancyEvent> findByDevice_IdAndSequenceNumber(Long deviceId, long sequenceNumber);
    Page<OccupancyEvent> findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(
            Long facilityId, LocalDateTime from, LocalDateTime to, Pageable pageable);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/occupancy"
cat > "$stage/java/src/main/java/com/campusflow/backend/occupancy/OccupancyState.java" <<'JAVA'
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
    // Sequence ordering, authoritative-device checks and concurrency belong in the occupancy service.

    public Long getFacilityId() { return facilityId; }
    public Facility getFacility() { return facility; }
    public Device getSourceDevice() { return sourceDevice; }
    public int getCurrentOccupancy() { return currentOccupancy; }
    public long getLastSequenceNumber() { return lastSequenceNumber; }
    public LocalDateTime getMeasuredAt() { return measuredAt; }
    public LocalDateTime getUpdatedAt() { return updatedAt; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/occupancy"
cat > "$stage/java/src/main/java/com/campusflow/backend/occupancy/OccupancyStateRepository.java" <<'JAVA'
package com.campusflow.backend.occupancy;

import org.springframework.data.jpa.repository.JpaRepository;

public interface OccupancyStateRepository extends JpaRepository<OccupancyState, Long> {

}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/user"
cat > "$stage/java/src/main/java/com/campusflow/backend/user/UserRole.java" <<'JAVA'
package com.campusflow.backend.user;

public enum UserRole {
    STUDENT, ADMIN
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/user"
cat > "$stage/java/src/main/java/com/campusflow/backend/user/CampusUser.java" <<'JAVA'
package com.campusflow.backend.user;

import jakarta.persistence.*;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;
import java.util.Locale;
import java.util.Objects;

@Entity
@Table(name = "users")
public class CampusUser {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @Column(name = "first_name", nullable = false, length = 100)
    private String firstName;
    @Column(name = "last_name", nullable = false, length = 100)
    private String lastName;
    @Column(nullable = false, length = 254, unique = true)
    private String email;
    @Column(name = "password_hash", nullable = false, length = 255)
    private String passwordHash;
    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.VARCHAR)
    @Column(name = "role", nullable = false, length = 20)
    private UserRole role = UserRole.STUDENT;
    @Column(nullable = false)
    private boolean active = true;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;
    @Column(name = "updated_at", nullable = false)
    private LocalDateTime updatedAt;

    protected CampusUser() {}

    public CampusUser(String firstName, String lastName, String email, String passwordHash) {
        this.firstName = Objects.requireNonNull(firstName);
        this.lastName = Objects.requireNonNull(lastName);
        this.email = Objects.requireNonNull(email).strip().toLowerCase(Locale.ROOT);
        this.passwordHash = Objects.requireNonNull(passwordHash);
    }

    // Pass a password hash, never a plaintext password. Authorization is enforced by the future service.
    public void changeRole(UserRole role) { this.role = Objects.requireNonNull(role); }
    public void deactivate() { active = false; }
    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); updatedAt = createdAt; }
    @PreUpdate
    protected void onUpdate() { updatedAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public Long getId() { return id; }
    public String getFirstName() { return firstName; }
    public String getLastName() { return lastName; }
    public String getEmail() { return email; }
    public String getPasswordHash() { return passwordHash; }
    public UserRole getRole() { return role; }
    public boolean isActive() { return active; }
    public LocalDateTime getCreatedAt() { return createdAt; }
    public LocalDateTime getUpdatedAt() { return updatedAt; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/user"
cat > "$stage/java/src/main/java/com/campusflow/backend/user/CampusUserRepository.java" <<'JAVA'
package com.campusflow.backend.user;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.Optional;
public interface CampusUserRepository extends JpaRepository<CampusUser, Long> {
    Optional<CampusUser> findByEmailIgnoreCase(String email);
    boolean existsByEmailIgnoreCase(String email);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/command"
cat > "$stage/java/src/main/java/com/campusflow/backend/command/CommandStatus.java" <<'JAVA'
package com.campusflow.backend.command;

public enum CommandStatus {
    PENDING, SUCCESS, FAILED
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/command"
cat > "$stage/java/src/main/java/com/campusflow/backend/command/DeviceCommand.java" <<'JAVA'
package com.campusflow.backend.command;

import jakarta.persistence.*;
import com.campusflow.backend.device.Device;
import com.campusflow.backend.user.CampusUser;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;
import java.util.Objects;

@Entity
@Table(name = "device_commands")
public class DeviceCommand {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "device_id", nullable = false)
    private Device device;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "requested_by", nullable = false)
    private CampusUser requestedBy;
    @Column(name = "command_type", nullable = false, length = 50)
    private String commandType;
    @JdbcTypeCode(SqlTypes.LONGVARCHAR)
    @Column(nullable = false, columnDefinition = "LONGTEXT")
    private String payload;
    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.VARCHAR)
    @Column(name = "status", nullable = false, length = 20)
    private CommandStatus status = CommandStatus.PENDING;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;
    @Column(name = "completed_at")
    private LocalDateTime completedAt;
    @Column(name = "error_message", length = 500)
    private String errorMessage;

    protected DeviceCommand() {}

    public DeviceCommand(Device device, CampusUser requestedBy, String commandType, String payload) {
        this.device = Objects.requireNonNull(device);
        this.requestedBy = Objects.requireNonNull(requestedBy);
        this.commandType = Objects.requireNonNull(commandType);
        this.payload = Objects.requireNonNull(payload);
    }

    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    public void completeSuccessfully() { complete(CommandStatus.SUCCESS, null); }
    public void fail(String errorMessage) { complete(CommandStatus.FAILED, errorMessage); }
    private void complete(CommandStatus result, String message) {
        if (status != CommandStatus.PENDING) throw new IllegalStateException("Command already completed");
        if (message != null && message.length() > 500) throw new IllegalArgumentException("Error message too long");
        this.status = result;
        this.errorMessage = message;
        this.completedAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS);
    }

    public Long getId() { return id; }
    public Device getDevice() { return device; }
    public CampusUser getRequestedBy() { return requestedBy; }
    public String getCommandType() { return commandType; }
    public String getPayload() { return payload; }
    public CommandStatus getStatus() { return status; }
    public LocalDateTime getCreatedAt() { return createdAt; }
    public LocalDateTime getCompletedAt() { return completedAt; }
    public String getErrorMessage() { return errorMessage; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/command"
cat > "$stage/java/src/main/java/com/campusflow/backend/command/DeviceCommandRepository.java" <<'JAVA'
package com.campusflow.backend.command;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface DeviceCommandRepository extends JpaRepository<DeviceCommand, Long> {
    List<DeviceCommand> findByDevice_IdAndStatusOrderByCreatedAtAscIdAsc(Long deviceId, CommandStatus status);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/measurement"
cat > "$stage/java/src/main/java/com/campusflow/backend/measurement/SensorMeasurement.java" <<'JAVA'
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
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/measurement"
cat > "$stage/java/src/main/java/com/campusflow/backend/measurement/SensorMeasurementRepository.java" <<'JAVA'
package com.campusflow.backend.measurement;

import org.springframework.data.jpa.repository.JpaRepository;
import java.time.LocalDateTime;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
public interface SensorMeasurementRepository extends JpaRepository<SensorMeasurement, Long> {
    Page<SensorMeasurement> findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(Long facilityId, LocalDateTime from, LocalDateTime to, Pageable pageable);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/schedule"
cat > "$stage/java/src/main/java/com/campusflow/backend/schedule/OpeningHour.java" <<'JAVA'
package com.campusflow.backend.schedule;

import jakarta.persistence.*;
import com.campusflow.backend.facility.Facility;
import java.time.DayOfWeek;
import java.time.LocalTime;
import java.util.Objects;

@Entity
@Table(name = "opening_hours")
public class OpeningHour {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false)
    private Facility facility;
    @Column(name = "day_of_week", nullable = false)
    private byte dayOfWeek;
    @Column(name = "opening_time", nullable = false)
    private LocalTime openingTime;
    @Column(name = "closing_time", nullable = false)
    private LocalTime closingTime;

    protected OpeningHour() {}

    public OpeningHour(Facility facility, DayOfWeek dayOfWeek, LocalTime openingTime, LocalTime closingTime) {
        this.facility = Objects.requireNonNull(facility);
        this.dayOfWeek = (byte) Objects.requireNonNull(dayOfWeek).getValue();
        this.openingTime = Objects.requireNonNull(openingTime).withNano(0);
        this.closingTime = Objects.requireNonNull(closingTime).withNano(0);
        if (this.openingTime.equals(this.closingTime)) throw new IllegalArgumentException("Opening and closing times must differ");
    }

    public DayOfWeek weekday() { return DayOfWeek.of(dayOfWeek); }

    public Long getId() { return id; }
    public Facility getFacility() { return facility; }
    public byte getDayOfWeek() { return dayOfWeek; }
    public LocalTime getOpeningTime() { return openingTime; }
    public LocalTime getClosingTime() { return closingTime; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/schedule"
cat > "$stage/java/src/main/java/com/campusflow/backend/schedule/OpeningHourRepository.java" <<'JAVA'
package com.campusflow.backend.schedule;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface OpeningHourRepository extends JpaRepository<OpeningHour, Long> {
    List<OpeningHour> findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(Long facilityId);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/favorite"
cat > "$stage/java/src/main/java/com/campusflow/backend/favorite/FavoriteId.java" <<'JAVA'
package com.campusflow.backend.favorite;

import jakarta.persistence.Column;
import jakarta.persistence.Embeddable;
import java.io.Serializable;
import java.util.Objects;

@Embeddable
public class FavoriteId implements Serializable {
    private static final long serialVersionUID = 1L;
    @Column(name = "user_id", nullable = false)
    private Long userId;
    @Column(name = "facility_id", nullable = false)
    private Long facilityId;

    protected FavoriteId() {}
    public FavoriteId(Long userId, Long facilityId) {
        this.userId = Objects.requireNonNull(userId);
        this.facilityId = Objects.requireNonNull(facilityId);
    }
    public Long getUserId() { return userId; }
    public Long getFacilityId() { return facilityId; }
    @Override public boolean equals(Object other) {
        if (this == other) return true;
        if (!(other instanceof FavoriteId id)) return false;
        return Objects.equals(userId, id.userId) && Objects.equals(facilityId, id.facilityId);
    }
    @Override public int hashCode() { return Objects.hash(userId, facilityId); }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/favorite"
cat > "$stage/java/src/main/java/com/campusflow/backend/favorite/Favorite.java" <<'JAVA'
package com.campusflow.backend.favorite;

import jakarta.persistence.*;
import com.campusflow.backend.user.CampusUser;
import com.campusflow.backend.facility.Facility;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

@Entity
@Table(name = "favorites")
public class Favorite {

    @EmbeddedId
    private FavoriteId id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false, insertable = false, updatable = false)
    private CampusUser user;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "facility_id", nullable = false, insertable = false, updatable = false)
    private Facility facility;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;

    protected Favorite() {}

    public Favorite(CampusUser user, Facility facility) {
        this.user = Objects.requireNonNull(user);
        this.facility = Objects.requireNonNull(facility);
        this.id = new FavoriteId(user.getId(), facility.getId());
    }

    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public FavoriteId getId() { return id; }
    public CampusUser getUser() { return user; }
    public Facility getFacility() { return facility; }
    public LocalDateTime getCreatedAt() { return createdAt; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/favorite"
cat > "$stage/java/src/main/java/com/campusflow/backend/favorite/FavoriteRepository.java" <<'JAVA'
package com.campusflow.backend.favorite;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface FavoriteRepository extends JpaRepository<Favorite, FavoriteId> {
    List<Favorite> findById_UserIdOrderByCreatedAtDesc(Long userId);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/notification"
cat > "$stage/java/src/main/java/com/campusflow/backend/notification/Notification.java" <<'JAVA'
package com.campusflow.backend.notification;

import jakarta.persistence.*;
import com.campusflow.backend.user.CampusUser;
import com.campusflow.backend.facility.Facility;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

@Entity
@Table(name = "notifications")
public class Notification {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private CampusUser user;
    @ManyToOne(fetch = FetchType.LAZY, optional = true)
    @JoinColumn(name = "facility_id", nullable = true)
    private Facility facility;
    @Column(name = "notification_type", nullable = false, length = 50)
    private String notificationType;
    @Column(nullable = false, length = 150)
    private String title;
    @Column(nullable = false, length = 1000)
    private String message;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;
    @Column(name = "read_at")
    private LocalDateTime readAt;

    protected Notification() {}

    public Notification(CampusUser user, Facility facility, String notificationType, String title, String message) {
        this.user = Objects.requireNonNull(user);
        this.facility = facility;
        this.notificationType = Objects.requireNonNull(notificationType);
        this.title = Objects.requireNonNull(title);
        this.message = Objects.requireNonNull(message);
    }

    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    public void markRead() { if (readAt == null) readAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }

    public Long getId() { return id; }
    public CampusUser getUser() { return user; }
    public Facility getFacility() { return facility; }
    public String getNotificationType() { return notificationType; }
    public String getTitle() { return title; }
    public String getMessage() { return message; }
    public LocalDateTime getCreatedAt() { return createdAt; }
    public LocalDateTime getReadAt() { return readAt; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/notification"
cat > "$stage/java/src/main/java/com/campusflow/backend/notification/NotificationRepository.java" <<'JAVA'
package com.campusflow.backend.notification;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
public interface NotificationRepository extends JpaRepository<Notification, Long> {
    Page<Notification> findByUser_IdOrderByCreatedAtDescIdDesc(Long userId, Pageable pageable);
    long countByUser_IdAndReadAtIsNull(Long userId);
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/notification"
cat > "$stage/java/src/main/java/com/campusflow/backend/notification/NotificationPreference.java" <<'JAVA'
package com.campusflow.backend.notification;

import jakarta.persistence.*;
import com.campusflow.backend.user.CampusUser;
import java.util.Objects;

@Entity
@Table(name = "notification_preferences")
public class NotificationPreference {

    @Id
    private Long userId;
    @MapsId
    @OneToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "user_id", nullable = false)
    private CampusUser user;
    @Column(nullable = false)
    private boolean enabled = true;
    @Column(name = "crowd_alerts_enabled", nullable = false)
    private boolean crowdAlertsEnabled = true;
    @Column(name = "availability_alerts_enabled", nullable = false)
    private boolean availabilityAlertsEnabled = true;
    @Column(name = "crowd_threshold_percent", nullable = false)
    private int crowdThresholdPercent = 80;

    protected NotificationPreference() {}

    public NotificationPreference(CampusUser user) {
        this.user = Objects.requireNonNull(user);
    }

    public void update(boolean enabled, boolean crowdAlertsEnabled, boolean availabilityAlertsEnabled, int threshold) {
        if (threshold < 1 || threshold > 100) throw new IllegalArgumentException("Threshold must be between 1 and 100");
        this.enabled = enabled;
        this.crowdAlertsEnabled = crowdAlertsEnabled;
        this.availabilityAlertsEnabled = availabilityAlertsEnabled;
        this.crowdThresholdPercent = threshold;
    }

    public Long getUserId() { return userId; }
    public CampusUser getUser() { return user; }
    public boolean isEnabled() { return enabled; }
    public boolean isCrowdAlertsEnabled() { return crowdAlertsEnabled; }
    public boolean isAvailabilityAlertsEnabled() { return availabilityAlertsEnabled; }
    public int getCrowdThresholdPercent() { return crowdThresholdPercent; }
}
JAVA

mkdir -p "$stage/java/src/main/java/com/campusflow/backend/notification"
cat > "$stage/java/src/main/java/com/campusflow/backend/notification/NotificationPreferenceRepository.java" <<'JAVA'
package com.campusflow.backend.notification;

import org.springframework.data.jpa.repository.JpaRepository;

public interface NotificationPreferenceRepository extends JpaRepository<NotificationPreference, Long> {

}
JAVA

mkdir -p "$stage/java/src/test/java/com/campusflow/backend/database"
cat > "$stage/java/src/test/java/com/campusflow/backend/database/PersistenceMappingIntegrationTest.java" <<'JAVA'
package com.campusflow.backend.database;

import com.campusflow.backend.facility.*;
import com.campusflow.backend.device.*;
import com.campusflow.backend.occupancy.*;
import com.campusflow.backend.user.*;
import com.campusflow.backend.command.*;
import com.campusflow.backend.measurement.*;
import com.campusflow.backend.schedule.*;
import com.campusflow.backend.favorite.*;
import com.campusflow.backend.notification.*;

import jakarta.persistence.EntityManager;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.data.domain.PageRequest;
import org.springframework.transaction.annotation.Transactional;

import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.UUID;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
@Transactional
class PersistenceMappingIntegrationTest {
    @Autowired EntityManager em;
    @Autowired JdbcTemplate jdbc;
    @Autowired FacilityRepository facilities;
    @Autowired DeviceRepository devices;
    @Autowired OccupancyEventRepository events;
    @Autowired OccupancyStateRepository states;
    @Autowired CampusUserRepository users;
    @Autowired DeviceCommandRepository commands;
    @Autowired SensorMeasurementRepository measurements;
    @Autowired OpeningHourRepository hours;
    @Autowired FavoriteRepository favorites;
    @Autowired NotificationRepository notifications;
    @Autowired NotificationPreferenceRepository preferences;

    private Facility facility;
    private Device device;
    private CampusUser user;
    private final LocalDateTime now = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS);

    @BeforeEach
    void setup() {
        assertEquals("campusflow_test", jdbc.queryForObject("SELECT DATABASE()", String.class));
        facility = facilities.saveAndFlush(new Facility("Mapping test library", null, FacilityType.LIBRARY, "Test address", 100));
        device = devices.saveAndFlush(new Device(UUID.randomUUID().toString(), facility, "Test device", "0".repeat(64)));
        user = users.saveAndFlush(new CampusUser("Test", "User", UUID.randomUUID() + "@example.invalid", "fixture-not-a-real-password"));
    }

    @Test
    void occupancyEventAndStateRoundTrip() {
        UUID eventId = UUID.randomUUID();
        events.saveAndFlush(new OccupancyEvent(eventId, device, 1, OccupancyEventType.SNAPSHOT, 120, now));
        states.saveAndFlush(new OccupancyState(device, 120, 1, now));
        em.clear();
        OccupancyEvent stored = events.findByEventId(eventId.toString()).orElseThrow();
        assertEquals(120, stored.getOccupancy());
        assertEquals(OccupancyEventType.SNAPSHOT, stored.getEventType());
        assertEquals(facility.getId(), stored.getFacility().getId());
        assertEquals(device.getId(), stored.getDevice().getId());
        assertEquals(now, stored.getRecordedAt());
        assertEquals(stored.getId(), events.findByDevice_IdAndSequenceNumber(device.getId(), 1).orElseThrow().getId());
        OccupancyState state = states.findById(facility.getId()).orElseThrow();
        assertEquals(device.getId(), state.getSourceDevice().getId());
        assertEquals(120, state.getCurrentOccupancy());
        state.updateReading(119, 2, now.plusSeconds(1));
        em.flush(); em.clear();
        assertEquals(119, states.findById(facility.getId()).orElseThrow().getCurrentOccupancy());
    }

    @Test
    void userAndCommandRoundTrip() {
        user.changeRole(UserRole.ADMIN);
        DeviceCommand command = commands.saveAndFlush(new DeviceCommand(device, user, "SET_OCCUPANCY", "{\"occupancy\":20}"));
        Long commandId = command.getId();
        em.clear();
        CampusUser storedUser = users.findByEmailIgnoreCase(user.getEmail().toUpperCase(java.util.Locale.ROOT)).orElseThrow();
        assertEquals(UserRole.ADMIN, storedUser.getRole());
        DeviceCommand pending = commands.findByDevice_IdAndStatusOrderByCreatedAtAscIdAsc(device.getId(), CommandStatus.PENDING).getFirst();
        assertEquals(commandId, pending.getId());
        assertEquals("{\"occupancy\":20}", pending.getPayload());
        assertEquals(user.getId(), pending.getRequestedBy().getId());
        pending.completeSuccessfully();
        em.flush(); em.clear();
        DeviceCommand completed = commands.findById(commandId).orElseThrow();
        assertEquals(CommandStatus.SUCCESS, completed.getStatus());
        assertNotNull(completed.getCompletedAt());
    }

    @Test
    void measurementAndOpeningHoursRoundTrip() {
        measurements.saveAndFlush(new SensorMeasurement(device, "TEMPERATURE", 22.5, "C", now));
        hours.saveAndFlush(new OpeningHour(facility, DayOfWeek.SUNDAY, LocalTime.of(22,0), LocalTime.of(2,0)));
        em.clear();
        SensorMeasurement measurement = measurements.findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(
                facility.getId(), now.minusSeconds(1), now.plusSeconds(1), PageRequest.of(0, 10)).getContent().getFirst();
        assertEquals(22.5, measurement.getMeasurementValue(), 0.0001);
        OpeningHour hour = hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(facility.getId()).getFirst();
        assertEquals(DayOfWeek.SUNDAY, hour.weekday());
        assertEquals(LocalTime.of(2,0), hour.getClosingTime());
    }

    @Test
    void favoriteAndNotificationRoundTrip() {
        FavoriteId id = new FavoriteId(user.getId(), facility.getId());
        favorites.saveAndFlush(new Favorite(user, facility));
        notifications.saveAndFlush(new Notification(user, facility, "CROWD_THRESHOLD", "Crowd alert", "Test"));
        preferences.saveAndFlush(new NotificationPreference(user));
        em.clear();
        Favorite favorite = favorites.findById(id).orElseThrow();
        assertEquals(id, favorite.getId());
        assertEquals(facility.getId(), favorite.getFacility().getId());
        assertEquals(1, favorites.findById_UserIdOrderByCreatedAtDesc(user.getId()).size());
        assertEquals(1L, notifications.countByUser_IdAndReadAtIsNull(user.getId()));
        Notification notification = notifications.findByUser_IdOrderByCreatedAtDescIdDesc(user.getId(), PageRequest.of(0, 10)).getContent().getFirst();
        notification.markRead();
        NotificationPreference preference = preferences.findById(user.getId()).orElseThrow();
        assertEquals(80, preference.getCrowdThresholdPercent());
        preference.update(true, true, false, 90);
        em.flush(); em.clear();
        assertEquals(0L, notifications.countByUser_IdAndReadAtIsNull(user.getId()));
        assertEquals(90, preferences.findById(user.getId()).orElseThrow().getCrowdThresholdPercent());
    }
}
JAVA

# Existing Facility and Device classes are authoritative: preserve them even if they differ.
# Other generated Java files must match exactly on subsequent runs.
is_existing_base() {
    case "$1" in
        src/main/java/com/campusflow/backend/device/Device.java) return 0 ;;
        src/main/java/com/campusflow/backend/device/DeviceRepository.java) return 0 ;;
        src/main/java/com/campusflow/backend/facility/Facility.java) return 0 ;;
        src/main/java/com/campusflow/backend/facility/FacilityRepository.java) return 0 ;;
        src/main/java/com/campusflow/backend/facility/FacilityType.java) return 0 ;;
        *) return 1 ;;
    esac
}
while IFS= read -r -d '' source; do
    target=${source#"$stage/java/"}
    if [[ -e "$target" || -L "$target" ]]; then
        [[ -f "$target" && ! -L "$target" ]] || fail "Not a regular Java file: $target"
        if ! is_existing_base "$target"; then
            cmp -s "$source" "$target" || fail "Existing Java file differs: $target. No files written."
        fi
    fi
done < <(find "$stage/java" -type f -print0)

# Preflight EVERY output before writing ANY output. Never change an existing
# migration's checksum, and never replace a user-edited test file.
shopt -s nullglob
for source in "$stage"/V*.sql; do
    name=${source##*/}
    version=${name%%__*}
    target="$migration_dir/$name"
    for existing in "$migration_dir/${version}"__*.sql; do
        [[ "$existing" == "$target" ]] || fail "Migration version $version already exists as $existing. No files written."
    done
    if [[ -e "$target" || -L "$target" ]]; then
        [[ -f "$target" && ! -L "$target" ]] || fail "Not a regular migration file: $target"
        if [[ "$version" == V2 ]]; then
            printf 'Preserving existing V2: %s (schema checked by tests)\n' "$target"
        else
            cmp -s "$source" "$target" || fail "Existing migration differs: $target. No files written."
        fi
    fi
done

test_target="$test_dir/DatabaseSchemaIntegrationTest.java"
if [[ -e "$test_target" || -L "$test_target" ]]; then
    [[ -f "$test_target" && ! -L "$test_target" ]] || fail "Not a regular file: $test_target"
    cmp -s "$stage/DatabaseSchemaIntegrationTest.java" "$test_target" || fail "Existing test differs: $test_target. No files written."
fi

mkdir -p "$test_dir"
write_new() {
    local source=$1 target=$2
    if [[ -e "$target" ]]; then
        printf 'Kept    %s\n' "$target"
    else
        (set -o noclobber; cat "$source" > "$target")
        printf 'Created %s\n' "$target"
    fi
}
for source in "$stage"/V*.sql; do
    write_new "$source" "$migration_dir/${source##*/}"
done
write_new "$stage/DatabaseSchemaIntegrationTest.java" "$test_target"
while IFS= read -r -d '' source; do
    target=${source#"$stage/java/"}
    mkdir -p "$(dirname "$target")"
    write_new "$source" "$target"
done < <(find "$stage/java" -type f -print0)

printf '\nPersistence files ready: V1–V9, 11 entities/repositories, 10 schema tests and 4 JPA tests.\n'
[[ "$mode" != --generate-only ]] || { printf 'Generation only; no database or Gradle execution.\n'; exit 0; }

# Force both the application's datasource URL and the existing Gradle test-task
# override to the local isolated database. Do not log or persist the password.
if [[ -z "${DB_PASSWORD:-}" ]]; then
    [[ -t 0 ]] || fail 'DB_PASSWORD is missing. Export it before running in non-interactive mode.'
    read -rsp 'MariaDB campusflow_app password: ' DB_PASSWORD
    printf '\n'
    [[ -n "$DB_PASSWORD" ]] || fail 'Database password cannot be empty.'
fi
export DB_PASSWORD
export DB_USERNAME=campusflow_app
export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow_test
export TEST_DB_URL="$DB_URL"
# Higher-precedence Spring environment variables should not redirect the tests.
export SPRING_DATASOURCE_URL="$DB_URL"
export SPRING_DATASOURCE_USERNAME="$DB_USERNAME"
export SPRING_DATASOURCE_PASSWORD="$DB_PASSWORD"
export SPRING_FLYWAY_URL="$DB_URL"
export SPRING_FLYWAY_USER="$DB_USERNAME"
export SPRING_FLYWAY_PASSWORD="$DB_PASSWORD"
export SPRING_JPA_HIBERNATE_DDL_AUTO=validate
export SPRING_FLYWAY_ENABLED=true
export SPRING_FLYWAY_CLEAN_DISABLED=true
# Avoid inherited JSON/Java property overrides in the child process.
unset SPRING_APPLICATION_JSON JAVA_TOOL_OPTIONS JDK_JAVA_OPTIONS _JAVA_OPTIONS

printf '\nRunning all Gradle tests against campusflow_test...\n'
./gradlew clean build
printf '\nAll Gradle build tasks passed. Report: build/reports/tests/test/index.html\n'

if [[ "$mode" == --apply-dev ]]; then
    printf '\nStarting CampusFlow on localhost to apply migrations to campusflow.\n'
    printf 'Check Flyway startup logs; press Ctrl+C when finished.\n'
    export DB_URL=jdbc:mariadb://127.0.0.1:3306/campusflow
    export SPRING_DATASOURCE_URL="$DB_URL"
    export SPRING_FLYWAY_URL="$DB_URL"
    ./gradlew bootRun --args='--server.address=127.0.0.1'
else
    printf '\nDevelopment database untouched by this script. Run with --apply-dev to migrate it after tests.\n'
fi
