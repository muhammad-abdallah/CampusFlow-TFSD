package com.campusflow.backend.occupancy;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.stereotype.Component;
import org.springframework.transaction.support.TransactionSynchronization;
import org.springframework.transaction.support.TransactionSynchronizationManager;

@Component
public class OccupancyIngestionMetrics {

    private final Counter applied;
    private final Counter historical;

    public OccupancyIngestionMetrics(MeterRegistry registry) {
        applied = Counter.builder("campusflow.occupancy.events")
                .description("Successfully committed occupancy events")
                .tag("outcome", "applied")
                .register(registry);

        historical = Counter.builder("campusflow.occupancy.events")
                .description("Successfully committed occupancy events")
                .tag("outcome", "historical")
                .register(registry);
    }

    public void recordAfterCommit(boolean updatesCurrentOccupancy) {
        Counter counter = updatesCurrentOccupancy ? applied : historical;

        TransactionSynchronizationManager.registerSynchronization(
                new TransactionSynchronization() {
                    @Override
                    public void afterCommit() {
                        counter.increment();
                    }
                }
        );
    }
}
