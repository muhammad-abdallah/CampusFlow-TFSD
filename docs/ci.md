# CampusFlow GitLab CI

The GitLab pipeline runs a Java 25 build against a disposable MariaDB 11.8 service. It uses the Gradle wrapper, runs all unit and integration tests and builds the application JAR. No native database or developer credentials are used. The CI-only fixture passwords in the YAML are intentionally non-secret and must never be reused elsewhere. The existing Gradle test configuration supplies the test-only JWT signing key.

## Enable the pipeline

Use a GitLab Runner with a Docker executor, unprivileged containers and access to Docker Hub, Ubuntu package mirrors and Gradle/Maven repositories. The job installs the MariaDB client to check that the database accepts the test credentials before running Gradle. No Docker-in-Docker or privileged runner is needed. A runner that requires tags must have matching job tags configured by the team.

The job lives at `.gitlab/ci/campusflow-backend.yml` in the Git repository root. If the root already has a `.gitlab-ci.yml`, preserve it and add the following item to its existing `include` list (or create one if absent):

```yaml
include:
  - local: '/.gitlab/ci/campusflow-backend.yml'
```

Ensure the existing pipeline contains a `test` stage (or adjust this job's stage to an existing one) and that its workflow permits branch or merge-request pipelines. For a shared project, coordinate pipeline edits with teammates. Run GitLab CI Lint / Pipeline editor validation before merging. Push a branch to GitLab; open Build > Pipelines to check the job and download its artifacts. The Tests tab exposes JUnit results. The job is expected to execute the existing 68 tests, plus any tests added later. Failed tests fail the job.

This is continuous integration, not automatic production deployment. Local Docker Compose remains the reproducible deployment method. The pipeline does not publish an image or deploy to a remote host. Artifacts expire after 14 days. Never commit `.env.docker`, production JWT keys or administrator passwords. A successful local container build does not prove that the GitLab runner is available or that its pipeline passes.
