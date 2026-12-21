package com.campusflow.backend.favorite.dto;
import com.campusflow.backend.facility.FacilityType;
import java.time.Instant;

public record FavoriteResponse(Long facilityId,String name,FacilityType type,String address,int capacity,Instant createdAt) {}
