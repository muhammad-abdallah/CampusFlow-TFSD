package com.campusflow.backend.command;

import com.campusflow.backend.command.dto.*;
import com.campusflow.backend.common.telemetry.TelemetryException;
import com.campusflow.backend.device.*;
import com.campusflow.backend.user.*;
import jakarta.persistence.EntityManager;
import jakarta.persistence.LockModeType;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import tools.jackson.databind.json.JsonMapper;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.Instant;
import java.util.*;
import static com.campusflow.backend.common.telemetry.TelemetryException.Kind.*;

@Service
@Transactional(readOnly = true)
public class CommandService {
    private final DeviceCommandRepository commands;
    private final DeviceRepository devices;
    private final CampusUserRepository users;
    private final DeviceAccess access;
    private final EntityManager em;
    private final JsonMapper json;

    public CommandService(DeviceCommandRepository commands, DeviceRepository devices,
                          CampusUserRepository users, DeviceAccess access, EntityManager em, JsonMapper json) {
        this.commands=commands; this.devices=devices; this.users=users;
        this.access=access; this.em=em; this.json=json;
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    public CommandResponse create(Long deviceId, Long userId, CommandRequest request) {
        // Facility-before-device lock order matches DeviceAccess. Facility disable and
        // device disable cannot race with a command creation transaction.
        List<Long> ids=em.createQuery("select d.facility.id from Device d where d.id=:id", Long.class)
                .setParameter("id", deviceId).getResultList();
        if (ids.isEmpty()) throw notFound("Device not found");
        var facility=em.find(com.campusflow.backend.facility.Facility.class, ids.getFirst(), LockModeType.PESSIMISTIC_WRITE);
        var device=em.find(Device.class, deviceId, LockModeType.PESSIMISTIC_WRITE);
        if (device==null || facility==null) throw notFound("Device not found");
        if (!device.isActive() || !facility.isActive()) throw new TelemetryException(CONFLICT,"Device or facility is disabled");
        var user=users.findById(userId).filter(u -> u.isActive() && u.getRole()==UserRole.ADMIN)
                .orElseThrow(() -> new TelemetryException(FORBIDDEN,"Administrator required"));
        if (commands.existsByDevice_IdAndStatus(deviceId, CommandStatus.PENDING))
            throw new TelemetryException(CONFLICT,"A command is already pending for this device");
        String payload=json.writeValueAsString(request.payload());
        return response(commands.saveAndFlush(new DeviceCommand(device,user,request.commandType().name(),payload)));
    }

    public List<CommandResponse> list(Long deviceId, int page, int size) {
        requirePage(page,size);
        if (!devices.existsById(deviceId)) throw notFound("Device not found");
        return commands.findByDevice_IdOrderByCreatedAtDescIdDesc(deviceId,PageRequest.of(page,size))
                .stream().map(this::response).toList();
    }

    public CommandResponse get(Long deviceId, Long commandId) { return response(find(deviceId,commandId)); }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    public List<CommandResponse> pending(Long deviceId, String key) {
        var device=access.authenticateById(deviceId,key);
        device.markSeen();
        return commands.findByDevice_IdAndStatusOrderByCreatedAtAscIdAsc(deviceId,CommandStatus.PENDING)
                .stream().map(this::response).toList();
    }

    @Transactional(isolation=Isolation.READ_COMMITTED)
    public CommandResponse acknowledge(Long deviceId, Long commandId, String key, CommandAcknowledgment request) {
        var device=access.authenticateById(deviceId,key);
        var command=find(deviceId,commandId);
        String message=request.errorMessage()==null ? null : request.errorMessage().strip();
        if (request.status()==CommandStatus.PENDING ||
            (request.status()==CommandStatus.FAILED && (message==null || message.isBlank())) ||
            (request.status()==CommandStatus.SUCCESS && message!=null && !message.isBlank()))
            throw new TelemetryException(INVALID,"Use SUCCESS without an error, or FAILED with an error");
        if (request.status()==CommandStatus.SUCCESS) message=null;
        if (command.getStatus()!=CommandStatus.PENDING) {
            if (command.getStatus()!=request.status() || !Objects.equals(command.getErrorMessage(),message))
                throw new TelemetryException(CONFLICT,"Command already has a different result");
        } else if (request.status()==CommandStatus.SUCCESS) command.completeSuccessfully();
        else command.fail(message);
        device.markSeen();
        // An ACK is not a measurement; the gateway must send a fresh occupancy event.
        return response(command);
    }

    private DeviceCommand find(Long deviceId,Long commandId) {
        return commands.findByIdAndDevice_Id(commandId,deviceId).orElseThrow(() -> notFound("Command not found"));
    }
    private ResponseStatusException notFound(String message) { return new ResponseStatusException(HttpStatus.NOT_FOUND,message); }
    private void requirePage(int page,int size) {
        if (page<0 || page>100000 || size<1 || size>100) throw new TelemetryException(INVALID,"Invalid pagination");
    }
    private Instant utc(LocalDateTime value) { return value==null?null:value.toInstant(ZoneOffset.UTC); }
    private CommandResponse response(DeviceCommand c) {
        return new CommandResponse(c.getId(),c.getDevice().getId(),c.getRequestedBy().getId(),c.getCommandType(),
                json.readTree(c.getPayload()),c.getStatus(),utc(c.getCreatedAt()),utc(c.getCompletedAt()),c.getErrorMessage());
    }
}
