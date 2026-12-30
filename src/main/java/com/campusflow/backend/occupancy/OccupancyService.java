package com.campusflow.backend.occupancy;

import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.device.Device;
import com.campusflow.backend.device.DeviceAccess;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.facility.FacilityNotFoundException;
import com.campusflow.backend.facility.FacilityRepository;
import com.campusflow.backend.occupancy.dto.*;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.time.*;
import java.time.temporal.ChronoUnit;
import java.util.Objects;

import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.*;
import static com.campusflow.backend.occupancy.dto.OccupancyIngestResponse.Outcome.*;
import static com.campusflow.backend.occupancy.dto.OccupancyResponse.Status.*;

@Service
public class OccupancyService {
    private static final Instant EARLIEST = Instant.parse("2000-01-01T00:00:00Z");
    private final DeviceAccess access;
    private final FacilityRepository facilities;
    private final OccupancyEventRepository events;
    private final OccupancyStateRepository states;
    private final com.campusflow.backend.notification.NotificationService notifications;
    private final OccupancyIngestionMetrics ingestionMetrics;
    private final long staleSeconds;
    private final long offlineSeconds;

    public OccupancyService(DeviceAccess access, FacilityRepository facilities,
            OccupancyEventRepository events, OccupancyStateRepository states,
            com.campusflow.backend.notification.NotificationService notifications,
            OccupancyIngestionMetrics ingestionMetrics,
            @Value("${campusflow.occupancy.stale-after-seconds:120}") long staleSeconds,
            @Value("${campusflow.devices.offline-after-seconds:60}") long offlineSeconds) {
        if (staleSeconds <= 0 || offlineSeconds <= 0) throw new IllegalArgumentException("Timeouts must be positive");
        this.access = access;
        this.facilities = facilities;
        this.events = events;
        this.states = states;
        this.notifications = notifications;
        this.ingestionMetrics = ingestionMetrics;
        this.staleSeconds = staleSeconds;
        this.offlineSeconds = offlineSeconds;
    }

    @Transactional(isolation = Isolation.READ_COMMITTED)
    public OccupancyIngestResponse ingest(OccupancyEventRequest request, String apiKey) {
        Device device = access.authenticateByIdentifier(request.deviceId(), apiKey);
        Facility facility = device.getFacility();
        Instant now = Instant.now();
        if (request.timestamp().isBefore(EARLIEST) || request.timestamp().isAfter(now.plusSeconds(30))) {
            throw new TelemetryException(INVALID, "Timestamp must be after 2000-01-01 and at most 30 seconds in the future");
        }
        LocalDateTime recorded = utc(request.timestamp());
        OccupancyState state = states.findById(facility.getId()).orElse(null);
        boolean replacingSource = state != null
                && !Objects.equals(state.getSourceDevice().getId(), device.getId());
        if (replacingSource) {
            if (state.getSourceDevice().isActive()) {
                throw new TelemetryException(CONFLICT, "Facility already has an authoritative occupancy device");
            }
            // An administrator must disable the old counter first. Never adopt a replayed old reading.
            if (request.eventType() != OccupancyEventType.SNAPSHOT
                    || request.timestamp().isBefore(now.minusSeconds(staleSeconds))) {
                throw new TelemetryException(CONFLICT, "Replacement requires a fresh SNAPSHOT");
            }
        }

        OccupancyEvent existing = events.findByEventId(request.eventId().toString()).orElse(null);
        if (existing != null) {
            boolean same = Objects.equals(existing.getDevice().getId(), device.getId())
                    && existing.getSequenceNumber() == request.sequenceNumber()
                    && existing.getEventType() == request.eventType()
                    && existing.getOccupancy() == request.occupancy()
                    && existing.getRecordedAt().equals(recorded);
            if (!same) throw new TelemetryException(CONFLICT, "Event ID already belongs to different data");
            device.markSeen();
            return new OccupancyIngestResponse(request.eventId(), DUPLICATE, response(facility, state));
        }
        if (events.findByDevice_IdAndSequenceNumber(device.getId(), request.sequenceNumber()).isPresent()) {
            throw new TelemetryException(CONFLICT, "Sequence number already belongs to a different event ID");
        }
        // Absolute count is authoritative, not the ENTER/EXIT delta.
        try {
            events.saveAndFlush(new OccupancyEvent(request.eventId(), device, request.sequenceNumber(),
                    request.eventType(), request.occupancy(), recorded));
        } catch (DataIntegrityViolationException ex) {
            // A globally unique UUID may have been used concurrently at another facility.
            throw new TelemetryException(CONFLICT, "Occupancy event conflicts with existing data");
        }
        device.markSeen();
        Integer previous = state == null || replacingSource ? null : state.getCurrentOccupancy();
        boolean newer = state == null || replacingSource
                || request.sequenceNumber() > state.getLastSequenceNumber();
        if (state == null) {
            state = states.saveAndFlush(new OccupancyState(device, request.occupancy(), request.sequenceNumber(), recorded));
        } else if (replacingSource) {
            state.replaceSource(device, request.occupancy(), request.sequenceNumber(), recorded);
        } else if (newer) {
            state.updateReading(request.occupancy(), request.sequenceNumber(), recorded);
        }
        OccupancyResponse current = response(facility, state);
        if (newer && current.status() == LIVE) notifications.occupancyChanged(facility, previous, request.occupancy());
        ingestionMetrics.recordAfterCommit(newer);
        return new OccupancyIngestResponse(request.eventId(), newer ? APPLIED : HISTORICAL, current);
    }

    @Transactional(readOnly = true)
    public OccupancyResponse current(Long facilityId) {
        Facility facility = activeFacility(facilityId);
        return response(facility, states.findById(facilityId).orElse(null));
    }

    @Transactional(readOnly = true)
    public OccupancyHistoryResponse history(Long facilityId, Instant from, Instant to, int page, int size) {
        activeFacility(facilityId);
        Instant end = to == null ? Instant.now() : to;
        if (end.isBefore(EARLIEST) || end.isAfter(Instant.now().plusSeconds(30))) {
            throw new TelemetryException(INVALID, "Invalid history end timestamp");
        }
        Instant start = from == null ? end.minus(1, ChronoUnit.DAYS) : from;
        if (page < 0 || page > 1_000_000 || size < 1 || size > 100 || start.isAfter(end)
                || start.isBefore(EARLIEST) || Duration.between(start, end).compareTo(Duration.ofDays(31)) > 0) {
            throw new TelemetryException(INVALID, "Invalid history range or page (maximum 31 days and 100 entries per page)");
        }
        var result = events.findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(
                facilityId, utc(start), utc(end), PageRequest.of(page, size));
        var entries = result.getContent().stream().map(event -> new OccupancyHistoryResponse.Entry(
                event.getEventId(), event.getDevice().getDeviceIdentifier(), event.getSequenceNumber(),
                event.getEventType(), event.getOccupancy(), instant(event.getRecordedAt()), instant(event.getReceivedAt()))).toList();
        return new OccupancyHistoryResponse(entries, result.getNumber(), result.getSize(), result.getTotalElements(), result.getTotalPages());
    }

    private Facility activeFacility(Long id) {
        return facilities.findByIdAndActiveTrue(id).orElseThrow(() -> new FacilityNotFoundException(id));
    }

    private OccupancyResponse response(Facility facility, OccupancyState state) {
        int capacity = facility.getCapacity();
        if (state == null) return new OccupancyResponse(facility.getId(), capacity, null, null, null, null, UNKNOWN, null, null);
        int count = state.getCurrentOccupancy();
        OccupancyMetrics metrics = OccupancyMetrics.calculate(count, capacity);
        Device source = state.getSourceDevice();
        Instant now = Instant.now();
        Instant measured = instant(state.getMeasuredAt());
        Instant seen = source.getLastSeenAt() == null ? null : instant(source.getLastSeenAt());
        boolean stale = !source.isActive() || seen == null || seen.isBefore(now.minusSeconds(offlineSeconds))
                || measured.isBefore(now.minusSeconds(staleSeconds));
        return new OccupancyResponse(facility.getId(), capacity, count, metrics.availableCapacity(),
                metrics.percentage(), metrics.crowdLevel(), stale ? STALE : LIVE,
                measured, source.getDeviceIdentifier());
    }

    private static LocalDateTime utc(Instant time) {
        return LocalDateTime.ofInstant(time, ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS);
    }
    private static Instant instant(LocalDateTime time) { return time.toInstant(ZoneOffset.UTC); }
}
