import Testing
@testable import VAUFeatures

@MainActor
@Test func repeatedToastsHaveIndependentExpiryAndABoundedStack() throws {
    let queue = ToastQueue()
    queue.show("A")
    let old = try #require(queue.notices.first?.id)
    queue.show("A")
    queue.dismiss(old)
    #expect(queue.notices.count == 1)
    for label in ["B", "C", "D"] { queue.show(label) }
    #expect(queue.notices.map(\.message) == ["D", "C", "B"])
}
