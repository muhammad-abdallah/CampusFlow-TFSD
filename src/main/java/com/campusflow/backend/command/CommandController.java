package com.campusflow.backend.command;
import com.campusflow.backend.command.dto.*;
import jakarta.validation.Valid;
import org.springframework.http.*;
import org.springframework.security.core.annotation.AuthenticationPrincipal;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.web.bind.annotation.*;
import java.net.URI;
import java.util.List;

@RestController
@RequestMapping("/api/v1/devices/{id}/commands")
public class CommandController {
    private final CommandService service;
    public CommandController(CommandService service) { this.service=service; }
    @PostMapping
    public ResponseEntity<CommandResponse> create(@PathVariable("id") Long id,
            @AuthenticationPrincipal Jwt jwt,@Valid @RequestBody CommandRequest request) {
        var result=service.create(id,Long.valueOf(jwt.getSubject()),request);
        return ResponseEntity.created(URI.create("/api/v1/devices/"+id+"/commands/"+result.id())).body(result);
    }
    @GetMapping
    public List<CommandResponse> list(@PathVariable("id") Long id,
            @RequestParam(name="page",defaultValue="0") int page,@RequestParam(name="size",defaultValue="50") int size) {
        return service.list(id,page,size);
    }
    @GetMapping("/{commandId}")
    public CommandResponse get(@PathVariable("id") Long id,@PathVariable("commandId") Long commandId) {
        return service.get(id,commandId);
    }
    @GetMapping("/pending")
    public ResponseEntity<List<CommandResponse>> pending(@PathVariable("id") Long id,
            @RequestHeader(name="X-API-Key",required=false) String key) {
        return ResponseEntity.ok().cacheControl(CacheControl.noStore()).body(service.pending(id,key));
    }
    @PatchMapping("/{commandId}")
    public CommandResponse acknowledge(@PathVariable("id") Long id,@PathVariable("commandId") Long commandId,
            @RequestHeader(name="X-API-Key",required=false) String key,@Valid @RequestBody CommandAcknowledgment request) {
        return service.acknowledge(id,commandId,key,request);
    }
}
