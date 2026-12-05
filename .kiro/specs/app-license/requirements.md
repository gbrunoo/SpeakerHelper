# Requirements Document

## Introduction

SpeakerHelperSwift is a Swift Package Manager application for macOS 14 or later. The SpeakerHelperSwift_Project has no external dependencies and no existing license. This feature establishes an open-source licensing model that permits commercial use, requires distributed modified versions to remain under the same license, and requires corresponding source code to be made available. The design phase will select the specific license that satisfies these requirements.

## Glossary

- **SpeakerHelperSwift_Project**: The SpeakerHelperSwift macOS application, its Swift Package Manager package, and its distribution artifacts.
- **Project_Materials**: All source code, tests, build scripts, configuration templates, resources, and application assets owned by Gabriel Bruno and distributed as part of the SpeakerHelperSwift_Project.
- **Licensor**: Gabriel Bruno, the owner and copyright holder of the Project_Materials.
- **Project_License**: The license selected during the design phase and applied to the Project_Materials.
- **Open_Source_License**: A license approved by the Open Source Initiative under the Open Source Definition.
- **Recipient**: Any person or organization that receives Project_Materials or a Modified_Version.
- **Modified_Version**: A version of the Project_Materials that a Recipient changes and distributes to another person or organization.
- **Corresponding_Source**: The complete machine-readable source code required to build, install, and run a Modified_Version, including the scripts used to control those activities.

## Requirements

### Requirement 1: Open-Source and Commercial Rights

**User Story:** As the Licensor, I want an open-source license that permits commercial use, so that recipients can use and distribute the SpeakerHelperSwift_Project while its open-source status remains clear.

#### Acceptance Criteria

1. THE SpeakerHelperSwift_Project SHALL use an Open_Source_License as the Project_License.
2. THE Project_License SHALL grant every Recipient the right to use the Project_Materials for commercial purposes.
3. THE Project_License SHALL grant every Recipient the right to reproduce and distribute the Project_Materials.
4. THE Project_License SHALL grant every Recipient the right to modify the Project_Materials and distribute Modified_Versions.

### Requirement 2: Reciprocal Distribution

**User Story:** As the Licensor, I want distributed improvements to remain available under the same license, so that recipients of modified versions retain the same freedoms and access to source code.

#### Acceptance Criteria

1. WHEN a Recipient distributes a Modified_Version, THE Project_License SHALL require that Recipient to license the entire Modified_Version under the Project_License.
2. WHEN a Recipient distributes a Modified_Version, THE Project_License SHALL require that Recipient to make the Corresponding_Source available to every recipient of the Modified_Version under the Project_License.
3. WHEN a Recipient distributes a Modified_Version, THE Project_License SHALL require that Recipient to provide a copy of the Project_License to every recipient of the Modified_Version.
4. WHEN a Recipient distributes a Modified_Version, THE Project_License SHALL require that Recipient to preserve the existing copyright notices and license notices in the Corresponding_Source.

### Requirement 3: Copyright and License Coverage

**User Story:** As a Recipient, I want clear ownership and licensing information, so that I can identify the copyright holder and determine the rights that apply to the complete application.

#### Acceptance Criteria

1. THE SpeakerHelperSwift_Project SHALL include the complete Project_License text in a top-level LICENSE file.
2. THE SpeakerHelperSwift_Project SHALL include a copyright notice in the top-level LICENSE file that names the Licensor as the copyright holder of the Project_Materials.
3. THE Project_License SHALL apply to all Project_Materials, including the application assets.
