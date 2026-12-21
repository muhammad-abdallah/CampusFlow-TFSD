package com.campusflow.backend.command;

import jakarta.persistence.*;
import com.campusflow.backend.device.Device;
import com.campusflow.backend.user.CampusUser;
import java.time.LocalDateTime;
import java.time.ZoneOffset;
import java.time.temporal.ChronoUnit;
import org.hibernate.annotations.JdbcTypeCode;
import org.hibernate.type.SqlTypes;
import java.util.Objects;

@Entity
@Table(name = "device_commands")
public class DeviceCommand {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "device_id", nullable = false)
    private Device device;
    @ManyToOne(fetch = FetchType.LAZY, optional = false)
    @JoinColumn(name = "requested_by", nullable = false)
    private CampusUser requestedBy;
    @Column(name = "command_type", nullable = false, length = 50)
    private String commandType;
    @JdbcTypeCode(SqlTypes.LONGVARCHAR)
    @Column(nullable = false, columnDefinition = "LONGTEXT")
    private String payload;
    @Enumerated(EnumType.STRING)
    @JdbcTypeCode(SqlTypes.VARCHAR)
    @Column(name = "status", nullable = false, length = 20)
    private CommandStatus status = CommandStatus.PENDING;
    @Column(name = "created_at", nullable = false, updatable = false)
    private LocalDateTime createdAt;
    @Column(name = "completed_at")
    private LocalDateTime completedAt;
    @Column(name = "error_message", length = 500)
    private String errorMessage;

    protected DeviceCommand() {}

    public DeviceCommand(Device device, CampusUser requestedBy, String commandType, String payload) {
        this.device = Objects.requireNonNull(device);
        this.requestedBy = Objects.requireNonNull(requestedBy);
        this.commandType = Objects.requireNonNull(commandType);
        this.payload = Objects.requireNonNull(payload);
    }

    @PrePersist
    protected void onCreate() { createdAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS); }
    public void completeSuccessfully() { complete(CommandStatus.SUCCESS, null); }
    public void fail(String errorMessage) { complete(CommandStatus.FAILED, errorMessage); }
    private void complete(CommandStatus result, String message) {
        if (status != CommandStatus.PENDING) throw new IllegalStateException("Command already completed");
        if (message != null && message.length() > 500) throw new IllegalArgumentException("Error message too long");
        this.status = result;
        this.errorMessage = message;
        this.completedAt = LocalDateTime.now(ZoneOffset.UTC).truncatedTo(ChronoUnit.MICROS);
    }

    public Long getId() { return id; }
    public Device getDevice() { return device; }
    public CampusUser getRequestedBy() { return requestedBy; }
    public String getCommandType() { return commandType; }
    public String getPayload() { return payload; }
    public CommandStatus getStatus() { return status; }
    public LocalDateTime getCreatedAt() { return createdAt; }
    public LocalDateTime getCompletedAt() { return completedAt; }
    public String getErrorMessage() { return errorMessage; }
}
