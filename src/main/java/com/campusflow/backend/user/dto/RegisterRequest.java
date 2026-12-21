package com.campusflow.backend.user.dto;
import com.fasterxml.jackson.annotation.JsonIgnoreProperties;
import jakarta.validation.constraints.*;
@JsonIgnoreProperties({"role"}) // Self-registration can never request a privileged role.
public record RegisterRequest(
    @NotBlank @Size(max=100) String firstName,
    @NotBlank @Size(max=100) String lastName,
    @NotBlank @Email @Size(max=254) String email,
    @NotBlank @Size(min=12,max=72) String password) {}
