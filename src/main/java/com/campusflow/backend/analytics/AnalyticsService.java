package com.campusflow.backend.analytics;

import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.facility.FacilityNotFoundException;
import com.campusflow.backend.facility.FacilityRepository;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.Duration;
import java.time.Instant;
import java.time.LocalDateTime;
import java.time.ZoneId;
import java.time.ZoneOffset;
import java.time.ZonedDateTime;
import java.util.ArrayList;
import java.util.List;

@Service
@Transactional(readOnly = true)
public class AnalyticsService {
    private static final ZoneId CAMPUS_ZONE = ZoneId.of("Europe/Paris");
    private final FacilityRepository facilities;
    private final JdbcTemplate jdbc;

    public AnalyticsService(FacilityRepository facilities, JdbcTemplate jdbc) {
        this.facilities = facilities;
        this.jdbc = jdbc;
    }

    public record Summary(long sampleCount, Double averageOccupancy,
                          Integer minimumOccupancy, Integer maximumOccupancy) {}

    public record Statistics(Long facilityId, Instant from, Instant to, int capacity, Summary summary) {}

    public record HistoricalSlot(Instant from, Instant to, long sampleCount, Double averageOccupancy) {}

    public record Prediction(Long facilityId, Instant target, String timeZone, String status,
                             int comparableWeeks, long sampleCount, Double predictedOccupancy,
                             Double predictedPercentage, List<HistoricalSlot> historicalSlots) {}

    public Statistics statistics(Long id, Instant from, Instant to) {
        Facility facility = active(id);
        Instant now = Instant.now();
        Instant end = to == null ? now : to;
        Instant start = from == null ? end.minus(Duration.ofDays(7)) : from;
        if (start.isBefore(Instant.parse("2000-01-01T00:00:00Z")) || !start.isBefore(end)
                || end.isAfter(now.plusSeconds(30)) || Duration.between(start, end).compareTo(Duration.ofDays(31)) > 0) {
            throw new IllegalArgumentException("Statistics require a valid interval of at most 31 days");
        }
        return new Statistics(id, start, end, facility.getCapacity(), summarize(id, start, end));
    }

    public Prediction prediction(Long id, Instant target) {
        Facility facility = active(id);
        Instant now = Instant.now();
        Instant requested = target == null ? now : target;
        if (requested.isBefore(now.minusSeconds(60)) || requested.isAfter(now.plus(Duration.ofDays(7)))) {
            throw new IllegalArgumentException("Prediction target must be within the next seven days");
        }
        ZonedDateTime slot = requested.atZone(CAMPUS_ZONE).withMinute(0).withSecond(0).withNano(0);
        List<HistoricalSlot> history = new ArrayList<>();
        int weeks = 0;
        long samples = 0;
        for (int i = 1; i <= 4; i++) {
            // Same local weekday and hour, with each historical week's mean weighted equally.
            ZonedDateTime previous = slot.minusWeeks(i);
            Instant start = previous.toInstant();
            Instant end = previous.plusHours(1).toInstant();
            if (end.isAfter(now)) {
                continue;
            }
            Summary summary = summarize(id, start, end);
            history.add(new HistoricalSlot(start, end, summary.sampleCount(), summary.averageOccupancy()));
            if (summary.sampleCount() > 0) {
                weeks++;
                samples += summary.sampleCount();
            }
        }
        Double estimate = PredictionModel.estimateFromWeeklyMeans(history.stream().map(HistoricalSlot::averageOccupancy).toList());
        return new Prediction(id, requested, CAMPUS_ZONE.getId(), estimate == null ? "INSUFFICIENT_DATA" : "AVAILABLE",
                weeks, samples, estimate, estimate == null ? null : round(100.0 * estimate / facility.getCapacity()),
                List.copyOf(history));
    }

    private Facility active(Long id) {
        return facilities.findByIdAndActiveTrue(id).orElseThrow(() -> new FacilityNotFoundException(id));
    }

    private Summary summarize(Long id, Instant from, Instant to) {
        return jdbc.queryForObject("""
                SELECT COUNT(*) AS n, AVG(occupancy) AS avg_count, MIN(occupancy) AS min_count, MAX(occupancy) AS max_count
                FROM occupancy_events WHERE facility_id=? AND recorded_at>=? AND recorded_at<?
                """, (rs, row) -> {
            long count = rs.getLong("n");
            return count == 0 ? new Summary(0, null, null, null)
                    : new Summary(count, round(rs.getDouble("avg_count")), rs.getInt("min_count"), rs.getInt("max_count"));
        }, id, LocalDateTime.ofInstant(from, ZoneOffset.UTC), LocalDateTime.ofInstant(to, ZoneOffset.UTC));
    }

    private static double round(double number) {
        return Math.round(number * 100.0) / 100.0;
    }
}
