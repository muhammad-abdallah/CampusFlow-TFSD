package com.campusflow.backend.schedule;
import com.campusflow.backend.schedule.dto.OpeningHoursInterval;
import org.junit.jupiter.api.Test;
import java.time.*;
import java.util.List;
import static org.junit.jupiter.api.Assertions.*;
class WeeklyScheduleTest {
    private OpeningHoursInterval h(DayOfWeek d,String start,String end) { return new OpeningHoursInterval(d,LocalTime.parse(start),LocalTime.parse(end)); }
    private ZonedDateTime at(String date) { return LocalDateTime.parse(date).atZone(ZoneId.of("Europe/Paris")); }
    @Test void openingInclusiveClosingExclusive() {
        var hours=List.of(h(DayOfWeek.MONDAY,"08:00","12:00"),h(DayOfWeek.MONDAY,"12:00","13:00"));
        assertDoesNotThrow(()->WeeklySchedule.validate(hours));
        assertTrue(WeeklySchedule.isOpen(hours,at("2026-12-21T08:00")));
        assertFalse(WeeklySchedule.isOpen(hours,at("2026-12-21T13:00")));
    }
    @Test void overnightAndWeekWrap() {
        var hours=List.of(h(DayOfWeek.SUNDAY,"22:00","02:00"));
        assertTrue(WeeklySchedule.isOpen(hours,at("2026-12-21T01:00")));
        assertFalse(WeeklySchedule.isOpen(hours,at("2026-12-21T02:00")));
    }
    @Test void rejectsOverlapAndAmbiguousIntervals() {
        assertThrows(IllegalArgumentException.class,()->WeeklySchedule.validate(List.of(h(DayOfWeek.SUNDAY,"22:00","02:00"),h(DayOfWeek.MONDAY,"01:00","04:00"))));
        assertThrows(IllegalArgumentException.class,()->WeeklySchedule.validate(List.of(h(DayOfWeek.MONDAY,"08:00","08:00"))));
        assertThrows(IllegalArgumentException.class,()->WeeklySchedule.validate(List.of(h(DayOfWeek.MONDAY,"08:00:00.1","09:00"))));
    }
}
