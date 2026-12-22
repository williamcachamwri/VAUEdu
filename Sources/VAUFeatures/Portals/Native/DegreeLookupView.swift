import Observation
import SwiftUI
import VAUCore
import VAUDesignSystem
import VAUNetworking

#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

@Observable
final class DegreeLookupStore {
    static let documentTypes: [(value: String, label: String)] = [
        ("", "Tất cả"),
        ("Văn bằng", "Văn bằng"),
        ("Chứng chỉ", "Chứng chỉ"),
        ("Chứng nhận", "Chứng nhận"),
        ("Bảng điểm", "Bảng điểm"),
        ("Phụ lục văn bằng", "Phụ lục"),
        ("Quyết định", "Quyết định"),
        ("Xác nhận", "Xác nhận"),
        ("Thỉnh giảng", "Thỉnh giảng"),
    ]

    private let endpoints: NativePortalEndpoints

    var selectedType: String = ""
    var queryText: String = ""
    var birthDateText: String = ""
    var captchaInput: String = ""

    private(set) var captchaImageData: Data?
    private(set) var captchaCookie: String = ""
    private(set) var isLoadingCaptcha = false
    private(set) var isSubmitting = false
    private(set) var hasSearched = false
    private(set) var records: [DegreeLookupRecord] = []
    private(set) var errorMessage: String?

    init(endpoints: NativePortalEndpoints, defaultFullName: String? = nil) {
        self.endpoints = endpoints
        if let defaultFullName, !defaultFullName.isEmpty {
            self.queryText = defaultFullName
        }
    }

    func clearError() {
        errorMessage = nil
    }

    func refreshCaptcha() async {
        isLoadingCaptcha = true
        defer { isLoadingCaptcha = false }
        do {
            let session = try await endpoints.fetchDegreeLookupCaptcha()
            captchaImageData = session.imageData
            captchaCookie = session.cookieHeader
            captchaInput = ""
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func submitSearch() async {
        let trimmedQuery = queryText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedCaptcha = captchaInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedQuery.isEmpty else {
            errorMessage = "Vui lòng nhập số hiệu văn bằng hoặc họ và tên."
            return
        }
        guard !trimmedCaptcha.isEmpty else {
            errorMessage = "Vui lòng nhập mã bảo vệ hiển thị trong ảnh."
            return
        }
        if captchaCookie.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            errorMessage = "Phiên mã bảo vệ đã hết hạn, vui lòng nhập mã mới."
            await refreshCaptcha()
            return
        }

        isSubmitting = true
        errorMessage = nil
        defer { isSubmitting = false }

        do {
            let result = try await endpoints.submitDegreeLookup(
                documentType: selectedType,
                query: trimmedQuery,
                birthDate: birthDateText,
                captchaCode: trimmedCaptcha,
                cookieHeader: captchaCookie
            )
            records = result.records
            hasSearched = true
            if result.records.isEmpty, let msg = result.serverMessage, !msg.isEmpty {
                errorMessage = msg
            }
            // Server invalidates the single-use PHP CAPTCHA token on submit; load a fresh image for the next lookup.
            await refreshCaptcha()
        } catch {
            errorMessage = error.localizedDescription
            await refreshCaptcha()
        }
    }
}

public struct DegreeLookupView: View {
    @Environment(\.vauPalette) private var palette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var store: DegreeLookupStore
    private let language: AppLanguage
    private let onCopyText: ((String) async -> Void)?

    @State private var hasAppeared = false
    @State private var captchaSpinAngle: Double = 0
    @State private var hapticTick = 0
    @State private var copiedBadge: String?

    public init(
        environment: AppEnvironment,
        defaultFullName: String? = nil,
        language: AppLanguage = .vi,
        onCopyText: ((String) async -> Void)? = nil
    ) {
        let endpoints = NativePortalEndpoints(environment: environment)
        self._store = State(initialValue: DegreeLookupStore(endpoints: endpoints, defaultFullName: defaultFullName))
        self.language = language
        self.onCopyText = onCopyText
    }

    public var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: VAUSpacing.md) {
                FlightHeading(
                    language == .en ? "Degree Lookup" : "Tra cứu văn bằng",
                    symbol: "checkmark.seal"
                )

                documentTypeRail
                    .vauEntrance(visible: hasAppeared, index: 0)

                lookupFormCard
                    .vauEntrance(visible: hasAppeared, index: 1)

                if let errorMessage = store.errorMessage {
                    ObsidianCard(
                        padding: VAUSpacing.sm,
                        cornerRadius: VAURadius.control,
                        elevated: true,
                        borderColor: palette.danger.opacity(0.35)
                    ) {
                        HStack(spacing: VAUSpacing.xs) {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(palette.danger)
                            Text(errorMessage)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.primaryInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }

                resultsSection
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas.ignoresSafeArea())
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .vauSensoryFeedback(trigger: hapticTick, style: .selection)
        .overlay(alignment: .bottom) {
            if let copiedBadge {
                StatusPill(copiedBadge, tone: .success, systemImage: "checkmark")
                    .padding(.bottom, VAUSpacing.lg)
                    .transition(.opacity)
            }
        }
        .task {
            if store.captchaImageData == nil {
                await store.refreshCaptcha()
            }
            hasAppeared = true
        }
    }

    private var documentTypeRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: VAUSpacing.xs) {
                ForEach(DegreeLookupStore.documentTypes, id: \.value) { item in
                    FlightFilter(item.label, selected: store.selectedType == item.value) {
                        hapticTick += 1
                        store.selectedType = item.value
                    }
                }
            }
        }
    }

    private var lookupFormCard: some View {
        let fieldShape = RoundedRectangle(cornerRadius: VAURadius.control, style: .continuous)

        return ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(language == .en ? "Certificate No. or Full Name" : "Số hiệu văn bằng hoặc Họ và tên")
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)

                    TextField(
                        language == .en ? "Enter number or full name" : "Nhập số hiệu, họ và tên",
                        text: $store.queryText
                    )
                    .vauTextStyle(.body)
                    .foregroundStyle(palette.primaryInk)
                    .padding(.horizontal, VAUSpacing.sm)
                    .padding(.vertical, 11)
                    .background(palette.elevatedSurface, in: fieldShape)
                    .overlay { fieldShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(language == .en ? "Date of Birth (optional)" : "Ngày sinh (tùy chọn · DD/MM/YYYY)")
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)

                    TextField("DD/MM/YYYY", text: $store.birthDateText)
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.primaryInk)
                        .padding(.horizontal, VAUSpacing.sm)
                        .padding(.vertical, 11)
                        .background(palette.elevatedSurface, in: fieldShape)
                        .overlay { fieldShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text(language == .en ? "Verification Code" : "Mã bảo vệ")
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.secondaryInk)

                    HStack(spacing: VAUSpacing.xs) {
                        captchaPreview
                            .frame(width: 118, height: 42)
                            .clipShape(fieldShape)
                            .overlay { fieldShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }

                        Button {
                            hapticTick += 1
                            withAnimation(VAUAnimation.reduced(VAUAnimation.smooth, reduceMotion: reduceMotion)) {
                                captchaSpinAngle += 360
                            }
                            Task { await store.refreshCaptcha() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                                .font(VAUType.subheadline.weight(.semibold))
                                .foregroundStyle(palette.primaryInk)
                                .rotationEffect(.degrees(captchaSpinAngle))
                                .frame(width: 42, height: 42)
                                .background(palette.elevatedSurface, in: fieldShape)
                                .overlay { fieldShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
                        }
                        .buttonStyle(.obsidianPressable)
                        .disabled(store.isLoadingCaptcha)
                        .accessibilityLabel(language == .en ? "Refresh code" : "Đổi mã bảo vệ")

                        TextField(
                            language == .en ? "Code" : "Nhập mã",
                            text: $store.captchaInput
                        )
                        .vauTextStyle(.code)
                        .foregroundStyle(palette.primaryInk)
                        .autocorrectionDisabled()
                        #if os(iOS)
                        .textInputAutocapitalization(.never)
                        #endif
                        .padding(.horizontal, VAUSpacing.sm)
                        .frame(height: 42)
                        .background(palette.elevatedSurface, in: fieldShape)
                        .overlay { fieldShape.strokeBorder(palette.hairline, lineWidth: VAURadius.hairline) }
                        .onSubmit {
                            Task { await store.submitSearch() }
                        }
                        .onChange(of: store.captchaInput) { _, newValue in
                            if !newValue.isEmpty, store.errorMessage != nil {
                                store.clearError()
                            }
                        }
                    }
                }

                Button {
                    hapticTick += 1
                    Task { await store.submitSearch() }
                } label: {
                    HStack(spacing: VAUSpacing.xs) {
                        if store.isSubmitting {
                            ProgressView()
                                .tint(palette.onAccent)
                                .controlSize(.small)
                        } else {
                            Image(systemName: "magnifyingglass")
                                .font(VAUType.subheadline.weight(.semibold))
                        }
                        Text(language == .en ? "Verify Degree" : "Tra cứu văn bằng")
                            .vauTextStyle(.headline)
                    }
                    .foregroundStyle(palette.onAccent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 13)
                    .background(palette.accentBlue, in: fieldShape)
                }
                .buttonStyle(.obsidianPressable)
                .disabled(store.isSubmitting || store.isLoadingCaptcha)
                .padding(.top, VAUSpacing.xxs)
            }
        }
    }

    @ViewBuilder
    private var captchaPreview: some View {
        if store.isLoadingCaptcha {
            ZStack {
                palette.elevatedSurface
                ProgressView().controlSize(.small)
            }
        } else if let data = store.captchaImageData, let img = decodePlatformImage(data) {
            ZStack {
                Color.white
                img
                    .resizable()
                    .scaledToFit()
                    .padding(.horizontal, 4)
            }
        } else {
            ZStack {
                palette.elevatedSurface
                Image(systemName: "photo")
                    .foregroundStyle(palette.tertiaryInk)
            }
        }
    }

    @ViewBuilder
    private var resultsSection: some View {
        if !store.records.isEmpty {
            SectionHeader(
                language == .en ? "Verified Records" : "Kết quả xác thực",
                subtitle: "\(store.records.count)"
            )

            ForEach(Array(store.records.enumerated()), id: \.element.id) { idx, record in
                degreeResultCard(record)
                    .vauEntrance(visible: true, index: min(idx, 6))
            }
        } else if store.hasSearched && store.errorMessage == nil {
            VAUEmptyStateView(
                systemImage: "doc.text.magnifyingglass",
                title: language == .en ? "No matching certificate" : "Không tìm thấy văn bằng phù hợp",
                message: language == .en
                    ? "Check the certificate number or full name and try again."
                    : "Kiểm tra lại số hiệu văn bằng, họ tên hoặc ngày sinh rồi thử lại."
            )
        }
    }

    private func degreeResultCard(_ record: DegreeLookupRecord) -> some View {
        ObsidianCard(padding: VAUSpacing.md, cornerRadius: VAURadius.card) {
            VStack(alignment: .leading, spacing: VAUSpacing.sm) {
                HStack(alignment: .center, spacing: VAUSpacing.xs) {
                    Text(record.primaryTitle)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .frame(maxWidth: .infinity, alignment: .leading)

                    StatusPill(
                        language == .en ? "Verified" : "Hợp lệ",
                        tone: .success,
                        systemImage: "checkmark.seal.fill",
                        compact: true
                    )
                }

                ObsidianDivider()

                VStack(spacing: VAUSpacing.xs) {
                    ForEach(record.fields) { field in
                        HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
                            Text(field.label)
                                .vauTextStyle(.footnote)
                                .foregroundStyle(palette.secondaryInk)
                                .frame(minWidth: 96, alignment: .leading)
                            Spacer(minLength: 4)
                            Text(field.value)
                                .vauTextStyle(.callout)
                                .foregroundStyle(palette.primaryInk)
                                .multilineTextAlignment(.trailing)
                        }
                    }
                }

                if let code = record.certificateCode, let onCopyText {
                    ObsidianDivider()
                    Button {
                        hapticTick += 1
                        Task {
                            await onCopyText(code)
                            copiedBadge = L10n.string("common.copied", language: language)
                            try? await Task.sleep(for: .seconds(1.5))
                            copiedBadge = nil
                        }
                    } label: {
                        Label(
                            "\(language == .en ? "Copy number" : "Sao chép số hiệu"): \(code)",
                            systemImage: "doc.on.doc"
                        )
                        .vauTextStyle(.footnoteMedium)
                        .foregroundStyle(palette.accentBlue)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func decodePlatformImage(_ data: Data) -> Image? {
        #if canImport(UIKit)
        UIImage(data: data).map(Image.init(uiImage:))
        #elseif canImport(AppKit)
        NSImage(data: data).map(Image.init(nsImage:))
        #else
        nil
        #endif
    }
}
