# Changelog

All notable changes to the CampusFlow backend
are documented in this file.

The project follows Semantic Versioning.

## Changes after 0.1.1 (main branch)

- Automated main-only MkDocs publication to GitHub Pages.
- Independent Docker deployment, persistence and security verification.
- Docker demonstration video and assessment documentation.
- Documentation consistency and archive setup fixes.

## [0.1.1] - Automated release

- Configurable Java toolchain and Java 21/25 build and test matrix.
- Automated Gitleaks analysis with precise historical test-fixture exceptions.
- Tag-triggered publication of executable JARs, test reports and changelog.
- Both Java targets passed all 82 tests.

The published release and its generated changelog are available on
[GitHub](https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases/tag/v0.1.1).

## [0.1.0] - Verified baseline tag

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
- Final collaborative release acceptance remains separate from the verified
  backend baseline. Earlier shared GitLab pipeline results are recorded in
  [CI documentation](docs/ci.md).
- Local HTTP deployment is not production-ready.
