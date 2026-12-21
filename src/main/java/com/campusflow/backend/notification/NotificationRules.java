package com.campusflow.backend.notification;

final class NotificationRules {
    private NotificationRules() {}

    static boolean crossedCrowdThreshold(int previous, int current, int capacity, int thresholdPercent) {
        long limit = (long) thresholdPercent * capacity;
        return 100L * previous < limit && 100L * current >= limit;
    }

    static boolean becameAvailable(int previous, int current, int capacity) {
        return previous >= capacity && current < capacity;
    }
}
