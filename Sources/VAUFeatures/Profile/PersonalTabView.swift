import SwiftUI
import VAUCore
import VAUDesignSystem

public struct PersonalTabView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var qrTransition
    @State private var showsQR = false
    @State private var showsClearCacheConfirm = false
    @State private var showsLogoutConfirm = false
    private let store: ProfileStore
    private let onNavigate: ((AppRoute) -> Void)?

    public init(
        store: ProfileStore,
        onNavigate: ((AppRoute) -> Void)? = nil
    ) {
        self.store = store
        self.onNavigate = onNavigate
    }

    private var language: AppLanguage { store.language }
    private func text(_ key: String) -> String { L10n.string(key, language: language) }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                VStack(spacing: 14) {
                    heading
                    if let envelope = store.summaryEnvelope, envelope.isStale {
                        StaleDataBanner(
                            cachedAt: envelope.cachedAt,
                            message: text("common.stale_data_title"),
                            refreshTitle: text("common.refresh"),
                            isRefreshing: store.isLoading
                        ) {
                            Task { await store.refresh() }
                        }
                    }
                    identity
                }
                PersonalLinks(language: language, group: .academic, onNavigate: onNavigate)
                PersonalPreferences(store: store, onNavigate: onNavigate)
                PersonalLinks(language: language, group: .portals, onNavigate: onNavigate)
                systemSection
                versionFooter
            }
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        #if os(iOS)
        .toolbar(.hidden, for: .navigationBar)
        #endif
        .refreshable { await store.refresh() }
        .task(id: ObjectIdentifier(store)) {
            // A full load already measures cache usage. Only rescan on a return visit.
            if store.hasLoadedOnce && store.summary != nil {
                await store.refreshCacheSize()
            } else {
                await store.loadIfNeeded()
            }
        }
        .sheet(isPresented: $showsQR) {
            if let profile = store.summary, let bridge = store.platformBridge {
                let pass = StudentIDPassView(profile: profile, avatarData: store.avatarData,
                                             language: language, platformBridge: bridge,
                                             initiallyShowingQR: true)
                    .presentationDragIndicator(.visible)
                #if os(iOS)
                if reduceMotion {
                    pass
                } else {
                    pass.navigationTransition(.zoom(sourceID: "personal-qr", in: qrTransition))
                }
                #else
                pass
                #endif
            }
        }
        .confirmationDialog(text("common.clear_cache_confirm_title"),
                            isPresented: $showsClearCacheConfirm, titleVisibility: .visible) {
            Button(text("common.clear_cache"), role: .destructive) {
                Task { await store.clearCache() }
            }
            Button(text("common.cancel"), role: .cancel) {}
        } message: {
            Text(text("common.clear_cache_confirm_content"))
        }
        .confirmationDialog(text("personal.logout_confirm_title"),
                            isPresented: $showsLogoutConfirm, titleVisibility: .visible) {
            Button(text("personal.logout"), role: .destructive) {
                Task { await store.signOut() }
            }
            Button(text("common.cancel"), role: .cancel) {}
        } message: {
            Text(text("personal.logout_confirm_content"))
        }
    }

    private var heading: some View {
        HStack(spacing: 12) {
            Text(text("personal.title"))
                .vauTextStyle(.displayLarge)
                .foregroundStyle(palette.primaryInk)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if store.summary?.hasValidQRCode == true, store.platformBridge != nil {
                Button { showsQR = true } label: {
                    Image(systemName: "qrcode")
                        .font(.system(size: 21, weight: .medium))
                        .foregroundStyle(palette.primaryInk)
                        .frame(width: 44, height: 44)
                        .background(palette.surface, in: Circle())
                }
                .accessibilityLabel(text("home.student_card_qr"))
                .buttonStyle(.obsidianPressable)
                #if os(iOS)
                .matchedTransitionSource(id: "personal-qr", in: qrTransition)
                #endif
            }
        }
        .frame(minHeight: 44)
    }

    @ViewBuilder private var identity: some View {
        if store.summary?.hasValidQRCode == true, store.platformBridge != nil {
            QRStubPass(language: language, isPresented: showsQR, onOpenQR: { showsQR = true }) { pull in
                profileLink(pull: pull, hasQR: true)
            }
        } else {
            profileLink(pull: 0, hasQR: false)
        }
    }

    @ViewBuilder private func profileLink(pull: CGFloat, hasQR: Bool) -> some View {
        let card = PersonalIdentity(
            name: store.displayName ?? text("brand.short_name"),
            code: store.displayStudentCode, portrait: store.avatarData,
            summary: store.summary, language: language, pull: pull, hasQR: hasQR
        )
        if let onNavigate {
            Button { onNavigate(.fullProfile) } label: { card }
                .buttonStyle(.obsidianPressable(scale: 0.985))
        } else {
            NavigationLink { AccountFullProfileView(store: store) } label: { card }
                .buttonStyle(.obsidianPressable(scale: 0.985))
        }
    }

    private var systemSection: some View {
        PersonalGroup(title: text("personal.section_system")) {
            Button { showsClearCacheConfirm = true } label: {
                PersonalRow(title: text("common.clear_cache"), symbol: "internaldrive",
                            detail: text("common.clear_cache_sub"), value: store.formattedCacheSize,
                            disclosure: false)
            }
            .buttonStyle(.obsidianPressable(scale: 0.985))
            .disabled(store.isClearingCache)
            ObsidianDivider(inset: 52)
            Button(role: .destructive) { showsLogoutConfirm = true } label: {
                PersonalRow(title: text("personal.logout"), symbol: "rectangle.portrait.and.arrow.right",
                            disclosure: false, tint: palette.danger)
            }
            .buttonStyle(.obsidianPressable(scale: 0.985))
        }
    }

    private var versionFooter: some View {
        VStack(spacing: 6) {
            Text(text("brand.school_name")).font(VAUType.footnoteMedium)
            Text(store.appVersionDisplay).font(VAUType.timestamp)
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(palette.secondaryInk)
        .frame(maxWidth: .infinity)
        .padding(.bottom, 18)
    }
}

private struct PersonalGroup<Content: View>: View {
    @Environment(\.vauPalette) private var palette
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(.title3, weight: .semibold))
                .tracking(-0.35)
                .foregroundStyle(palette.primaryInk)
                .accessibilityAddTraits(.isHeader)
                .padding(.leading, 3)
            ObsidianCard(padding: 0, cornerRadius: 20) {
                VStack(spacing: 0, content: content)
            }
        }
    }
}

private struct PersonalRow: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var type
    let title: String
    let symbol: String
    var detail: String? = nil
    var value: String? = nil
    var disclosure = true
    var tint: Color? = nil

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.body.weight(.medium))
                .frame(width: 24)
                .foregroundStyle(tint ?? palette.secondaryInk)
                .accessibilityHidden(true)
            let layout = type >= .xLarge || (value?.count ?? 0) > 10
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
                : AnyLayout(HStackLayout(spacing: 10))
            layout {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body).foregroundStyle(tint ?? palette.primaryInk)
                    if let detail {
                        Text(detail).font(.footnote).foregroundStyle(palette.secondaryInk)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let value {
                    Text(value).font(.subheadline.monospacedDigit())
                        .foregroundStyle(palette.secondaryInk)
                        .layoutPriority(1)
                }
            }
            if disclosure {
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(palette.tertiaryInk)
                    .accessibilityHidden(true)
            }
        }
        .multilineTextAlignment(.leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct PersonalLinks: View {
    enum Group { case academic, portals }
    private struct Link: Identifiable {
        let key: String
        let symbol: String
        let route: AppRoute
        var id: AppRoute { route }

        init(_ key: String, _ symbol: String, _ route: AppRoute) {
            self.key = key
            self.symbol = symbol
            self.route = route
        }
    }

    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var type
    let language: AppLanguage
    let group: Group
    let onNavigate: ((AppRoute) -> Void)?

    private static let shortcuts = [
        Link("home.utility_grades", "chart.bar.fill", .grades),
        Link("home.utility_discipline", "medal.fill", .disciplineResults),
        Link("home.utility_attendance", "checkmark.circle.fill", .attendance)
    ]
    private static let academics = [
        Link("home.utility_tuition", "creditcard", .tuition),
        Link("home.utility_surveys", "checklist", .surveys),
        Link("home.utility_library", "books.vertical", .library),
        Link("home.utility_campus_map", "map", .campusMap(focusRoom: nil))
    ]
    private static let portals = [
        Link("home.utility_training_days", "flag", .webPortal(.trainingDays)),
        Link("personal.exam_portal", "checklist.checked", .webPortal(.examPortal)),
        Link("personal.support", "lifepreserver", .webPortal(.support)),
        Link("personal.voice", "bubble.left.and.text.bubble.right", .webPortal(.voice)),
        Link("personal.admissions", "airplane.departure", .admissionsDirectory),
        Link("personal.degree_lookup", "doc.text.magnifyingglass", .webPortal(.degreeLookup)),
        Link("personal.student_services", "building.columns", .webPortal(.studentServices)),
        Link("personal.handbook", "book.closed", .webPortal(.handbook))
    ]

    var body: some View {
        let academic = group == .academic
        let links = academic ? Self.academics : Self.portals
        PersonalGroup(title: L10n.string(academic ? "personal.section_academic" : "personal.section_portals",
                                         language: language)) {
            if academic {
                if type >= .xxLarge {
                    rows(Self.shortcuts)
                } else {
                    HStack(spacing: 0) {
                        ForEach(Self.shortcuts) { link in
                            if link.id != Self.shortcuts.first?.id {
                                ObsidianDivider(axis: .vertical).frame(height: 32)
                            }
                            Button { onNavigate?(link.route) } label: {
                                VStack(spacing: 8) {
                                    Image(systemName: link.symbol)
                                        .font(.system(size: 21, weight: .medium))
                                        .foregroundStyle(palette.accentBlue)
                                        .frame(height: 25)
                                    Text(shortTitle(link))
                                        .font(.footnote.weight(.medium))
                                        .foregroundStyle(palette.primaryInk)
                                        .multilineTextAlignment(.center)
                                }
                                .frame(maxWidth: .infinity, minHeight: 64)
                                .padding(.vertical, 10)
                                .contentShape(Rectangle())
                            }
                            .accessibilityLabel(L10n.string(link.key, language: language))
                            .buttonStyle(.obsidianPressable)
                        }
                    }
                }
                ObsidianDivider()
            }
            rows(links)
        }
    }

    private func shortTitle(_ link: Link) -> String {
        switch link.route {
        case .grades: L10n.string("personal.grades_short", language: language)
        case .disciplineResults: L10n.string("personal.conduct_short", language: language)
        default: L10n.string(link.key, language: language)
        }
    }

    private func rows(_ links: [Link]) -> some View {
        ForEach(links) { link in
            if link.id != links.first?.id { ObsidianDivider(inset: 52) }
            Button { onNavigate?(link.route) } label: {
                PersonalRow(title: L10n.string(link.key, language: language), symbol: link.symbol)
            }
            .buttonStyle(.obsidianPressable(scale: 0.985))
        }
    }
}

struct PersonalPreferences: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var selection
    @State private var hapticTick = 0
    let store: ProfileStore
    let onNavigate: ((AppRoute) -> Void)?

    private func text(_ key: String) -> String { L10n.string(key, language: store.language) }

    var body: some View {
        PersonalGroup(title: text("personal.section_preferences")) {
            appearance
            ObsidianDivider(inset: 16)
            languagePicker
            ObsidianDivider(inset: 52)
            Toggle(isOn: Binding(
                get: { store.biometricEnabled },
                set: { enabled in
                    hapticTick += 1
                    Task { await store.setBiometricEnabled(enabled) }
                }
            )) {
                controlLabel("personal.face_id", symbol: "faceid")
            }
            .toggleStyle(.switch)
            .tint(palette.accentBlue)
            .disabled(!store.biometricAvailable)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(minHeight: 52)
            ObsidianDivider(inset: 52)
            setting(.reminders, title: "personal.reminders", symbol: "bell.badge",
                    value: store.preferences.studyRemindersEnabled
                        ? L10n.string("schedule.reminders_lead", language: store.language,
                                      arguments: ["minutes": "\(store.preferences.reminderLeadMinutes)"])
                        : text("common.no")) {
                ReminderSettingsView(store: store)
            }
            ObsidianDivider(inset: 52)
            setting(.bellSchedule, title: "personal.bell_schedule", symbol: "clock", value: "1–15") {
                BellScheduleEditorView(store: store)
            }
        }
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
    }

    private var appearance: some View {
        let stacked = type >= .xxLarge
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 3))
        return VStack(alignment: .leading, spacing: 10) {
            Text(text("personal.appearance")).font(.body).foregroundStyle(palette.primaryInk)
            layout {
                themeOption(.daylight, title: "personal.theme_daylight", symbol: "sun.max.fill")
                themeOption(.obsidian, title: "personal.theme_obsidian", symbol: "moon.fill")
                themeOption(.system, title: "personal.theme_system", symbol: "circle.lefthalf.filled")
            }
            .padding(3)
            .background(palette.canvas, in: .rect(cornerRadius: 15))
            .animation(reduceMotion ? nil : VAUAnimation.snappy, value: store.themePreference)
        }
        .padding(16)
    }

    private func themeOption(_ theme: AppThemePreference, title: String, symbol: String) -> some View {
        let selected = store.themePreference == theme
        return Button {
            guard !selected else { return }
            hapticTick += 1
            Task { await store.setTheme(theme) }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: symbol).accessibilityHidden(true)
                Text(text(title))
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(selected ? palette.primaryInk : palette.secondaryInk)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 12).fill(palette.elevatedSurface)
                        .matchedGeometryEffect(id: "appearance", in: selection)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var languagePicker: some View {
        let layout = type >= .xxLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            controlLabel("personal.language", symbol: "globe")
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityHidden(true)
            Picker(text("personal.language"), selection: Binding(
                get: { store.language },
                set: { next in
                    hapticTick += 1
                    Task { await store.setLanguage(next) }
                }
            )) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(language.displayName).tag(language)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .tint(palette.accentBlue)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 52)
    }

    private func controlLabel(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .frame(width: 24)
                .foregroundStyle(palette.secondaryInk)
                .accessibilityHidden(true)
            Text(text(title)).foregroundStyle(palette.primaryInk)
        }
        .font(.body)
    }

    @ViewBuilder private func setting<Destination: View>(
        _ route: SettingsDestination, title: String, symbol: String, value: String,
        @ViewBuilder destination: () -> Destination
    ) -> some View {
        let row = PersonalRow(title: text(title), symbol: symbol, value: value)
        if let onNavigate {
            Button { onNavigate(.settingsDetail(route)) } label: { row }
                .buttonStyle(.obsidianPressable(scale: 0.985))
        } else {
            NavigationLink { destination() } label: { row }
                .buttonStyle(.obsidianPressable(scale: 0.985))
        }
    }
}
