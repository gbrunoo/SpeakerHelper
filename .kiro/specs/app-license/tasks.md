# Implementation Plan: App License

## Overview

Apply the approved GPL-3.0-only licensing model by adding the canonical license and project notice, documenting distribution obligations, and embedding the license and copyright in the built app bundle. Verification uses the design's deterministic static checks and build-output integration checks; no property-based test harness is needed.

## Tasks

- [ ] 1. Add the top-level LICENSE file
  - Obtain the complete canonical text from `https://www.gnu.org/licenses/gpl-3.0.txt` and write it byte-for-byte to `LICENSE`; do not substitute a summary or reconstructed text
  - Append the separator and exact project notice from the design, including `Copyright (C) 2026 Gabriel Bruno`, `SPDX-License-Identifier: GPL-3.0-only`, the version-3-only wording, and the scope covering source, tests, scripts, configuration templates, resources, icons, and application assets
  - Keep the project notice outside the canonical GPL text and do not add an "any later version" option
  - _Requirements: 1.1, 3.1, 3.2, 3.3_

- [ ] 2. Append the license section to README.md
  - Add the design's `## License` section with the copyright line, GPL-3.0-only identification, and link to `LICENSE`
  - Describe commercial use, reproduction, distribution, modification, whole-work copyleft, notice preservation, license-copy, and Corresponding Source obligations for distributed modified versions
  - Retain the guidance to keep `Contents/Resources/LICENSE` in distributed app bundles
  - _Requirements: 1.2, 1.3, 1.4, 2.1, 2.2, 2.3, 2.4_

- [ ] 3. Update build-app.sh to include license metadata
  - After the existing `Resources/config.toml` copy, add `cp LICENSE "$APP/Contents/Resources/LICENSE"` so the existing `set -e` behavior aborts the build if the license is missing
  - Add `<key>NSHumanReadableCopyright</key><string>Copyright © 2026 Gabriel Bruno</string>` to the generated `Info.plist` dictionary
  - Leave `Package.swift`, Swift sources, tests, resources, and signing behavior unchanged
  - _Requirements: 2.3, 3.2_

- [ ] 4. Checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

- [ ] 5. Verify licensing artifacts and distribution output
  - [ ]* 5.1 Verify canonical license text and project notices
    - Download the FSF text to a temporary file and diff it against the canonical prefix of `LICENSE`
    - Confirm the exact copyright line and SPDX identifier, verify the scope covers the repository inventory including `Resources/AppIcon.icns`, `Resources/AppIcon.icon`, and both SVG assets, and confirm no later-version option was added
    - _Requirements: 1.1, 3.1, 3.2, 3.3_

  - [ ]* 5.2 Verify README license summary
    - Confirm the section links to `LICENSE` and accurately summarizes commercial rights and all modified-distribution obligations
    - _Requirements: 1.2, 1.3, 1.4, 2.1, 2.2, 2.3, 2.4_

  - [ ]* 5.3 Verify built app bundle and run regressions
    - Run `./build-app.sh` and confirm `dist/SpeakerHelper.app/Contents/Resources/LICENSE` is byte-identical to `LICENSE`
    - Read `NSHumanReadableCopyright` from the generated `Info.plist` and confirm it equals `Copyright © 2026 Gabriel Bruno`
    - Run `codesign --verify --strict dist/SpeakerHelper.app` and `swift test` from the repository root
    - _Requirements: 2.3, 3.2_

- [ ] 6. Final checkpoint - Ensure all tests pass
  - Ensure all tests pass, ask the user if questions arise.

## Notes

- Tasks marked with `*` are optional and can be skipped for faster MVP
- The design's correctness properties are static smoke/review invariants, not generated-input behavior; verification therefore uses byte comparisons, metadata assertions, inventory review, and build integration checks instead of property-based tests
- `LICENSE` remains authoritative over the README summary
- Distributing a non-source app still requires Corresponding Source under GPL-3.0 section 6; bundling the license does not replace that obligation

## Task Dependency Graph

```json
{
  "waves": [
    { "id": 0, "tasks": ["1", "2", "3"] },
    { "id": 1, "tasks": ["4"] },
    { "id": 2, "tasks": ["5.1", "5.2", "5.3"] },
    { "id": 3, "tasks": ["6"] }
  ]
}
```