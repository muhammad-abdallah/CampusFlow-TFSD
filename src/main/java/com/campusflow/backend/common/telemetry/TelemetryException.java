package com.campusflow.backend.common.telemetry;

public class TelemetryException extends RuntimeException {
    public enum Kind { UNAUTHENTICATED, FORBIDDEN, CONFLICT, INVALID }
    private final Kind kind;

    public TelemetryException(Kind kind, String message) {
        super(message);
        this.kind = kind;
    }

    public Kind getKind() { return kind; }
}
