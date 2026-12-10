import Testing
@testable import MeetingRecorder

@Suite("Onboarding decision")
struct OnboardingDecisionTests {
    @Test("Already completed never presents")
    func alreadyComplete() {
        #expect(OnboardingCoordinator.decide(hasCompleted: true) == .alreadyComplete)
    }

    @Test("Not completed presents, whatever is already granted (reinstall)")
    func present() {
        #expect(OnboardingCoordinator.decide(hasCompleted: false) == .present)
    }
}
