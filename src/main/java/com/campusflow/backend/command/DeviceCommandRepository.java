package com.campusflow.backend.command;

import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;
public interface DeviceCommandRepository extends JpaRepository<DeviceCommand, Long> {
    boolean existsByDevice_IdAndStatus(Long deviceId, CommandStatus status);
    java.util.Optional<DeviceCommand> findByIdAndDevice_Id(Long id, Long deviceId);
    org.springframework.data.domain.Page<DeviceCommand> findByDevice_IdOrderByCreatedAtDescIdDesc(
            Long deviceId, org.springframework.data.domain.Pageable pageable);
    List<DeviceCommand> findByDevice_IdAndStatusOrderByCreatedAtAscIdAsc(Long deviceId, CommandStatus status);
}
