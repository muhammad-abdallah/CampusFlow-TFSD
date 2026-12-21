# Release procedure

This document defines the release gates for the semester backend. The Gradle version is currently `0.1.0`; no final release tag, package publication or shared CI result is asserted here. Coordinate the version and repository structure with the team before creating a tag.

## 1. Verify

- [ ] Review the final source and documentation diff (`git diff --check`).
- [ ] Run the complete Docker Gradle build and inspect the test report totals (see [testing](testing.md)).
- [ ] Export the current OpenAPI contract; confirm the expected 38 operations and both security schemes.
- [ ] Run the isolated clean-checkout acceptance procedure on the final committed version and record its SHA and output.
- [ ] Verify actual gateway/embedded, web and Android integration; record failures and limitations.
- [ ] Run the shared GitLab pipeline; check JUnit results and JAR artifact.

## 2. Document

- [ ] Check the README from a fresh checkout and resolve broken local links.
- [ ] Verify architecture, database and API documentation against source and migrations.
- [ ] Record test results, exact commit and unresolved limitations without claiming unexecuted tests.
- [ ] Verify team contributions, source attribution and course AI disclosure requirements.
- [ ] Keep operational scripts and required build files; review obsolete development generators separately without rewriting Git history.
- [ ] Ensure private configuration and credentials are excluded from Git and artifacts.

## 3. Release

After the team approves a version, update `version` in `build.gradle` to the agreed value and verify the resulting versioned artifact. Commit the release changes, repeat acceptance on that commit and ensure the working tree is clean. Coordinate branch names and the remote with the team; do not force-push or overwrite another team's CI configuration.

Example commands for an agreed version (illustrative, not yet executed):

```bash
git status --short
git log -1 --oneline
git remote -v
# After the version change, commit, full verification and team approval:
git tag -a v0.1.0 -m "CampusFlow backend v0.1.0"
git show v0.1.0 --no-patch
# Push the approved branch and tag only to the authorized team remote.
```

The example version is a proposal, not a course requirement. Current CI rules cover branch, merge request and manually triggered pipelines, not a dedicated tag-release job. Verify the tagged commit via its branch/MR pipeline and use its JAR artifact or the documented local Docker build. Do not claim automated publication.

Create a GitLab release for the agreed tag if the team uses GitLab Releases. Include the commit SHA, version, changes, installation link, verified test summary, known limitations and links to the build artifact if available. Preserve the final source and reproducible instructions; no local database dump or credential file is needed.

## Release record (complete when verified)

| Item | Status |
|---|---|
| Release version/tag | 0.1.0 candidate; tag pending |
| Final commit SHA | Pending |
| Automated test totals | Pending final evidence |
| Clean-checkout result | Pending final version |
| GitLab pipeline and artifact | Pending |
| Integrated demonstration | Pending |
| Known limitations | [Development notes](development.md) |
