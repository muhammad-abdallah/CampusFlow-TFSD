# Continuous integration and delivery

The independent CampusFlow backend repository uses GitHub
Actions for automated verification and release publication.

The collaborative semester project retains its separate
GitLab CI configuration.

## GitHub Actions

### Workflow architecture

```mermaid
flowchart TD
    A[Push or pull request] --> B[Java 21 build and tests]
    A --> C[Java 25 build and tests]
    A --> D[Gitleaks security analysis]
    B --> E{All required jobs passed?}
    C --> E
    D --> E
    E -->|No| F[Verification failed]
    E -->|Yes| G[Verification successful]
    G --> H{Version tag push?}
    H -->|No| I[CI completed]
    H -->|Yes| J[Publish GitHub Release]
```

### Workflow configuration

The workflow is defined in
[ci.yml](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/.github/workflows/ci.yml).

It executes automatically on pushes and pull requests,
and supports manual execution.

| Job | Responsibility |
|---|---|
| Java 21 | Compile, test and package the application |
| Java 25 | Compile, test and package the application |
| Gitleaks | Detect secrets in Git history |
| Release | Publish verified artifacts on version-tag pushes |

Each Java job uses an independent MariaDB service container
with disposable credentials.

### Verified test results

| Metric | Java 21 | Java 25 |
|---|---:|---:|
| Tests | 82 | 82 |
| Passed | 82 | 82 |
| Failures | 0 | 0 |
| Errors | 0 | 0 |
| Skipped | 0 | 0 |

All 164 test executions passed during the verified release
pipeline.

### Automated security analysis

Gitleaks scans the reachable Git history using a pinned
Docker image, read-only repository access and secret redaction.

Two historical findings were verified as public test-only
JWT fixtures and excluded through precise fingerprints
in `.gitleaksignore`.

No complete detection rule is disabled.

### Artifacts and releases

Each successful Java matrix execution publishes an
executable JAR and automated test reports.

Temporary CI artifacts are retained for 14 days.

Version-tag pushes additionally trigger automated release
publication after successful verification.

See the [release procedure](release.md) for versioning,
artifact publication and changelog generation.

### Verification evidence

- [Successful Java matrix](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52257198423)
- [Successful automated analysis](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52258608010)
- [Successful release pipeline](https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52677101647)
- [Published release v0.1.1](https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases/tag/v0.1.1)

Continuous integration and release publication do not
automatically deploy the backend application to production.

Local Docker Compose remains the reproducible application
deployment method.

---

## GitLab CI — collaborative project

The GitLab pipeline runs a Java 25 build against a disposable MariaDB 11.8 service. It uses the Gradle wrapper, runs all unit and integration tests and builds the application JAR. No native database or developer credentials are used. The CI-only fixture passwords in the YAML are intentionally non-secret and must never be reused elsewhere. The existing Gradle test configuration supplies the test-only JWT signing key.

### Enable the pipeline

Use a GitLab Runner with a Docker executor, unprivileged containers and access to Docker Hub, Ubuntu package mirrors and Gradle/Maven repositories. The job installs the MariaDB client to check that the database accepts the test credentials before running Gradle. No Docker-in-Docker or privileged runner is needed. A runner that requires tags must have matching job tags configured by the team.

The standalone backend job lives at `.gitlab/ci/campusflow-backend.yml` in the Git repository root. If moved into a team monorepo, adapt the include path, working directory, cache keys and artifact paths to the actual layout before running it. If the root already has a `.gitlab-ci.yml`, preserve it and add the following item to its existing `include` list (or create one if absent):

```yaml
include:
  - local: '/.gitlab/ci/campusflow-backend.yml'
```

Ensure the existing pipeline contains a `test` stage (or adjust this job's stage to an existing one) and that its workflow permits branch or merge-request pipelines. For a shared project, coordinate pipeline edits with teammates. Run GitLab CI Lint / Pipeline editor validation before merging. Push a branch to GitLab; open Build > Pipelines to check the job and download its artifacts. The Tests tab exposes JUnit results. The job executes the configured test suite. After hardening, 82 tests are expected; confirm the actual total and failures from the JUnit report. Failed tests fail the job.

This is continuous integration, not automatic production deployment. Local Docker Compose remains the reproducible deployment method. The pipeline does not publish an image or deploy to a remote host. Artifacts expire after 14 days. Never commit `.env.docker`, production JWT keys or administrator passwords. A successful local container build does not prove that the GitLab runner is available or that its pipeline passes.
