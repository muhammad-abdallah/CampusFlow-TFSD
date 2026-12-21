package com.campusflow.backend.schedule;

import com.campusflow.backend.facility.*;
import com.campusflow.backend.schedule.dto.*;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import java.time.*;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class OpeningHoursService {
    private static final ZoneId CAMPUS_ZONE=ZoneId.of("Europe/Paris");
    private final FacilityRepository facilities;
    private final OpeningHourRepository hours;
    private final EntityManager em;
    public OpeningHoursService(FacilityRepository facilities, OpeningHourRepository hours, EntityManager em) {
        this.facilities=facilities; this.hours=hours; this.em=em;
    }
    public OpeningHoursResponse get(Long id) {
        facilities.findByIdAndActiveTrue(id).orElseThrow(()->new FacilityNotFoundException(id));
        return response(id, hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(id));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public OpeningHoursResponse replace(Long id, OpeningHoursRequest request) {
        WeeklySchedule.validate(request.hours());
        Facility f=em.find(Facility.class,id,LockModeType.PESSIMISTIC_WRITE);
        if(f==null || !f.isActive()) throw new FacilityNotFoundException(id);
        // Flush removals before inserts to avoid conflicting with the unique weekly start constraint.
        hours.deleteAll(hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(id));
        hours.flush();
        hours.saveAllAndFlush(request.hours().stream().map(h->new OpeningHour(f,h.dayOfWeek(),h.openingTime(),h.closingTime())).toList());
        return response(id,hours.findByFacility_IdOrderByDayOfWeekAscOpeningTimeAsc(id));
    }
    private OpeningHoursResponse response(Long id,List<OpeningHour> rows) {
        var intervals=rows.stream().map(h->new OpeningHoursInterval(h.weekday(),h.getOpeningTime(),h.getClosingTime())).toList();
        boolean configured=!intervals.isEmpty();
        return new OpeningHoursResponse(id,CAMPUS_ZONE.getId(),configured,
                configured ? WeeklySchedule.isOpen(intervals,ZonedDateTime.now(CAMPUS_ZONE)) : null,intervals);
    }
}
