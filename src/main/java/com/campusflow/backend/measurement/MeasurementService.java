package com.campusflow.backend.measurement;
import com.campusflow.backend.measurement.dto.*;
import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.device.DeviceAccess;
import com.campusflow.backend.facility.*;
import org.springframework.data.domain.PageRequest;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import java.time.*;
import java.time.temporal.ChronoUnit;
import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.INVALID;

@Service
@Transactional(readOnly=true)
public class MeasurementService {
    private final DeviceAccess access;
    private final SensorMeasurementRepository measurements;
    private final FacilityRepository facilities;
    public MeasurementService(DeviceAccess access,SensorMeasurementRepository measurements,FacilityRepository facilities) {
        this.access=access; this.measurements=measurements; this.facilities=facilities;
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public MeasurementResponse record(Long id,String key,MeasurementRequest request) {
        var device=access.authenticateById(id,key);
        var type=request.measurementType();
        if (!type.unit().equals(request.unit()) || !type.accepts(request.value()))
            throw new TelemetryException(INVALID,"Invalid measurement value or unit for "+type);
        Instant now=Instant.now();
        if (request.timestamp().isAfter(now.plusSeconds(30)) || request.timestamp().isBefore(Instant.parse("2000-01-01T00:00:00Z")))
            throw new TelemetryException(INVALID,"Invalid measurement timestamp");
        var reading=measurements.saveAndFlush(new SensorMeasurement(device,type.name(),request.value(),type.unit(),utc(request.timestamp())));
        device.markSeen();
        return response(reading);
    }
    public MeasurementHistory history(Long facilityId,Instant from,Instant to,int page,int size) {
        if (facilities.findByIdAndActiveTrue(facilityId).isEmpty()) throw new FacilityNotFoundException(facilityId);
        if (page<0 || page>100000 || size<1 || size>100) throw new TelemetryException(INVALID,"Invalid pagination");
        Instant end=to==null?Instant.now():to;
        if (end.isBefore(Instant.parse("2000-02-01T00:00:00Z")) || end.isAfter(Instant.now().plusSeconds(30)))
            throw new TelemetryException(INVALID,"Invalid end timestamp");
        Instant start=from==null?end.minus(1,ChronoUnit.DAYS):from;
        if (start.isBefore(Instant.parse("2000-01-01T00:00:00Z")) || start.isAfter(end) || Duration.between(start,end).compareTo(Duration.ofDays(31))>0)
            throw new TelemetryException(INVALID,"Invalid date range (maximum 31 days)");
        var results=measurements.findByFacility_IdAndRecordedAtBetweenOrderByRecordedAtDescIdDesc(facilityId,utc(start),utc(end),PageRequest.of(page,size));
        return new MeasurementHistory(results.stream().map(this::response).toList(),page,size,results.getTotalElements(),results.getTotalPages());
    }
    private LocalDateTime utc(Instant time){ return LocalDateTime.ofInstant(time,ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    private MeasurementResponse response(SensorMeasurement m){
        return new MeasurementResponse(m.getId(),m.getDevice().getId(),m.getFacility().getId(),m.getMeasurementType(),m.getMeasurementValue(),m.getUnit(),m.getRecordedAt().toInstant(ZoneOffset.UTC));
    }
}
