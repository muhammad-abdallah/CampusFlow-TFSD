package com.campusflow.backend.command.dto;
import com.campusflow.backend.command.CommandType;
import jakarta.validation.Valid;
import jakarta.validation.constraints.*;

public record CommandRequest(@NotNull CommandType commandType, @NotNull @Valid Payload payload) {
    public record Payload(@NotNull @PositiveOrZero Integer occupancy) {}
}
