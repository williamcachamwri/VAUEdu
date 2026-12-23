<div align="center">

<h1>VAUEdu</h1>

<p>
  Native iOS 26+ SwiftUI student client for <strong>Vietnam Aerospace University (VAU)</strong>.<br />
  Built to Apple Human Interface Guidelines in Swift 6.2 with zero third-party dependencies.
</p>

<p>
  <code>iOS 26.0+</code> &nbsp;&middot;&nbsp; <code>Swift 6.2</code> &nbsp;&middot;&nbsp; <code>SwiftUI</code> &nbsp;&middot;&nbsp; <code>WidgetKit</code> &nbsp;&middot;&nbsp; <code>SceneKit</code> &nbsp;&middot;&nbsp; <code>PDFKit</code>
</p>

</div>

---

## Interface

<div align="center">
  <table>
    <tr>
      <td align="center" width="33%">
        <img src="docs/screenshots/home.png" alt="Home Screen with Student Boarding Pass" width="260" /><br />
        <sub><strong>Home</strong> &mdash; Boarding pass, live class &amp; utilities</sub>
      </td>
      <td align="center" width="33%">
        <img src="docs/screenshots/schedule.png" alt="Timetable Week and Month View" width="260" /><br />
        <sub><strong>Timetable</strong> &mdash; Month/week view, room &amp; LMS links</sub>
      </td>
      <td align="center" width="33%">
        <img src="docs/screenshots/profile.png" alt="Student Profile Boarding Pass and Academic Hub" width="260" /><br />
        <sub><strong>Profile</strong> &mdash; Boarding pass, grades, conduct &amp; settings</sub>
      </td>
    </tr>
    <tr>
      <td align="center" width="33%">
        <img src="docs/screenshots/home-tear.png" alt="Tearable Home Student Pass Gesture" width="260" /><br />
        <sub><strong>Tear Home Pass</strong> &mdash; Peel stub to open full student ID</sub>
      </td>
      <td align="center" width="33%">
        <img src="docs/screenshots/profile-tear.png" alt="Tearable Profile Boarding Pass Gesture" width="260" /><br />
        <sub><strong>Tear Profile Pass</strong> &mdash; Boarding-pass stub peel physics</sub>
      </td>
      <td align="center" width="33%">
        <img src="docs/screenshots/login-tear.png" alt="Tearable Boarding Pass Sign-In Gesture" width="260" /><br />
        <sub><strong>Tear-to-Board</strong> &mdash; Interactive boarding-pass sign-in gesture</sub>
      </td>
    </tr>
    <tr>
      <td align="center" width="33%">
        <img src="docs/screenshots/login.png" alt="Boarding-Pass Sign In with Live Flight Map" width="260" /><br />
        <sub><strong>Sign In</strong> &mdash; SGN &rarr; VAU flight map &amp; Keycloak OIDC</sub>
      </td>
      <td align="center" width="33%">
        <img src="docs/screenshots/library.png" alt="Digital Library Catalog with Original VAU Covers" width="260" /><br />
        <sub><strong>Digital Library</strong> &mdash; Original VAU covers &amp; PDFKit reader</sub>
      </td>
      <td align="center" width="33%">
        <img src="docs/screenshots/student-pass.png" alt="Full Student ID Pass with Barcode and QR" width="260" /><br />
        <sub><strong>Student ID Pass</strong> &mdash; Code 128 barcode &amp; QR sheet</sub>
      </td>
    </tr>
  </table>
</div>

### Home Screen Widgets

`VAUScheduleWidget` renders boarding-pass class cards across `systemSmall`, `systemMedium`, and `systemLarge` sizes. Timeline entries roll over automatically at class start, class end, and midnight from an App Group snapshot that contains only room, subject, and time fields (no credentials, student ID, or seat numbers).

<div align="center">
  <img src="docs/screenshots/widgets.png" alt="VAUEdu iOS Home Screen Widgets in Large, Medium, and Small sizes" width="760" />
</div>

---

## Native Portals & Backends

Every student workflow speaks directly to VAU's production backends in native SwiftUI rather than wrapping web views:

| Feature | Host | Integration |
| --- | --- | --- |
| Core Student BFF (Profile, Timetable, Grades, Attendance, News, Surveys) | `portal.vau.edu.vn` | Keycloak OIDC + PKCE, Bearer JWT, single-flight refresh, offline `LocalCacheStore`, batch survey submission |
| Tuition (Học phí) | `portal.vau.edu.vn/bff/v1` | Shares the portal web session with Conduct for installment plans, extensions, debt lookup and transaction history. Reads can refresh once on HTTP 401. Payment and extension writes are never replayed automatically. |
| Conduct Results & Appeals (Kết quả rèn luyện) | `portal.vau.edu.vn/bff/sams/v1` | PKCE `vaa-portal-web` session, 5-tier conduct scorecard, PDF export, self-evaluation, appeals & evidence upload |
| Digital Library & PDF Reader | `lib.vau.edu.vn` | Direct HTTP SSO cookie exchange, streaming downloads to 1 GB LRU disk cache, memory-mapped `PDFKit` reader |
| Exam Portal (VAA Exam) | `thi.vau.edu.vn` / `thi-api.vau.edu.vn` | PKCE `vaa-exam-web` SSO callback, live schedules, scores, and room deep-links |
| Training Days (Ngày rèn luyện) | `nrl.vau.edu.vn` | Native earned-days ledger, history, and event registration |
| Student Services (Dịch vụ sinh viên công) | `dichvusinhvien.vau.edu.vn` | Bilingual service catalog, dynamic form schemas, application tracking |
| Support Center | `support.vau.edu.vn` | Support ticket list, threaded replies, and new ticket creation |
| Voice Feedback (Tiếng nói của bạn) | `voice.vau.edu.vn` | Student feedback feed, department/topic filters, posting, and reactions |
| Degree Lookup | `vbcc.vau.edu.vn` | Native certificate/degree verification with live server verification image |
| Student Handbook & Admissions | `portal.vau.edu.vn` | Cached handbook PDF viewer, program directory, AES-256-GCM student code onboarding |

---

## Architecture & Engineering Notes

- **Auth & Security**: Keycloak OIDC + PKCE sign-in, single-flight `TokenRefreshCoordinator` that prevents concurrent refresh races, Keychain token/credential storage, and Face ID / Touch ID gated offline refresh tokens.
- **Performance**: `ProfileStore` hydrates immediately from `LocalCacheStore` and pre-warms at the app root upon sign-in so switching to the Personal tab never triggers redundant network loads. Large textbooks (300+ pages) stream directly to an LRU disk cache and open memory-mapped in `PDFKit` with page scrubber, TOC outline, in-book search, bookmarks, and Day/Sepia/Dark reader themes.
- **Campus Navigation**: `VAUMapEngine` normalizes VAU room codes across both campuses, powers 2D vector floor plans and a `SceneKit` 3D map, and computes walking routes with Apple Maps handoff.
- **Zero External Packages**: Pure Apple SDKs and Swift 6.2 strict concurrency across 7 internal SwiftPM modules plus a thin iOS host app and widget extension.

| Target | Responsibility |
| --- | --- |
| `VAUCore` | Domain models, environment endpoints, localization (`vi` / `en`), `WidgetAgenda`, platform contracts |
| `VAUCrypto` | PKCE, Base64URL, and AES-256-GCM admission code encryption |
| `VAUStorage` | Keychain vault, offline `LocalCacheStore`, reading progress store, 1 GB LRU PDF disk cache |
| `VAUNetworking` | `HTTPClient`, OIDC endpoints, BFF envelope decoding, `LiveStudentRepository`, native portal clients |
| `VAUMapEngine` | Campus graph, floor layouts, room-code normalization, and walking route solver |
| `VAUDesignSystem` | Obsidian & Flight color tokens, typography, spacing, charts, and motion primitives |
| `VAUFeatures` | SwiftUI feature views and `@Observable` stores for all student workflows |
| `App/` | `VAUEdu` iOS host target, `VAUScheduleWidget` extension, XcodeGen spec (`App/project.yml`), `PDFKit`, `SceneKit`, and platform bridges |

---

## Build & Test

Requires macOS with **Xcode 26+** (Swift 6.2 toolchain), **iOS 26.0+**, and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

Run the unit test suite across all 7 Swift packages:

```bash
swift test
```

Generate the Xcode project at the repository root and open it:

```bash
xcodegen generate --spec App/project.yml --project .
open VAUEdu.xcodeproj
```

Configure your own Apple Development signing team and bundle identifier in Xcode before deploying to a physical device.

---

## License

**Personal Non-Commercial License (All Other Rights Reserved)** &mdash; see [LICENSE](LICENSE) for full terms.

- **Individuals**: May view, clone, build, and run this project on their own devices strictly for personal, non-commercial study or evaluation (no redistribution, app store uploads, or publishing modified builds).
- **Organizations, Universities & Government Entities**: Any use, deployment, modification, integration, or redistribution by or on behalf of any company, educational institution, university, or government/state agency requires **prior express written permission** from the copyright holder.

## Disclaimer

This is an independent, unofficial, non-commercial student project and is not affiliated with, endorsed by, or officially connected with Vietnam Aerospace University (VAU). All university trademarks, logos, and backend services belong to Vietnam Aerospace University. If you are a rights holder and would like any asset or reference removed, please open an issue or contact the repository owner for prompt action.
