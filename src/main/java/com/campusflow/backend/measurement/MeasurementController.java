package com.campusflow.backend.measurement;
import com.campusflow.backend.measurement.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.*;
import org.springframework.web.bind.annotation.*;
import java.time.Instant;

@RestController
@RequestMapping("/api/v1")
public class MeasurementController {
    private final MeasurementService service;
    public MeasurementController(MeasurementService service){ this.service=service; }
    @PostMapping("/devices/{id}/measurements")
    public ResponseEntity<MeasurementResponse> record(@PathVariable("id") Long id,
            @RequestHeader(name="X-API-Key",required=false) String key,@Valid @RequestBody MeasurementRequest request) {
        return ResponseEntity.status(HttpStatus.CREATED).body(service.record(id,key,request));
    }
    @GetMapping("/facilities/{id}/measurements")
    public MeasurementHistory history(@PathVariable("id") Long id,
            @RequestParam(name="from",required=false) Instant from,@RequestParam(name="to",required=false) Instant to,
            @RequestParam(name="page",defaultValue="0") int page,@RequestParam(name="size",defaultValue="50") int size) {
        return service.history(id,from,to,page,size);
    }
}
