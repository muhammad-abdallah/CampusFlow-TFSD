package com.campusflow.backend.analytics;
import org.springframework.web.bind.annotation.*;
import java.time.Instant;

@RestController
@RequestMapping("/api/v1/facilities/{id}")
public class AnalyticsController {
    private final AnalyticsService service;
    public AnalyticsController(AnalyticsService service){this.service=service;}
    @GetMapping("/statistics")
    public AnalyticsService.Statistics statistics(@PathVariable("id") Long id,
            @RequestParam(name="from",required=false) Instant from,@RequestParam(name="to",required=false) Instant to){
        return service.statistics(id,from,to);
    }
    @GetMapping("/predictions")
    public AnalyticsService.Prediction prediction(@PathVariable("id") Long id,@RequestParam(name="target",required=false) Instant target){
        return service.prediction(id,target);
    }
}
