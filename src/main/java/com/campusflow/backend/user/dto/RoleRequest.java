package com.campusflow.backend.user.dto;
import com.campusflow.backend.user.UserRole;
import jakarta.validation.constraints.NotNull;
public record RoleRequest(@NotNull UserRole role) {}
