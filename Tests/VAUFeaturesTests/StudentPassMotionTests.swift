import Testing
@testable import VAUFeatures

@MainActor
@Suite("Student pass animation")
struct StudentPassMotionTests {
    @Test(arguments: [0.0, 0.25, 0.499, 0.5, 0.75, 1.0])
    func onlyOneFaceIsVisibleDuringRotation(progress: Double) {
        let front = PassFace(progress: progress, reverse: false, reduceMotion: false)
        let back = PassFace(progress: progress, reverse: true, reduceMotion: false)
        #expect(front.opacity == (progress < 0.5 ? 1 : 0))
        #expect(back.opacity == 1 - front.opacity)
    }

    @Test func reducedMotionCrossfadesTheTwoFaces() {
        #expect(PassFace(progress: 0.25, reverse: false, reduceMotion: true).opacity == 0.75)
        #expect(PassFace(progress: 0.25, reverse: true, reduceMotion: true).opacity == 0.25)
    }
}
