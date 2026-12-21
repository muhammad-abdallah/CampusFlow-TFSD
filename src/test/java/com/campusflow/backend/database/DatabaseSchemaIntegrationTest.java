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
