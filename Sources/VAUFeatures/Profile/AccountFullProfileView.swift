import SwiftUI
import VAUCore
import VAUDesignSystem

public struct AccountFullProfileView: View {
    @Environment(\.vauPalette) private var palette

    @Bindable private var store: ProfileStore
    private let languageOverride: AppLanguage?

    @State private var copyHapticTick = 0
    @State private var copiedToast: String?

    public init(store: ProfileStore, language: AppLanguage? = nil) {
        self.store = store
        self.languageOverride = language
    }

    private var language: AppLanguage {
        languageOverride ?? store.language
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VAUSpacing.lg) {
                if let envelope = store.fullProfileEnvelope, envelope.isStale {
                    StaleDataBanner(
                        cachedAt: envelope.cachedAt,
                        message: L10n.string("common.stale_data_title", language: language),
                        refreshTitle: L10n.string("common.refresh", language: language)
                    ) {
                        Task { await store.refresh() }
                    }
                }

                if let profile = store.fullProfile {
                    profileHeader(profile.summary)
                    profileSection(
                        title: L10n.string("profile.section_basic", language: language),
                        fields: basicFields(profile.basic)
                    )
                    profileSection(
                        title: L10n.string("profile.section_identity", language: language),
                        fields: identityFields(profile.identityCard)
                    )
                    profileSection(
                        title: L10n.string("profile.section_academic", language: language),
                        fields: academicFields(profile.academic)
                    )
                    profileSection(
                        title: L10n.string("profile.section_advisor", language: language),
                        fields: advisorFields(profile.advisor)
                    )
                    profileSection(
                        title: L10n.string("profile.section_contact", language: language),
                        fields: contactFields(profile.contact)
                    )
                    profileSection(
                        title: L10n.string("profile.section_bank", language: language),
                        fields: bankFields(profile.bank)
                    )
                    profileSection(
                        title: L10n.string("profile.section_insurance", language: language),
                        fields: insuranceFields(profile.insurance)
                    )
                    profileSection(
                        title: L10n.string("profile.section_youth", language: language),
                        fields: youthPolicyFields(profile.youthPolicy)
                    )
                    profileSection(
                        title: L10n.string("profile.section_scores", language: language),
                        fields: entranceScoreFields(profile.entranceScore)
                    )
                    familySection(profile.familyRelations)
                } else if store.isLoading {
                    VStack(spacing: VAUSpacing.sm) {
                        ForEach(0..<4, id: \.self) { _ in
                            ObsidianCard {
                                VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                    VAUSkeletonBlock(width: 140, height: 14)
                                    VAUSkeletonBlock(height: 18)
                                    VAUSkeletonBlock(width: 200, height: 14)
                                }
                            }
                        }
                    }
                } else if let error = store.errorMessage {
                    VAUErrorRetryView(
                        title: L10n.string("common.error", language: language),
                        message: error,
                        retryTitle: L10n.string("common.retry", language: language)
                    ) {
                        Task { await store.refresh() }
                    }
                } else {
                    VAUEmptyStateView(
                        systemImage: "person.text.rectangle",
                        title: L10n.string("common.no_data", language: language)
                    )
                }
            }
            .padding(.horizontal, VAUSpacing.screenHorizontal)
            .padding(.vertical, VAUSpacing.md)
        }
        .background(palette.canvas)
        .navigationTitle(L10n.string("personal.full_profile", language: language))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .refreshable {
            await store.refresh()
        }
        .task {
            if store.fullProfile == nil {
                await store.load()
            }
        }
        .vauSensoryFeedback(trigger: copyHapticTick, style: .lightImpact)
        .overlay(alignment: .bottom) {
            if let copiedToast {
                StatusPill(copiedToast, tone: .success, systemImage: "checkmark")
                    .padding(.bottom, VAUSpacing.lg)
                    .transition(.opacity)
            }
        }
    }

    private func profileHeader(_ summary: StudentSummaryProfile) -> some View {
        ObsidianCard {
            HStack(spacing: VAUSpacing.md) {
                ZStack {
                    Circle()
                        .fill(palette.subtleBlueFill)
                    Circle()
                        .strokeBorder(palette.accentBlue.opacity(0.28), lineWidth: VAURadius.hairline)
                    Text(initials(from: summary.fullName))
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.accentBlue)
                }
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 4) {
                    Text(summary.fullName)
                        .vauTextStyle(.headline)
                        .foregroundStyle(palette.primaryInk)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)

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

                    Text(summary.faculty)
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 0)
            }
        }
    }

    private func profileSection(title: String, fields: [ProfileFieldRow]) -> some View {
        let visibleFields = fields.filter { !$0.value.isEmpty }
        return VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(title)

            ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                VStack(spacing: 0) {
                    ForEach(Array(visibleFields.enumerated()), id: \.offset) { index, field in
                        if index > 0 {
                            ObsidianDivider(inset: VAUSpacing.md)
                        }
                        fieldRow(field)
                    }
                }
            }
        }
    }

    private func fieldRow(_ field: ProfileFieldRow) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: VAUSpacing.sm) {
            Text(field.label)
                .vauTextStyle(.footnote)
                .foregroundStyle(palette.secondaryInk)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minWidth: 96, maxWidth: 132, alignment: .leading)

            Spacer(minLength: VAUSpacing.xs)

            if field.copyable {
                Button {
                    triggerCopy(field.value)
                } label: {
                    HStack(spacing: VAUSpacing.xxs) {
                        Text(field.value)
                            .vauTextStyle(field.monospaced ? .code : .subheadline)
                            .foregroundStyle(palette.primaryInk)
                            .lineLimit(1)
                            .minimumScaleFactor(0.80)
                            .truncationMode(.middle)
                            .multilineTextAlignment(.trailing)
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 12))
                            .foregroundStyle(palette.accentBlue)
                    }
                }
                .buttonStyle(.plain)
            } else {
                Text(field.value)
                    .vauTextStyle(field.monospaced ? .code : .subheadline)
                    .foregroundStyle(palette.primaryInk)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, VAUSpacing.md)
        .padding(.vertical, VAUSpacing.sm)
    }

    private func familySection(_ relations: [FamilyRelation]) -> some View {
        VStack(alignment: .leading, spacing: VAUSpacing.xs) {
            SectionHeader(
                L10n.string("profile.section_family", language: language),
                subtitle: relations.isEmpty ? nil : "\(relations.count)"
            )

            if relations.isEmpty {
                ObsidianCard {
                    Text(L10n.string("common.no_data", language: language))
                        .vauTextStyle(.footnote)
                        .foregroundStyle(palette.secondaryInk)
                }
            } else {
                ObsidianCard(padding: 0, cornerRadius: VAURadius.card) {
                    VStack(spacing: 0) {
                        ForEach(Array(relations.enumerated()), id: \.element.id) { index, member in
                            if index > 0 {
                                ObsidianDivider(inset: VAUSpacing.md)
                            }
                            VStack(alignment: .leading, spacing: VAUSpacing.xs) {
                                HStack(spacing: VAUSpacing.xs) {
                                    StatusPill(member.relationType, tone: .copper, compact: true)
                                    Text(member.fullName)
                                        .vauTextStyle(.bodyMedium)
                                        .foregroundStyle(palette.primaryInk)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.82)
                                    Spacer(minLength: VAUSpacing.xs)
                                    if let year = member.yearOfBirth, !year.isEmpty {
                                        Text(year)
                                            .vauTextStyle(.code)
                                            .foregroundStyle(palette.secondaryInk)
                                            .lineLimit(1)
                                            .fixedSize(horizontal: true, vertical: false)
                                    }
                                }

                                HStack(spacing: VAUSpacing.sm) {
                                    if let occupation = member.occupation, !occupation.isEmpty {
                                        Text(occupation)
                                            .vauTextStyle(.footnote)
                                            .foregroundStyle(palette.secondaryInk)
                                            .lineLimit(1)
                                            .truncationMode(.tail)
                                    }

                                    Spacer(minLength: VAUSpacing.xs)

                                    if let phone = member.phone, !phone.isEmpty {
                                        Button {
                                            triggerCopy(phone)
                                        } label: {
                                            HStack(spacing: VAUSpacing.xxs) {
                                                Text(phone)
                                                    .vauTextStyle(.code)
                                                    .foregroundStyle(palette.accentBlue)
                                                    .lineLimit(1)
                                                Image(systemName: "doc.on.doc")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(palette.accentBlue)
                                            }
                                            .fixedSize(horizontal: true, vertical: false)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                            }
                            .padding(.horizontal, VAUSpacing.md)
                            .padding(.vertical, VAUSpacing.sm)
                        }
                    }
                }
            }
        }
    }

    private func triggerCopy(_ value: String) {
        copyHapticTick += 1
        Task {
            await store.copyText(value)
            copiedToast = L10n.string("common.copied", language: language)
            try? await Task.sleep(for: .seconds(1.5))
            copiedToast = nil
        }
    }

    private func basicFields(_ basic: BasicInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Student ID" : "Mã sinh viên", value: basic.studentID, monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "Status" : "Trạng thái", value: basic.status),
            ProfileFieldRow(label: isEN ? "Gender" : "Giới tính", value: basic.gender),
            ProfileFieldRow(label: isEN ? "Date of Birth" : "Ngày sinh", value: basic.dateOfBirth, monospaced: true),
            ProfileFieldRow(label: isEN ? "Birthplace" : "Nơi sinh", value: basic.birthplace),
            ProfileFieldRow(label: isEN ? "Native Place" : "Quê quán", value: basic.nativePlace),
            ProfileFieldRow(label: isEN ? "Class Role" : "Chức vụ lớp", value: basic.classRole ?? ""),
            ProfileFieldRow(label: isEN ? "Ethnicity" : "Dân tộc", value: basic.ethnicity ?? ""),
            ProfileFieldRow(label: isEN ? "Religion" : "Tôn giáo", value: basic.religion ?? ""),
            ProfileFieldRow(label: isEN ? "Nationality" : "Quốc tịch", value: basic.nationality ?? ""),
        ]
    }

    private func identityFields(_ idCard: IdentityCardInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "CCCD / ID Number" : "Số CCCD / CMND", value: idCard.identityNumber, monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "Issued Date" : "Ngày cấp", value: idCard.issuedDate ?? "", monospaced: true),
            ProfileFieldRow(label: isEN ? "Issued Place" : "Nơi cấp", value: idCard.issuedPlace ?? ""),
        ]
    }

    private func academicFields(_ academic: AcademicInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Level" : "Bậc đào tạo", value: academic.level),
            ProfileFieldRow(label: isEN ? "Cohort" : "Khóa học", value: academic.courseYear, monospaced: true),
            ProfileFieldRow(label: isEN ? "Major" : "Ngành", value: academic.major),
            ProfileFieldRow(label: isEN ? "Specialization" : "Chuyên ngành", value: academic.specialization ?? ""),
            ProfileFieldRow(label: isEN ? "Faculty" : "Khoa", value: academic.faculty),
            ProfileFieldRow(label: isEN ? "Second Major" : "Ngành thứ 2", value: academic.secondMajor ?? ""),
            ProfileFieldRow(label: isEN ? "Class" : "Lớp học", value: academic.className, monospaced: true),
            ProfileFieldRow(label: isEN ? "Campus" : "Cơ sở", value: academic.campus),
            ProfileFieldRow(label: isEN ? "Training Type" : "Loại hình đào tạo", value: academic.trainingType),
        ]
    }

    private func advisorFields(_ advisor: AdvisorInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Homeroom Lecturer" : "GV chủ nhiệm", value: advisor.homeroomTeacherName ?? ""),
            ProfileFieldRow(label: isEN ? "Homeroom Phone" : "SĐT GV chủ nhiệm", value: advisor.homeroomTeacherPhone ?? "", monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "Academic Advisor" : "Cố vấn học tập", value: advisor.academicAdvisorName ?? ""),
            ProfileFieldRow(label: isEN ? "Advisor Phone" : "SĐT cố vấn", value: advisor.academicAdvisorPhone ?? "", monospaced: true, copyable: true),
        ]
    }

    private func contactFields(_ contact: ContactInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Phone" : "Điện thoại", value: contact.phone ?? "", monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "VAU Email" : "Email sinh viên", value: contact.email ?? "", copyable: true),
            ProfileFieldRow(label: isEN ? "Secondary Email" : "Email cá nhân", value: contact.secondaryEmail ?? "", copyable: true),
            ProfileFieldRow(label: isEN ? "Contact Address" : "Địa chỉ liên hệ", value: contact.contactAddress ?? ""),
            ProfileFieldRow(label: isEN ? "Permanent Address" : "Hộ khẩu thường trú", value: contact.permanentAddress ?? ""),
        ]
    }

    private func bankFields(_ bank: BankInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Account Number" : "Số tài khoản", value: bank.accountNumber ?? "", monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "Account Holder" : "Chủ tài khoản", value: bank.accountHolderName ?? ""),
            ProfileFieldRow(label: isEN ? "Bank" : "Ngân hàng", value: bank.bankName ?? ""),
            ProfileFieldRow(label: isEN ? "Branch" : "Chi nhánh", value: bank.branchName ?? ""),
        ]
    }

    private func insuranceFields(_ insurance: InsuranceInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Social Insurance (BHXH)" : "Mã số BHXH", value: insurance.socialInsuranceCode ?? "", monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "Health Insurance (BHYT)" : "Mã thẻ BHYT", value: insurance.healthInsuranceCode ?? "", monospaced: true, copyable: true),
            ProfileFieldRow(label: isEN ? "Valid From" : "Hiệu lực từ", value: insurance.healthInsuranceValidFrom ?? "", monospaced: true),
            ProfileFieldRow(label: isEN ? "Valid To" : "Đến ngày", value: insurance.healthInsuranceValidTo ?? "", monospaced: true),
            ProfileFieldRow(label: isEN ? "Hospital" : "Nơi ĐKKCB ban đầu", value: insurance.registeredHospital ?? ""),
        ]
    }

    private func youthPolicyFields(_ youth: YouthPolicyInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Youth Union Date" : "Ngày vào Đoàn", value: youth.youthUnionJoinDate ?? "", monospaced: true),
            ProfileFieldRow(label: isEN ? "Priority Group" : "Đối tượng ưu tiên", value: youth.priorityCategory ?? ""),
            ProfileFieldRow(label: isEN ? "Region" : "Khu vực", value: youth.region ?? ""),
            ProfileFieldRow(label: isEN ? "Policy Category" : "Diện chính sách", value: youth.policyCategory ?? ""),
        ]
    }

    private func entranceScoreFields(_ score: EntranceScoreInfo) -> [ProfileFieldRow] {
        let isEN = language == .en
        return [
            ProfileFieldRow(label: isEN ? "Total Score" : "Tổng điểm xét tuyển", value: score.totalScore ?? "", monospaced: true),
            ProfileFieldRow(label: isEN ? "High School Rank" : "Học lực THPT", value: score.academicRanking ?? ""),
            ProfileFieldRow(label: isEN ? "High School" : "Trường THPT", value: score.highSchoolName ?? ""),
            ProfileFieldRow(label: isEN ? "Graduation Year" : "Năm tốt nghiệp", value: score.graduationYear ?? "", monospaced: true),
        ]
    }

    private func initials(from fullName: String) -> String {
        let parts = fullName.split(whereSeparator: \.isWhitespace)
        let first = parts.first?.first.map(String.init) ?? "V"
        let last = parts.count > 1 ? parts.last?.first.map(String.init) ?? "" : ""
        return (first + last).uppercased()
    }
}

private struct ProfileFieldRow {
    let label: String
    let value: String
    var monospaced: Bool = false
    var copyable: Bool = false
}
