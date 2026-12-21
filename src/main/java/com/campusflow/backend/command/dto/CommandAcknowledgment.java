package com.campusflow.backend.command.dto;
import com.campusflow.backend.command.CommandStatus;
import jakarta.validation.constraints.*;

public record CommandAcknowledgment(@NotNull CommandStatus status, @Size(max=500) String errorMessage) {}
