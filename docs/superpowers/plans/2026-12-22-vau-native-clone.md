# VAU Edu Native iOS Clone Implementation Plan

> **For agentic workers:** Execution runs via `/swarm` in 4 waves using isolated `branch` workspaces for parallel authors, merging cleanly without squashing so all 100+ atomic conventional commits remain intact on `main`. Every author follows `/Users/wica/.gemini/config/skills/thinking-like-torvalds/SKILL.md`, `write-swift`, `swiftui-liquid-glass`, `apple-design`, and `emil-design-eng`. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a 1:1+ Student-only native iOS 26/27 SwiftUI clone of VAU Edu (`vau.ipa`) in `/Users/wica/Downloads/VAU` with Obsidian + Apple HIG Liquid Glass aesthetics, 100% native Metal SceneKit 3D Campus Map, native `PDFKit` library reader, verified live Keycloak/BFF wire contracts + offline Demo Mode, 100+ atomic conventional Torvalds git commits verified via `swift build` / `swift test`, and one final signed build & install to the connected physical iPhone 16e.

**Architecture:** Modular 7-target Swift Package (`VAUCore`, `VAUCrypto`, `VAUStorage`, `VAUNetworking`, `VAUMapEngine`, `VAUDesignSystem`, `VAUFeatures`) with zero third-party dependencies, compiled on macOS 27.2.1 (`swift build` / `swift test`, Swift 6.4, `.iOS(.v26), .macOS(.v26)`), wrapped by a thin `xcodegen` iOS 26+ host in `App/` that supplies UIKit/SceneKit/PDFKit/WKWebView/LocalAuthentication/CoreImage/UserNotifications bridges.

**Tech Stack:** Swift 6.4, SwiftPM, Swift Testing (`import Testing`), SwiftUI (iOS 26+ Liquid Glass `.glassEffect`, `GlassEffectContainer`, `@Observable`), CryptoKit, Security (Keychain), LocalAuthentication, PDFKit, SceneKit (Metal), WebKit (`WKWebView` + `WKScriptMessageHandler`), CoreImage (`CIQRCodeGenerator`), UserNotifications, `xcodegen`, `xcodebuild`, `xcrun devicectl`.

**Spec:** `/Users/wica/Downloads/VAU/docs/superpowers/specs/2026-12-22-vau-native-clone-design.md` (backed by `/Users/wica/.gemini/antigravity/brain/eef4e77f-efe5-4ba2-bb86-bee5fde9cbed/scratch/re/{dart-binary,assets-config-i18n,map-and-stack,live-contracts}.md`).

## Global Constraints

- **Target Device & Signing:** Physical `iPhone 16e` (`iPhone17,5`, `iOS 27.2.1`, UDID `00008140-001135821181801C`), `DEVELOPMENT_TEAM = RV2GXBQQP2`, `PRODUCT_BUNDLE_IDENTIFIER = com.vinhkhang.vau.edu`, `IPHONEOS_DEPLOYMENT_TARGET = 26.0`, `CFBundleURLSchemes = ["vn.vaa.edu.portal"]`, `CFBundleShortVersionString = 1.0.9`, `CFBundleVersion = 31`.
- **No `/api/app-versions/check`:** Explicitly omitted by user; zero startup version check calls or update gates.
- **Student-Only Scope:** No Staff/Lecturer/CVHT/Invigilation/Timekeeping UI; non-student JWTs land cleanly on `.unsupportedRole`.
- **Zero External Dependencies:** Apple system frameworks only; no CocoaPods, no SPM external packages, no PDFium, no Three.js, no Firebase SDK.
- **No Leaked Secrets:** Never commit the raw 256-bit `ADMISSION_STUDENT_CODE_ENCRYPTION_KEY` or `SSO_CLIENT_SECRET` to git; load Admission AES key from Keychain/UserDefaults or gitignored `App/LocalSecrets.xcconfig`.
- **Swift 6 Concurrency Hygiene:** Library targets (`VAUCore`, `VAUCrypto`, `VAUStorage`, `VAUNetworking`, `VAUMapEngine`) remain `nonisolated` with explicit `public ...: Sendable` types; UI targets (`VAUDesignSystem`, `VAUFeatures`, `App`) use `.defaultIsolation(MainActor.self)` and `@Observable`. Use `Logger` from `os`, never `print`.
- **Anti-AI-Slop & Apple HIG:** Matte Obsidian Dark (`#0B0D10` / `#13161B` / `#1B1F27`, `0.5pt` hairlines, SF Pro + `.monospacedDigit()`, `#4C8DFF` / `#C88246` restrained accents) + Crisp Daylight Light (`#F6F7F9` / `#FFFFFF` / `#102544`) + System mode. `.glassEffect` + `GlassEffectContainer` ONLY on floating chrome, NEVER on scrolling cards. Never animate from `scale(0)`, always honor `accessibilityReduceMotion`, press scale `0.97`.
- **Build & Commit Discipline:** Use `swift build` (and `swift test`) ONLY during implementation; run `xcodegen` + `xcodebuild` + `devicectl` ONLY ONCE at the end when all code is complete. Target **105-125 real atomic conventional commits** with **NO scope in titles** (`feat: ...`, `fix: ...`, `test: ...`, `docs: ...`, `chore: ...`, `refactor: ...`) and plain-text Torvalds prose bodies (~72-col wrap, no Markdown, no Unicode em-dashes).

## Review Focus

1. **Concurrent 401 token refresh race:** Multiple tabs (`Home`, `Schedule`, `News`) firing in parallel when `access_token` expires must trigger exactly ONE `POST /protocol/openid-connect/token` refresh call, retrying all waiting callers without logging out (pinned in `VAUNetworkingTests/TokenRefreshCoordinatorTests.swift`).
2. **Tolerant BFF envelope & Vietnamese data decoding:** Live endpoints wrap payloads in `{statusCode, success, message, data}` or return bare JSON, with stringified decimals (`"3.45"`) and mixed ISO-8601 / `dd/MM/yyyy` dates; decoder must handle all variants without crashing or silently zeroing GPA (pinned in `VAUNetworkingTests/BFFEnvelopeDecoderTests.swift`).
3. **JWT role precedence & malformed claims:** Dual-role tokens carrying both `"staff"`/`"teacher"` and `"student"` in `realm_access.roles` must resolve `.staff` (landing on `.unsupportedRole`), `"user_source": "edu"` fallback must resolve `.student`, and missing claims must throw `UnknownUserRole` instead of crashing (pinned in `VAUCryptoTests/JWTDecoderTests.swift`).
4. **Campus map room normalization & routing edge cases:** Inputs like `"F100"`, `"Phòng thi G506"`, `"P. A303"`, `"A.201"`, and unknown codes like `"Z999"` must normalize cleanly, map `F100` to `toaH` floor 0 (fixing the original app's bug), reach every stair `02`..`18` from every campus gate with zero disconnected nodes, and reject unknown rooms gracefully (pinned in `VAUMapEngineTests/CampusRoutingTests.swift`).
5. **Admission AES-256-GCM exact wire format:** Plaintext `studentCode.trim()` UTF-8, empty AAD, 12-byte nonce, exact byte concatenation `nonce || ciphertext || tag` (16-byte MAC), unpadded base64url (no `=`), decryptable back to original trimmed student code; invalid key length or blank student code must fail with typed errors (pinned in `VAUCryptoTests/AdmissionEncryptorTests.swift`).

---

## File Structure & Wave Map (~116 Atomic Commits)

```text
/Users/wica/Downloads/VAU/
├── .gitignore
├── Package.swift
├── docs/superpowers/specs/2026-12-22-vau-native-clone-design.md
├── docs/superpowers/plans/2026-12-22-vau-native-clone.md
├── Sources/
│   ├── VAUCore/                  (Wave 1 - ~20 commits w/ bootstrap + VAUCoreTests)
│   │   ├── Environment/AppEnvironment.swift
│   │   ├── Models/AuthModels.swift
│   │   ├── Models/StudentProfileModels.swift
│   │   ├── Models/ScheduleModels.swift
│   │   ├── Models/GradeModels.swift
│   │   ├── Models/AttendanceModels.swift
│   │   ├── Models/TuitionModels.swift
│   │   ├── Models/NewsModels.swift
│   │   ├── Models/LibraryModels.swift
│   │   ├── Models/AdmissionModels.swift
│   │   ├── Models/PlatformContracts.swift
│   │   ├── Logic/PeriodClockSchedule.swift
│   │   ├── Logic/GPACalculator.swift
│   │   ├── Logic/RoomCodeNormalizer.swift
│   │   ├── Localization/LocalizationCatalog.swift
│   │   ├── Localization/VietnameseStrings.swift
│   │   ├── Localization/EnglishStrings.swift
│   │   └── Demo/DemoFixtures.swift
│   ├── VAUCrypto/                (Wave 2 Worker 1 - ~7 commits w/ tests)
│   │   ├── PKCEGenerator.swift
│   │   ├── JWTDecoder.swift
│   │   └── AdmissionEncryptor.swift
│   ├── VAUStorage/               (Wave 2 Worker 1 - ~9 commits w/ tests)
│   │   ├── KeychainStore.swift
│   │   ├── SessionVault.swift
│   │   ├── LocalCacheStore.swift
│   │   ├── ReadingProgressStore.swift
│   │   └── UserPreferencesStore.swift
│   ├── VAUNetworking/            (Wave 2 Worker 1 - ~16 commits w/ tests)
│   │   ├── HTTPClient.swift
│   │   ├── BFFEnvelopeDecoder.swift
│   │   ├── TokenRefreshCoordinator.swift
│   │   ├── Endpoints/OIDCEndpoints.swift
│   │   ├── Endpoints/ProfileEndpoints.swift
│   │   ├── Endpoints/ScheduleEndpoints.swift
│   │   ├── Endpoints/GradeEndpoints.swift
│   │   ├── Endpoints/AttendanceEndpoints.swift
│   │   ├── Endpoints/TuitionEndpoints.swift
│   │   ├── Endpoints/NewsEndpoints.swift
│   │   ├── Endpoints/LibraryEndpoints.swift
│   │   ├── Repositories/LiveStudentRepository.swift
│   │   └── Repositories/DemoStudentRepository.swift
│   ├── VAUMapEngine/             (Wave 2 Worker 2 - ~16 commits w/ tests)
│   │   ├── MapModels.swift
│   │   ├── Campus1Catalog.swift
│   │   ├── Campus2Catalog.swift
│   │   ├── CampusRoomsCatalog.swift
│   │   ├── CampusWalkGraphs.swift
│   │   ├── DijkstraRouter.swift
│   │   ├── CampusSearchEngine.swift
│   │   ├── CampusMapController.swift
│   │   └── LandmarkDescriptors.swift
│   ├── VAUDesignSystem/          (Wave 2 Worker 3 - ~14 commits w/ tests)
│   │   ├── ObsidianPalette.swift
│   │   ├── VAUTypography.swift
│   │   ├── VAUSpacing.swift
│   │   ├── VAUAnimation.swift
│   │   ├── VAUHaptics.swift
│   │   ├── VAUCrestMark.swift
│   │   ├── LiquidGlassModifiers.swift
│   │   ├── ObsidianCard.swift
│   │   ├── StatusPill.swift
│   │   ├── MetricStrip.swift
│   │   ├── SectionHeader.swift
│   │   ├── EmptyAndErrorViews.swift
│   │   └── StaleDataBanner.swift
│   └── VAUFeatures/              (Wave 3 - 3 parallel branch workers, ~40 commits total)
│       ├── AppState/AppSessionStore.swift
│       ├── AppState/AppRouter.swift
│       ├── Auth/SplashView.swift
│       ├── Auth/OnboardingView.swift
│       ├── Auth/LoginView.swift
│       ├── Auth/SessionGateViews.swift
│       ├── Shell/StudentRootShellView.swift
│       ├── Home/HomeView.swift
│       ├── Home/LiveClassCountdownCard.swift
│       ├── Home/StudentIDPassView.swift
│       ├── Home/UtilitiesGridView.swift
│       ├── Schedule/ScheduleStore.swift
│       ├── Schedule/ScheduleRootView.swift
│       ├── Schedule/WeekScheduleView.swift
│       ├── Schedule/MonthScheduleView.swift
│       ├── Schedule/ScheduleDetailSheet.swift
│       ├── Grades/GradesStore.swift
│       ├── Grades/StudyResultsView.swift
│       ├── Grades/SemesterDetailView.swift
│       ├── Grades/GPAWhatIfView.swift
│       ├── Attendance/AttendanceStore.swift
│       ├── Attendance/AttendanceHistoryView.swift
│       ├── Attendance/AttendanceComplaintSheet.swift
│       ├── Tuition/TuitionStore.swift
│       ├── Tuition/TuitionExtensionView.swift
│       ├── Tuition/TuitionExtensionEditSheet.swift
│       ├── News/NewsStore.swift
│       ├── News/NewsFeedView.swift
│       ├── News/NewsDetailView.swift
│       ├── News/NotificationInboxView.swift
│       ├── Library/LibraryStore.swift
│       ├── Library/LibraryHomeView.swift
│       ├── Library/LibraryBookDetailView.swift
│       ├── Library/LibraryReaderChromeView.swift
│       ├── CampusMap/CampusMapView.swift
│       ├── CampusMap/Campus2DVectorCanvas.swift
│       ├── CampusMap/CampusFloorScrubber.swift
│       ├── CampusMap/CampusSearchSheet.swift
│       ├── CampusMap/CampusDetailSheet.swift
│       ├── Profile/ProfileStore.swift
│       ├── Profile/PersonalTabView.swift
│       ├── Profile/AccountFullProfileView.swift
│       ├── Profile/SettingsDetailViews.swift
│       ├── Admissions/AdmissionsDirectoryView.swift
│       └── Portals/ExternalPortalHostView.swift
├── Tests/
│   ├── VAUCoreTests/
│   ├── VAUCryptoTests/
│   ├── VAUStorageTests/
│   ├── VAUNetworkingTests/
│   ├── VAUMapEngineTests/
│   ├── VAUDesignSystemTests/
│   └── VAUFeaturesTests/
└── App/                          (Wave 4 - iOS 26+ XcodeGen Host, ~14 commits)
    ├── project.yml
    ├── Info.plist
    ├── Assets.xcassets/AppIcon.appiconset/
    ├── VAUEduApp.swift
    ├── Bridges/IOSPlatformBridge.swift
    ├── Bridges/KeycloakWebViewLogin.swift
    ├── Bridges/ExternalAutoLoginWebView.swift
    ├── Bridges/VaaFileBridgeHandler.swift
    ├── Bridges/BiometricAuthBridge.swift
    ├── Bridges/QRCodeGeneratorBridge.swift
    ├── Bridges/StudyReminderScheduler.swift
    ├── Bridges/DeviceSecurityInspector.swift
    ├── Reader/PDFKitReaderRepresentable.swift
    ├── Reader/DemoSamplePDFGenerator.swift
    └── Map3D/SceneKitCampusView.swift
        ├── Map3D/CampusSceneBuilder.swift
        ├── Map3D/CampusLandmarkBuilder.swift
        └── Map3D/CampusRouteAnimator.swift
```

---

## Wave 1: Repository Bootstrap & `VAUCore` Foundation (Worker: `foundation`, `workspace:"inherit"`)

### Task 1: Git Bootstrap, Spec/Plan Commit & `Package.swift` Skeleton
**Files:**
- Create: `.gitignore`, `Package.swift`, placeholder `Sources/<Target>/<Target>.swift` files so all 7 targets compile cleanly via `swift build` from commit 3 onward.
- Commit existing: `docs/superpowers/specs/2026-12-22-vau-native-clone-design.md`, `docs/superpowers/plans/2026-12-22-vau-native-clone.md`.

**Interfaces:**
- Produces: 7 SPM library targets (`VAUCore`, `VAUCrypto`, `VAUStorage`, `VAUNetworking`, `VAUMapEngine`, `VAUDesignSystem`, `VAUFeatures`) and 7 corresponding Swift Testing test targets using `platforms: [.iOS(.v26), .macOS(.v26)]`, `swift-tools-version: 6.2` (with `.defaultIsolation(MainActor.self)` on `VAUDesignSystem` and `VAUFeatures` only).

- [ ] **Step 1:** Initialize git repo on `main`, commit design doc (`docs: add vau native clone design specification`), commit plan doc (`docs: add modular implementation plan for vau native clone`).
- [ ] **Step 2:** Create `.gitignore` (ignoring `.build/`, `.swiftpm/`, `*.xcodeproj`, `App/LocalSecrets.xcconfig`, `.DS_Store`, `DerivedData/`) and commit (`chore: add swift and xcode gitignore rules`).
- [ ] **Step 3:** Write `Package.swift` with exact DAG and minimal target stub files; verify `swift build` exits 0; commit (`chore: initialize modular swift package layout`).

### Task 2: `VAUCore` Models, Logic, Localization & Demo Data (~17 atomic commits)
**Files:**
- Create all files under `Sources/VAUCore/` and `Tests/VAUCoreTests/`.

**Interfaces:**
- Produces:
  - `AppEnvironment`: exact verified URLs (`ssoIssuer = "https://sso.vau.edu.vn/realms/vaa-platform"`, `ssoClientID = "vaa-portal-app"`, `ssoRedirectURI = "vn.vaa.edu.portal://oauth/callback"`, `bffBaseURL = "https://bff.vau.edu.vn"`, `portalBaseURL = "https://portal.vau.edu.vn"`, `libraryBaseURL = "https://dev-library.vau.edu.vn"`, `lmsBaseURL = "https://lms.vau.edu.vn"`, `supportBaseURL = "https://support.vau.edu.vn"`, `trainingDaysBaseURL = "https://nrl.vau.edu.vn"`, `voiceBaseURL = "https://voice.vau.edu.vn"`, `personalProfileWebURL = "https://portal.vau.edu.vn/personal-profile"`, `admissionOnboardingBaseURL = "https://portal.vau.edu.vn/admission/onboarding"`, `keycloakResetPasswordURL = "https://sso.vau.edu.vn/realms/vaa-platform/login-actions/reset-credentials"`, `vrTourURL = "https://vrtour.vaa.edu.vn/"`, `degreeLookupURL = "https://vbcc.vau.edu.vn/tracuu/index/"`, `studentServicesURL = "https://dichvusinhvien.vau.edu.vn/vi"`, `handbookURL = "https://heyzine.com/flip-book/fa9fad344f.html"`, `admission2026URL = "https://tuyensinhhvhk.vau.edu.vn/"`, `admissionMasterURL = "https://tuyensinh.vau.edu.vn/dang-ky-xet-tuyen-thac-sy.html"`).
  - `UserRole` (`.student`, `.staff`), `SessionMode` (`.live(TokenBundle)`, `.demo`), `TokenBundle`, `StudentIdentity`, `SessionContext`, `SessionState`.
  - `StudentSummaryProfile`, `StudentFullProfile` (all 10 sections + `[FamilyRelation]`).
  - `SemesterInfo`, `ScheduleEntry`, `ScheduleKind` (`.lesson`, `.exam(ExamMetadata)`), `PeriodClockSchedule` (prefers explicit `periodStartTime`/`periodEndTime`, falls back to configurable Period 1..15 table + observed exam hour-to-period mapping `hour <= 7 -> 1`, `8...16 -> hour - 6`, `>= 17 -> 11`).
  - `AcademicTranscript`, `AcademicOverview`, `SemesterTranscript`, `CourseGrade`, `VietnameseLetterGrade`, `WhatIfCourse`, `ProjectedGPA`, `GPACalculator`.
  - `AttendanceHistory`, `AttendanceStats`, `AttendanceSessionRecord`, `AttendanceStatus`, `AttendanceAuditEntry`, `AttendanceComplaint`.
  - `TuitionOverview`, `TuitionSectionItem`, `TuitionStatus`, `TuitionExtensionUpdateItem`, `TuitionExtensionUpdateResult`.
  - `NewsCategory` (all 10 categories), `NewsArticleSummary`, `NewsArticleDetail`, `NewsAttachment`, `LocalStudyReminder`.
  - `LibraryBook`, `LibraryPage`, `LibraryTOCItem`, `LibraryReadSession`, `ReadingProgress`, `ReaderTheme` (`.light`, `.paper`, `.obsidianDark`).
  - `AdmissionProgram`, `AdmissionMethod`, `AdmissionContactInfo`.
  - `RoomCodeNormalizer.normalize(_ raw: String) -> NormalizedRoomQuery?` (strips diacritics, `PHONG (THI)? [-:]?`, spaces/dots/hyphens/underscores; explicitly maps `F100` -> `F100`; handles `A303`, `G506`, `D13`, `E01`).
  - `AppLanguage` (`.vi`, `.en`), `AppThemePreference` (`.system`, `.obsidian`, `.daylight`), `L10n` + complete Vietnamese & English dictionaries (`vi` / `en`, 100% key parity, clean unified VAU branding, zero dead debug/staff strings).
  - `StudentDataRepository` protocol (async read/write operations consumed by `VAUNetworking` and `VAUFeatures` so Wave 2 & Wave 3 compile independently!) + `PlatformBridge` protocol (async hooks for Silent OIDC WebView, Biometric Auth, QR PNG/Image data, Local Reminders, External URL/Apple Maps open, Device Security check, Admission AES key lookup) + `AppTab` & `AppRoute` enums.
  - `DemoFixtures`: rich, authentic Vietnamese VAU student dataset (student `Nguyen Minh Khang`, MSSV `2254810128`, Faculty of Information Technology / Aviation, classes today/this week/this month + upcoming exam at `G506` & `F100`, 4 semesters of grades + conduct scores, attendance records, tuition sections with extension eligible item, 10-category news articles, 8 library books with TOC, full 10-section profile & family relations).

- [ ] **Step 1-17 (TDD per cohesive file/group):** For each domain unit (`AppEnvironment`, `AuthModels`, `StudentProfileModels`, `ScheduleModels` + `PeriodClockSchedule`, `GradeModels` + `GPACalculator`, `AttendanceModels`, `TuitionModels`, `NewsModels`, `LibraryModels`, `AdmissionModels`, `RoomCodeNormalizer`, `PlatformContracts`, `LocalizationCatalog` + `vi`/`en`, `DemoFixtures`), write Swift Testing `@Test` cases first, verify failure, implement clean flat Swift 6 structs/enums, run `swift build && swift test`, and commit atomically with Torvalds plain-text commit messages (no scope in title).

---

## Wave 2: 3 Parallel Isolated-Branch Workers (Zero File Overlap)

### Task 3 (Worker `engine-data`, `workspace:"branch"`): `VAUCrypto` + `VAUStorage` + `VAUNetworking` (~32 atomic commits)

**Files:**
- Owns exclusively: `Sources/VAUCrypto/*`, `Tests/VAUCryptoTests/*`, `Sources/VAUStorage/*`, `Tests/VAUStorageTests/*`, `Sources/VAUNetworking/*`, `Tests/VAUNetworkingTests/*`.

**Interfaces:**
- Consumes: `VAUCore` models, `AppEnvironment`, `StudentDataRepository`, `DemoFixtures`.
- Produces:
  - `VAUCrypto`:
    - `PKCEGenerator.makeTransaction(issuer:clientID:redirectURI:) -> OIDCAuthorizationTransaction` (32B cryptographic verifier, SHA-256 base64url no-pad challenge, state, nonce, full authorize URL with `scope=openid profile email offline_access`).
    - `JWTDecoder.decode(_ token: String) throws -> JWTClaims` and `resolveRole(payloadUserType:claims:) throws -> UserRole` (exact recovered precedence: `userType`/`user_type` -> `realm_access.roles` where `staff`/`teacher` wins over `student` -> `user_source` `hrm`/`edu` -> throw `JWTError.unknownUserRole`), plus `verifyNonce(_ expected: String, in idToken: String) throws`.
    - `AdmissionEncryptor.encrypt(studentCode: String, base64Key: String, nonce: Data? = nil) throws -> String` (raw UTF-8 `studentCode.trim()`, 32-byte key from base64/base64url, 12B nonce, empty AAD, `AES.GCM.seal` `.combined` = `nonce || ciphertext || tag`, unpadded base64url) + `decrypt` helper for round-trip tests.
  - `VAUStorage`:
    - `KeychainBackend` protocol (with real `SecurityKeychainBackend` + in-memory `MemoryKeychainBackend` for deterministic `swift test` without macOS Keychain prompts!).
    - `SessionVault` (stores `TokenBundle`, `userType`, `rememberMe`, `biometricEnabled`, `biometricTokenLocked`, `externalWebCredentials`) and `BiometricTokenVault` (isolated service `vn.vau.edu.biometric_vault` storing `offline_token`).
    - `LocalCacheStore` (atomic JSON file writes with `Date` timestamp + `CacheReadResult<T>(value, cachedAt, isStale)` + `clearAll()`).
    - `ReadingProgressStore` (keyed by `library.reading.<encodedAccountId>`, persists last page, total pages, saved book IDs, `ReaderTheme`, last opened timestamp).
    - `UserPreferencesStore` (theme preference, language, demo mode flag, reminder lead minutes, custom fallback bell schedule, read news IDs for inbox badge).
  - `VAUNetworking`:
    - `URLSessionTransport` + `MockHTTPTransport` (for deterministic Swift Testing without real internet!).
    - `BFFEnvelopeDecoder`: unwraps `{statusCode, success, message, data}` / `result` / `payload` OR decodes bare root object, with resilient decimal/date parsing (`ISO8601` fractional + standard, `dd/MM/yyyy`, `yyyy-MM-dd`).
    - `TokenRefreshCoordinator` (`actor`): deduplicates concurrent refresh requests so N simultaneous 401 responses trigger exactly 1 `POST /protocol/openid-connect/token` (`grant_type=refresh_token`) call; throws `.refreshFailed` / `.noRefreshToken` when unrecoverable.
    - All verified Student endpoint builders/parsers: `OIDCEndpoints` (token exchange, refresh, revoke, logout), `ProfileEndpoints` (`/api/user/get-summary-profile`, `/api/user/profile`, `/api/user/image`, `/api/personal-profile/me`), `ScheduleEndpoints` (`/api/academic/semesters`, `/api/academic/weekly-schedule?date=&viewMode=&scheduleType=0&isEnglish=`, `/api/academic/semester-schedule?semesterId=&scheduleType=0`, `/api/v1/mobile/exam/schedule/by-day` with NO query params + merge logic), `GradeEndpoints` (`/api/academic/results`), `AttendanceEndpoints` (`/api/attendance/students/history`, `/api/attendance/records/history`, `POST /api/attendance/records/complaints?recordId=` body `{"content"}`), `TuitionEndpoints` (`GET` & `PUT /bff/v1/integrations/students/by-code/{code}/tuition-extension` with exact `items[]` payload), `NewsEndpoints` (`/api/news?pageNumber=&pageSize=&categoryId=&filter=`, `/api/news/{id}`, `/api/news/category`), `LibraryEndpoints` (`GET /api/books?pageSize=12&onlyPublished=true`, `POST /api/mobile/books/{id}/read` body `{"viewMode":"native"}` with `followRedirects=false`, `GET /api/mobile/books/{id}/file` with `Range`, `GET .../table-of-contents`, `POST .../read/end` body `{"sessionId","durationSeconds","viewMode":"native"}`), `AdmissionEndpoints` (`GET /api/student/admission?code=`).
    - `LiveStudentRepository: StudentDataRepository` (backed by `HTTPClient`, `TokenRefreshCoordinator`, `LocalCacheStore` offline fallback) & `DemoStudentRepository: StudentDataRepository` (rich stateful demo mutations: submit complaint, update tuition extension date, toggle bookmarks/reading progress, mark notices read!).

- [ ] **Step 1-32:** TDD + `swift build && swift test` + atomic Torvalds commit per file/feature group, including all Review Focus tests (`TokenRefreshCoordinatorTests`, `BFFEnvelopeDecoderTests`, `JWTDecoderTests`, `AdmissionEncryptorTests`).

### Task 4 (Worker `engine-map`, `workspace:"branch"`): `VAUMapEngine` (~16 atomic commits)

**Files:**
- Owns exclusively: `Sources/VAUMapEngine/*`, `Tests/VAUMapEngineTests/*`.
- Reference data source (read-only): `/Users/wica/.gemini/antigravity/brain/eef4e77f-efe5-4ba2-bb86-bee5fde9cbed/scratch/re/map-and-stack.md` and `/Users/wica/.gemini/antigravity/brain/eef4e77f-efe5-4ba2-bb86-bee5fde9cbed/scratch/extracted_ipa/Payload/Runner.app/Frameworks/App.framework/flutter_assets/assets/map/bando.html` (for exact polygon/node/edge arrays).

**Interfaces:**
- Consumes: `VAUCore` (`RoomCodeNormalizer`).
- Produces:
  - `CampusID` (`.cs1`, `.cs2`), `MapPoint2D`, `BuildingBlockSpec` (polygon, floors `n`, `baseFloor`, `hasTerrace`, `isAuditorium`, `recessedGroundPolygon`, `columns`, `barrelArch`), `CampusBuilding`, `CampusStaircase` (all 17 stairs `02`..`18` INCLUDING synthesized 3D shaft descriptors for Radar `17`/`18`!), `CampusGate` (3 gates), `CampusRoom` (all 24 rooms with exact hours/services + explicit `F100` entry on `toaH` floor 0), `CampusWC` (13), `CampusTree` (13), `CampusGreenZone` (4), `LandmarkDescriptor` (`wingGate`, `yak40`).
  - `CampusCatalog.campus(_:)`, `allBuildings`, `allStairs`, `allRooms`, `allGates`.
  - `DijkstraRouter.shortestRoute(fromGate:toRoom:in:)` & `shortestRoute(fromGate:toStair:in:)` returning `WalkingRoute(points3D:, distanceMeters:, targetStairID:, steps:)` over exact CS1 (36 edges) & CS2 (23 edges) undirected graphs.
  - `CampusSearchEngine.search(_ query: String, filters: Set<MapCategory>)` (Vietnamese diacritic-insensitive across both campuses + dynamic room synthesis `/^([A-Z])(\d)\d*[A-Z]?$/` + `F100` fix).
  - `CampusMapController` (`@Observable` state machine: `selectedCampus`, `renderMode: .threeD | .twoD`, `selectedEntity`, `manualFloorLevel: Int?`, `originGateByCampus`, `activeRoute`, `categoryFilters`, `searchQuery`, `focusRoom(_ rawCode: String) -> RoomFocusResult`).

- [ ] **Step 1-16:** Extract exact coordinate datasets cleanly into pure Swift structs, build Dijkstra solver, search + `F100` fix, floor peel-away + manual floor scrubber state machine, write thorough Swift Testing reachability/routing/search tests (every gate reaches every stair `02`..`18`, `F100` resolves to `toaH` floor 0, diacritic-insensitive search works), verify `swift build && swift test`, commit atomically.

### Task 5 (Worker `engine-design`, `workspace:"branch"`): `VAUDesignSystem` (~14 atomic commits)

**Files:**
- Owns exclusively: `Sources/VAUDesignSystem/*`, `Tests/VAUDesignSystemTests/*`.

**Interfaces:**
- Consumes: `VAUCore` (`AppThemePreference`).
- Produces:
  - `ObsidianPalette` (exact Obsidian Dark `#0B0D10` / `#13161B` / `#1B1F27` + Daylight Light `#F6F7F9` / `#FFFFFF` / `#FAF9F0` + hairline border + VAU Signal Blue `#4C8DFF`/`#1D5CD6` + Aerospace Copper `#C88246`/`#A25625` + Semantic Green/Amber/Red tokens, dynamic `Color` resolvers).
  - `VAUTypography` (SF Pro dynamic type hierarchy, tight negative tracking on large display headings, `.monospacedDigit()` metric/code styles, min legibility 13pt).
  - `VAUSpacing` & `VAURadius` (consistent 4pt/8pt grid, card radius 16pt, pill capsule, 0.5pt hairlines).
  - `VAUAnimation` (`snappy`, `smooth`, `cardFlip`, `pressResponse`, `reducedMotionAware(_:reduceMotion:)`, non-uniform short stagger helper).
  - `ObsidianPressableButtonStyle` (`scaleEffect(configuration.isPressed ? 0.97 : 1.0)` on press-down, zero `scale(0)`).
  - `VAUCrestMark: Shape` (clean, minimalist geometric vector VAU wing-monogram emblem, zero raster bitmaps).
  - `LiquidGlassModifiers`: `.vauFloatingGlass(shape:interactive:)` using native iOS 26/macOS 26 `.glassEffect(...)` + `VAUFloatingGlassBar` wrapping `GlassEffectContainer(spacing:)`.
  - Reusable anti-AI-slop components: `ObsidianCard` (flat surface + `0.5pt` hairline, zero glow), `StatusPill`, `MetricStrip` (tabular numerals), `SectionHeader`, `StaleDataBanner`, `EmptyStateView`, `ErrorRetryView`, `SkeletonShimmerView`.

- [ ] **Step 1-14:** Build every token, animation preset, vector crest, Liquid Glass wrapper, and HIG component cleanly, add `VAUDesignSystemTests` (verifying contrast ratios, animation reduced-motion behavior, crest path non-empty bounds), verify `swift build && swift test`, commit atomically.

---

## Wave 2 Integration (Coordinator / Integrator on `main`)
- Cherry-pick / fast-forward merge all commits from `engine-data`, `engine-map`, and `engine-design` linearly onto `main` (preserving every single atomic commit, zero squashing!), verify `swift build && swift test` passes 100%, then kill Wave 2 workers.

---

## Wave 3: 3 Parallel Isolated-Branch UI Workers (`VAUFeatures`, Zero File Overlap)

### Task 6 (Worker `ui-core-home-schedule`, `workspace:"branch"`): AppState + Auth + RootShell + Home + Schedule (~16 atomic commits)

**Files:**
- Owns exclusively: `Sources/VAUFeatures/AppState/*`, `Sources/VAUFeatures/Auth/*`, `Sources/VAUFeatures/Shell/*`, `Sources/VAUFeatures/Home/*`, `Sources/VAUFeatures/Schedule/*`, `Tests/VAUFeaturesTests/HomeScheduleTests.swift`.
- Note: Defines clean `@ViewBuilder` destination hooks or closure slots in `StudentRootShellView` (wired in Wave 3 integration) OR uses `VAUFeatures` shared route enum so it compiles independently without touching sibling feature directories!

**Interfaces:**
- Produces:
  - `AppSessionStore` (`@Observable` managing `SessionState`, Demo/Live switching, OIDC login via `PlatformBridge`, Face ID unlock via `BiometricTokenVault`, Profile Confirmation gate, clean Sign Out + Cache Clear).
  - `SplashView` (minimal Obsidian/Ivory crest reveal, zero artificial delay), `OnboardingView` (3 crisp typographic/vector slides, Skip/Continue/Login), `LoginView` (MSSV/Password, Remember Me, Face ID pill, Enter Demo Mode button, Forgot Password -> Keycloak web reset URL, Guide/FAQ/Hotline/About sheet, VI/EN picker), `SessionExpiredView`, `UnsupportedRoleView`, `DeviceSecurityNoticeView`, `ProfileConfirmationSheet`.
  - `StudentRootShellView`: native iOS 26 floating Liquid Glass `TabView` (`Trang chu`, `Lich hoc`, `Ca nhan`).
  - `HomeView`: greeting header + Inbox bell badge + Demo badge, `LiveClassCountdownCard` (real-time next/ongoing class countdown + room tap -> 3D Map + LMS tap), `StudentIDPassView` (matte Obsidian Wallet pass with `.navigationTransition(.zoom)` / tap-to-flip 3D spring rotation + high-brightness QR modal + Copy MSSV haptic), `UtilitiesGridView` (clean 2-row HIG grid), Latest Notices preview.
  - `ScheduleStore` & `ScheduleRootView`: `WeekScheduleView` (swipeable Mon-Sun ribbon + day timeline) & `MonthScheduleView` (native calendar grid + selected day timeline), unified Class + Exam cards (copper accent for Exams with SBD/sitting/duration), Semester selector sheet, Smart Local Study Reminders toggle + lead-time picker (`15/30/60 min`), 1-tap `Chi duong` -> 3D Campus Map & `Mo LMS`.

- [ ] **Step 1-16:** Build each view & store with Torvalds clarity + Apple HIG craft + Swift Testing store tests (`HomeScheduleTests`), verifying `swift build && swift test` at each commit.

### Task 7 (Worker `ui-academics-news`, `workspace:"branch"`): Grades + Attendance + Tuition + News/Inbox (~14 atomic commits)

**Files:**
- Owns exclusively: `Sources/VAUFeatures/Grades/*`, `Sources/VAUFeatures/Attendance/*`, `Sources/VAUFeatures/Tuition/*`, `Sources/VAUFeatures/News/*`, `Tests/VAUFeaturesTests/AcademicsNewsTests.swift`.

**Interfaces:**
- Produces:
  - `GradesStore`, `StudyResultsView` (GPA 4.0 & 10.0 hero strip, credit progress bar, conduct score `DRL`, semester rows), `SemesterDetailView` (all subject score breakdowns: self-study, midterm 1/2, process, final, 4-scale, letter, pass badge, notes), `GPAWhatIfView` (interactive What-If GPA simulator where student adds/edits hypothetical credits & letter grades with live animated tabular GPA updates).
  - `AttendanceStore`, `AttendanceHistoryView` (attendance rate ring, 4 status counters, subject filter chips, temporal sections Today/This Week/Last Week/Older), `AttendanceComplaintSheet` (audit trail + 1..2000-char complaint form calling `POST /api/attendance/records/complaints`).
  - `TuitionStore`, `TuitionExtensionView` (semester picker, paid/extension summary, 6-state status pills, course section list), `TuitionExtensionEditSheet` (native DatePicker + reason + `PUT` submission).
  - `NewsStore`, `NewsFeedView` (10 category chips, `.searchable`, paginated feed), `NewsDetailView` (clean article layout, attachments download/share, related news), `NotificationInboxView` (2-segment Inbox: `Thong bao` from `/api/news` with read-state tracking + `Nhac lich` local scheduled study reminders).

- [ ] **Step 1-14:** Implement stores, views, and Swift Testing store tests (`AcademicsNewsTests`), verifying `swift build && swift test` at each commit.

### Task 8 (Worker `ui-library-map-profile`, `workspace:"branch"`): Library + Campus Map UI + Profile + Admissions & Portals (~15 atomic commits)

**Files:**
- Owns exclusively: `Sources/VAUFeatures/Library/*`, `Sources/VAUFeatures/CampusMap/*`, `Sources/VAUFeatures/Profile/*`, `Sources/VAUFeatures/Admissions/*`, `Sources/VAUFeatures/Portals/*`, `Tests/VAUFeaturesTests/LibraryMapProfileTests.swift`.

**Interfaces:**
- Produces:
  - `LibraryStore`, `LibraryHomeView` (Discover + My Shelf tabs, `.searchable` by title/author/ISBN, Continue Reading rail, Saved Books), `LibraryBookDetailView` (metadata, save toggle, Read/Resume button with zoom transition), `LibraryReaderChromeView` (floating Liquid Glass toolbar, Light/Paper/Obsidian Dark switcher, TOC sheet, Jump-to-Page sheet, Focus Mode tap toggle, reading session start/end telemetry, hosting injected native PDF content view).
  - `CampusMapView` (hosts injected native SceneKit 3D canvas + `Campus2DVectorCanvas` pure SwiftUI Canvas 2D vector toggle), `CampusFloorScrubber` (floating Liquid Glass vertical floor pill `Tret..Lau 6` with haptic ticks), `CampusSearchSheet` (native `.searchable` + 5 category filter chips + cross-campus results), `CampusDetailSheet` (room office hours & service list, gate selector for CS1, stair room links, Apple Maps external handoff).
  - `ProfileStore`, `PersonalTabView` (profile summary hero, quick shortcuts, Appearance Obsidian/Daylight/System picker, Language VI/EN toggle, Face ID toggle, Reminders & Fallback Bell Schedule editor, Demo/Live switcher, Clear Cache & Sign Out confirmations, dynamic `Bundle` version), `AccountFullProfileView` (all 10 structured profile sections + Family Relations), `SettingsDetailViews`.
  - `AdmissionsDirectoryView` (8 program cards across 4 filter groups, 2026 admission methods, core values, VR Tour button, Hotline dialer `028 3844 2239` with clipboard fallback), `ExternalPortalHostView` (generic wrapper for injected `WKWebView` portals: LMS, Training Days NRL, Support Center, Your Voice, Profile Confirmation, AES-256-GCM Admission Onboarding, Degree Lookup, Public Services, Handbook).

- [ ] **Step 1-15:** Implement stores, views, and Swift Testing store tests (`LibraryMapProfileTests`), verifying `swift build && swift test` at each commit.

---

## Wave 3 Integration (on `main`)
- Merge all 3 Wave 3 branches linearly onto `main`, add `StudentRootShellWiring.swift` connecting every Home/Schedule/Personal navigation destination to its live `VAUFeatures` screen (~2 commits), run `swift build && swift test`, then kill Wave 3 workers.

---

## Wave 4: iOS 26+ Native App Shell (`App/`), Final Audit & Physical iPhone 16e Build/Install

### Task 9 (Worker `ios-app-ship`, `workspace:"inherit"`): `App/` Native Bridges, SceneKit 3D, PDFKit, WebViews & `project.yml` (~14 atomic commits)

**Files:**
- Owns `App/*` (`project.yml`, `Info.plist`, `Assets.xcassets`, `VAUEduApp.swift`, `Bridges/*`, `Reader/*`, `Map3D/*`).

**Interfaces:**
- Consumes: All 7 SwiftPM targets.
- Produces:
  1. `App/project.yml` (xcodegen spec: `DEVELOPMENT_TEAM: RV2GXBQQP2`, `PRODUCT_BUNDLE_IDENTIFIER: com.vinhkhang.vau.edu`, `IPHONEOS_DEPLOYMENT_TARGET: 26.0`, `CODE_SIGN_STYLE: Automatic`, local package reference `..`, linked frameworks `SceneKit`, `PDFKit`, `WebKit`, `LocalAuthentication`, `UserNotifications`, `CoreImage`, `Security`).
  2. `App/Info.plist` (Display Name `VAU Edu`, version `1.0.9` / `31`, URL scheme `vn.vaa.edu.portal`, clean permissions: `NSFaceIDUsageDescription`, `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`, ProMotion `CADisableMinimumFrameDurationOnPhone = true`, strict ATS).
  3. `App/Assets.xcassets/AppIcon.appiconset` (cleanly generated crisp 1024x1024 vector-rendered VAU Obsidian & Warm Ivory icon PNGs — zero Apple wireframe grid, zero Gemini watermark!).
  4. `App/Bridges/KeycloakWebViewLogin.swift`: Hidden `WKWebView` Silent OIDC PKCE login with strict origin/path validation, JS credential submission, `.kc-feedback-text` error mapping, and `vn.vaa.edu.portal://oauth/callback` interception.
  5. `App/Bridges/ExternalAutoLoginWebView.swift` + `VaaFileBridgeHandler.swift`: Authenticated `WKWebView` with Keycloak auto-login, `SsoPasswordSheet` fallback, and `VaaFileBridge` 256 KB chunked base64 download -> `UIActivityViewController` / QuickLook.
  6. `App/Bridges/BiometricAuthBridge.swift`, `QRCodeGeneratorBridge.swift` (`CIQRCodeGenerator` Level `H` + screen brightness boost on appear/restore on disappear), `StudyReminderScheduler.swift` (`UNUserNotificationCenter`), `DeviceSecurityInspector.swift` (exact 11 paths + `cydia://`/`sileo://` + sandbox write probe, non-blocking inspector), `IOSPlatformBridge.swift`.
  7. `App/Reader/PDFKitReaderRepresentable.swift` + `DemoSamplePDFGenerator.swift` (real multi-page VAU Student Handbook PDF generated natively via `UIGraphicsPDFRenderer` for offline Demo Mode testing, `PDFView` with Light / Warm Paper sepia / Obsidian Dark invert filter, TOC outline jump, page binding).
  8. `App/Map3D/SceneKitCampusView.swift`, `CampusSceneBuilder.swift`, `CampusLandmarkBuilder.swift`, `CampusRouteAnimator.swift`: 100% native Metal SceneKit 3D renderer for CS1 & CS2 (all 11 buildings extruded floor-by-floor with glass window facade texture, 17 staircases including Radar `17`/`18`, CS1 Wing Gate + Vietnam flag + plaque, CS2 Yak-40 trijet, animated orange x-ray Dijkstra walking tube, smooth floor peel-away + manual floor scrubber animations, Obsidian Dark & Daylight lighting/skybox, pinch/pan/orbit gestures + raycast tap selection).
  9. `App/VAUEduApp.swift`: Root `@main` SwiftUI `App` wiring `IOSPlatformBridge`, `SceneKitCampusView`, `PDFKitReaderRepresentable`, `ExternalAutoLoginWebView`, and `StudentRootShellView`.

- [ ] **Step 1-14:** Implement each iOS bridge, SceneKit 3D builder, PDFKit representable, AppIcon asset, and `project.yml` cleanly with atomic Torvalds commits, running `swift build && swift test` to keep core green throughout (NO `xcodebuild` until Task 10!).

### Task 10 (Worker `verifier`, `workspace:"inherit"`): Full Verification, Commit Audit & Final Physical iPhone 16e Build/Install

- [ ] **Step 1:** Audit `git log`: verify total commit count `>= 100`, verify ZERO commit titles have a `(scope)` prefix, verify plain-text Torvalds commit bodies (no Markdown backticks/headings/em-dashes), verify zero leaked secrets and zero `/api/app-versions/check` calls in source.
- [ ] **Step 2:** Run `swift build && swift test` on `main` and confirm 100% pass.
- [ ] **Step 3:** Run `xcodegen generate --spec App/project.yml` to generate `VAUEdu.xcodeproj`.
- [ ] **Step 4:** Run the **ONE final signed iOS device build**:
  `xcodebuild -project VAUEdu.xcodeproj -scheme VAUEdu -configuration Debug -destination 'id=00008140-001135821181801C' -allowProvisioningUpdates build`
  (If any UIKit/SceneKit/iOS-only compile issue appears on first device compile, report exact errors back to `ios-app-ship` to fix cleanly with a real `fix:` commit, then re-verify.)
- [ ] **Step 5:** Install and launch the built `.app` directly on the connected **iPhone 16e** (`3ED15DD9-5440-5F6E-8EC4-DCF3B9420C16`) via `xcrun devicectl device install app` and `xcrun devicectl device process launch`, reporting exact build output, commit count, test count, and launch PID.

---

## Self-Review Results

1. **Spec Coverage:** Every Student requirement in `2026-12-22-vau-native-clone-design.md` maps directly to a task across Waves 1-4; `/api/app-versions/check` is absent everywhere; Staff UI is cleanly omitted with `.unsupportedRole` guard.
2. **Step Scan:** Every module has concrete filenames, exact verified endpoints/wire formats, explicit `Consumes`/`Produces` interfaces, and concrete Swift Testing assertions.
3. **Type Consistency:** `StudentDataRepository`, `PlatformBridge`, `SessionState`, `CampusMapController`, `ObsidianPalette`, and `VAUAnimation` signatures align across Waves 1, 2, 3, and 4.
4. **Review Focus:** All 5 high-risk runtime failure modes are explicitly named and pinned to concrete test files.
5. **Proportion:** Concise plan (~260 lines) vs design doc (~240 lines) — architectural blueprint, not a code transcript.
