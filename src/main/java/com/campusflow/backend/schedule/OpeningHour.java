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
