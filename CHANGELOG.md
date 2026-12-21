# Changelog

All notable changes to the CampusFlow backend
are documented in this file.

The project follows Semantic Versioning.

## [0.1.0] - Unreleased

### Added

- Facility and device management.
- Student and administrator authentication.
- Occupancy tracking and historical records.
- Environmental sensor measurements.
- Bidirectional device commands.
- Facility opening hours and favorites.
- Statistics and historical-average predictions.
- In-app notifications and user preferences.
- MariaDB persistence and Flyway migrations.
- OpenAPI documentation and Swagger UI.
- Docker deployment and GitLab CI configuration.
- Automated unit and integration tests.
- Synthetic demonstration data.
- Technical documentation and handover instructions.

### Fixed

- Concurrent facility update and deletion.
- Replacement of disabled occupancy devices.
- Facility description validation.

### Verification

- Baseline commit 13e5163b passed 82 automated tests.
- Zero failures, errors or skipped tests.
- Independent clean-checkout installation verified.
- Database persistence after restart verified.

### Known limitations

- Real embedded hardware integration is pending.
- Web and Android integration is pending.
- Shared GitLab pipeline execution is pending.
- Local HTTP deployment is not production-ready.
