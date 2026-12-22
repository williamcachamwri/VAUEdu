# VAU Edu Native iOS Clone - Design Document

Date: 2026-12-22
Workspace: `/Users/wica/Downloads/VAU`
Reference Artifact: `/Users/wica/Downloads/vau.ipa` (VAU Edu v1.0.9, build 31, `vn.edu.vaa.portal`)

## 1. Intent and Why

VAU Edu (`vau.ipa`) is the Vietnam Aerospace University (VAU, formerly VAA) mobile portal shipped as a Flutter app. Static reverse engineering of the decrypted, unobfuscated IPA showed a rich student workflow hidden behind heavy cross-platform compromises: no Dark Mode, an AI-mockup-derived UI (including a Gemini-watermarked JPEG-as-PNG onboarding image), 11pt cramped grids, a 7 MB bundled PDFium library, a 600 KB Three.js WebView campus map with missing building photos and broken room routing (`F100`), plaintext `.env` secrets, and zero native iOS polish.

This project rebuilds the complete **Student** experience from `vau.ipa` as a pure native Apple HIG iOS app for daily use on a physical **iPhone 16e running iOS 27.2.1**. The visual language merges native iOS 26/27 HIG (Liquid Glass floating controls, native `TabView`, sheet detents, `.searchable`, `navigationTransition(.zoom)`, 120Hz spring physics, haptics) with an **Obsidian aesthetic**: calm matte-black dark surfaces, crisp adaptive daylight surfaces, `0.5pt` hairline dividers instead of shadow-heavy cards, SF Pro + SF Mono tabular figures, disciplined VAU aerospace navy/copper accents, and zero decorative AI slop.

The app supports **both live VAU backend connectivity** (`sso.vau.edu.vn`, `bff.vau.edu.vn`, `dev-library.vau.edu.vn`, and all external SSO portals) **and a complete offline Demo/Sandbox Student mode** so every screen, animation, 3D campus route, PDF reader flow, and GPA calculation can be used and verified immediately on-device without needing live credentials or network access.

## 2. Goals, Non-Goals, and Anti-Goals

### Goals

1. **1:1 Student Feature Parity with `vau.ipa`**:
   - Onboarding (3 slides) and unified Login (MSSV + password via Keycloak OIDC PKCE `S256` with `offline_access`, Remember Me, Face ID / Touch ID via Biometric Keychain Vault, Keycloak web password-reset link, language switch, guide/FAQ/hotline/about access, plus an explicit Demo Mode entry).
   - Startup pipeline: non-blocking developer-safe Device Security inspection (with optional strict mode) and Profile Confirmation Gate (`/api/personal-profile/me`). No `/api/app-versions/check` polling.
   - 3-tab Student Shell: **Trang chu (Home)**, **Lich hoc (Schedule)**, **Ca nhan (Personal)**.
   - **Home**: Greeting header, Live Next/Ongoing Class card, interactive Electronic Student ID Card with high-brightness QR popup, organized Utilities drawer/grid, and Latest Notices preview.
   - **Schedule**: Week and Month views merging portal timetable (`/api/academic/weekly-schedule`, `/api/academic/semester-schedule`) with BFF exams (`/api/v1/mobile/exam/schedule/by-day`), semester picker, 1-tap room directions into the 3D Campus Map, and 1-tap Moodle LMS course launch.
   - **Grades**: Cumulative & semester GPA (4.0 and 10.0 scales), credit progress, conduct score (`Diem ren luyen` + rank), and per-subject score detail (self-study, midterm 1/2, process, final, letter grade, notes).
   - **Attendance**: Student attendance rate & 4-status counts (`Present`, `Late`, `Excused`, `Absent`), subject filter, temporal history grouping, record audit trail, and complaint submission (`/api/attendance/records/complaints`).
   - **Tuition**: Semester overview, paid/unpaid/extension status pills, course section list, and extension date + reason submission.
   - **News & Notifications**: News feed with 10 category chips, search, pagination, rich HTML detail viewer, related news, attachment download/share, plus the Home Bell Notification Inbox (backed by `/api/news` announcements matching `vau.ipa`, plus a dedicated local Study Reminders tab powered by `UNUserNotificationCenter`).
   - **Personal & 10-Section Profile**: Full student profile across all 10 sections (Basic, Identity, Academic, Advisors, Contact, Bank, Insurance, Youth/Policy, Entrance Scores, Family Relations), Face ID toggle, language toggle (VI/EN, 100% parity across all student keys with unified VAU naming), cache clear, and logout with OIDC token revocation.
   - **Digital Library & Reader**: Discover + My Shelf tabs, book search (title/author/ISBN), book detail, bookmarks, continue reading, and a native **`PDFKit`** reader supporting Light / Warm Paper / Obsidian Dark modes, TOC outline, jump-to-page, zoom/fit, focus mode, and reading session telemetry (`/read`, `/read/end`).
   - **3D Campus Map (CS1 & CS2)**: Complete spatial model from `bando.html` (2 campuses, 11 buildings/zones, 17 staircases, 3 gates, 24 cataloged rooms with office hours/services, dynamic room code synthesis, 13 WCs, 13 trees, procedural CS1 Wing Gate + CS2 Yak-40 trijet, Dijkstra pedestrian pathfinding, 2D + 3D views, and `room` focus from schedule cards).
   - **External Student Portals**: Authenticated `WKWebView` with Keycloak auto-login (`SsoPasswordSheet` fallback) and `VaaFileBridge` (256 KB chunked base64 download/share) for LMS, Training Days (`nrl.vau.edu.vn`), Support Center, Your Voice Feedback, Personal Profile Confirmation, and Admission Onboarding with `AES-256-GCM` (12-byte nonce) student-code encryption; plus Admissions Guide (programs, methods, hotline dialer, VR Tour), Degree Lookup, Public Student Services, and Handbook Flipbook.

2. **Concrete Upgrades Beyond the Old App**:
   - **Obsidian + Native iOS 26/27 HIG** with full Obsidian Dark, Daylight Light, and System appearance modes (the old app had no Dark Mode).
   - **Native Metal SceneKit 3D Campus Map** fixing every static bug found in `bando.html`: manual floor scrubber (`Tret` through `Lau 6`), Obsidian Dark skybox & materials, fixed `F100` (`toaH`) room lookup, 3D geometry for Radar staircases `17` & `18`, native SwiftUI search/detail sheet, and Apple Maps external handoff.
   - **Interactive GPA What-If Simulator** inside Grades so students can adjust projected letter grades for current/upcoming credits and see immediate cumulative GPA 4.0/10.0 impact.
   - **Live Next-Class Countdown & Smart Local Study Reminders** (`UNUserNotificationCenter`) scheduled from timetable items (configurable lead time: 15/30/60 min).
   - **Apple Wallet-Style Student ID Pass** with 3D subtle tilt / card flip, brightness boost while QR is visible, and instant Copy MSSV with haptic confirmation.
   - **Zero Production Bloat or Leakage**: No bundled dev handoff zip, no `.DS_Store`, no Gemini-watermarked images, no `PDFium.framework`, no hardcoded `1.0.0` version string, no plaintext `.env` secrets bundled inside app assets.

3. **Torvalds Engineering & Git Discipline**:
   - **100+ real, atomic, conventional git commits** (no scope in subject line: `feat: ...`, `fix: ...`, `refactor: ...`, `test: ...`, `docs: ...`, `chore: ...`).
   - Plain-text Torvalds prose bodies wrapped near 72 columns (no Markdown, no Unicode em-dashes, bare function names, causal explanation + preserved invariants + exact test status).
   - Clean, flat Swift 6 code (max 3 indentation levels, value types and tagged enums over parallel booleans, no single-implementation protocol bloat, `guard`/`defer`, WHY-only comments).
   - **`swift build` (and `swift test`) ONLY** to catch compile and logic errors across all commits; **one final `xcodebuild` + install** onto the connected physical iPhone 16e once all code is complete.

### Non-Goals

- **Staff / Lecturer / CVHT / Invigilation / Timekeeping screens** (explicitly excluded by the user's choice of Student-only scope). If a staff account signs in through live Keycloak, the app decodes the JWT role cleanly and shows a dedicated Student-Only Account notice with a Sign Out button rather than crashing or rendering half-built screens.
- **App Version Check API (`/api/app-versions/check`)**: Explicitly omitted by user request - no startup version polling or App Store update gate/banner.
- Remote APNs push delivery (requires a paid Push Notification entitlement that was absent even from the original signed `vau.ipa`; local reminders via `UNUserNotificationCenter` and REST-polled `/api/news` Inbox remain fully supported).
- macOS / iPad-specific multi-window / watchOS / visionOS app targets (macOS compilation exists strictly so `swift build` and `swift test` run fast on the host).
- Backend server implementation or live credential harvesting.

### Anti-Goals

- **AI-slop visuals**: neon purple/cyan gradients, glowing borders, floating blur blobs, drop-shadow soup, cramped 11pt grids, emoji used as UI icons, or stock AI hero banners.
- **Fake commit inflation**: empty commits, formatting-only noise, or splitting a 5-line edit into 3 commits just to hit 100+. Every commit must own one coherent unit of data structure, algorithm, endpoint, component, screen, or test suite.
- **Unusable device build**: locking out the user's physical iPhone 16e via over-aggressive jailbreak checks, failing code signing due to bundle ID collision with `vn.edu.vaa.portal`, or gating the whole UI behind live credentials with no Demo Mode.

## 3. Hardware, Toolchain, and Constraints

- **Target Device**: Physical `iPhone 16e` (`iPhone17,5`), `iOS 27.2.1`, UDID `00008140-001135821181801C`, connected via USB/CoreDevice (`3ED15DD9-5440-5F6E-8EC4-DCF3B9420C16`).
- **Host Toolchain**: `Xcode 27.0` (`iphoneos27.0`), `xcodegen` (`/opt/homebrew/bin/xcodegen`), Swift 6. Note: no iOS Simulator runtime is installed on this host, so automated verification during development relies on `swift build` and `swift test` on macOS, followed by the final `xcodebuild` + `xcrun devicectl` install/launch on the physical iPhone 16e.
- **Signing**: User-selected certificate `Apple Development: levinhkhang631@gmail.com (W27VYLZ2BT)`, Team ID **`RV2GXBQQP2`**.
- **Bundle Identifier (My Call)**: Use `com.vinhkhang.vau.edu` (NOT `vn.edu.vaa.portal`, which is owned by VAA's team `X5C7YXGCAS` and would fail automatic personal provisioning). Retain `CFBundleURLSchemes = ["vn.vaa.edu.portal"]` so Keycloak OIDC redirect interception (`vn.vaa.edu.portal://oauth/callback`) works identically.
- **Deployment Target & Versioning (My Call)**: `iOS 26.0` for the Xcode app target (full access to native iOS 26/27 Liquid Glass APIs on the user's iOS 27.2.1 iPhone 16e), while `Package.swift` declares `.iOS(.v26), .macOS(.v26)` (host runs `macOS 27.2.1` + Swift 6.4, so `.glassEffect` and `GlassEffectContainer` compile directly under `swift build`). Initial version metadata is set to **`1.0.9` (build `31`)** in `Info.plist` for display in Personal settings; `/api/app-versions/check` is NOT called.
- **Verified Live Wire Contracts (Recovered via ARM64 Disassembly & ObjectPool of `App.framework/App`)**:
  - **JWT Role Resolution**: Check response `userType`/`user_type` (`"student"` / `"staff"`); if empty, inspect `claims["realm_access"]["roles"]` lowercased (`"staff"` or `"teacher"` wins over `"student"`); fallback `claims["user_source"]` (`"hrm"` -> Staff, `"edu"` -> Student); else unsupported role.
  - **Admission AES-256-GCM**: Plaintext = raw UTF-8 `studentCode.trim()`; 32-byte key from base64 (fallback base64url); 12-byte random nonce; empty AAD; wire bytes = `nonce (12B) || cipherText || mac (16B)` (exact match to CryptoKit `AES.GCM.SealedBox.combined`); encoded as unpadded base64url (`=` stripped) passed to `?code=<token>` on `GET /api/student/admission` and `ADMISSION_WEBVIEW_URL`.
  - **Tuition BFF Endpoints**: `GET /bff/v1/integrations/students/by-code/{encodedStudentCode}/tuition-extension?semesterId=<int>` and `PUT /bff/v1/integrations/students/by-code/{encodedStudentCode}/tuition-extension` with JSON body `{"items":[{"courseSectionCode":"...","tuitionExtensionDate":"YYYY-MM-DDTHH:mm:ss+07:00"}]}`.
  - **Digital Library Protocol**: `GET /api/books?pageSize=12&onlyPublished=true[&search=<q>]` (unauthenticated); `LibraryReaderApi` requires `Authorization: Bearer <OIDC accessToken>` on relative `/api/mobile/` paths with `followRedirects = false`: `POST /api/mobile/books/{id}/read` body `{"viewMode":"native"}` -> `{success, viewMode, sessionId, fileUrl}`, `GET /api/mobile/books/{id}/file` (supports `Range: bytes=start-end` streaming, verified `%PDF-` header), `GET /api/mobile/books/{id}/table-of-contents`, `POST /api/mobile/books/{id}/read/end` body `{"sessionId","durationSeconds","viewMode":"native"}`. Local reading key namespace: `library.reading.<encodedAccountId>`.
  - **Schedule, Exam, News, Attendance & LMS Contracts**:
    - `GET /api/academic/weekly-schedule?date=YYYY-MM-DD&viewMode=weekly|monthly&scheduleType=0&isEnglish=<bool>`
    - `GET /api/academic/semester-schedule?semesterId=<int>&scheduleType=0`
    - `GET /api/v1/mobile/exam/schedule/by-day` (no query params; coarse hour-to-period fallback `hour <= 7 -> 1`, `8..16 -> 2..10`, `>= 17 -> 11`)
    - `GET /api/news?pageNumber=<int>&pageSize=<int>[&categoryId=<id>][&filter=<trimmed>]`
    - `POST /api/attendance/records/complaints?recordId=<id>` body `{"content":"<1..2000 chars>"}`
    - LMS course handoff: `https://lms.vau.edu.vn/course/view.php?idnumber=<courseSectionId>` via `ExternalAutoLoginWebView` (Keycloak web login, no Bearer token header).
  - **Student ID QR Payload**: Raw trimmed `studentCode.trim()` (non-empty and `!= "--"`), error correction level **H** (`CIQRCodeGenerator` `inputCorrectionLevel = "H"`).
  - **Notifications Inbox & Forgot Password**: Static disassembly proved `vau.ipa` contains zero Novu endpoints and zero `ForgotPasswordPage` in release (`auth.forgot.*` and `personal.simulate_session_expired` are dead i18n; `NotificationPage` queries `/api/news`). Our clone maps the Home Bell directly to a unified **Inbox** (`Thong bao` backed by `/api/news` + local read-state tracking for the unread badge, plus a `Nhac lich` tab showing scheduled local study reminders), and links "Quen mat khau" on Login directly to Keycloak's web credential-reset URL (`https://sso.vau.edu.vn/realms/vaa-platform/login-actions/reset-credentials`).
  - **BFF Envelope Tolerance**: All BFF endpoints unwrap `{statusCode, success, message, data}` (and fallback to `result`/`payload` or bare root object) via `BFFEnvelopeDecoder`.
- **Admission AES-256-GCM Secret Handling**: Do not commit the raw 256-bit key recovered from `vau.ipa`'s `.env` into git history. Load it at runtime from `UserDefaults`/Keychain or a gitignored `App/LocalSecrets.xcconfig` (`ADMISSION_AES_KEY`), falling back cleanly to a clear configuration prompt if unset when opening Live Admission Onboarding.

## 4. Approaches Considered

Three concrete architectures were evaluated against the user's constraints (`swift build`-only inner loop, 100+ atomic commits, physical iPhone 16e deployment, native Apple HIG + Obsidian anti-AI-slop):

### Approach A - Multi-Module SwiftPM-First Core + Thin `xcodegen` iOS Shell + Native SceneKit 3D Map (Selected by User)

- **Structure**: Root `Package.swift` with 7 cohesive targets (`VAUCore`, `VAUCrypto`, `VAUStorage`, `VAUNetworking`, `VAUMapEngine`, `VAUDesignSystem`, `VAUFeatures`) plus unit test targets, compiled by `swift build` on macOS at every commit. A thin `App/` iOS host (`project.yml` -> `VAUEdu.xcodeproj`) wires UIKit/iOS-only bridges (`SCNView`, `PDFView`, `WKWebView`, `LocalAuthentication`, `UNUserNotificationCenter`, `CoreImage`).
- **3D Campus Map**: 100% native Metal via SceneKit driven directly by `VAUMapEngine`'s exact coordinates, polygons, procedural Wing Gate & Yak-40 trijet, Dijkstra walking tubes, floor peel-away animations, manual floor scrubber, and Obsidian Dark / Daylight materials.
- **Trade-offs**: Higher upfront geometry math for procedural SceneKit landmarks compared to wrapping `bando.html`; UIKit/SceneKit representables compile only during the final `xcodebuild` (mitigated by keeping all data, state, geometry descriptors, and SwiftUI views inside SwiftPM targets checked by `swift build`).

### Approach B - Multi-Module SwiftPM-First Core + Upgraded `bando.html` Three.js in `WKWebView`

- **Structure**: Identical SwiftPM-First core, Liquid Glass + Obsidian UI, and native `PDFKit`, except the 3D Campus Map patches and embeds `bando.html` inside `WKWebView` with a 2-way `WKScriptMessageHandler` bridge.
- **Trade-offs**: Lower 3D geometry risk and pixel-exact parity with the original Three.js Yak-40/Wing Gate; pays a ~300ms WebView cold start, Three.js memory overhead, and dual CSS/SwiftUI styling maintenance.

### Approach C - Monolithic Xcode-First iOS App + Tiny SwiftPM Core

- **Structure**: Views live directly inside the Xcode iOS target; only models/router live in a small SwiftPM package.
- **Trade-offs**: Simplest project file, but breaks the `swift build` safety net because SwiftUI view and state errors accumulate until the final device build.

**Decision (Selected by User)**: **Approach A**. It keeps >95% of code typechecked on every single commit via `swift build`, pairs naturally with 100+ clean modular commits, and delivers genuine 100% native Metal 3D + `PDFKit` + Liquid Glass smoothness with zero WebView stutter on the primary campus map.

## 5. Architecture and Data Structures First

### 5.1 Module Dependency DAG (`Package.swift`)

```text
                    App (iOS 26+ XcodeGen host: UIKit/SceneKit/PDFKit/WKWebView bridges)
                                                 |
                                            VAUFeatures
                                    /        |        |        \
                        VAUDesignSystem  VAUMapEngine VAUNetworking  VAUStorage
                                              |         /     \         |
                                           VAUCore  VAUCrypto  VAUStorage
                                              \       /
                                               VAUCore (zero external deps)
```

- **Zero third-party SPM dependencies**: Built 100% on Apple system frameworks (`Foundation`, `SwiftUI`, `CryptoKit`, `Security`, `LocalAuthentication`, `PDFKit`, `SceneKit`, `WebKit`, `CoreImage`, `UserNotifications`, `MapKit` handoff). Fast builds, zero supply-chain bloat, zero license clutter.

### 5.2 Core Data Models & State Machines (`VAUCore`)

1. **Session & Auth State** (single tagged enum - eliminates parallel `isLoggedIn` / `isDemo` / `isExpired` booleans):
   - `SessionState`:
     - `.launching`
     - `.securityBlocked(reasons: [SecurityFinding])`
     - `.onboarding`
     - `.unauthenticated(lastUsername: String?, biometricAvailable: Bool)`
     - `.authenticated(SessionContext)` where `SessionContext` carries `mode: SessionMode` (`.live(TokenBundle)` or `.demo`), `identity: StudentIdentity`, and `profileConfirmed: Bool`
     - `.unsupportedRole(roleName: String)` (clean exit for non-student JWTs)
     - `.sessionExpired(reason: String)`
2. **Schedule & Exams**:
   - `ScheduleEntry`: unified value type merging weekly/semester classes and BFF exams (`kind: .lesson | .exam(format:, sitting:, seatNumber:, durationMinutes:)`), `courseCode`, `subjectName`, `roomCode`, `normalizedRoom: CampusRoomQuery?`, `startPeriod`, `endPeriod`, `startTime`, `endTime`, `lecturer`, `lmsCourseURL`, `date`.
   - Primary clock times come directly from BFF `periodStartTime`/`periodEndTime` (as observed in `vau.ipa`). When an item omits explicit clock strings (e.g., exam entries or sparse payloads), `PeriodClockSchedule` falls back to a configurable VAU default bell schedule editable in Settings, plus the observed exam hour-to-period mapping (`hour <= 7 -> 1`, `8..16 -> 2..10`, `>= 17 -> 11`).
3. **Grades & GPA Simulator**:
   - `AcademicTranscript`: `overview` (GPA 4/10, cumulative credits, registered credits, debt credits, required credits, academic rank) + `[SemesterTranscript]` (each carrying `conductScore`, `conductRank`, semester GPA 4/10, and `[CourseGrade]` with every recovered score component).
   - `GPAWhatIfEngine`: pure value function taking `(current: AcademicTranscript, hypotheticalCourses: [WhatIfCourse]) -> ProjectedGPA` using standard Vietnamese 4.0 letter-grade conversion (`A=4.0, B+=3.5, B=3.0, C+=2.5, C=2.0, D+=1.5, D=1.0, F=0.0`).
4. **Attendance, Tuition, News, Inbox, Profile, Library**:
   - `AttendanceHistory`: aggregate stats + `[AttendanceSessionRecord]` (`status: .present | .late(seconds:) | .excused | .absent | .unmarked`, `auditLog`, `complaintStatus`).
   - `TuitionOverview`: semester summary + `[TuitionSectionItem]` (`status: .paid | .extensionActive | .extensionExpired | .paymentActive | .paymentExpired | .noDeadline`, deadlines, extension date/reason).
   - `NewsArticle`, `NewsCategory` (all 10 categories), `NewsAttachment`, `LocalStudyReminder`.
   - `StudentFullProfile`: all 10 structured sections (`BasicInfo`, `IdentityCardInfo`, `AcademicInfo`, `AdvisorInfo`, `ContactInfo`, `BankInfo`, `InsuranceInfo`, `YouthPolicyInfo`, `EntranceScoreInfo`, `[FamilyRelation]`).
   - `LibraryBook`, `LibraryTOCItem`, `ReadingProgress`, `ReaderTheme` (`.light`, `.paper`, `.obsidianDark`).
5. **3D Campus Map Spatial Data (`VAUMapEngine`)**:
   - Exact embedded catalog extracted from `bando.html`: `Campus` (`cs1`, `cs2`), `CampusBuilding` (all 11 buildings with exact polygon vertices, block heights, floor counts, skybridges, barrel arch `toaC`, circular `radar1`/`radar2`, `parking`), `CampusStaircase` (all 17 stairs `02`..`18`, with synthetic 3D shaft entries added for `17`/`18`), `CampusGate` (3 gates), `CampusRoom` (all 24 cataloged rooms with hours/services + `F100` mapped explicitly to `toaH` floor 0 + dynamic regex room synthesis `/^([A-Z])(\d)\d*[A-Z]?$/`), `CampusWC` (13), `CampusTree` (13), `LandmarkSpec` (`wingGate` at CS1, `yak40` at CS2), and both undirected weighted Dijkstra pedestrian graphs (`cs1`: 36 edges; `cs2`: 23 edges).
   - `CampusMapState`: `selectedCampus`, `renderMode: .threeD | .twoD`, `selectedItem`, `activeFloorOverride: Int?` (enables manual floor scrubbing on any building!), `originGateID`, `activeRoute: WalkingRoute?`, `categoryFilters`, `searchQuery`.

### 5.3 Visual Design System (`VAUDesignSystem`) - Obsidian + Apple HIG

- **Theme Modes**: `.system`, `.obsidian` (default), `.daylight`.
- **Obsidian Dark Palette** (matte neutral graphite, zero blue-cast mud, zero neon glow):
  - Canvas: `#0B0D10`
  - Primary Surface: `#13161B`
  - Elevated Surface: `#1B1F27`
  - Hairline Border: `#FFFFFF` @ `8%` (`0.5pt` stroke)
  - Primary Ink: `#F3F5F8`, Secondary Ink: `#8F98A6`, Tertiary Ink: `#5D6573`
  - Brand Accents (used with extreme restraint): VAU Signal Blue `#4C8DFF` (interactive controls/active focus), VAU Aerospace Copper `#C88246` (academic honors, active class indicator, crest detail), Semantic Green `#34C77B`, Amber `#E5A93B`, Red `#F05A5A`.
- **Daylight Light Palette**:
  - Canvas: `#F6F7F9` (Warm Ivory `#FAF9F0` reserved for splash/ID card paper sheen)
  - Surface: `#FFFFFF`, Hairline Border: `#102544` @ `9%`
  - Primary Ink: `#102544` (VAU Aerospace Navy), Secondary Ink: `#5B677A`
  - Brand Accents: `#1D5CD6`, Copper `#A25625`.
- **Typography**: System SF Pro with Dynamic Type scaling; `.monospacedDigit()` on all GPA scores, credit ratios, period ranges, countdown timers, room codes, and student codes (`MSSV`). Minimum body legibility `13pt` (eliminating the old app's cramped `11pt` labels).
- **Liquid Glass & Motion Rules (Apple HIG + Anti-Slop)**:
  - Use iOS 26/27 native floating `TabView` and `.glassEffect` ONLY on true floating chrome (map HUD pills, 2D/3D switcher, floor scrubber pill, PDF reader floating bar, modal close pills) - NEVER on scrolling feed/list cards.
  - Springs: `VAUAnimation.snappy` (`.spring(duration: 0.28, bounce: 0.08)` for button/chip/tab response), `VAUAnimation.smooth` (`.spring(duration: 0.42, bounce: 0.0)` for sheets/floor peel/panel reveals), `VAUAnimation.cardFlip` (`.spring(duration: 0.50, bounce: 0.14)` for Student ID card flip). Every animation checks `accessibilityReduceMotion` and falls back to crisp opacity crossfades.
  - Haptics via SwiftUI `.sensoryFeedback` on tab switches, QR reveal, copy MSSV, floor scrubber ticks, attendance complaint submit, and route calculation.
  - Custom minimalist geometric VAU crest (`VAUCrestMark: Shape`) rendered natively in vector - zero legacy VAA bitmaps or watermarked AI illustrations.

### 5.4 Auth, Networking, and Persistence (`VAUCrypto`, `VAUStorage`, `VAUNetworking`)

- **Keycloak OIDC PKCE (`sso.vau.edu.vn/realms/vaa-platform`)**:
  - Generates cryptographic 32-byte `code_verifier`, `S256` `code_challenge`, `state`, and `nonce` using `CryptoKit`.
  - Executes silent credential submission inside a hidden `WKWebView` guarded by strict origin/path validation (exact parity with `SilentOidcLogin`), intercepting `vn.vaa.edu.portal://oauth/callback?code=...&state=...`, exchanging at `/protocol/openid-connect/token`, verifying `id_token` `nonce`, enforcing `offline_access`, and decoding JWT claims.
  - `TokenRefreshCoordinator` (Swift `actor`) deduplicates concurrent 401 refresh calls so parallel Home/Schedule requests share a single refresh flight.
  - Logout revokes refresh token (`/protocol/openid-connect/revoke`), calls `/protocol/openid-connect/logout`, wipes Keychain + caches, and cancels local notifications.
- **Biometric Keychain Vault**:
  - Active tokens stored in Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`).
  - Biometric offline token stored separately with `SecAccessControlCreateWithFlags(..., .biometryCurrentSet)` / `LAContext` Face ID gate (`vn.vau.edu.biometric_vault`), matching `vau.ipa`'s passwordless biometric refresh model.
- **Offline Cache & Stale Banner**:
  - `LocalCacheStore` writes atomic JSON snapshots with timestamps for Home, Schedule, Grades, Attendance, News, and Profile. When offline or on timeout, screens render cached data immediately with a subtle Obsidian `StaleDataBanner` ("Dang hien thi du lieu da luu") and pull-to-refresh.
- **WebView File Bridge (`VaaFileBridge`)**:
  - Registers `WKScriptMessageHandler` named `VaaFileBridge` for authenticated downloads inside LMS/NRL/Support/Admission/Voice portals, streaming 256 KB base64 chunks to temp storage and presenting native `UIActivityViewController` / QuickLook.

### 5.5 Screen Map & Navigation Flow (`VAUFeatures`)

1. **Tab 1 - Trang chu (Home)**:
   - Top bar: VAU geometric crest + student greeting + Notification Inbox bell (with unread indicator) + Demo/Live badge pill when in Demo mode.
   - **Live Now / Next Class Strip**: Countdown to ongoing or next class/exam with room chip (tap -> opens 3D Campus Map focused on that room) and LMS chip.
   - **Student ID Card**: Compact Obsidian matte card with MSSV, class, major, and QR trigger. Tapping expands via `.navigationTransition(.zoom)` into the full Apple Wallet-style Electronic Student ID Pass (Ministry of Construction / VAU crest, front/back flip, brightness boost on QR, copy MSSV).
   - **Quick Access Grid**: Crisp 2-row HIG grid (Grades, Attendance, Tuition, 3D Campus Map, Digital Library, News, Training Days, Portals & Admissions).
   - **Latest Notices Preview**: Top 3 notices with category tags and hairline dividers -> tap opens News Detail.
2. **Tab 2 - Lich hoc (Schedule)**:
   - Segmented `Tuan | Thang` control + Semester selector sheet + Smart Reminders toggle.
   - Swipeable week day strip (Monday-Sunday) with activity dots; Month grid with day timeline below.
   - Unified Class + Exam cards (distinct subtle copper accent for Exams showing SBD, sitting, duration, format) with 1-tap `Chi duong` (3D Campus Map) and `Mo LMS`.
3. **Tab 3 - Ca nhan (Personal)**:
   - Student summary card -> **10-Section Full Profile** (all 54 fields + Family Relations).
   - Quick shortcuts: Attendance History, Tuition Extension, Grades, Saved Library Shelf.
   - Preferences: Appearance (`Obsidian Dark / Daylight / System`), Language (`Tieng Viet / English`), Face ID toggle, Smart Study Reminders config, Switch Demo/Live Mode.
   - System: Support Center, Your Voice Feedback, Admissions & Campus VR Tour, Degree Lookup, Public Services, Handbook, Clear Cache (confirmation dialog), Sign Out (confirmation dialog), dynamic app version from `Bundle.main`.
4. **Dedicated Feature Flows** (pushed or presented from Home/Schedule/Personal):
   - **Study Results + GPA What-If Simulator**
   - **Attendance History + Record Audit + Complaint Sheet**
   - **Tuition Overview + Extension DatePicker Sheet**
   - **News Feed (10 Categories + Search) + Article Reader + Attachment Share + Unified Notification & Study Reminders Inbox**
   - **Digital Library (Discover + My Shelf) + Book Detail + Native `PDFKit` Reader (Light/Paper/Obsidian Dark, TOC, Go-to-Page, Focus Mode)**
   - **Native SceneKit 3D Campus Map (CS1/CS2, 3D/2D toggle, Manual Floor Scrubber, Wing Gate & Yak-40, Animated Dijkstra Route, Search & Room/Office Hours Sheet, Gate Picker, Apple Maps Handoff)**
   - **External SSO WebView Host** (LMS, NRL, Support, Voice, Profile Confirmation, AES-256-GCM Admission Onboarding) + **Native Admissions Directory** (Programs, 2026 Methods, Hotline Dialer with clipboard fallback, VR Tour).

### 5.6 Commit Plan Strategy (100+ Conventional Torvalds Commits)

The modular 7-package + App shell structure naturally yields **~110 to 125 atomic commits** with zero filler:
- Repository bootstrap, design spec, `Package.swift`, and `.gitignore` (~5 commits)
- `VAUCore` models, normalizers, GPA calculator, localization catalog (VI/EN), and realistic Demo dataset (~18 commits)
- `VAUCrypto` PKCE, JWT decoder, and AES-256-GCM admission encryptor + tests (~7 commits)
- `VAUStorage` Keychain vaults, atomic cache store, reading store, preferences + tests (~8 commits)
- `VAUNetworking` HTTP transport, flexible envelope decoder, token refresh actor, 9 endpoint groups, live/demo repositories + tests (~16 commits)
- `VAUMapEngine` CS1/CS2 campus catalogs, 11 buildings, 17 stairs, 24 rooms + `F100` fix, Dijkstra graphs, search, floor state machine + tests (~14 commits)
- `VAUDesignSystem` Obsidian/Daylight palettes, typography, springs, haptics, VAU vector crest, Liquid Glass & Obsidian components (~12 commits)
- `VAUFeatures` Auth/Onboarding, RootShell, Home + Wallet ID card, Schedule + Reminders, Grades + What-If Simulator, Attendance, Tuition, News + Inbox, Library + Reader state, Campus Map UI, Profile + Admissions + Portals (~28 commits)
- `App/` XcodeGen `project.yml`, SceneKit 3D renderer (buildings, stairs, Wing Gate, Yak-40, animated walking tube, floor peel), `PDFKit` reader bridge, `WKWebView` OIDC + `VaaFileBridge`, `LocalAuthentication`, `CoreImage` QR, `DeviceSecurityChecker`, `Info.plist`, and final iPhone 16e build verification (~14 commits)

Every commit obeys:
- Title: `<type>: <lowercase imperative under ~68 chars>` (NO scope parentheses, e.g. `feat: add dijkstra pedestrian router for campus graphs`).
- Body: 2-4 plain-text paragraphs wrapped near 72 cols, zero Markdown, zero em-dashes, noting mechanism, invariants, and what `swift build` / `swift test` checked.

## 6. What Is Left to the Builder

- Exact file layout inside each SwiftPM target and helper decomposition (staying flat, <= 3 nesting levels, single-caller helpers kept private).
- Exact polygon tessellation and lighting intensity tuning for SceneKit procedural meshes (`WingGate`, `Yak40`, radar dome, floor slab gaps) as long as all coordinates and landmarks from `map-and-stack.md` are preserved.
- Exact realistic Vietnamese sample student data in `DemoFixtures` (names, courses, rooms like `A303`/`G506`/`F100`, exam dates, sample locally generated PDF book for testing the `PDFKit` reader offline in Demo Mode).
- Exact `xcodegen` build settings in `App/project.yml` beyond `DEVELOPMENT_TEAM: RV2GXBQQP2`, `PRODUCT_BUNDLE_IDENTIFIER: com.vinhkhang.vau.edu`, `IPHONEOS_DEPLOYMENT_TARGET: 26.0`, and URL scheme `vn.vaa.edu.portal`.
- Exact unit test case selection beyond covering PKCE/JWT/AES-GCM, BFF envelope decoding, token refresh deduplication, room code normalization + `F100` fix, Dijkstra reachability across CS1 & CS2, GPA/What-If calculations, and VI/EN localization key parity.
