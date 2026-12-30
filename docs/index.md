# CampusFlow

**Backend technical documentation**

CampusFlow is a platform designed to monitor facility
occupancy and availability.

The backend provides REST APIs, persistent storage,
authentication, device management, occupancy tracking,
analytics and notifications.

!!! info "Project context"
    CampusFlow is a collaborative academic project developed
    within the CPS2 Master's programme at Mines Saint-Étienne
    and Université Jean Monnet.

    This repository contains the individual backend module
    and its TFSD engineering infrastructure.

## Explore the documentation

<div class="grid cards" markdown>

- :material-docker: **Docker deployment**

    ---

    Configure and run the multi-container application.

    [Deployment guide](docker.md)

- :material-sitemap: **Architecture**

    ---

    Understand the backend components and their interactions.

    [Architecture](architecture.md)

- :material-database: **Database**

    ---

    Explore the relational schema, migrations and persistence.

    [Database documentation](database.md)

- :material-api: **REST API**

    ---

    Discover the application interfaces and security contracts.

    [OpenAPI documentation](openapi.md)

- :material-test-tube: **Testing**

    ---

    Review the automated tests and verification procedures.

    [Testing documentation](testing.md)

- :material-source-branch: **Continuous integration**

    ---

    Explore the Java build matrix and automated analysis.

    [CI documentation](ci.md)

- :material-tag: **Releases**

    ---

    Access the release procedure, artifacts and changelog.

    [Release documentation](release.md)

- :material-school: **TFSD assessment**

    ---

    Review the assignment implementation and technical evidence.

    [Assessment README](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/README-TFSD.md)

</div>

## Technology stack

| Technology | Purpose |
|---|---|
| Java 21 and 25 | Application build and execution |
| Spring Boot | Backend application framework |
| Spring Security | Authentication and authorization |
| MariaDB | Relational persistence |
| Flyway | Database migrations |
| Gradle | Build automation |
| Docker Compose | Multi-container deployment |
| GitHub Actions | Continuous integration and release automation |
| Gitleaks | Automated secret analysis |
| Material for MkDocs | Technical documentation |

## Verified engineering results

| Verification | Result |
|---|---|
| Java 21 automated tests | 82/82 passed |
| Java 25 automated tests | 82/82 passed |
| Automated secret analysis | Passed |
| Automated release | v0.1.1 |
| Published release assets | 5/5 verified |
| Generated changelog | Exact Git history match |

## Project resources

- [Source repository](https://github.com/muhammad-abdallah/CampusFlow-TFSD)
- [GitHub Actions](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions)
- [Published releases](https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases)
- [OpenAPI JSON contract](openapi.json)

!!! warning "Development status"
    CampusFlow is an academic prototype.
    Production deployment and complete integration with the
    other semester project components require additional
    verification.
