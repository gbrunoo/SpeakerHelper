# Design Document

## Overview

The CI design is one GitHub Actions workflow with exactly two independent jobs. The `test` job runs the Swift package tests. The `release` job runs the repository's packaging script in build-only mode and then applies explicit bundle, architecture, icon, and signature checks.

Both jobs run on an arm64 macOS 15 hosted runner with an explicitly selected Xcode 26 toolchain. The workflow is validation only: it does not upload a release, create a tag, mutate a GitHub Release, or install the app on the runner.

The implementation targets are `.github/workflows/ci.yml` and separate branch-ruleset documentation. This design phase does not create either file.

## Scope and Non-Goals

### In scope

- `swift test` from the repository root.
- A release build through `./build-app.sh` with no arguments.
- Validation of `dist/SpeakerHelper.app`, its required contents, arm64 executable, Icon Composer outputs, and ad-hoc signature.
- Pull requests targeting `main` and manual workflow dispatches.
- Least-privilege token permissions, concurrency behavior, failure reporting, and deterministic verification.
- Separate guidance for a repository ruleset that requires pull requests and both checks.

### Out of scope

- Publishing a GitHub Release or uploading release assets.
- Developer ID signing, notarization, stapling, or distribution.
- Installing or launching the app on the CI runner.
- Deployment, release-version management, or changelog generation.
- Adding push, schedule, tag, or merge-queue triggers.
- Modifying `build-app.sh`, the Swift package, or application code.

## Architecture

### Workflow shape

| Concern | Design |
|---|---|
| Workflow | One workflow named `CI`, stored at `.github/workflows/ci.yml` |
| Job IDs | Exactly `test` and `release` |
| Check-run names | `Test_Check` and `Release_Build_Check`, respectively |
| Job relationship | Independent and parallel; neither uses `needs` on the other |
| Pull-request trigger | `pull_request` with base branch `main` and types `opened`, `synchronize`, `reopened` |
| Manual trigger | `workflow_dispatch` using GitHub's standard ref selector |
| Runner | `macos-15`, which is the arm64 M1 runner label |
| Toolchain | Xcode 26.3, build 17C529, selected explicitly rather than relying on the image default |
| Token | `contents: read`; all other `GITHUB_TOKEN` scopes are none |
| Artifacts | None retained; `dist/` is ephemeral build output |
| GitHub Releases | Never created, edited, deleted, or published |

The descriptive names "test check" and "release check" refer to these two jobs. The job `name` values are the names GitHub exposes to branch protection, so they must remain `Test_Check` and `Release_Build_Check`; neither job may expose an additional check.

### Pinned environment and why it is suitable

The selected environment is `macos-15` plus:

```text
/Applications/Xcode_26.3.app/Contents/Developer
```

This choice is based on the current official runner metadata:

- The [GitHub-hosted runner reference](https://docs.github.com/en/actions/reference/runners/github-hosted-runners) maps the `macos-15` label to the arm64 M1 image, whose manifest is `macos-15-arm64-Readme.md`.
- The [macOS 15 arm64 image manifest](https://github.com/actions/runner-images/blob/main/images/macos/macos-15-arm64-Readme.md) lists Xcode 26.3, build 17C529, at `/Applications/Xcode_26.3.app`, with the macOS 26.2 SDK. The observed image version was 20261130.0572.1.
- Xcode 26.3 supplies a Swift 6 toolchain and the Xcode 26 `actool` generation required for the Icon Composer `.icon` input used by `build-app.sh`. The workflow still verifies the Swift major version at runtime instead of assuming it.
- Building on arm64 avoids relying on cross-compilation for the required arm64 executable. The package's macOS 14 deployment target remains unchanged; compiling with a newer SDK does not raise `LSMinimumSystemVersion`.

The image's default Xcode is intentionally not used. `macos-latest` is also not used because it can move to a different major OS and toolchain without a repository change.

A hosted image label is not an immutable OS snapshot: GitHub updates the contents behind `macos-15`. Pinning here means a fixed runner-label family and an exact Xcode application path/version. Every run records `sw_vers` output and rejects an unexpected Xcode version. A truly immutable OS image would require a controlled self-hosted or custom image and is not justified for this small validation workflow.

### Source revision selection

Both jobs check out the exact revision being validated:

- For `pull_request`, use `github.event.pull_request.head.sha`, not the synthetic merge commit and not a moving branch name.
- For `workflow_dispatch`, use `github.sha`, which identifies the selected ref's commit at dispatch time.
- Use a shallow checkout, and do not persist the checkout token into the local Git configuration.

This makes the two check results attributable to the same commit and avoids validating a different tree from the one shown as the pull-request head.

## Data Models

This feature does not change an application data store or add a serialized data format. Its design contracts are the small set of values passed between CI stages:

| Contract | Fields | Invariant |
|---|---|---|
| `ValidatedRevision` | Event name, optional PR base/head, checkout ref | Checkout ref resolves to the PR head SHA for pull requests and the dispatch SHA for manual runs |
| `ToolchainPin` | Runner label, developer directory, Xcode version/build, Swift major, architecture | `macos-15`, Xcode 26.3 build 17C529, Swift 6, and `arm64` are all verified before validation commands run |
| `ReleaseBundle` | App path, Info.plist path, executable path, icon outputs, signature | The bundle is rooted at `dist/SpeakerHelper.app`, contains an executable arm64 Mach-O, includes nonempty icon outputs, and has a strict valid ad-hoc signature |
| `CheckResult` | Test conclusion, release conclusion, release-mutation flag | Each conclusion is derived from its own job's exit statuses; release-mutation is always false |

The existing `Info.plist` remains the source of bundle metadata and is consumed through `plutil` and macOS bundle validation. No generated Swift model is required.

## Workflow Contract

The following is the target design. It is a specification for later implementation, not a file created by this phase.

```yaml
name: CI

on:
  pull_request:
    branches: [main]
    types: [opened, synchronize, reopened]
  workflow_dispatch:

permissions:
  contents: read

concurrency:
  group: ${{ github.workflow }}-${{ github.event.pull_request.number || github.run_id }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}

env:
  DEVELOPER_DIR: /Applications/Xcode_26.3.app/Contents/Developer

jobs:
  test:
    name: Test_Check
    runs-on: macos-15
    timeout-minutes: 15
    steps:
      - name: Check out the validated revision
        uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          ref: ${{ github.event.pull_request.head.sha || github.sha }}
          fetch-depth: 1
          persist-credentials: false

      - name: Verify pinned toolchain
        run: |
          set -euo pipefail
          export PATH="$DEVELOPER_DIR/usr/bin:$PATH"
          test "$(uname -m)" = "arm64"
          sw_vers
          test "$(xcodebuild -version | sed -n '1p')" = "Xcode 26.3"
          test "$(xcodebuild -version | sed -n '2p')" = "Build version 17C529"
          swift --version
          swift --version | grep -Eq 'Apple Swift version 6\.'

      - name: Run Swift tests
        run: |
          export PATH="$DEVELOPER_DIR/usr/bin:$PATH"
          swift test

  release:
    name: Release_Build_Check
    runs-on: macos-15
    timeout-minutes: 20
    steps:
      - name: Check out the validated revision
        uses: actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1 # v7.0.1
        with:
          ref: ${{ github.event.pull_request.head.sha || github.sha }}
          fetch-depth: 1
          persist-credentials: false

      - name: Verify pinned toolchain and icon compiler
        run: |
          set -euo pipefail
          export PATH="$DEVELOPER_DIR/usr/bin:$PATH"
          test "$(uname -m)" = "arm64"
          test -d "$DEVELOPER_DIR"
          test "$(xcodebuild -version | sed -n '1p')" = "Xcode 26.3"
          test "$(xcodebuild -version | sed -n '2p')" = "Build version 17C529"
          swift --version
          swift --version | grep -Eq 'Apple Swift version 6\.'
          xcrun --find actool
          xcrun actool --version

      - name: Build release app without installing
        run: |
          export PATH="$DEVELOPER_DIR/usr/bin:$PATH"
          ./build-app.sh

      - name: Validate release app
        run: |
          set -euo pipefail
          app="dist/SpeakerHelper.app"
          executable="$app/Contents/MacOS/SpeakerHelper"
          plist="$app/Contents/Info.plist"

          test -d "$app"
          test -f "$plist"
          /usr/bin/plutil -lint "$plist"
          test -x "$executable"
          /usr/bin/lipo "$executable" -verify_arch arm64

          test -s "$app/Contents/Resources/Assets.car"
          test -s "$app/Contents/Resources/AppIcon.icns"

          /usr/bin/codesign --verify --strict --verbose=4 "$app"
          signature="$(/usr/bin/codesign --display --verbose=4 "$app" 2>&1)"
          printf '%s\n' "$signature"
          printf '%s\n' "$signature" | grep -q '^Signature=adhoc$'
```

The checkout action is pinned to a full commit SHA rather than a floating tag. The pin is `actions/checkout@3d3c42e5aac5ba805825da76410c181273ba90b1` (v7.0.1), the current official release confirmed through the [actions/checkout latest-release metadata](https://api.github.com/repos/actions/checkout/releases/latest). Its [v7.0.1 tag ref](https://api.github.com/repos/actions/checkout/git/ref/tags/v7.0.1) resolves directly to that commit, and its [action.yml at v7.0.1](https://github.com/actions/checkout/blob/v7.0.1/action.yml) declares `runs.using: node24`. This replaces v4.2.2, which declares the Node 20 runtime and is no longer supported on GitHub-hosted runners because GitHub [removed Node 20 from Actions runners on September 23, 2026](https://blog.github.com/changelog/2026-09-23-node-20-is-no-longer-available-in-github-actions/). The Xcode path and build are asserted in both jobs so an image migration cannot silently change the compiler or icon tooling.

Source facts above were rephrased for compliance with licensing restrictions.

## Components and Interfaces

### Test_Check

1. Check out the selected revision.
2. Fail immediately unless the runner is arm64, Xcode is exactly 26.3 build 17C529, and `swift --version` reports Swift 6.
3. Run `swift test` with the repository root as the working directory. Do not pass a package path or alter the test selection.
4. Let the process exit status determine the job result. No `continue-on-error`, status inversion, or shell wrapper may convert a nonzero test exit into success.
5. Run independently of Release_Build_Check so both failures are visible on the same revision.

### Release_Build_Check

1. Perform the same checkout and toolchain assertions as Test_Check.
2. Confirm that `actool` resolves from the selected Xcode toolchain and record its version.
3. Invoke `./build-app.sh` from the repository root without `--install`. The script builds with `swift build -c release --arch arm64`, assembles the app, compiles the Icon Composer asset, ad-hoc signs the bundle, and performs its own strict signature check.
4. Stop immediately if the script exits nonzero. The later validation step must not run as though packaging succeeded.
5. Apply the independent post-build gates described below.
6. Report success only when every gate succeeds.

| Gate | Deterministic assertion | Requirement coverage |
|---|---|---|
| Bundle exists | `dist/SpeakerHelper.app` is a directory | 2.2 |
| Property list | `Contents/Info.plist` is a regular file and passes `plutil -lint` | 2.3 |
| Executable | `Contents/MacOS/SpeakerHelper` is a regular executable file | 2.3 |
| Architecture | `lipo -verify_arch arm64` exits zero | 2.4 |
| Icon compilation | `Contents/Resources/Assets.car` and `Contents/Resources/AppIcon.icns` exist and are nonempty | 2.1, supporting 2.2 and 2.8 |
| Signature | `codesign --verify --strict` exits zero and the displayed signature is `adhoc` | 2.5 |
| Script failure | A nonzero `build-app.sh` exit fails the job | 2.6 |
| Validation failure | Any failed assertion fails the job | 2.7 |
| Success | All gates pass and the check succeeds | 2.8 |

The script's internal `codesign --verify --strict` remains useful, but the separate gate makes the validation requirement explicit in the workflow and provides a distinct failure location. Icon output assertions are intentional: a successful build that silently stopped producing the fallback icon would still be a packaging regression.

## Trigger and Concurrency Semantics

### Pull requests

The workflow responds only when the pull-request base is `main`. Opening, synchronizing, and reopening are included explicitly. A pull request targeting another branch produces no run. A closed-but-unmerged pull request does not trigger these checks.

For a given pull request, a newer run supersedes an older in-progress run:

```text
group = CI-<pull-request-number>
cancel-in-progress = true
```

This avoids spending macOS runner time on obsolete commits. The newest head still receives both required checks. A canceled obsolete run is not a failure of the latest revision.

### Manual runs

`workflow_dispatch` exposes the same two jobs and no publish option. A manual run uses `CI-<run_id>` as its group and does not cancel other manual runs. This prevents an accidental branch-name collision from canceling unrelated manual validations.

## Permissions and Supply-Chain Boundaries

- Set workflow-level `permissions: contents: read`. This also prevents release creation through the job token.
- Do not add `contents: write`, `id-token: write`, release actions, `gh release` commands, or deployment credentials.
- Use no repository secrets and no privileged `pull_request_target` trigger. Fork pull requests execute with the same read-only boundary.
- Set `persist-credentials: false` after checkout so subsequent scripts do not inherit a token in `.git/config`.
- Pin the one action dependency, `actions/checkout`, to a reviewed full commit SHA. The version comment is documentation; the SHA is the enforcement.
- Do not use a third-party Xcode setup action. Selecting a preinstalled path with `DEVELOPER_DIR` reduces dependencies and makes the exact toolchain visible in the log.

## Artifact Handling

No build artifact is uploaded or retained. The app is ad-hoc signed and intended only as validation output, so retaining it could be mistaken for a distributable or notarized release. The hosted VM and its `dist/` directory are discarded after the job.

If artifact retention is requested later, it should be a deliberate extension with a retention policy and explicit download-only semantics. It must not turn into a GitHub Release or add a third check without changing the requirements.

## Repository Ruleset Guidance

The ruleset documentation should live outside the workflow definitions, for example in a repository administration or contributing document. It should specify an active repository ruleset targeting `main` with:

1. **Require a pull request before merging**, preventing direct pushes to `main`.
2. **Require status checks to pass**, selecting `Test_Check` and `Release_Build_Check` from the GitHub Actions app. Select the names from a completed run so GitHub records the correct check-source association.
3. **Require branches to be up to date before merging** when strict validation of the exact merge result is desired. If a merge queue is adopted later, add and verify the corresponding `merge_group` trigger before enabling it.
4. **Block force pushes and branch deletion** for `main`.
5. **Restrict bypass actors** to a documented emergency administrator path, preferably with no routine bypass. Required reviews and stale-approval dismissal can be added independently of CI.

The workflow supplies checks; it cannot enforce them. The separate ruleset is what turns those checks into a merge gate and blocks direct pushes. The documentation should also record that a GitHub Release must be a separate, explicitly authorized operation with its own credentials and review.

## Error Handling

| Failure | Expected behavior |
|---|---|
| Selected Xcode path is absent after a runner-image change | Toolchain preflight fails before build or test; update the pin only after checking the new image manifest |
| Wrong Xcode is selected | Exact version/build assertion fails; the default image Xcode is never accepted implicitly |
| Swift is not major version 6 | Toolchain preflight fails in both jobs |
| `swift test` returns nonzero | Test_Check fails; there is no status inversion |
| Swift compilation or `actool` fails | `build-app.sh` exits nonzero and Release_Build_Check fails |
| Icon Composer input is unsupported or produces no output | The build fails, or the `Assets.car`/`AppIcon.icns` assertions fail |
| Bundle or required file is missing | The corresponding filesystem assertion fails |
| Executable loses its execute bit | `test -x` fails |
| Executable lacks arm64 | `lipo -verify_arch arm64` fails |
| Bundle is modified after signing | Strict `codesign --verify` fails |
| Signature is not ad-hoc | The signature-description assertion fails |
| A pull request receives several pushes | Obsolete PR runs are canceled and the latest head receives both checks |
| A fork pull request runs | It receives a read-only token, no secrets, and cannot publish a release |
| A required check is missing from a ruleset | GitHub configuration is incomplete; consult the separate ruleset guidance rather than adding another CI job |

A failed release build must not attempt repair by signing with a developer certificate, installing into `/Applications`, or publishing a partial app.

## Testing Strategy

### Deterministic Verification Plan

The following cases provide deterministic acceptance coverage. Fault injection uses disposable branches or commits that are not merged.

| Case | Procedure | Expected result |
|---|---|---|
| Workflow shape | Parse the workflow and inspect one run | Exactly two jobs/checks: `Test_Check` and `Release_Build_Check`; no third job |
| Pinned environment | Inspect both job logs and deliberately select an unavailable/wrong path in a test branch | Normal runs log arm64, Xcode 26.3 build 17C529, Swift 6, and `actool`; wrong paths fail preflight |
| Test success | Run the unmodified suite | Test_Check succeeds only with `swift test` exit zero |
| Test failure | Add a temporary failing test | Test_Check fails and identifies the test step; release remains independent |
| Release success | Build the unmodified app | Script and all bundle gates pass; Release_Build_Check succeeds |
| Script failure | Temporarily make packaging fail | Release job fails and does not report a successful release validation |
| Bundle defects | In separate temporary cases, remove the bundle, Info.plist, or executable; remove execute permission; substitute a non-arm64 executable; remove icon outputs | Each corresponding gate fails |
| Bad signature | Alter a signed bundle file after signing in a temporary test fixture | Strict signature verification fails |
| PR base filtering | Open disposable PRs against `main` and a non-main base | Only the `main`-targeted PR triggers the workflow |
| PR event types | Open, push to, and reopen a `main`-targeted PR | Each event runs both jobs against the current `head.sha`; logs match the PR head rather than a synthetic merge SHA |
| Manual trigger | Dispatch once from a selected ref | Both jobs run against that ref's `github.sha` |
| Superseded PR run | Push twice while an older PR run is active | The obsolete run is canceled and the newest run determines the checks |
| Release immutability | Capture release IDs, tags, and asset metadata before and after PR and manual runs | Before/after values are identical; no release or tag is created |
| Permissions | Inspect effective workflow permissions and repository state after a run | `contents: read`; no release mutation, artifact retention, or credential persistence |
| Ruleset documentation | Review the separate guidance and repository settings | Direct pushes are blocked, both exact check names are required, and bypass policy is documented |

The design-time environment verification used official runner metadata. A real GitHub-hosted run remains the final acceptance check for `actool`, because the design phase does not execute a hosted job.

## Correctness Properties

*A property is a characteristic or behavior that should hold true across all valid executions of a system.* These are integration-level invariants rather than randomized property-based tests. GitHub Actions, hosted macOS tools, GitHub Releases, and documentation are external or configuration concerns, so randomized PBT is not appropriate; the deterministic integration and example cases above are the executable verification strategy.

### Property 1: Test execution and result propagation

For any Test_Check run, `swift test` executes from the checked-out repository root on the pinned arm64 macOS 15/Swift 6 environment, and Test_Check succeeds if and only if that process exits with status zero.

**Validates: Requirements 1.1, 1.2, 1.3**

### Property 2: Release success is the conjunction of all validations

For any Release_Build_Check run, the no-argument packaging script must exit zero and every bundle existence, content, arm64, icon, and strict-signature validation must succeed; Release_Build_Check succeeds if and only if that complete conjunction holds.

**Validates: Requirements 2.1, 2.2, 2.3, 2.4, 2.5, 2.6, 2.7, 2.8**

### Property 3: Validation never mutates GitHub Releases

For any pull-request or manual workflow run, the repository's GitHub Release identities, tags, and assets are identical before and after the run, and the outcome is exposed only through the two check statuses.

**Validates: Requirements 2.9**

### Property 4: Trigger and revision selection

For any repository event, the workflow runs exactly when the event is an opened, synchronized, or reopened pull request based on `main`, or a manual dispatch; pull-request runs validate the pull-request head SHA and manual runs validate the selected ref's dispatch SHA.

**Validates: Requirements 3.2, 3.3, 3.4**

### Property 5: Exactly two checks per accepted trigger

For any accepted pull-request or manual trigger, the workflow exposes exactly two checks named Test_Check and Release_Build_Check and no additional CI job.

**Validates: Requirements 3.1**

Requirements 4.1 and 4.2 are documentation and repository-administration examples, not runtime properties; they are verified by the separate ruleset review described above.