package com.campusflow.backend.common.telemetry;

import com.campusflow.backend.device.DeviceHeartbeatController;
import com.campusflow.backend.occupancy.OccupancyController;
import org.springframework.http.HttpStatus;
import org.springframework.http.ProblemDetail;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.RestControllerAdvice;

@RestControllerAdvice(assignableTypes = {DeviceHeartbeatController.class, OccupancyController.class,
        com.campusflow.backend.command.CommandController.class,
        com.campusflow.backend.measurement.MeasurementController.class})
public class TelemetryExceptionHandler {
    @ExceptionHandler(TelemetryException.class)
    public ProblemDetail handle(TelemetryException exception) {
        HttpStatus status = switch (exception.getKind()) {
            case UNAUTHENTICATED -> HttpStatus.UNAUTHORIZED;
            case FORBIDDEN -> HttpStatus.FORBIDDEN;
            case CONFLICT -> HttpStatus.CONFLICT;
            case INVALID -> HttpStatus.BAD_REQUEST;
        };
        ProblemDetail problem = ProblemDetail.forStatusAndDetail(status, exception.getMessage());
        problem.setTitle(status.getReasonPhrase());
        return problem;
    }
}
