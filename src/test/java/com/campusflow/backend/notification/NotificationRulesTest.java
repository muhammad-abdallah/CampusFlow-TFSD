package com.campusflow.backend.notification;

import org.junit.jupiter.api.Test;
import static org.junit.jupiter.api.Assertions.*;

class NotificationRulesTest {
    @Test
    void crowdAlertOccursOnlyOnUpwardThresholdCrossing() {
        assertTrue(NotificationRules.crossedCrowdThreshold(79, 80, 100, 80));
        assertFalse(NotificationRules.crossedCrowdThreshold(80, 90, 100, 80));
        assertFalse(NotificationRules.crossedCrowdThreshold(80, 79, 100, 80));
        assertFalse(NotificationRules.crossedCrowdThreshold(10, 79, 100, 80));
        assertTrue(NotificationRules.crossedCrowdThreshold(1, 2, 3, 60));
    }

    @Test
    void availabilityAlertRequiresTransitionFromFullToNotFull() {
        assertTrue(NotificationRules.becameAvailable(100, 99, 100));
        assertTrue(NotificationRules.becameAvailable(110, 50, 100));
        assertFalse(NotificationRules.becameAvailable(99, 80, 100));
        assertFalse(NotificationRules.becameAvailable(110, 100, 100));
    }
}
