import Testing
import VAUDesignSystem

@MainActor
@Test func designSystemModuleIdentifierMatchesTargetName() {
    #expect(VAUDesignSystemModule.identifier == "VAUDesignSystem")
}
