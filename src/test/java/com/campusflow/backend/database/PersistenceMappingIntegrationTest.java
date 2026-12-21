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
