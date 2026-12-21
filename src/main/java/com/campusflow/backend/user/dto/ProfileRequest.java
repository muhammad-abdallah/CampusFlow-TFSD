package com.campusflow.backend.user.dto;
import jakarta.validation.constraints.*;
public record ProfileRequest(@NotBlank @Size(max=100) String firstName,
    @NotBlank @Size(max=100) String lastName) {}
