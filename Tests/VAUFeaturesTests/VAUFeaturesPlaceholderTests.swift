import Testing
import VAUFeatures

@MainActor
@Test func featuresModuleIdentifierMatchesTargetName() {
    #expect(VAUFeaturesModule.identifier == "VAUFeatures")
}
