package com.campusflow.backend.command.dto;
import com.campusflow.backend.command.CommandStatus;
import tools.jackson.databind.JsonNode;
import java.time.Instant;

public record CommandResponse(Long id, Long deviceId, Long requestedBy, String commandType,
        JsonNode payload, CommandStatus status, Instant createdAt, Instant completedAt, String errorMessage) {}
