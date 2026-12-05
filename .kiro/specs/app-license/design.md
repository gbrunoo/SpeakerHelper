# Design Document

## Overview

This design licenses SpeakerHelper under a strong-copyleft, OSI-approved GPL-family license while preserving the Licensor's commercial and redistribution freedoms for Recipients. The implementation is repository metadata and distribution plumbing only: it adds the canonical license and project notices, documents the obligations of modified distributions, and ensures the app bundle produced by `build-app.sh` carries the license and copyright notice.

No Swift runtime behavior, package dependencies, configuration formats, or test logic changes are required.

## License Selection

### Decision

Use the **GNU General Public License, version 3 only**, identified as **`GPL-3.0-only`**.

The authoritative license text is the Free Software Foundation's canonical plain-text publication:

- URL: `https://www.gnu.org/licenses/gpl-3.0.txt`
- License name: `GNU GENERAL PUBLIC LICENSE`
- Version: `Version 3, 29 June 2007`
- SPDX identifier: `GPL-3.0-only`

The project notice must state "version 3 only". It must not use the GPL's "or (at your option) any later version" wording, because this decision does not grant Recipients the option to substitute a later GPL version.

### Rationale

GPL-3.0-only satisfies the approved requirements:

- It is an OSI-approved open-source license.
- It permits commercial use, reproduction, modification, and distribution.
- Its copyleft provisions require a distributed Modified_Version to remain under the same license.
- Sections 4 and 5 require license notices, copyright notices, and modification notices to be preserved or supplied as applicable.
- Section 6 requires Corresponding Source to be provided under the same license when the work is conveyed in non-source form.
- Its express patent grant and installation-information provisions make it preferable to the older GPL-2.0 text for a new project.
- Fixing the license to version 3 avoids automatically accepting unknown future license terms while still allowing the Licensor to relicense or offer separate terms for his own work in the future.

Private modification without distribution does not trigger the source-distribution obligations. AGPL-style network-use obligations are not needed because the requirement concerns distributed Modified_Versions, not remote interaction with a hosted service.

### Alternatives Considered

| License | Decision | Reason |
|---|---|---|
| `GPL-2.0-only` | Rejected | Strong copyleft, but older and lacks GPL-3.0's express patent grant and other clarified provisions. |
| `GPL-3.0-or-later` | Not selected | Also satisfies the requirements, but allows substitution of future GPL versions. `GPL-3.0-only` gives the repository one fixed license text. |
| `AGPL-3.0-only` | Rejected | Adds network-service source obligations beyond the approved distribution-focused scope. |
| `LGPL-3.0-only` | Rejected | Permits forms of proprietary combination that do not provide the requested whole-work copyleft. |
| MIT, BSD, or Apache-2.0 | Rejected | Permissive licenses do not require distributed Modified_Versions to remain under the same license. |

## Architecture

The licensing design has three layers:

1. **Authoritative terms**: `LICENSE` contains the complete, unmodified GPL-3.0 text and a clearly separated project notice.
2. **Scope and discovery**: The project notice and `README.md` identify the copyright holder, SPDX license, and coverage of code and application assets.
3. **Distribution support**: `build-app.sh` copies the license into each generated app bundle and records the human-readable copyright in `Info.plist`.

The flow is:

```text
Repository checkout
  ├── LICENSE: canonical GPL-3.0 text + project copyright/scope notice
  ├── README.md: license summary and modified-distribution obligations
  └── build-app.sh
        └── dist/SpeakerHelper.app
              ├── Contents/Resources/LICENSE
              └── Contents/Info.plist: NSHumanReadableCopyright
```

The build does not create a corresponding-source archive automatically. A distributor of a non-source form must still satisfy GPL-3.0 section 6 by providing Corresponding Source through an allowed mechanism; bundling the license alone is not a substitute for that obligation.

## Repository Changes

### 1. Add top-level `LICENSE`

Create `/Users/gabriel/Documents/Code/GitHub/SpeakerHelperSwift/LICENSE`.

The first part of the file must be the complete contents of `https://www.gnu.org/licenses/gpl-3.0.txt`, byte-for-byte and without editing its terms. Do not substitute a shortened license, an SPDX description, or a differently formatted copy.

Append the following separator and project-specific notice after the canonical text. The separator makes clear that the project notice is not an additional GPL term or a modification of the FSF license document:

```text
================================================================================
SpeakerHelper project notice (not part of the GPL terms)
================================================================================

SpeakerHelper
Copyright (C) 2026 Gabriel Bruno

All Project Materials in this repository are licensed under the GNU General
Public License, version 3 only (SPDX-License-Identifier: GPL-3.0-only). This
includes, without limitation, source code, tests, build scripts, configuration
templates, resources, icons, images, and other application assets owned by
Gabriel Bruno.

This program is free software: you can redistribute it and/or modify it under
the terms of the GNU General Public License as published by the Free Software
Foundation, version 3 of the License.

This program is distributed in the hope that it will be useful, but WITHOUT ANY
WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A
PARTICULAR PURPOSE. See the GNU General Public License for more details.

You should have received a copy of the GNU General Public License along with
this program. If not, see <https://www.gnu.org/licenses/>.
```

The year is 2026, the year in which the project is being licensed. Existing copyright notices must be retained in future modifications, with any additional notices added separately rather than replacing Gabriel Bruno's notice.

### 2. Update `README.md`

Append this section to `/Users/gabriel/Documents/Code/GitHub/SpeakerHelperSwift/README.md`:

```markdown
## License

Copyright (C) 2026 Gabriel Bruno.

SpeakerHelper, including its source code, tests, build scripts, configuration
templates, resources, icons, and other assets, is licensed under the
**GNU General Public License v3.0 only** (`GPL-3.0-only`). See [LICENSE](LICENSE)
for the complete terms.

You may use SpeakerHelper commercially and reproduce, distribute, and modify it
under that license. If you distribute a modified version, you must license the
entire modified work under GPL-3.0-only, preserve the existing copyright and
license notices, include a copy of the license, and make the Corresponding
Source available to its recipients under the same license. State that you
changed the work and retain the required notices in the Corresponding Source.

When distributing the built app, keep `Contents/Resources/LICENSE` in the app
bundle and provide Corresponding Source as required by section 6 of the GPL.
```

This is an explanatory summary only. `LICENSE` remains authoritative if the summary and license text ever differ.

### 3. Update `build-app.sh`

Make two targeted changes in `/Users/gabriel/Documents/Code/GitHub/SpeakerHelperSwift/build-app.sh`:

1. After the existing copy of `Resources/config.toml`, copy the top-level license into the app resources:

```zsh
cp LICENSE "$APP/Contents/Resources/LICENSE"
```

2. Add this entry to the generated `Info.plist` dictionary, alongside the existing bundle metadata:

```xml
<key>NSHumanReadableCopyright</key><string>Copyright © 2026 Gabriel Bruno</string>
```

Because the script already uses `set -e`, a missing top-level `LICENSE` causes the build to stop instead of silently producing an app without the license. The script's ad-hoc signing behavior does not need to change.

### 4. Files Intentionally Unchanged

- `Package.swift`: Swift Package Manager tools version 6.0 has no package-license declaration to set. Do not add a nonexistent manifest property. Keep the package dependency-free.
- Swift sources and tests: no functional code changes are needed for this feature.
- Per-file source headers: not required by this design. The top-level scope statement is authoritative, and binary assets do not have a useful comment syntax.
- `Resources/config.toml`, icons, and other assets: no separate proprietary license is added; they are covered by the `LICENSE` scope statement.
- `.build` and `dist`: generated outputs, not separate licensing scopes. A distributed app is handled by the `build-app.sh` changes above.

If third-party material is introduced later, it must have GPL-3.0-compatible terms and its own preserved notices. The current design does not create an empty third-party-notice file or imply that any current dependency exists.

## Components and Interfaces

| Component | Responsibility and interface |
|---|---|
| `LICENSE` | Authoritative legal text, copyright notice, SPDX identifier, and all-material scope statement. It is the required source of the app-bundle license copy. |
| `README.md` | Human-readable license discovery, link to `LICENSE`, and summary of commercial and copyleft obligations. |
| `build-app.sh` | Consumes the required top-level `LICENSE` input and emits an app bundle containing `Contents/Resources/LICENSE` and the `NSHumanReadableCopyright` plist value. |
| `SpeakerHelper.app` | Distribution artifact carrying the license and copyright notice. It does not alter GPL rights or implement license enforcement. |

No runtime software interfaces are introduced. The only build-interface change is that a valid top-level `LICENSE` becomes a required input to `build-app.sh`.

## Data Models

No persistent data or Swift data models are introduced. The repository metadata contract is:

| Field | Value |
|---|---|
| SPDX license expression | `GPL-3.0-only` |
| Copyright holder | `Gabriel Bruno` |
| Copyright line | `Copyright (C) 2026 Gabriel Bruno` |
| Canonical license source | `https://www.gnu.org/licenses/gpl-3.0.txt` |
| Source license path | `LICENSE` |
| App-bundle license path | `Contents/Resources/LICENSE` |
| App-bundle copyright key | `NSHumanReadableCopyright` |
| App-bundle copyright value | `Copyright © 2026 Gabriel Bruno` |

## Error Handling

| Condition | Required behavior |
|---|---|
| Canonical license cannot be obtained while preparing the change | Stop; do not create a partial or reconstructed license file. Retry from the FSF URL or obtain the canonical text through another trusted verbatim copy. |
| `LICENSE` differs from the canonical GPL-3.0 text | Fail verification and restore the unmodified text. Keep the project notice outside the canonical block. |
| Copyright, SPDX identifier, or asset-scope notice is missing | Treat the repository change as incomplete and correct it before distribution. |
| `LICENSE` is absent when `build-app.sh` runs | Let `set -e` abort on the failed `cp`; do not publish an app bundle produced without the license. |
| A Modified_Version is distributed in non-source form | Apply GPL-3.0 section 6: provide Corresponding Source under GPL-3.0-only through an allowed mechanism, include the license, and preserve notices. Do not add DRM, signing, platform, or contractual restrictions that prevent exercise of GPL rights. |
| A future third-party dependency or asset is added | Verify license compatibility and preserve its notices before distribution; do not silently claim it is owned by Gabriel Bruno. |

## Correctness Properties

The prework classifies every acceptance criterion as a static smoke/review check. A license is fixed legal text and repository configuration, not a function over generated inputs, so these invariants do not justify a property-based testing harness. They remain universal statements for verification.

Reflection consolidated the criteria into four non-redundant invariants: license identity and canonical text are checked together; Recipient freedoms are grouped; all modified-distribution duties are grouped because they arise from the same GPL sections; repository ownership/scope and build-output behavior are checked separately from the legal terms.

### Property 1: Fixed open-source license identity

For any repository checkout of the licensed revision, `LICENSE` SHALL contain the complete canonical GNU GPL version 3 text and identify the project's selected license as `GPL-3.0-only`, with no license terms altered.

**Validates: Requirements 1.1, 3.1**

### Property 2: Recipient freedoms

For any Recipient, the unmodified GPL-3.0-only terms SHALL grant the rights to use the Project_Materials commercially, reproduce and distribute them, modify them, and distribute Modified_Versions.

**Validates: Requirements 1.2, 1.3, 1.4**

### Property 3: Copyleft follows distributed modifications

For any Modified_Version distributed by a Recipient, the GPL-3.0-only terms SHALL require the entire modified work to remain under that license, Corresponding Source to be made available under that license, a license copy to accompany the distribution, and existing copyright and license notices to be preserved.

**Validates: Requirements 2.1, 2.2, 2.3, 2.4**

### Property 4: Ownership and scope are explicit

For any first-party material in the repository, including every source, test, script, configuration template, resource, icon, and application asset, the project notice SHALL identify Gabriel Bruno as copyright holder and include that material within the `GPL-3.0-only` scope.

**Validates: Requirements 3.2, 3.3**

## Testing Strategy

### Static and integration checks

Use deterministic smoke checks rather than unit or property-based tests:

1. **Canonical text comparison**
   - Download the canonical FSF text to a temporary file.
   - Compare it with the canonical prefix of `LICENSE`; the project notice is the only appended material.
   - Confirm that `LICENSE` is at the repository root and is non-empty.

2. **Notice and scope review**
   - Confirm the exact line `Copyright (C) 2026 Gabriel Bruno` appears in `LICENSE`.
   - Confirm `SPDX-License-Identifier: GPL-3.0-only` appears in the project notice.
   - Review the scope statement against the current repository inventory, explicitly including `Resources/AppIcon.icns`, `Resources/AppIcon.icon`, and both SVG assets under `Resources/AppIcon.icon/Assets/`.
   - Confirm the README license section links to `LICENSE` and describes commercial use and modified-distribution obligations.

3. **License-clause review**
   - Review GPL-3.0 sections 2, 4, 5, and 6 to confirm the freedoms and reciprocal obligations in Properties 2 and 3.
   - Confirm the project notice does not grant an "any later version" option.

4. **Build-output integration check**
   - Run `./build-app.sh`.
   - Verify `dist/SpeakerHelper.app/Contents/Resources/LICENSE` exists and is byte-identical to the top-level `LICENSE`.
   - Read `NSHumanReadableCopyright` from the generated `Info.plist` and confirm it is `Copyright © 2026 Gabriel Bruno`.
   - Run `codesign --verify --strict dist/SpeakerHelper.app` and `swift test` as regression checks.

Representative verification commands, run from the repository root, are:

```zsh
set -e

curl -fsSL https://www.gnu.org/licenses/gpl-3.0.txt -o /tmp/speakerhelper-gpl-3.0.txt
canonical_lines=$(wc -l < /tmp/speakerhelper-gpl-3.0.txt)
head -n "$canonical_lines" LICENSE | diff -u /tmp/speakerhelper-gpl-3.0.txt -
grep -F "Copyright (C) 2026 Gabriel Bruno" LICENSE
grep -F "SPDX-License-Identifier: GPL-3.0-only" LICENSE

./build-app.sh
cmp LICENSE dist/SpeakerHelper.app/Contents/Resources/LICENSE
/usr/libexec/PlistBuddy \
  -c 'Print :NSHumanReadableCopyright' \
  dist/SpeakerHelper.app/Contents/Info.plist
codesign --verify --strict dist/SpeakerHelper.app
swift test
```

The `diff` command assumes the canonical text is the prefix of `LICENSE`, exactly as specified above. A failure in the canonical comparison must not be "fixed" by editing the FSF text.

### Why no property-based tests

Generating random files, recipients, license versions, or modified versions would not test project logic: there is no parser, serializer, transformation, state machine, or business rule in this feature. The meaningful checks are a byte comparison, a small set of exact metadata assertions, one repository inventory review, and one build-output integration check. Repeating those fixed checks would add cost without increasing coverage.

## Requirements Traceability

| Requirement | Design element |
|---|---|
| 1.1 | `GPL-3.0-only` selection; canonical `LICENSE`; SPDX identifier |
| 1.2 | GPL-3.0 commercial-use rights retained without additional restrictions |
| 1.3 | GPL-3.0 reproduction and distribution rights retained |
| 1.4 | GPL-3.0 modification and Modified_Version distribution rights retained |
| 2.1 | GPL-3.0 sections 2 and 5; README whole-work copyleft summary |
| 2.2 | GPL-3.0 section 6; README Corresponding Source guidance; app license resource |
| 2.3 | GPL-3.0 section 4; top-level and app-bundle license copies |
| 2.4 | GPL-3.0 sections 4 and 5; preserved project copyright notice and modification guidance |
| 3.1 | Complete canonical text in top-level `LICENSE` |
| 3.2 | `Copyright (C) 2026 Gabriel Bruno` in `LICENSE` and app `Info.plist` |
| 3.3 | Explicit all-material scope in `LICENSE`, including resources and assets; no separate asset license |
