package com.campusflow.backend.occupancy;

import com.campusflow.backend.occupancy.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;
import java.time.Instant;

@RestController
@RequestMapping("/api/v1")
public class OccupancyController {
    private final OccupancyService service;

    public OccupancyController(OccupancyService service) { this.service = service; }

    @PostMapping("/occupancy/events")
    public ResponseEntity<OccupancyIngestResponse> ingest(@Valid @RequestBody OccupancyEventRequest request,
            @RequestHeader(name = "X-API-Key", required = false) String apiKey) {
        var result = service.ingest(request, apiKey);
        return ResponseEntity.status(result.outcome() == OccupancyIngestResponse.Outcome.DUPLICATE
                ? HttpStatus.OK : HttpStatus.CREATED).body(result);
    }

    @GetMapping("/facilities/{id}/occupancy")
    public OccupancyResponse current(@PathVariable("id") Long id) { return service.current(id); }

    @GetMapping("/facilities/{id}/history")
    public OccupancyHistoryResponse history(@PathVariable("id") Long id,
            @RequestParam(name = "from", required = false) Instant from,
            @RequestParam(name = "to", required = false) Instant to,
            @RequestParam(name = "page", defaultValue = "0") int page,
            @RequestParam(name = "size", defaultValue = "50") int size) {
        return service.history(id, from, to, page, size);
    }
}
