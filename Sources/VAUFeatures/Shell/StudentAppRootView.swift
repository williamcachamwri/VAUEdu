import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUMapEngine
import VAUNetworking
import VAUStorage

public struct StudentAppRootView<
    Scene3DContent: View,
    PDFReaderContent: View,
    WebPortalContent: View
>: View {
    private let sessionStore: AppSessionStore
    private let router: AppRouter
    private let readingProgressStore: ReadingProgressStore
    private let scene3DContent: (CampusMapController, VAUColorTokens) -> Scene3DContent
    private let pdfReaderContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFReaderContent
    private let webPortalContent: (URL, WebPortalDestination, ExternalPortalState) -> WebPortalContent

    @State private var gradesStore: GradesStore
    @State private var disciplineFeed: DisciplineResultsFeed
    @State private var lmsFeed: LMSFeed
    @State private var attendanceStore: AttendanceStore
    @State private var surveysStore: SurveyStore
    @State private var tuitionStore: TuitionStore
    @State private var newsStore: NewsStore
    @State private var libraryStore: LibraryStore
    @State private var campusMapController: CampusMapController
    @State private var profileStore: ProfileStore

    public init(
        sessionStore: AppSessionStore,
        router: AppRouter = AppRouter(),
        readingProgressStore: ReadingProgressStore = ReadingProgressStore(),
        campusMapController: CampusMapController = CampusMapController(),
        @ViewBuilder scene3DContent: @escaping (CampusMapController, VAUColorTokens) -> Scene3DContent,
        @ViewBuilder pdfReaderContent: @escaping (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFReaderContent,
        @ViewBuilder webPortalContent: @escaping (URL, WebPortalDestination, ExternalPortalState) -> WebPortalContent
    ) {
        self.sessionStore = sessionStore
        self.router = router
        self.readingProgressStore = readingProgressStore
        self.scene3DContent = scene3DContent
        self.pdfReaderContent = pdfReaderContent
        self.webPortalContent = webPortalContent

        let repository = sessionStore.activeRepository
        let accountID = Self.resolvedAccountID(for: sessionStore)
        let studentCode = sessionStore.currentIdentity?.studentCode

        self._gradesStore = State(initialValue: GradesStore(repository: repository))
        self._disciplineFeed = State(initialValue: DisciplineResultsFeed(
            endpoints: .init(portal: sessionStore.portalWeb)
        ))
        let lmsFeed = Self.makeLMSFeed(sessionStore: sessionStore)
        self._lmsFeed = State(initialValue: lmsFeed)
        self._attendanceStore = State(initialValue: AttendanceStore(repository: repository))
        self._surveysStore = State(initialValue: SurveyStore(repository: repository))
        self._tuitionStore = State(
            initialValue: TuitionStore(repository: repository, studentCode: studentCode)
        )
        self._newsStore = State(
            initialValue: NewsStore(
                repository: repository,
                preferences: sessionStore.preferencesStore,
                platformBridge: sessionStore.platformBridge
            )
        )
        self._libraryStore = State(
            initialValue: LibraryStore(
                repository: repository,
                progressStore: readingProgressStore,
                accountID: accountID
            )
        )
        self._campusMapController = State(initialValue: campusMapController)
        self._profileStore = State(
            initialValue: Self.makeProfileStore(sessionStore: sessionStore, lmsFeed: lmsFeed)
        )
    }

    public var body: some View {
        StudentRootShellView(
            sessionStore: sessionStore,
            router: router,
            sessionKey: sessionIdentity,
            lmsFeed: lmsFeed,
            destinationView: { route in
                destinationView(for: route)
            },
            personalTabView: {
                PersonalTabView(store: profileStore) { route in
                    router.openRoute(route)
                }
            },
            inboxView: {
                NotificationInboxView(
                    store: newsStore,
                    language: sessionStore.language,
                    platformBridge: sessionStore.platformBridge,
                    onOpenURL: openExternalURL,
                    onSelectNewsID: openNewsArticle
                )
                .onDisappear {
                    Task {
                        await sessionStore.refreshUnreadNoticeCount()
                    }
                }
            }
        )
        .environment(gradesStore)
        .environment(disciplineFeed)
        .environment(lmsFeed)
        .onChange(of: sessionIdentity) { _, _ in
            rebuildFeatureStores()
        }
        .task(id: ObjectIdentifier(profileStore)) {
            guard sessionStore.sessionState.isAuthenticated else { return }
            await profileStore.loadIfNeeded()
        }
        .onChange(of: sessionStore.preferences.fallbackBellSchedule) { _, _ in
            Task {
                await profileStore.syncPreferences()
            }
        }
    }

    private var sessionIdentity: String {
        let account = sessionStore.currentIdentity?.accountID ?? "guest"
        let authTag = sessionStore.sessionState.isAuthenticated ? "auth" : "anon"
        return "\(sessionStore.sessionGeneration)-\(authTag)-\(account)"
    }

    @ViewBuilder
    private func destinationView(for route: AppRoute) -> some View {
        switch route {
        case .grades:
            StudyResultsView(
                store: gradesStore,
                language: sessionStore.language,
                onOpenWhatIf: {
                    router.openRoute(.gpaWhatIf)
                },
                onSelectSemester: { semester in
                    router.openRoute(.semesterGrades(semesterID: semester.id))
                }
            )

        case let .semesterGrades(semesterID):
            SemesterGradesRouteView(
                semesterID: semesterID,
                store: gradesStore,
                language: sessionStore.language
            )

        case .gpaWhatIf:
            GPAWhatIfView(
                store: gradesStore,
                language: sessionStore.language
            )

        case .attendance:
            AttendanceHistoryView(
                store: attendanceStore,
                language: sessionStore.language
            )

        case .surveys:
            SurveysView(
                store: surveysStore,
                language: sessionStore.language
            )

        case .disciplineResults:
            DisciplineResultsView(
                feed: disciplineFeed,
                language: sessionStore.language,
                pdfContent: pdfReaderContent
            )

        case .tuition:
            TuitionBillingView(
                repository: sessionStore.activeRepository,
                extensions: tuitionStore,
                bridge: sessionStore.platformBridge,
                language: sessionStore.language
            )
            .id(ObjectIdentifier(tuitionStore))

        case .courseRegistration:
            CourseRegistrationView(
                environment: sessionStore.environment,
                platformBridge: sessionStore.platformBridge,
                studentCode: sessionStore.currentIdentity?.studentCode
                    ?? profileStore.summary?.studentCode
                    ?? sessionStore.rememberedUsername,
                language: sessionStore.language,
                onFocusRoom: { room in
                    router.openCampusRoom(room)
                },
                onOpenSemesterProgress: {
                    router.openRoute(.semesterProgressSchedule)
                },
                onOpenTuition: {
                    router.openRoute(.tuition)
                }
            )

        case .semesterProgressSchedule:
            SemesterProgressScheduleView(
                environment: sessionStore.environment,
                platformBridge: sessionStore.platformBridge,
                studentCode: sessionStore.currentIdentity?.studentCode
                    ?? profileStore.summary?.studentCode
                    ?? sessionStore.rememberedUsername,
                language: sessionStore.language,
                onFocusRoom: { room in
                    router.openCampusRoom(room)
                },
                onOpenLMS: { courseID in
                    router.openPortal(.lms(courseID: courseID))
                },
                onOpenTuition: {
                    router.openRoute(.tuition)
                },
                onOpenCourseRegistration: {
                    router.openRoute(.courseRegistration)
                }
            )

        case .news:
            NewsFeedView(
                store: newsStore,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge,
                onOpenURL: openExternalURL,
                onSelectNewsID: openNewsArticle
            )

        case let .newsDetail(articleID):
            NewsDetailView(
                articleID: articleID,
                store: newsStore,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge,
                onOpenURL: openExternalURL,
                onSelectNewsID: openNewsArticle
            )
            .task(id: articleID) {
                await sessionStore.markNoticeAsRead(articleID)
            }

        case .notificationInbox:
            NotificationInboxView(
                store: newsStore,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge,
                onOpenURL: openExternalURL,
                onSelectNewsID: openNewsArticle
            )

        case .library:
            LibraryHomeView(
                store: libraryStore,
                language: sessionStore.language,
                onSelectBook: { book in
                    router.openRoute(.libraryBookDetail(bookID: book.id))
                },
                onCopyText: { text in
                    await sessionStore.platformBridge.copyToClipboard(text)
                },
                pdfContent: pdfReaderContent
            )

        case let .libraryBookDetail(bookID):
            LibraryBookRouteView(
                bookID: bookID,
                store: libraryStore,
                language: sessionStore.language,
                onCopyText: { text in
                    await sessionStore.platformBridge.copyToClipboard(text)
                },
                pdfContent: pdfReaderContent
            )

        case let .libraryReader(bookID):
            LibraryReaderRouteView(
                bookID: bookID,
                store: libraryStore,
                language: sessionStore.language,
                pdfContent: pdfReaderContent
            )

        case let .campusMap(focusRoom):
            CampusMapView(
                controller: campusMapController,
                language: sessionStore.language,
                initialFocusRoom: focusRoom,
                onOpenAppleMaps: openAppleMaps(for:),
                scene3DContent: scene3DContent
            )

        case .fullProfile:
            AccountFullProfileView(
                store: profileStore,
                language: sessionStore.language
            )

        case .admissionsDirectory:
            AdmissionsDirectoryView(
                studentCode: sessionStore.currentIdentity?.studentCode
                    ?? profileStore.summary?.studentCode
                    ?? sessionStore.rememberedUsername,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge,
                repository: sessionStore.activeRepository,
                environment: sessionStore.environment,
                onOpenPortal: { destination in
                    router.openPortal(destination)
                }
            )

        case let .settingsDetail(destination):
            settingsDestinationView(for: destination)

        case let .webPortal(destination):
            switch destination {
            case let .lms(courseID):
                LMSHubView(
                    feed: lmsFeed,
                    initialCourseIdentifier: courseID,
                    language: sessionStore.language,
                    onOpenURL: openExternalURL,
                    pdfContent: pdfReaderContent
                )
            case .trainingDays:
                TrainingDaysView(
                    environment: sessionStore.environment,
                    platformBridge: sessionStore.platformBridge,
                    language: sessionStore.language,
                    onFocusRoom: { room in
                        router.openRoute(.campusMap(focusRoom: room))
                    }
                )
            case .examPortal:
                ExamPortalView(
                    environment: sessionStore.environment,
                    platformBridge: sessionStore.platformBridge,
                    language: sessionStore.language,
                    router: router,
                    preferencesStore: sessionStore.preferencesStore,
                    accountKey: sessionStore.currentIdentity?.studentCode ?? sessionStore.rememberedUsername,
                    bellSchedule: sessionStore.preferences.fallbackBellSchedule,
                    onFocusRoom: { room in
                        router.openRoute(.campusMap(focusRoom: room))
                    }
                )
            case .degreeLookup:
                DegreeLookupView(
                    environment: sessionStore.environment,
                    defaultFullName: sessionStore.currentIdentity?.fullName,
                    language: sessionStore.language,
                    onCopyText: { text in
                        await sessionStore.platformBridge.copyToClipboard(text)
                    }
                )
            case .studentServices:
                StudentServicesView(
                    environment: sessionStore.environment,
                    platformBridge: sessionStore.platformBridge,
                    language: sessionStore.language
                )
            case .handbook:
                StudentHandbookView(
                    environment: sessionStore.environment,
                    language: sessionStore.language,
                    pdfContent: pdfReaderContent
                )
            case .voice:
                VoiceFeedbackView(
                    environment: sessionStore.environment,
                    platformBridge: sessionStore.platformBridge,
                    language: sessionStore.language
                )
            case .support:
                SupportCenterView(
                    environment: sessionStore.environment,
                    platformBridge: sessionStore.platformBridge,
                    language: sessionStore.language
                )
            default:
                ExternalPortalRouteView(
                    destination: destination,
                    sessionStore: sessionStore,
                    onOpenInSafari: openExternalURL,
                    webPortalContent: webPortalContent
                )
            }
        }
    }

    @ViewBuilder
    private func settingsDestinationView(for destination: SettingsDestination) -> some View {
        switch destination {
        case .reminders:
            ReminderSettingsView(store: profileStore, language: sessionStore.language)
        case .bellSchedule:
            BellScheduleEditorView(store: profileStore, language: sessionStore.language)
        case .about:
            LoginHelpSheet(
                initialTopic: .about,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge
            )
        case .faq:
            LoginHelpSheet(
                initialTopic: .faq,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge
            )
        case .guide:
            LoginHelpSheet(
                initialTopic: .guide,
                language: sessionStore.language,
                platformBridge: sessionStore.platformBridge
            )
        }
    }

    private func rebuildFeatureStores() {
        let repository = sessionStore.activeRepository
        let accountID = Self.resolvedAccountID(for: sessionStore)
        let studentCode = sessionStore.currentIdentity?.studentCode

        gradesStore = GradesStore(repository: repository)
        disciplineFeed = DisciplineResultsFeed(
            endpoints: .init(portal: sessionStore.portalWeb)
        )
        let newLMSFeed = Self.makeLMSFeed(sessionStore: sessionStore)
        lmsFeed = newLMSFeed
        attendanceStore = AttendanceStore(repository: repository)
        surveysStore = SurveyStore(repository: repository)
        tuitionStore = TuitionStore(repository: repository, studentCode: studentCode)
        newsStore = NewsStore(
            repository: repository,
            preferences: sessionStore.preferencesStore,
            platformBridge: sessionStore.platformBridge
        )
        libraryStore = LibraryStore(
            repository: repository,
            progressStore: readingProgressStore,
            accountID: accountID
        )
        profileStore = Self.makeProfileStore(sessionStore: sessionStore, lmsFeed: newLMSFeed)
    }

    private func openNewsArticle(_ articleID: String) {
        Task {
            await sessionStore.markNoticeAsRead(articleID)
        }
        router.openRoute(.newsDetail(articleID: articleID))
    }

    private func openExternalURL(_ url: URL) {
        Task {
            _ = await sessionStore.platformBridge.openExternalURL(url)
        }
    }

    private func openAppleMaps(for gate: CampusGate) {
        let info = CampusCatalog.campus(gate.campus)
        let destinationName = "Học viện Hàng không Việt Nam - \(gate.shortName)"
        Task {
            let opened = await sessionStore.platformBridge.openAppleMapsDirections(
                destinationName: destinationName,
                address: info.address,
                latitude: gate.latitude,
                longitude: gate.longitude
            )
            if !opened {
                _ = await sessionStore.platformBridge.openExternalURL(
                    CampusCatalog.appleMapsURL(for: gate)
                )
            }
        }
    }

    private static func resolvedAccountID(for sessionStore: AppSessionStore) -> String {
        if let accountID = sessionStore.currentIdentity?.accountID, !accountID.isEmpty {
            return accountID
        }
        return "vau-guest"
    }

    private static func makeLMSFeed(sessionStore: AppSessionStore) -> LMSFeed {
        let bridge = sessionStore.platformBridge
        let endpoints = LMSEndpoints(
            environment: sessionStore.environment,
            credentialProvider: { forceRefresh in
                try await bridge.acquirePortalCookieHeader(for: .lms, forceRefresh: forceRefresh)
            }
        )
        return LMSFeed(
            endpoints: endpoints,
            cacheStore: sessionStore.cacheStore,
            preferencesStore: sessionStore.preferencesStore,
            platformBridge: bridge
        )
    }

    private static func makeProfileStore(sessionStore: AppSessionStore, lmsFeed: LMSFeed) -> ProfileStore {
        ProfileStore(
            repository: sessionStore.activeRepository,
            preferencesStore: sessionStore.preferencesStore,
            cacheStore: sessionStore.cacheStore,
            pdfDiskCache: LibraryPDFDiskCache(),
            includeSystemCaches: true,
            platformBridge: sessionStore.platformBridge,
            fallbackIdentity: sessionStore.currentIdentity,
            initialBiometricEnabled: sessionStore.biometricEnabled,
            onThemeChanged: { preference in
                Task {
                    await sessionStore.setTheme(preference)
                }
            },
            onLanguageChanged: { language in
                Task {
                    await sessionStore.setLanguage(language)
                }
            },
            onToggleBiometric: { enabled in
                await sessionStore.toggleBiometrics(enabled)
                return sessionStore.biometricEnabled
            },
            onSignOut: {
                await sessionStore.signOut()
            },
            onRemindersChanged: { enabled, leadMinutes in
                await sessionStore.setStudyReminders(enabled: enabled, leadMinutes: leadMinutes)
            },
            onLMSRemindersChanged: { enabled, leadMinutes in
                await sessionStore.setLMSDeadlineReminders(enabled: enabled, leadMinutes: leadMinutes)
                await lmsFeed.syncDeadlineNotifications()
            }
        )
    }
}

extension StudentAppRootView where
    Scene3DContent == Campus2DVectorCanvas,
    PDFReaderContent == LibraryReaderFallbackView,
    WebPortalContent == ExternalPortalFallbackView
{
    public init(
        sessionStore: AppSessionStore,
        router: AppRouter = AppRouter(),
        readingProgressStore: ReadingProgressStore = ReadingProgressStore(),
        campusMapController: CampusMapController = CampusMapController()
    ) {
        self.init(
            sessionStore: sessionStore,
            router: router,
            readingProgressStore: readingProgressStore,
            campusMapController: campusMapController,
            scene3DContent: { controller, _ in
                Campus2DVectorCanvas(controller: controller)
            },
            pdfReaderContent: { context, currentPage, theme in
                LibraryReaderFallbackView(
                    pdfData: context.data,
                    currentPage: currentPage,
                    totalPages: max(1, currentPage.wrappedValue),
                    theme: theme,
                    bookTitle: L10n.string("library.title", language: sessionStore.language)
                )
            },
            webPortalContent: { url, _, _ in
                ExternalPortalFallbackView(
                    url: url,
                    language: sessionStore.language,
                    onOpenInSafari: {
                        Task {
                            _ = await sessionStore.platformBridge.openExternalURL(url)
                        }
                    }
                )
            }
        )
    }
}

private struct SemesterGradesRouteView: View {
    @Environment(\.vauPalette) private var palette

    let semesterID: String
    let store: GradesStore
    let language: AppLanguage

    var body: some View {
        Group {
            if let semester = store.semester(withID: semesterID) {
                SemesterDetailView(semester: semester, language: language)
            } else if case .loading = store.loadState {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.canvas)
            } else {
                VAUEmptyStateView(
                    systemImage: "doc.text.magnifyingglass",
                    title: L10n.string("common.no_data", language: language)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvas)
            }
        }
        .task(id: semesterID) {
            if store.semester(withID: semesterID) == nil {
                await store.load()
            }
        }
    }
}

private struct LibraryBookRouteView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette

    let bookID: String
    let store: LibraryStore
    let language: AppLanguage
    let onCopyText: (String) async -> Void
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    private var resolvedBook: LibraryBook? {
        store.books.first(where: { $0.id == bookID })
            ?? store.continueReading.first(where: { $0.book.id == bookID })?.book
    }

    var body: some View {
        Group {
            if let book = resolvedBook {
                LibraryBookDetailView(
                    store: store,
                    book: book,
                    language: language,
                    onCopyText: onCopyText,
                    pdfContent: pdfContent
                )
            } else if store.catalogState == .loading {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.canvas)
            } else {
                VAUEmptyStateView(
                    systemImage: "books.vertical",
                    title: L10n.string("common.no_data", language: language)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvas)
            }
        }
        .task(id: bookID) {
            if resolvedBook == nil {
                await store.loadInitial()
            }
        }
    }
}

private struct LibraryReaderRouteView<PDFContent: View>: View {
    @Environment(\.vauPalette) private var palette

    let bookID: String
    let store: LibraryStore
    let language: AppLanguage
    let pdfContent: (LibraryPDFReaderContext, Binding<Int>, ReaderTheme) -> PDFContent

    var body: some View {
        Group {
            if let reader = store.activeReader, reader.book.id == bookID {
                LibraryReaderChromeView(
                    store: store,
                    reader: reader,
                    language: language,
                    pdfContent: pdfContent
                )
            } else if let errorMessage = store.readerErrorMessage {
                VAUErrorRetryView(
                    title: L10n.string("common.error", language: language),
                    message: errorMessage,
                    retryTitle: L10n.string("common.retry", language: language)
                ) {
                    Task {
                        await openBookIfPossible()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(palette.canvas)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(palette.canvas)
            }
        }
        .task(id: bookID) {
            await openBookIfPossible()
        }
    }

    private func openBookIfPossible() async {
        if store.books.isEmpty {
            await store.loadInitial()
        }
        let target = store.books.first(where: { $0.id == bookID })
            ?? store.continueReading.first(where: { $0.book.id == bookID })?.book
        guard let target else { return }
        _ = await store.openReader(for: target)
    }
}

private struct ExternalPortalRouteView<WebPortalContent: View>: View {
    let destination: WebPortalDestination
    let sessionStore: AppSessionStore
    let onOpenInSafari: (URL) -> Void
    let webPortalContent: (URL, WebPortalDestination, ExternalPortalState) -> WebPortalContent

    @State private var portalState = ExternalPortalState()

    var body: some View {
        ExternalPortalHostView(
            destination: destination,
            environment: sessionStore.environment,
            language: sessionStore.language,
            state: portalState,
            onOpenInSafari: onOpenInSafari,
            onSubmitSSOPassword: { password in
                let username = sessionStore.currentIdentity?.studentCode
                    ?? sessionStore.rememberedUsername
                    ?? ""
                if !username.isEmpty {
                    try? sessionStore.sessionVault.saveExternalWebCredentials(
                        ExternalWebCredentials(username: username, password: password)
                    )
                }
                portalState.requestReauthenticate()
            },
            webContent: { url, state in
                webPortalContent(url, destination, state)
            }
        )
    }
}
