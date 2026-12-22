# VAUEdu

A native iOS 26+ SwiftUI student client for **Vietnam Aerospace University (VAU)**, built with Apple Human Interface Guidelines, an Obsidian/Flight design system, and zero third-party dependencies.

## Screenshots

<p align="center">
  <img src="docs/screenshots/home.png" width="260" alt="Home Screen with Student Boarding Pass" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/schedule.png" width="260" alt="Timetable Month & Agenda View" />
  &nbsp;&nbsp;
  <img src="docs/screenshots/profile.png" width="260" alt="Student Profile & Academic Utilities" />
</p>

## Features

- **Home & Student ID Pass**: Boarding-pass inspired student card with live QR code, cached profile avatar, daily class agenda status, quick utilities grid, and latest announcements.
- **Timetable & Reminders**: Interactive week and month calendar views, semester switcher, room deep-links to Campus Map, LMS course links, and local class reminders.
- **Academic Results & Attendance**: Semester-by-semester transcript ledger, cumulative GPA/credit summaries, GPA what-if calculator, attendance history, and attendance complaint submission.
- **Tuition & Finance**: Per-semester tuition extension overview and deadline management.
- **Digital Library & Fast PDF Reader**: Paginated book search with Vietnamese diacritic-insensitive filtering, direct HTTP Keycloak SSO with Keychain cookie persistence, streaming downloads to a 1 GB LRU disk cache, and a memory-mapped PDFKit reader with page scrubber, TOC outline, in-book search, bookmarks, and Day/Sepia/Dark themes.
- **Campus Map**: Interactive 2D vector floor plans, 3D SceneKit view, MapKit campus overview, room search, floor scrubber, and walking directions.
- **100% Native University Portals**:
  - **Training Days (`nrl.vau.edu.vn`)**: Earned training days tracker, history, and event registration.
  - **Degree Lookup (`vbcc.vau.edu.vn`)**: Native certificate and degree verification with live server verification image.
  - **Student Services (`dichvusinhvien.vau.edu.vn`)**: Bilingual service catalog, dynamic form schemas, and personal application tracking.
  - **Student Handbook**: Direct PDF fetch, offline caching, and native PDFKit viewer.
  - **Voice Feedback (`voice.vau.edu.vn`)**: Community forum, department filtering, topic creation, and reactions.
  - **Support Center (`support.vau.edu.vn`)**: Support ticket list, ticket detail threads, and new ticket submission.
  - **Admissions & Onboarding**: Program directory, hotline/VR tour access, and automatic AES-256-GCM student code onboarding launch.
- **Security & Auth**: Keycloak OIDC + PKCE authentication, single-flight token refresh, Keychain token/credential vault, Face ID / Touch ID biometric gate, and an offline Demo Mode.

## Architecture

The codebase is organized as a modular Swift 6.2 workspace (`Package.swift`) with zero external SPM dependencies, paired with a thin iOS app host (`App/`):

| Module | Responsibility |
| --- | --- |
| `VAUCore` | Domain models, environment endpoints, localization (Vietnamese & English), platform contracts |
| `VAUCrypto` | PKCE generator, Base64URL, and AES-256-GCM admission code encryption |
| `VAUStorage` | Keychain vault, local cache store, reading progress store, 1 GB LRU PDF disk cache |
| `VAUNetworking` | HTTP client, OIDC endpoints, BFF envelope decoding, live & demo repositories, native portal clients |
| `VAUMapEngine` | Campus graph, floor layouts, room lookup, and routing engine |
| `VAUDesignSystem` | Obsidian & Flight palette, typography, spacing, charts, controls, and motion primitives |
| `VAUFeatures` | SwiftUI feature views and `@Observable` stores for all student workflows |
| `App/` | iOS app entry point, XcodeGen spec (`App/project.yml`), PDFKit reader, SceneKit 3D map, SSO & platform bridges |

## Requirements

- macOS with Xcode 26+ (Swift 6.2 toolchain)
- iOS 26.0+ device or simulator
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) (to generate `VAUEdu.xcodeproj`)

## Build & Test

Run the Swift Package unit test suite across all modules:

```bash
swift test
```

Generate the Xcode project and open it:

```bash
xcodegen generate --spec App/project.yml
open VAUEdu.xcodeproj
```

Configure your Apple Development signing team and bundle identifier in Xcode before deploying to a physical iPhone.

## License

**Personal Non-Commercial License (All Other Rights Reserved)** — see [LICENSE](LICENSE) for full terms.

- **Individuals:** May view, clone, build, and run this project on their own devices strictly for personal, non-commercial study or evaluation (no redistribution, app store uploads, or publishing modified builds).
- **Organizations, Universities & Government Entities:** Any use, deployment, modification, integration, or redistribution by or on behalf of any company, educational institution, university, or government/state agency requires **prior express written permission** from the copyright holder.

## Disclaimer

This is an independent, unofficial, non-commercial student project and is not affiliated with, endorsed by, or officially connected with Vietnam Aerospace University (VAU). All university trademarks, logos, and backend services belong to Vietnam Aerospace University. If you are a rights holder and would like any asset or reference removed, please open an issue or contact the repository owner for prompt action.
