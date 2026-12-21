package com.campusflow.backend.schedule;
import com.campusflow.backend.schedule.dto.*;
import jakarta.validation.Valid;
import org.springframework.web.bind.annotation.*;

@RestController
@RequestMapping("/api/v1/facilities/{id}/opening-hours")
public class OpeningHoursController {
    private final OpeningHoursService service;
    public OpeningHoursController(OpeningHoursService service) { this.service=service; }
    @GetMapping public OpeningHoursResponse get(@PathVariable("id") Long id) { return service.get(id); }
    @PutMapping public OpeningHoursResponse replace(@PathVariable("id") Long id,@Valid @RequestBody OpeningHoursRequest request) {
        return service.replace(id,request);
    }
}
