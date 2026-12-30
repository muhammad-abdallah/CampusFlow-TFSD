# Release procedure

This document describes the automated release procedure
for the independent CampusFlow backend repository and the
additional acceptance requirements for the collaborative
semester project.

## 1. Release architecture

The backend uses GitHub Actions for continuous integration
and automated release publication.

The workflow is defined in:

[GitHub Actions workflow](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/.github/workflows/ci.yml)

Every push triggers:

- Java 21 compilation and automated tests.
- Java 25 compilation and automated tests.
- Gitleaks analysis of the Git history.
- Publication of build artifacts and test reports.

A version-tag push additionally triggers automated GitHub
Release publication after all required verification jobs
have succeeded.

Normal branch pushes do not publish releases.

```mermaid
flowchart TD
    A[Push commit or tag] --> B[Java 21 build and tests]
    A --> C[Java 25 build and tests]
    A --> D[Gitleaks analysis]
    B --> E{All required jobs passed?}
    C --> E
    D --> E
    E -->|No| F[Release blocked]
    E -->|Yes| G{Version tag?}
    G -->|No| H[CI completed]
    G -->|Yes| I[Collect verified artifacts]
    I --> J[Generate changelog]
    J --> K[Publish GitHub Release]
```

## 2. Versioning

The application uses version numbers in the form
MAJOR.MINOR.PATCH.

The application version is declared in `build.gradle`.

Annotated Git tags identify individual releases.

| Version | Purpose |
|---|---|
| `v0.1.0` | Original verified backend baseline |
| `v0.1.1` | First automatically published backend release |

The Git tag must match the Gradle application version.

For example, Gradle version `0.1.1` corresponds to Git tag
`v0.1.1`.

The release workflow verifies this correspondence before
publishing artifacts.

Existing version tags must not be overwritten.

## 3. Pre-release verification

Before creating a new backend release:

- [ ] Review the source and documentation changes.
- [ ] Verify `git diff --check`.
- [ ] Update the Gradle version.
- [ ] Verify that the normal CI pipeline passes.
- [ ] Inspect Java 21 and Java 25 test results.
- [ ] Confirm that Gitleaks analysis passes.
- [ ] Verify documentation and local repository links.
- [ ] Ensure credentials and private configuration are excluded.
- [ ] Record known limitations and unresolved issues.
- [ ] Confirm that the working tree is clean.

For additional verification procedures, see
[Testing](testing.md) and [Docker deployment](docker.md).

## 4. Triggering a release

The following procedure illustrates a future release using
version `0.1.2`. It does not create an existing release again.

First, update the version in `build.gradle`:

```groovy
version = '0.1.2'
```

Review, commit and push the version change:

```bash
git diff --check
git add build.gradle
git commit -m "chore(release): prepare version 0.1.2"
git push origin main
```

Verify the normal CI pipeline:

```bash
gh run list --workflow ci.yml --limit 5
gh run watch --exit-status
```

After confirming successful verification and selecting
the intended release commit:

```bash
git status
git log -1 --oneline
git tag -a v0.1.2 -m "CampusFlow backend v0.1.2"
git push origin v0.1.2
```

The tag push automatically initiates the release workflow.

No manual GitHub Release creation is required.

## 5. Automated release contents

Each release contains:

| Asset | Description |
|---|---|
| `campusflow-<tag>-java21.jar` | Java 21 executable Spring Boot application |
| `campusflow-<tag>-java25.jar` | Java 25 executable Spring Boot application |
| `test-reports-java21.zip` | Java 21 HTML and XML test reports |
| `test-reports-java25.zip` | Java 25 HTML and XML test reports |
| `CHANGELOG.md` | Automatically generated changelog |

GitHub additionally provides source-code archives.

The release job downloads artifacts produced by the
successful verification jobs in the same workflow execution.

The application is not rebuilt separately for publication.

## 6. Changelog generation

The previous version tag is selected from the first-parent
Git history preceding the release commit.

Commit messages and abbreviated commit hashes are extracted
from the range between the previous version and the current
release commit.

For example:

```bash
git log --format='- %s (%h)' v0.1.0..v0.1.1
```

The generated changelog also contains verification results
and a link to the corresponding CI execution.

The same changelog is published as both the release
description and a downloadable Markdown file.

A previous version tag is required by the current
implementation.

## 7. Release security

The release procedure applies the following controls:

- Successful completion of all required verification jobs.
- Validation of the version-tag format.
- Validation of the Gradle version.
- Verification that required artifacts are present.
- Automated secret detection.
- Read-only repository permissions for verification jobs.
- Write permission restricted to the release job.
- Temporary GitHub Actions authentication.
- No stored personal access token.
- No persisted Git checkout credentials.

Private configuration files, database dumps and application
credentials must not be included in release assets.

## 8. Verified release record

The first automated release is available at:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/releases/tag/v0.1.1

The corresponding pipeline is available at:

https://github.com/muhammad-abdallah/CampusFlow-TFSD/actions/runs/52677101647

| Item | Result |
|---|---|
| Release version | v0.1.1 |
| Release commit | fd68506 |
| Publication mechanism | GitHub Actions |
| Published by | github-actions[bot] |
| Java 21 tests | 82/82 passed |
| Java 25 tests | 82/82 passed |
| Total test executions | 164/164 passed |
| Failures | 0 |
| Errors | 0 |
| Skipped tests | 0 |
| Gitleaks analysis | Passed |
| Published release assets | 5 |
| Changelog commits | 5/5 verified |
| JAR archive integrity | Passed for both artifacts |
| Test-report archive integrity | Passed for both archives |
| HTML test reports | Present for both Java versions |

Independent inspection of the downloaded JARs confirmed:

| Property | Java 21 | Java 25 |
|---|---:|---:|
| Application classes | 117 | 117 |
| Class-file major version | 65 | 69 |
| Implementation version | 0.1.1 | 0.1.1 |
| XML test reports | 19 | 19 |

Both JARs contain the Spring Boot executable manifest
and the application entry point.

The downloaded changelog exactly matches the Git history
between `v0.1.0` and `v0.1.1`.

All release asset inspections passed.

## 9. Inspecting published releases

List available releases:

```bash
gh release list
```

Inspect a specific release:

```bash
gh release view v0.1.1
```

Download release assets into an isolated directory:

```bash
RELEASE_DIR=$(mktemp -d)
gh release download v0.1.1 --dir "$RELEASE_DIR"
ls -lh "$RELEASE_DIR"
```

The application requires appropriate database and runtime
configuration before executing a downloaded JAR.

See the [main README](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/README.md) and
[Docker documentation](docker.md).

## 10. Failure handling and limitations

If a required build, test or security analysis job fails,
the dependent release job does not execute.

Invalid version tags, version mismatches, missing artifacts
and changelog generation failures prevent the release
publication command from being reached.

The successful tagged release and the exclusion of release
publication during normal branch pushes have been
experimentally verified.

A deliberately failing pipeline has not been introduced
to test the failure scenario.

The downloaded executable JARs have been inspected but
not independently launched during release asset verification.

## 11. Collaborative semester project acceptance

The automated backend release does not constitute final
acceptance of the complete CampusFlow semester project.

Before the final collaborative project release, the team
must additionally complete the following verification gates.

### 11.1 Technical acceptance

- [ ] Run the complete Docker Gradle build.
- [ ] Inspect the final automated test totals.
- [ ] Export the current OpenAPI contract.
- [ ] Confirm the expected API operations and security schemes.
- [ ] Run isolated clean-checkout acceptance on the final commit.
- [ ] Verify actual gateway and embedded-device integration.
- [ ] Verify web frontend integration.
- [ ] Verify Android application integration.
- [ ] Verify the shared GitLab pipeline and its artifacts.
- [ ] Record integration failures and known limitations.

### 11.2 Documentation and handover

- [ ] Verify architecture, database and API documentation.
- [ ] Review the README from a fresh checkout.
- [ ] Record verified test results and unresolved limitations.
- [ ] Verify individual and team contributions.
- [ ] Verify source attribution and course AI disclosure requirements.
- [ ] Preserve operational scripts and required build files.
- [ ] Review obsolete development generators separately.
- [ ] Exclude local databases, credentials and private configuration.

### 11.3 Team release coordination

The final collaborative release version must be agreed
with the team.

The shared GitLab repository has its own integration and
release requirements.

The independent TFSD repository does not replace the
shared semester repository or its CI configuration.

Do not force-push, overwrite existing version tags or
modify another team member's work without coordination.

For known application limitations, see
[Development notes](development.md).

## 12. TFSD assessment documentation

Detailed implementation explanations, experimental results
and assessment evidence are available in:

[TFSD TODO 6 assessment README](https://github.com/muhammad-abdallah/CampusFlow-TFSD/blob/main/README-TFSD.md).
