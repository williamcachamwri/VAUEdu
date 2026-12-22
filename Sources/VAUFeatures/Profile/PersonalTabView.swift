import SwiftUI
import VAUCore
import VAUDesignSystem

public struct PersonalTabView: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var store: ProfileStore
    private let onNavigate: ((AppRoute) -> Void)?

    @State private var showsClearCacheConfirm = false
    @State private var showsLogoutConfirm = false
    @State private var preferenceHapticTick = 0

    public init(
        store: ProfileStore,
        onNavigate: ((AppRoute) -> Void)? = nil
    ) {
        self.store = store
        self.onNavigate = onNavigate
    }

    private var language: AppLanguage {
        store.language
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                if let envelope = store.summaryEnvelope, envelope.isStale {
                    StaleDataBanner(
                        cachedAt: envelope.cachedAt,
                        message: L10n.string("common.stale_data_title", language: language),
                        refreshTitle: L10n.string("common.refresh", language: language)
                    ) {
                        Task { await store.refresh() }
                    }
                }

                studentIdentityCard
                academicSection
                preferencesSection
                portalsSection
                dangerZoneSection
                versionFooter
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("personal.title", language: language))
        .refreshable {
            await store.refresh()
        }
        .task {
            if store.summary == nil {
                await store.load()
            }
        }
        .vauSensoryFeedback(trigger: preferenceHapticTick, style: .selection)
        .confirmationDialog(
            L10n.string("common.clear_cache_confirm_title", language: language),
            isPresented: $showsClearCacheConfirm,
            titleVisibility: .visible
        ) {
            Button(L10n.string("common.clear_cache", language: language), role: .destructive) {
                Task { await store.clearCache() }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        } message: {
            Text(L10n.string("common.clear_cache_confirm_content", language: language))
        }
        .confirmationDialog(
            L10n.string("personal.logout_confirm_title", language: language),
            isPresented: $showsLogoutConfirm,
            titleVisibility: .visible
        ) {
            Button(L10n.string("personal.logout", language: language), role: .destructive) {
                Task { await store.signOut() }
            }
            Button(L10n.string("common.cancel", language: language), role: .cancel) {}
        } message: {
            Text(L10n.string("personal.logout_confirm_content", language: language))
        }
    }

    @ViewBuilder
    private var studentIdentityCard: some View {
        let cardContent = ObsidianCard(padding: VAUSpacing.md) {
            HStack(spacing: VAUSpacing.md) {
                ZStack {
                    Circle()
                        .fill(palette.subtleBlueFill)
                    Circle()
                        .strokeBorder(palette.accentBlue.opacity(0.28), lineWidth: VAURadius.hairline)
                    Text(initials(from: store.summary?.fullName ?? "VAU"))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.accentBlue)
                }
                .frame(width: 54, height: 54)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: VAUSpacing.xs) {
                        Text(store.summary?.fullName ?? L10n.string("brand.short_name", language: language))
                            .vauTextStyle(.headline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .allowsTightening(true)

                        StatusPill(
                            L10n.string(store.isDemoMode ? "common.demo_badge" : "common.live_badge", language: language),
                            tone: store.isDemoMode ? .copper : .success,
                            compact: true
                        )
                    }

                    if let summary = store.summary {
                        HStack(spacing: VAUSpacing.xs) {
                            Text(summary.trimmedStudentCode)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.accentBlue)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                            Text("·")
                                .foregroundStyle(palette.tertiaryInk)
                            Text(summary.className)
                                .vauTextStyle(.footnoteMedium)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .minimumScaleFactor(0.82)
                        }

                        Text(summary.major)
                            .vauTextStyle(.footnote)
                            .foregroundStyle(palette.secondaryInk)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }

                Spacer(minLength: VAUSpacing.xs)

                Image(systemName: "chevron.right")
                    .font(VAUType.footnoteMedium)
                    .foregroundStyle(palette.tertiaryInk)
            }
        }

        if let onNavigate {
            Button {
                onNavigate(.fullProfile)
            } label: {
                cardContent
            }
            .buttonStyle(.obsidianPressable)
        } else {
            NavigationLink {
                AccountFullProfileView(store: store)
            } label: {
                cardContent
            }
            .buttonStyle(.obsidianPressable)
        }
    }

    private var academicSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("personal.section_academic", language: language))
            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    routeRow(
                        title: L10n.string("home.utility_grades", language: language),
                        symbol: "chart.bar.doc.horizontal",
                        tint: palette.accentBlue,
                        route: .grades
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("home.utility_attendance", language: language),
                        symbol: "checkmark.circle",
                        tint: palette.success,
                        route: .attendance
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("home.utility_tuition", language: language),
                        symbol: "creditcard",
                        tint: palette.accentCopper,
                        route: .tuition
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("home.utility_library", language: language),
                        symbol: "books.vertical",
                        tint: palette.accentBlue,
                        route: .library
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("home.utility_campus_map", language: language),
                        symbol: "map",
                        tint: palette.accentCopper,
                        route: .campusMap(focusRoom: nil)
                    )
                }
            }
        }
    }

    private var preferencesSection: some View {
        let themeBinding = Binding<AppThemePreference>(
            get: { store.themePreference },
            set: { next in
                preferenceHapticTick += 1
                Task { await store.setTheme(next) }
            }
        )
        let languageBinding = Binding<AppLanguage>(
            get: { store.language },
            set: { next in
                preferenceHapticTick += 1
                Task { await store.setLanguage(next) }
            }
        )
        let biometricBinding = Binding<Bool>(
            get: { store.biometricEnabled },
            set: { next in
                preferenceHapticTick += 1
                Task { await store.setBiometricEnabled(next) }
            }
        )

        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("personal.section_preferences", language: language))

            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                        Label(
                            L10n.string("personal.appearance", language: language),
                            systemImage: "circle.lefthalf.filled"
                        )
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.primaryInk)

                        Picker(
                            L10n.string("personal.appearance", language: language),
                            selection: themeBinding
                        ) {
                            Text(L10n.string("personal.theme_obsidian", language: language))
                                .tag(AppThemePreference.obsidian)
                            Text(L10n.string("personal.theme_daylight", language: language))
                                .tag(AppThemePreference.daylight)
                            Text(L10n.string("personal.theme_system", language: language))
                                .tag(AppThemePreference.system)
                        }
                        .pickerStyle(.segmented)
                    }
                    .padding(VAUSpacing.md)

                    ObsidianDivider(inset: VAUSpacing.md)

                    HStack {
                        Label(
                            L10n.string("personal.language", language: language),
                            systemImage: "globe"
                        )
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.primaryInk)

                        Spacer()

                        Picker(
                            L10n.string("personal.language", language: language),
                            selection: languageBinding
                        ) {
                            ForEach(AppLanguage.allCases, id: \.self) { lang in
                                Text(lang.displayName).tag(lang)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(palette.accentBlue)
                    }
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.sm)

                    ObsidianDivider(inset: VAUSpacing.md)

                    Toggle(isOn: biometricBinding) {
                        Label(
                            L10n.string("personal.face_id", language: language),
                            systemImage: "faceid"
                        )
                        .vauTextStyle(.subheadline)
                        .foregroundStyle(palette.primaryInk)
                    }
                    .tint(palette.accentBlue)
                    .disabled(!store.biometricAvailable)
                    .opacity(store.biometricAvailable ? 1.0 : 0.5)
                    .padding(.horizontal, VAUSpacing.md)
                    .padding(.vertical, VAUSpacing.sm)

                    ObsidianDivider(inset: VAUSpacing.md)

                    settingsRow(
                        title: L10n.string("personal.reminders", language: language),
                        trailing: store.preferences.studyRemindersEnabled
                            ? L10n.string(
                                "schedule.reminders_lead",
                                language: language,
                                arguments: ["minutes": "\(store.preferences.reminderLeadMinutes)"]
                            )
                            : L10n.string("common.no", language: language),
                        symbol: "bell.badge",
                        destination: .reminders
                    ) {
                        ReminderSettingsView(store: store)
                    }

                    ObsidianDivider(inset: VAUSpacing.md)

                    settingsRow(
                        title: L10n.string("personal.bell_schedule", language: language),
                        trailing: "1-15",
                        symbol: "clock",
                        destination: .bellSchedule
                    ) {
                        BellScheduleEditorView(store: store)
                    }

                    ObsidianDivider(inset: VAUSpacing.md)

                    Button {
                        preferenceHapticTick += 1
                        Task { await store.switchDemoMode(!store.isDemoMode) }
                    } label: {
                        HStack(spacing: VAUSpacing.sm) {
                            iconBadge(
                                symbol: store.isDemoMode ? "antenna.radiowaves.left.and.right" : "sparkles.rectangle.stack",
                                tint: palette.accentCopper
                            )
                            Text(
                                L10n.string(
                                    store.isDemoMode ? "personal.switch_to_live" : "personal.switch_to_demo",
                                    language: language
                                )
                            )
                            .vauTextStyle(.subheadline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.82)
                            .allowsTightening(true)

                            Spacer()

                            Image(systemName: "arrow.left.arrow.right")
                                .font(VAUType.footnote)
                                .foregroundStyle(palette.accentCopper)
                        }
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var portalsSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("personal.section_portals", language: language))

            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    routeRow(
                        title: L10n.string("home.utility_training_days", language: language),
                        symbol: "flag",
                        tint: palette.accentBlue,
                        route: .webPortal(.trainingDays)
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("personal.support", language: language),
                        symbol: "lifepreserver",
                        tint: palette.accentBlue,
                        route: .webPortal(.support)
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("personal.voice", language: language),
                        symbol: "bubble.left.and.text.bubble.right",
                        tint: palette.accentCopper,
                        route: .webPortal(.voice)
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("personal.admissions", language: language),
                        symbol: "airplane.departure",
                        tint: palette.accentCopper,
                        route: .admissionsDirectory
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("personal.degree_lookup", language: language),
                        symbol: "doc.text.magnifyingglass",
                        tint: palette.secondaryInk,
                        route: .webPortal(.degreeLookup)
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("personal.student_services", language: language),
                        symbol: "building.columns",
                        tint: palette.secondaryInk,
                        route: .webPortal(.studentServices)
                    )
                    ObsidianDivider(inset: 52)
                    routeRow(
                        title: L10n.string("personal.handbook", language: language),
                        symbol: "book.closed",
                        tint: palette.secondaryInk,
                        route: .webPortal(.handbook)
                    )
                }
            }
        }
    }

    private var dangerZoneSection: some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(L10n.string("personal.section_system", language: language))

            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    Button {
                        showsClearCacheConfirm = true
                    } label: {
                        HStack(spacing: VAUSpacing.sm) {
                            iconBadge(symbol: "internaldrive", tint: palette.warning)

                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.string("common.clear_cache", language: language))
                                    .vauTextStyle(.subheadline)
                                    .foregroundStyle(palette.primaryInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.84)
                                Text(L10n.string("common.clear_cache_sub", language: language))
                                    .vauTextStyle(.footnote)
                                    .foregroundStyle(palette.secondaryInk)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.82)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)

                            Text(store.formattedCacheSize)
                                .vauTextStyle(.code)
                                .foregroundStyle(palette.secondaryInk)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    ObsidianDivider(inset: 52)

                    Button {
                        showsLogoutConfirm = true
                    } label: {
                        HStack(spacing: VAUSpacing.sm) {
                            iconBadge(symbol: "rectangle.portrait.and.arrow.right", tint: palette.danger)
                            Text(L10n.string("personal.logout", language: language))
                                .vauTextStyle(.bodyMedium)
                                .foregroundStyle(palette.danger)
                            Spacer()
                        }
                        .padding(.horizontal, VAUSpacing.md)
                        .padding(.vertical, VAUSpacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var versionFooter: some View {
        VStack(spacing: VAUSpacing.xxs) {
            HStack(spacing: VAUSpacing.xs) {
                VAUCrestMark()
                    .fill(palette.accentCopper)
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                Text(L10n.string("brand.school_name", language: language))
                    .vauTextStyle(.footnoteMedium)
                    .foregroundStyle(palette.secondaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
            }
            Text(store.appVersionDisplay)
                .vauTextStyle(.timestamp)
                .foregroundStyle(palette.tertiaryInk)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, VAUSpacing.sm)
    }

    private func routeRow(
        title: String,
        symbol: String,
        tint: Color,
        route: AppRoute
    ) -> some View {
        Button {
            onNavigate?(route)
        } label: {
            HStack(spacing: VAUSpacing.sm) {
                iconBadge(symbol: symbol, tint: tint)

                Text(title)
                    .vauTextStyle(.subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .lineLimit(1)
                    .minimumScaleFactor(0.82)
                    .allowsTightening(true)

                Spacer()

                Image(systemName: "chevron.right")
                    .font(VAUType.footnote)
                    .foregroundStyle(palette.tertiaryInk)
            }
            .padding(.horizontal, VAUSpacing.md)
            .padding(.vertical, VAUSpacing.sm)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private func settingsRow<Destination: View>(
        title: String,
        trailing: String,
        symbol: String,
        destination: SettingsDestination,
        @ViewBuilder localView: () -> Destination
    ) -> some View {
        let rowBody = HStack(spacing: VAUSpacing.sm) {
            iconBadge(symbol: symbol, tint: palette.accentBlue)
            Text(title)
                .vauTextStyle(.subheadline)
                .foregroundStyle(palette.primaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.82)
                .allowsTightening(true)
            Spacer(minLength: VAUSpacing.xs)
            Text(trailing)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                .fixedSize(horizontal: true, vertical: false)
            Image(systemName: "chevron.right")
                .font(VAUType.footnote)
                .foregroundStyle(palette.tertiaryInk)
        }
        .padding(.horizontal, VAUSpacing.md)
        .padding(.vertical, VAUSpacing.sm)
        .contentShape(Rectangle())

        if let onNavigate {
            Button {
                onNavigate(.settingsDetail(destination))
            } label: {
                rowBody
            }
            .buttonStyle(.plain)
        } else {
            NavigationLink {
                localView()
            } label: {
                rowBody
            }
            .buttonStyle(.plain)
        }
    }

    private func iconBadge(symbol: String, tint: Color) -> some View {
        let resolvedTint = tint == palette.danger || tint == palette.accentCopper ? tint : palette.secondaryInk
        return Image(systemName: symbol)
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(resolvedTint)
            .frame(width: 24, height: 24, alignment: .center)
            .accessibilityHidden(true)
    }

    private func initials(from fullName: String) -> String {
        let parts = fullName.split(whereSeparator: \.isWhitespace)
        let first = parts.first?.first.map(String.init) ?? "V"
        let last = parts.count > 1 ? parts.last?.first.map(String.init) ?? "" : ""
        return (first + last).uppercased()
    }
}
