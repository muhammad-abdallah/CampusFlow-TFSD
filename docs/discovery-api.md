# Facility discovery API

Base path: `/api/v1`. All routes require `Authorization: Bearer <JWT>` from a STUDENT or ADMIN account, except schedule replacement which requires ADMIN. No new database migration.

## Search and filtering

`GET /facilities?search=library&type=LIBRARY`

Both parameters are optional and combined with AND. Search is a case-insensitive literal substring of name, description or address; whitespace is trimmed and the search text is limited to 150 characters. Type is the existing FacilityType enum. Inactive facilities are excluded. Response remains the existing JSON array of FacilityResponse; no pagination in this batch.

## Opening hours

`GET /facilities/{id}/opening-hours` returns `{facilityId, timeZone, configured, openNow, hours}`.

`PUT /facilities/{id}/opening-hours` (admin only) replaces the whole weekly schedule atomically. Example:

```json
{"hours":[{"dayOfWeek":"MONDAY","openingTime":"08:00","closingTime":"12:00"},{"dayOfWeek":"MONDAY","openingTime":"13:00","closingTime":"18:00"}]}
```

Use ISO weekday names and local times (whole-second precision). Closing before opening means overnight; Sunday can wrap into Monday. Opening is inclusive, closing exclusive. Equal endpoints, overlapping intervals and more than 70 intervals are rejected with 400. An empty list means no schedule configured, not known closed: `configured=false`, `openNow=null`. All local times use Europe/Paris including DST; no special holiday exceptions or explicit 24-hour intervals yet. Missing or inactive facility: 404.

## Favorites

`GET /favorites` returns the authenticated user's active favorite facilities (array of `{facilityId,name,type,address,capacity,createdAt}`).

`PUT /favorites/{facilityId}` adds a favorite or returns the existing one with HTTP 200. No request body or user ID. Inactive or missing facility: 404. `DELETE /favorites/{facilityId}` returns 204, including when not previously favorited. Inactive favorites are hidden but can be removed. The authenticated JWT subject defines ownership; administrators cannot use this endpoint to read another user's favorites. Repeated adds/deletes are safe.
