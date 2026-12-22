import Foundation

public struct StudentSummaryProfile: Codable, Hashable, Sendable {
    public let studentCode: String
    public let fullName: String
    public let className: String
    public let major: String
    public let faculty: String
    public let dateOfBirth: String?
    public let avatarBase64: String?
    public let academicStatus: String?

    public init(
        studentCode: String,
        fullName: String,
        className: String,
        major: String,
        faculty: String,
        dateOfBirth: String? = nil,
        avatarBase64: String? = nil,
        academicStatus: String? = nil
    ) {
        self.studentCode = studentCode
        self.fullName = fullName
        self.className = className
        self.major = major
        self.faculty = faculty
        self.dateOfBirth = dateOfBirth
        self.avatarBase64 = avatarBase64
        self.academicStatus = academicStatus
    }

    public var trimmedStudentCode: String {
        studentCode.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Matches vau.ipa StudentIdentityCard._hasQrData validity rule.
    public var hasValidQRCode: Bool {
        let code = trimmedStudentCode
        return !code.isEmpty && code != "--"
    }
}

public struct ProfileConfirmationStatus: Codable, Hashable, Sendable {
    public let isConfirmed: Bool
    public let confirmationURL: URL?

    public init(isConfirmed: Bool, confirmationURL: URL? = nil) {
        self.isConfirmed = isConfirmed
        self.confirmationURL = confirmationURL
    }
}

public struct BasicInfo: Codable, Hashable, Sendable {
    public let studentID: String
    public let status: String
    public let gender: String
    public let dateOfBirth: String
    public let birthplace: String
    public let nativePlace: String
    public let classRole: String?
    public let ethnicity: String?
    public let religion: String?
    public let nationality: String?

    public init(
        studentID: String,
        status: String,
        gender: String,
        dateOfBirth: String,
        birthplace: String,
        nativePlace: String,
        classRole: String? = nil,
        ethnicity: String? = nil,
        religion: String? = nil,
        nationality: String? = nil
    ) {
        self.studentID = studentID
        self.status = status
        self.gender = gender
        self.dateOfBirth = dateOfBirth
        self.birthplace = birthplace
        self.nativePlace = nativePlace
        self.classRole = classRole
        self.ethnicity = ethnicity
        self.religion = religion
        self.nationality = nationality
    }
}

public struct IdentityCardInfo: Codable, Hashable, Sendable {
    public let identityNumber: String
    public let issuedDate: String?
    public let issuedPlace: String?

    public init(
        identityNumber: String,
        issuedDate: String? = nil,
        issuedPlace: String? = nil
    ) {
        self.identityNumber = identityNumber
        self.issuedDate = issuedDate
        self.issuedPlace = issuedPlace
    }
}

public struct AcademicInfo: Codable, Hashable, Sendable {
    public let level: String
    public let courseYear: String
    public let major: String
    public let specialization: String?
    public let faculty: String
    public let secondMajor: String?
    public let className: String
    public let campus: String
    public let trainingType: String

    public init(
        level: String,
        courseYear: String,
        major: String,
        specialization: String? = nil,
        faculty: String,
        secondMajor: String? = nil,
        className: String,
        campus: String,
        trainingType: String
    ) {
        self.level = level
        self.courseYear = courseYear
        self.major = major
        self.specialization = specialization
        self.faculty = faculty
        self.secondMajor = secondMajor
        self.className = className
        self.campus = campus
        self.trainingType = trainingType
    }
}

public struct AdvisorInfo: Codable, Hashable, Sendable {
    public let homeroomTeacherName: String?
    public let homeroomTeacherPhone: String?
    public let academicAdvisorName: String?
    public let academicAdvisorPhone: String?

    public init(
        homeroomTeacherName: String? = nil,
        homeroomTeacherPhone: String? = nil,
        academicAdvisorName: String? = nil,
        academicAdvisorPhone: String? = nil
    ) {
        self.homeroomTeacherName = homeroomTeacherName
        self.homeroomTeacherPhone = homeroomTeacherPhone
        self.academicAdvisorName = academicAdvisorName
        self.academicAdvisorPhone = academicAdvisorPhone
    }
}

public struct ContactInfo: Codable, Hashable, Sendable {
    public let phone: String?
    public let email: String?
    public let secondaryEmail: String?
    public let contactAddress: String?
    public let permanentAddress: String?

    public init(
        phone: String? = nil,
        email: String? = nil,
        secondaryEmail: String? = nil,
        contactAddress: String? = nil,
        permanentAddress: String? = nil
    ) {
        self.phone = phone
        self.email = email
        self.secondaryEmail = secondaryEmail
        self.contactAddress = contactAddress
        self.permanentAddress = permanentAddress
    }
}

public struct BankInfo: Codable, Hashable, Sendable {
    public let accountNumber: String?
    public let accountHolderName: String?
    public let bankName: String?
    public let branchName: String?

    public init(
        accountNumber: String? = nil,
        accountHolderName: String? = nil,
        bankName: String? = nil,
        branchName: String? = nil
    ) {
        self.accountNumber = accountNumber
        self.accountHolderName = accountHolderName
        self.bankName = bankName
        self.branchName = branchName
    }
}

public struct InsuranceInfo: Codable, Hashable, Sendable {
    public let socialInsuranceCode: String?
    public let healthInsuranceCode: String?
    public let healthInsuranceValidFrom: String?
    public let healthInsuranceValidTo: String?
    public let registeredHospital: String?

    public init(
        socialInsuranceCode: String? = nil,
        healthInsuranceCode: String? = nil,
        healthInsuranceValidFrom: String? = nil,
        healthInsuranceValidTo: String? = nil,
        registeredHospital: String? = nil
    ) {
        self.socialInsuranceCode = socialInsuranceCode
        self.healthInsuranceCode = healthInsuranceCode
        self.healthInsuranceValidFrom = healthInsuranceValidFrom
        self.healthInsuranceValidTo = healthInsuranceValidTo
        self.registeredHospital = registeredHospital
    }
}

public struct YouthPolicyInfo: Codable, Hashable, Sendable {
    public let youthUnionJoinDate: String?
    public let priorityCategory: String?
    public let region: String?
    public let policyCategory: String?

    public init(
        youthUnionJoinDate: String? = nil,
        priorityCategory: String? = nil,
        region: String? = nil,
        policyCategory: String? = nil
    ) {
        self.youthUnionJoinDate = youthUnionJoinDate
        self.priorityCategory = priorityCategory
        self.region = region
        self.policyCategory = policyCategory
    }
}

public struct EntranceScoreInfo: Codable, Hashable, Sendable {
    public let totalScore: String?
    public let academicRanking: String?
    public let highSchoolName: String?
    public let graduationYear: String?

    public init(
        totalScore: String? = nil,
        academicRanking: String? = nil,
        highSchoolName: String? = nil,
        graduationYear: String? = nil
    ) {
        self.totalScore = totalScore
        self.academicRanking = academicRanking
        self.highSchoolName = highSchoolName
        self.graduationYear = graduationYear
    }
}

public struct FamilyRelation: Codable, Hashable, Sendable, Identifiable {
    public let id: String
    public let relationType: String
    public let fullName: String
    public let yearOfBirth: String?
    public let occupation: String?
    public let phone: String?

    public init(
        id: String,
        relationType: String,
        fullName: String,
        yearOfBirth: String? = nil,
        occupation: String? = nil,
        phone: String? = nil
    ) {
        self.id = id
        self.relationType = relationType
        self.fullName = fullName
        self.yearOfBirth = yearOfBirth
        self.occupation = occupation
        self.phone = phone
    }
}

public struct StudentFullProfile: Codable, Hashable, Sendable {
    public typealias BasicInfo = VAUCore.BasicInfo
    public typealias IdentityCardInfo = VAUCore.IdentityCardInfo
    public typealias AcademicInfo = VAUCore.AcademicInfo
    public typealias AdvisorInfo = VAUCore.AdvisorInfo
    public typealias ContactInfo = VAUCore.ContactInfo
    public typealias BankInfo = VAUCore.BankInfo
    public typealias InsuranceInfo = VAUCore.InsuranceInfo
    public typealias YouthPolicyInfo = VAUCore.YouthPolicyInfo
    public typealias EntranceScoreInfo = VAUCore.EntranceScoreInfo
    public typealias FamilyRelation = VAUCore.FamilyRelation

    public let summary: StudentSummaryProfile
    public let basic: BasicInfo
    public let identityCard: IdentityCardInfo
    public let academic: AcademicInfo
    public let advisor: AdvisorInfo
    public let contact: ContactInfo
    public let bank: BankInfo
    public let insurance: InsuranceInfo
    public let youthPolicy: YouthPolicyInfo
    public let entranceScore: EntranceScoreInfo
    public let familyRelations: [FamilyRelation]

    public init(
        summary: StudentSummaryProfile,
        basic: BasicInfo,
        identityCard: IdentityCardInfo,
        academic: AcademicInfo,
        advisor: AdvisorInfo,
        contact: ContactInfo,
        bank: BankInfo,
        insurance: InsuranceInfo,
        youthPolicy: YouthPolicyInfo,
        entranceScore: EntranceScoreInfo,
        familyRelations: [FamilyRelation]
    ) {
        self.summary = summary
        self.basic = basic
        self.identityCard = identityCard
        self.academic = academic
        self.advisor = advisor
        self.contact = contact
        self.bank = bank
        self.insurance = insurance
        self.youthPolicy = youthPolicy
        self.entranceScore = entranceScore
        self.familyRelations = familyRelations
    }
}
