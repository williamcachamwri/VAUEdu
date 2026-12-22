import Foundation
import Testing
import VAUCore

@Suite("StudentProfileModels")
struct StudentProfileModelsTests {
    @Test func qrCodeValidationRejectsBlankAndPlaceholderCodes() {
        let valid = StudentSummaryProfile(
            studentCode: "  2254810128  ",
            fullName: "Nguyễn Minh Khang",
            className: "22ĐHTH01",
            major: "Công nghệ thông tin",
            faculty: "Khoa Công nghệ thông tin"
        )
        #expect(valid.trimmedStudentCode == "2254810128")
        #expect(valid.hasValidQRCode)

        let placeholder = StudentSummaryProfile(
            studentCode: " -- ",
            fullName: "Nguyễn Minh Khang",
            className: "22ĐHTH01",
            major: "CNTT",
            faculty: "Khoa CNTT"
        )
        #expect(!placeholder.hasValidQRCode)

        let empty = StudentSummaryProfile(
            studentCode: "   ",
            fullName: "Nguyễn Minh Khang",
            className: "22ĐHTH01",
            major: "CNTT",
            faculty: "Khoa CNTT"
        )
        #expect(!empty.hasValidQRCode)
    }

    @Test func fullProfileRoundTripsAllTenSectionsThroughJSON() throws {
        let profile = StudentFullProfile(
            summary: StudentSummaryProfile(
                studentCode: "2254810128",
                fullName: "Nguyễn Minh Khang",
                className: "22ĐHTH01",
                major: "Công nghệ thông tin",
                faculty: "Khoa Công nghệ thông tin",
                dateOfBirth: "14/08/2004",
                academicStatus: "Đang học"
            ),
            basic: BasicInfo(
                studentID: "2254810128",
                status: "Đang học",
                gender: "Nam",
                dateOfBirth: "14/08/2004",
                birthplace: "TP. Hồ Chí Minh",
                nativePlace: "Bình Định",
                classRole: "Lớp phó học tập",
                ethnicity: "Kinh",
                religion: "Không",
                nationality: "Việt Nam"
            ),
            identityCard: IdentityCardInfo(
                identityNumber: "079204018291",
                issuedDate: "12/05/2021",
                issuedPlace: "Cục Cảnh sát QLHC về TTXH"
            ),
            academic: AcademicInfo(
                level: "Đại học",
                courseYear: "2022 - 2026",
                major: "Công nghệ thông tin",
                specialization: "Kỹ thuật phần mềm hàng không",
                faculty: "Khoa Công nghệ thông tin",
                className: "22ĐHTH01",
                campus: "Cơ sở 1 - Nguyễn Văn Trỗi",
                trainingType: "Chính quy"
            ),
            advisor: AdvisorInfo(
                homeroomTeacherName: "ThS. Trần Quốc Bảo",
                homeroomTeacherPhone: "0903812445",
                academicAdvisorName: "TS. Lê Hoàng Nam",
                academicAdvisorPhone: "0918442109"
            ),
            contact: ContactInfo(
                phone: "0934810128",
                email: "2254810128@vau.edu.vn",
                secondaryEmail: "minhkhang.dev@gmail.com",
                contactAddress: "18A Cộng Hòa, Tân Bình, TP.HCM",
                permanentAddress: "Phú Nhuận, TP. Hồ Chí Minh"
            ),
            bank: BankInfo(
                accountNumber: "19038844120018",
                accountHolderName: "NGUYEN MINH KHANG",
                bankName: "Vietcombank",
                branchName: "Chi nhánh Tân Bình"
            ),
            insurance: InsuranceInfo(
                socialInsuranceCode: "7922548101",
                healthInsuranceCode: "SV4797922548101",
                healthInsuranceValidFrom: "01/01/2026",
                healthInsuranceValidTo: "31/12/2026",
                registeredHospital: "Bệnh viện Quận Phú Nhuận"
            ),
            youthPolicy: YouthPolicyInfo(
                youthUnionJoinDate: "26/03/2020",
                priorityCategory: "Không",
                region: "Khu vực 3",
                policyCategory: "Sinh viên chính quy"
            ),
            entranceScore: EntranceScoreInfo(
                totalScore: "25.40",
                academicRanking: "Giỏi",
                highSchoolName: "THPT Phú Nhuận",
                graduationYear: "2022"
            ),
            familyRelations: [
                FamilyRelation(
                    id: "rel-1",
                    relationType: "Cha",
                    fullName: "Nguyễn Văn Hùng",
                    yearOfBirth: "1974",
                    occupation: "Kỹ sư cơ khí",
                    phone: "0908112233"
                )
            ]
        )

        let data = try JSONEncoder().encode(profile)
        let decoded = try JSONDecoder().decode(StudentFullProfile.self, from: data)
        #expect(decoded == profile)
        #expect(decoded.familyRelations.count == 1)
    }
}
