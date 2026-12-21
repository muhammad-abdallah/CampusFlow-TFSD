package com.campusflow.backend.analytics;

import java.util.List;
import java.util.Objects;

/** Each comparable historical week has equal weight; missing weeks are not zero. */
final class PredictionModel {
    private PredictionModel() {}

    static Double estimateFromWeeklyMeans(List<Double> means) {
        var comparable = means.stream().filter(Objects::nonNull).toList();
        if (comparable.size() < 2) {
            return null;
        }
        double mean = comparable.stream().mapToDouble(Double::doubleValue).average().orElseThrow();
        return Math.round(mean * 100.0) / 100.0;
    }
}
