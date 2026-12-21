# Analytics and personal notifications
All endpoints require a student or admin JWT. Prefix `/api/v1`.

- `GET /facilities/{id}/statistics?from=<UTC instant>&to=<UTC instant>`: defaults to last seven days; maximum 31 days; half-open interval. Returns capacity and summary (sampleCount, averageOccupancy, minimumOccupancy, maximumOccupancy). Empty summary values are null, not zero. Samples include historical accepted events; duplicate events are excluded by the ingestion rules. This is a sample mean, not a time-weighted occupancy average.
- `GET /facilities/{id}/predictions?target=<UTC instant>`: defaults to now; target up to seven days ahead. Uses the same local weekday/hour (Europe/Paris) over previous four weeks, omitting incomplete future windows. At least two weeks with samples are required. Each week's sample mean is weighted equally; response includes historicalSlots, comparableWeeks, sampleCount, predictedOccupancy and predictedPercentage, or null estimates with INSUFFICIENT_DATA. This baseline is not a guaranteed forecast. No historical capacity tracking or special holiday effects.
- `GET /notifications?page=0&size=20`: own inbox, latest first, with unreadCount and pagination metadata.
- `PATCH /notifications/{id}/read`: mark own notification read (idempotent); unknown or other user's ID returns 404.
- `GET /users/me/notification-preferences`: defaults enabled, both alert types enabled, threshold 80.
- `PUT /users/me/notification-preferences`: replace settings with `{ "enabled": true, "crowdAlertsEnabled": true, "availabilityAlertsEnabled": true, "crowdThresholdPercent": 80 }` (threshold 1–100).

Alerts are persisted in the same transaction as a newly applied LIVE occupancy update. Only active accounts that favorited the facility are eligible. Crowd alerts fire on crossing upward through each user's threshold; availability alerts fire when a full/overcrowded facility becomes non-full. No alert for initial, stale, duplicate or out-of-order readings. Notifications are in-app only, not push messages. Repeated crossings may generate repeated notifications. No automatic expiration/retention. No SQL migration required.
