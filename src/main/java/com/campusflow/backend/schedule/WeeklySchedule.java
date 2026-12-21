package com.campusflow.backend.schedule;

import com.campusflow.backend.schedule.dto.OpeningHoursInterval;
import java.time.*;
import java.util.*;

/** Half-open weekly intervals [opening, closing), including overnight and Sunday rollover. */
public final class WeeklySchedule {
    private static final int DAY=86400, WEEK=7*DAY;
    private WeeklySchedule() {}
    private record Range(int start, int end) {}

    private static List<Range> ranges(List<OpeningHoursInterval> hours) {
        List<Range> ranges=new ArrayList<>();
        for (var hour:hours) {
            if (hour==null || hour.dayOfWeek()==null || hour.openingTime()==null || hour.closingTime()==null)
                throw new IllegalArgumentException("Opening hours require weekday and both times");
            if (hour.openingTime().getNano()!=0 || hour.closingTime().getNano()!=0)
                throw new IllegalArgumentException("Opening hours support whole seconds only");
            int start=hour.openingTime().toSecondOfDay(), end=hour.closingTime().toSecondOfDay();
            if (start==end) throw new IllegalArgumentException("Opening and closing times must differ");
            int base=(hour.dayOfWeek().getValue()-1)*DAY;
            if (end<start) end+=DAY;
            int until=base+end;
            ranges.add(new Range(base+start,Math.min(until,WEEK)));
            if (until>WEEK) ranges.add(new Range(0,until-WEEK));
        }
        ranges.sort(Comparator.comparingInt(Range::start));
        return ranges;
    }
    public static void validate(List<OpeningHoursInterval> hours) {
        int previousEnd=-1;
        for (var r:ranges(hours)) {
            if (r.start()<previousEnd) throw new IllegalArgumentException("Opening intervals overlap");
            previousEnd=r.end();
        }
    }
    public static boolean isOpen(List<OpeningHoursInterval> hours, ZonedDateTime localTime) {
        int now=(localTime.getDayOfWeek().getValue()-1)*DAY+localTime.toLocalTime().toSecondOfDay();
        return ranges(hours).stream().anyMatch(r->r.start()<=now && now<r.end());
    }
}
