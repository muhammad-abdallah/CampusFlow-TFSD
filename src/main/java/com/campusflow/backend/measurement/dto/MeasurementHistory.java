package com.campusflow.backend.measurement.dto;
import java.util.List;
public record MeasurementHistory(List<MeasurementResponse> content,int page,int size,long totalElements,int totalPages) {}
