# Implementation Plan: GitHub Actions Checks

## Overview

Implement the approved validation-only CI design: one `CI` workflow with exactly `Test_Check` and `Release_Build_Check`, exercised on pull requests to `main` and manual dispatches. Verify both success and failure paths, then document and configure the separate repository ruleset that makes the two checks mandatory and blocks direct pushes. No task publishes a release, installs the app, or changes the packaging script, Swift package, or application code.

## Tasks

- [ ] 1. Create the two-job CI workflow and shared execution policy
  - Create `.github/workflows/ci.yml` as the only CI workflow, named `CI`, with exactly two independent jobs: `test` named `Test_Check` and `release` named `Release_Build_Check`. Do not add a `needs` relationship or any third job.
  - Configure `pull_request` for base branch `main` with types `opened`, `synchronize`, and `reopened`, plus `workflow_dispatch` with no inputs.
  - Set workflow-level `permissions` to `contents: read`, with no write permissions, secrets, release actions, deployment credentials, or artifact uploads.
  - Set the concurrency group to `${{ github.workflow }}-${{ github.event.pull_request.number || github.run_id }}` and cancel in-progress runs only for pull requests.
  - Set `DEVELOPER_DIR` to `/Applications/Xcode_26.3.app/Contents/Developer` and use `macos-15` for both jobs. Do not use `macos-latest`, a floating Xcode selection, or a third-party Xcode setup action.
  - In each job, check out `actions/checkout` pinned to commit `3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1, which declares the Node 24 runtime), using ref `${{ github.event.pull_request.head.sha || github.sha }}`, `fetch-depth: 1`, and `persist-credentials: false`.
  - _Requirements: 2.1, 2.9, 3.1, 3.2, 3.3, 3.4_

- [ ] 2. Implement `Test_Check` as a direct Swift test gate
  - Give the `test` job a 15-minute timeout and a toolchain preflight that requires an arm64 runner, records `sw_vers`, verifies Xcode 26.3 build `17C529`, prints `swift --version`, and fails unless the Swift major version is 6.
  - Run `swift test` from the repository root with the selected toolchain on `PATH`, without a package path, test filter, `continue-on-error`, or any status-wrapping logic.
  - Confirm the job succeeds only when `swift test` exits zero and fails when it exits nonzero, independently of the release job.
  - _Requirements: 1.1, 1.2, 1.3_

- [ ] 3. Implement `Release_Build_Check` as build-only packaging validation
  - Give the `release` job a 20-minute timeout and the same checkout, arm64, Xcode 26.3/17C529, and Swift 6 preflight as `Test_Check`; additionally verify that `xcrun --find actool` resolves and record `xcrun actool --version`.
  - Invoke `./build-app.sh` from the repository root with no arguments. Do not pass `--install`, modify `build-app.sh`, install or launch the app, upload `dist/`, or create/edit/delete a GitHub Release, tag, or release asset.
  - Add a separate strict post-build validation step that fails unless `dist/SpeakerHelper.app` exists, `Contents/Info.plist` exists and passes `plutil -lint`, and `Contents/MacOS/SpeakerHelper` is executable.
  - Verify the executable with `/usr/bin/lipo "$executable" -verify_arch arm64`; verify that `Contents/Resources/Assets.car` and `Contents/Resources/AppIcon.icns` exist and are nonempty.
  - Run `/usr/bin/codesign --verify --strict --verbose=4` on the app and require its displayed signature to be exactly `Signature=adhoc`. Let any script or validation failure fail the job without attempting repair or publication.
  - _Requirements: 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8, 2.9_

- [ ] 4. Validate successful checks and failure propagation in GitHub Actions
  - Parse the workflow and inspect a run to confirm there are exactly two jobs/check names, `Test_Check` and `Release_Build_Check`, running independently and in parallel.
  - On an unmodified disposable branch, confirm both jobs succeed and their logs show arm64, the pinned Xcode 26.3 build 17C529, Swift 6, `actool`, a successful `swift test`, and all release bundle gates.
  - Using disposable, unmerged commits, verify that a failing test fails only `Test_Check` and that packaging failures fail `Release_Build_Check` without running later validation as a success.
  - Exercise the release gates individually with temporary fixtures: missing bundle, plist, executable, execute bit, arm64 architecture, `Assets.car`, or `AppIcon.icns`, plus an invalid post-signing modification. Confirm each corresponding assertion fails and that a valid rebuild restores success.
  - Verify a deliberately unavailable or wrong Xcode path fails toolchain preflight before tests or packaging; do not change the approved pin merely to accommodate an unreviewed runner image.
  - _Requirements: 1.1, 1.2, 1.3, 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8_

- [ ] 5. Validate triggers, revision selection, concurrency, and release immutability
  - Open disposable pull requests against `main` and a non-`main` base; confirm only the `main`-targeted pull request runs, and that opening, pushing, and reopening it each run both jobs against the pull-request head SHA rather than the synthetic merge commit.
  - Dispatch the workflow manually from a selected ref and confirm both jobs check out that ref's `github.sha`; confirm manual runs do not cancel one another.
  - Push twice while an older pull-request run is active and confirm the obsolete run is canceled while the newest head receives both checks.
  - Record GitHub Release IDs, tags, and asset metadata before and after pull-request and manual runs; confirm they are unchanged and no release or tag is created.
  - Inspect the run to confirm effective token permissions are read-only, no secrets or persisted checkout credentials are used, no artifacts are retained, and fork pull requests receive the same validation-only boundary.
  - _Requirements: 2.9, 3.1, 3.2, 3.3, 3.4_

- [ ] 6. Document the required checks and main-branch protection separately
  - Create repository-administration documentation outside `.github/workflows/`, such as `docs/repository-ruleset.md`, describing an active ruleset targeting `main` that requires a pull request before merging and rejects direct pushes.
  - Document required status checks named exactly `Test_Check` and `Release_Build_Check`, sourced from the GitHub Actions app and selected from a completed run so the check-source association is correct.
  - Include guidance to require branches to be up to date before merging when strict merge-result validation is desired, to block force pushes and branch deletion, and to restrict bypass actors to a documented emergency administrator path.
  - State that the workflow only supplies checks and the repository ruleset enforces them; a GitHub Release is a separate, explicitly authorized operation with its own credentials and review, never part of this CI workflow.
  - Note that enabling a merge queue later requires adding and verifying a `merge_group` trigger first.
  - _Requirements: 4.1, 4.2_

- [ ] 7. Configure and verify the repository ruleset
  - As a repository maintainer, create or update the active `main` ruleset in GitHub to match the separate documentation: require pull requests, require both `Test_Check` and `Release_Build_Check`, block force pushes and deletion, and apply the documented bypass policy.
  - Verify from repository settings that both required checks are attached to the GitHub Actions check source and that no additional CI check is required by this feature.
  - Confirm a direct push to `main` is rejected and that a disposable pull request cannot merge until both required checks pass on the latest revision.
  - Run one final pull-request validation and one manual dispatch after the ruleset is active; confirm both checks pass, the release inventory remains unchanged, and the approved workflow design has not gained publishing, installation, artifact-retention, or extra-job behavior.
  - _Requirements: 2.9, 3.1, 3.2, 3.3, 3.4, 4.1, 4.2_

## Notes

- Verification uses the design's deterministic workflow-shape, hosted-run, fault-injection, metadata-comparison, and repository-settings checks; randomized property-based testing is not applicable to these CI and repository-administration behaviors.
- Fault-injection commits and pull requests must remain disposable and unmerged.
- Tasks 6 and 7 require repository-maintainer access for documentation of the chosen administration location and GitHub ruleset configuration; workflow files alone cannot enforce branch protection.

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1"] },
    { "id": 1, "tasks": ["2", "3"] },
    { "id": 2, "tasks": ["4", "5"] },
    { "id": 3, "tasks": ["6"] },
    { "id": 4, "tasks": ["7"] }
  ]
}
```
