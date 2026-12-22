import Testing
import VAUCore

@Suite("AdmissionModels")
struct AdmissionModelsTests {
    @Test func catalogContainsEightProgramsAcrossAllFourGroups() {
        #expect(AdmissionCatalog.programs.count == 8)
        #expect(AdmissionCatalog.coreValues.count == 3)
        #expect(AdmissionCatalog.methods.count == 5)

        for group in AdmissionProgramGroup.allCases {
            #expect(!AdmissionCatalog.programs(in: group).isEmpty)
        }
        #expect(AdmissionCatalog.programs(in: nil).count == 8)
    }

    @Test func contactInfoUsesUnifiedVAUBrandingAndDialableHotline() throws {
        let contact = AdmissionCatalog.contact
        #expect(contact.schoolCode == "HHK")
        #expect(contact.hotlineDisplay == "028 3844 2239")
        #expect(contact.email == "tuyensinh@vau.edu.vn")
        #expect(!contact.schoolName.contains("VAA"))

        let telURL = try #require(contact.telURL)
        #expect(telURL.absoluteString == "tel://02838442239")
    }
}
