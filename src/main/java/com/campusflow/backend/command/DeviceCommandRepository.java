package com.campusflow.backend.command;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface DeviceCommandRepository extends JpaRepository<DeviceCommand, Long> {
    List<DeviceCommand> findByDevice_IdAndStatusOrderByCreatedAtAscIdAsc(Long deviceId, CommandStatus status);
}
