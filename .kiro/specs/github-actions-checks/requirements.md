# Requirements Document

## Introduction

SpeakerHelper uses GitHub Actions to validate changes before merge. The CI surface consists of two checks: Test_Check runs the Swift Package Manager test suite, and Release_Build_Check uses the existing packaging script to assemble and validate the arm64 macOS release app. Both checks run for pull requests targeting `main` and for manual workflow dispatches. Release validation does not publish a GitHub Release. Repository rules that block direct pushes to `main` are documented separately from the CI workflows.

## Glossary

- **GitHub_Actions_CI**: The repository's GitHub Actions automation that runs Test_Check and Release_Build_Check.
- **Main_Branch**: The repository branch named `main`.
- **Pull_Request_Trigger**: A GitHub Actions `pull_request` event for a pull request whose base branch is Main_Branch.
- **Workflow_Dispatch_Trigger**: A GitHub Actions `workflow_dispatch` event used to run the CI checks manually.
- **Test_Check**: The CI check that runs `swift test` from the repository root.
- **Release_Build_Check**: The CI check that builds and validates the release app bundle.
- **Release_Packaging_Script**: The repository-root `build-app.sh` script, invoked without `--install` to perform a build-only operation.
- **Release_App_Bundle**: The `dist/SpeakerHelper.app` bundle produced for macOS 14 or later on arm64 and signed with an ad-hoc signature.
- **Repository_Ruleset_Documentation**: Separate documentation describing the repository rules that block direct pushes to Main_Branch.

## Requirements

### Requirement 1: Automated Swift tests

**User Story:** As a contributor, I want the Swift test suite to run automatically, so that test regressions are visible before a pull request is merged.

#### Acceptance Criteria

1. WHEN Test_Check starts, THE Test_Check SHALL execute `swift test` from the repository root using a Swift 6 toolchain on macOS 14 or later.
2. WHEN `swift test` exits with status zero, THE Test_Check SHALL report a successful check result.
3. IF `swift test` exits with a nonzero status, THEN THE Test_Check SHALL report a failed check result.

### Requirement 2: Release app build validation

**User Story:** As a maintainer, I want every proposed change to produce a validated release app, so that packaging failures are detected before merge without publishing a release.

#### Acceptance Criteria

1. WHEN Release_Build_Check starts, THE Release_Build_Check SHALL invoke Release_Packaging_Script in build-only mode using a Swift 6 toolchain on macOS 14 or later.
2. WHEN Release_Packaging_Script completes successfully, THE Release_Build_Check SHALL verify that Release_App_Bundle exists at `dist/SpeakerHelper.app`.
3. WHEN Release_App_Bundle exists, THE Release_Build_Check SHALL verify that the bundle contains `Contents/Info.plist` and an executable file at `Contents/MacOS/SpeakerHelper`.
4. WHEN the release executable is present, THE Release_Build_Check SHALL verify that the executable includes the arm64 architecture.
5. WHEN Release_App_Bundle is assembled, THE Release_Build_Check SHALL validate the bundle using strict macOS code-signature verification.
6. IF Release_Packaging_Script exits with a nonzero status, THEN THE Release_Build_Check SHALL report a failed check result.
7. IF any release bundle validation fails, THEN THE Release_Build_Check SHALL report a failed check result.
8. WHEN Release_Packaging_Script and all release bundle validations succeed, THE Release_Build_Check SHALL report a successful check result.
9. WHEN Release_Build_Check runs from Pull_Request_Trigger or Workflow_Dispatch_Trigger, THE GitHub_Actions_CI SHALL leave all GitHub Releases unchanged and report the validation result through the check status.

### Requirement 3: CI check triggers

**User Story:** As a maintainer, I want consistent check triggers for pull requests and manual runs, so that validation covers the same two checks in both cases.

#### Acceptance Criteria

1. THE GitHub_Actions_CI SHALL define exactly two CI checks named Test_Check and Release_Build_Check.
2. THE Pull_Request_Trigger SHALL select pull requests whose base branch is Main_Branch.
3. WHEN a pull request targeting Main_Branch is opened, synchronized, or reopened, THE GitHub_Actions_CI SHALL run Test_Check and Release_Build_Check against the pull request head commit.
4. WHERE Workflow_Dispatch_Trigger is configured, WHEN a user manually dispatches the GitHub_Actions_CI workflow, THE GitHub_Actions_CI SHALL run Test_Check and Release_Build_Check.

### Requirement 4: Main branch direct-push rules

**User Story:** As a repository maintainer, I want direct pushes to `main` blocked by repository rules documented separately, so that changes reach `main` through the validated pull request path.

#### Acceptance Criteria

1. THE Repository_Ruleset_Documentation SHALL specify repository rules that reject direct pushes to Main_Branch.
2. THE Repository_Ruleset_Documentation SHALL describe the direct-push rules separately from the GitHub_Actions_CI workflow definitions.
