package com.campusflow.backend.facility;

import com.campusflow.backend.facility.dto.FacilityRequest;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.support.TransactionTemplate;

import java.util.concurrent.*;

import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest
class FacilityConcurrencyIntegrationTest {
    @Autowired FacilityRepository facilities;
    @Autowired FacilityService service;
    @Autowired JdbcTemplate jdbc;
    @Autowired PlatformTransactionManager transactions;

    @Test
    void updateWaitingForDeletionCannotReactivateFacility() throws Exception {
        assertEquals("campusflow_test", jdbc.queryForObject("SELECT DATABASE()", String.class));
        Long id = facilities.saveAndFlush(new Facility("Concurrency fixture", null,
                FacilityType.LIBRARY, "Test address", 100)).getId();
        ExecutorService worker = Executors.newSingleThreadExecutor();
        CompletableFuture<Void> updateResult = new CompletableFuture<>();
        try {
            TransactionTemplate tx = new TransactionTemplate(transactions);
            CountDownLatch started = new CountDownLatch(1);
            // Hold an uncommitted deletion; a separate service transaction must wait for the row.
            tx.executeWithoutResult(status -> {
                jdbc.update("UPDATE facilities SET active = false WHERE id = ?", id);
                worker.submit(() -> {
                    started.countDown();
                    try {
                        service.updateFacility(id, new FacilityRequest("Changed", null,
                                FacilityType.LIBRARY, "Test address", 200));
                        updateResult.complete(null);
                    } catch (Throwable ex) {
                        updateResult.completeExceptionally(ex);
                    }
                });
                try {
                    assertTrue(started.await(5, TimeUnit.SECONDS));
                } catch (InterruptedException ex) {
                    Thread.currentThread().interrupt();
                    throw new AssertionError(ex);
                }
                assertThrows(TimeoutException.class, () -> updateResult.get(300, TimeUnit.MILLISECONDS));
            });
            ExecutionException failure = assertThrows(ExecutionException.class,
                    () -> updateResult.get(10, TimeUnit.SECONDS));
            assertInstanceOf(FacilityNotFoundException.class, failure.getCause());
            Facility persisted = facilities.findById(id).orElseThrow();
            assertFalse(persisted.isActive());
            assertEquals(100, persisted.getCapacity());
        } finally {
            worker.shutdownNow();
            if (worker.awaitTermination(15, TimeUnit.SECONDS)) {
                facilities.deleteById(id);
            }
        }
    }
}
