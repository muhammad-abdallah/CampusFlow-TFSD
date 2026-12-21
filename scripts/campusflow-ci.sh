#!/usr/bin/env bash
set -Eeuo pipefail
fail(){ printf 'ERROR: %s\n' "$*" >&2; exit 1; }
[[ $# -eq 0 ]] || fail 'Usage: bash scripts/campusflow-ci.sh'
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[[ -f gradlew && -f build.gradle && -f gradle/wrapper/gradle-wrapper.properties && -f compose.yaml ]] || fail 'Place this script in backend/scripts/ after Docker setup.'
grep -q TEST_DB_URL build.gradle || fail 'Missing isolated Gradle test configuration.'
command -v python3 >/dev/null || fail 'Python 3 is required.'
root=$(git rev-parse --show-toplevel) || fail 'No Git repository found.'
python3 - "$root" "$PWD" <<'PY'
from pathlib import Path
import sys
root, backend = map(lambda v: Path(v).resolve(), sys.argv[1:])
rel = backend.relative_to(root).as_posix()
if rel != '.' and not all(c.isalnum() or c in '/_.-' for c in rel):
    sys.exit('Unsupported backend path; configure CI manually.')
prefix = '' if rel == '.' else rel + '/'
job_path = '.gitlab/ci/campusflow-backend.yml'
job = '''# CampusFlow backend CI. Credentials below are disposable CI-only fixtures.
# Never reuse them in development or production.
campusflow_backend_verify:
  stage: test
  image: eclipse-temurin:25-jdk-noble
  services:
    - name: mariadb:11.8
      alias: db-test
      variables:
        MARIADB_DATABASE: campusflow_test
        MARIADB_USER: campusflow_app
        MARIADB_PASSWORD: campusflow-ci-test-only-2026
        MARIADB_ROOT_PASSWORD: campusflow-ci-root-only-2026
  variables:
    FF_NETWORK_PER_BUILD: "true"
    GRADLE_USER_HOME: "$CI_PROJECT_DIR/.gradle-ci"
  cache:
    key:
      files:
        - @PREFIX@gradle/wrapper/gradle-wrapper.properties
        - @PREFIX@build.gradle
    paths:
      - .gradle-ci/wrapper/
      - .gradle-ci/caches/modules-2/
    policy: pull-push
  before_script:
    - cd "$CI_PROJECT_DIR/@REL@"
    - chmod +x gradlew
    - apt-get update -qq && apt-get install -y --no-install-recommends mariadb-client
    - |
      # Explicitly set both datasource and Flyway credentials: the Docker tests
      # established that supplying only DB_PASSWORD is insufficient here.
      export DB_URL=jdbc:mariadb://db-test:3306/campusflow_test
      export TEST_DB_URL="$DB_URL"
      export DB_USERNAME=campusflow_app DB_PASSWORD=campusflow-ci-test-only-2026
      export SPRING_DATASOURCE_URL="$DB_URL" SPRING_FLYWAY_URL="$DB_URL"
      export SPRING_DATASOURCE_USERNAME="$DB_USERNAME" SPRING_FLYWAY_USER="$DB_USERNAME"
      export SPRING_DATASOURCE_PASSWORD="$DB_PASSWORD" SPRING_FLYWAY_PASSWORD="$DB_PASSWORD"
      export SPRING_JPA_HIBERNATE_DDL_AUTO=validate SPRING_FLYWAY_ENABLED=true SPRING_FLYWAY_CLEAN_DISABLED=true
      export CAMPUSFLOW_ADMIN_BOOTSTRAP=false CAMPUSFLOW_DOCS_ENABLED=false
      ready=false
      for attempt in $(seq 1 60); do
        if MYSQL_PWD="$DB_PASSWORD" mariadb --skip-ssl --connect-timeout=3 --protocol=TCP -h db-test -u "$DB_USERNAME" campusflow_test -e 'SELECT 1' >/dev/null 2>&1; then
          ready=true
          break
        fi
        sleep 2
      done
      if [ "$ready" != true ]; then
        echo 'CI MariaDB did not accept the test credentials.' >&2
        exit 1
      fi
  script:
    - ./gradlew --no-daemon clean build
    - test -n "$(find build/test-results/test -name 'TEST-*.xml' -print -quit)"
    - test -n "$(find build/libs -name '*.jar' ! -name '*-plain.jar' -print -quit)"
  artifacts:
    when: always
    expire_in: 14 days
    reports:
      junit: '@PREFIX@build/test-results/test/TEST-*.xml'
    paths:
      - '@PREFIX@build/reports/tests/test/'
      - '@PREFIX@build/test-results/test/'
      - '@PREFIX@build/libs/*.jar'
  rules:
    - if: '$CI_PIPELINE_SOURCE == "merge_request_event"'
    - if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_BRANCH'
    - if: '$CI_PIPELINE_SOURCE == "web"'
'''.replace('@PREFIX@',prefix).replace('@REL@',rel)
entry = '''# CampusFlow GitLab CI entry point.
# Avoid duplicate branch and merge-request pipelines.
workflow:
  rules:
    - if: '$CI_PIPELINE_SOURCE == "merge_request_event"'
    - if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_BRANCH && $CI_OPEN_MERGE_REQUESTS'
      when: never
    - if: '$CI_PIPELINE_SOURCE == "push" && $CI_COMMIT_BRANCH'
    - if: '$CI_PIPELINE_SOURCE == "web"'
include:
  - local: '/.gitlab/ci/campusflow-backend.yml'
'''
doc = '''# CampusFlow GitLab CI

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
'''
files = {root/job_path: job, backend/'docs/ci.md':doc}
entry_path=root/'.gitlab-ci.yml'
existing_entry=entry_path.exists()
if entry_path.is_symlink(): sys.exit('Refusing symbolic link: '+str(entry_path))
if not existing_entry or entry_path.read_text()==entry:
    files[entry_path]=entry
for path, text in files.items():
    if path.is_symlink() or (path.exists() and (not path.is_file() or path.read_text()!=text)):
        sys.exit(f'Existing file differs: {path}. No generated files changed.')
for path,text in files.items():
    if path.exists(): print('Kept   ',path.relative_to(root))
    else:
        path.parent.mkdir(parents=True,exist_ok=True)
        path.write_text(text)
        print('Created',path.relative_to(root))
if existing_entry and entry_path not in files:
    print('Existing root pipeline preserved. Add this item to its include list if not already present:')
    print("  - local: '/.gitlab/ci/campusflow-backend.yml'")
    print('Check the test stage and workflow rules; see docs/ci.md.')
print('CI files ready. Run GitLab CI Lint and push to an authorized project to verify the actual pipeline.')
PY
printf '\nGit repository root: %s\n' "$root"
git -C "$root" status --short
