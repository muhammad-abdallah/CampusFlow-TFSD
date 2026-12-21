package com.campusflow.backend.user.dto;
import com.campusflow.backend.user.UserRole;
public record UserResponse(Long id, String firstName, String lastName, String email, UserRole role, boolean active) {}
