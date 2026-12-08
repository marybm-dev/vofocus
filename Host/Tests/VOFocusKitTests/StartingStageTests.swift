import Testing
@testable import VOFocusKit

struct StartingStageTests {
    @Test func buildingUntilTheTestLogAppears() {
        #expect(RunnerManager.startingStage(fullLog: nil, quietFor: 0, onDevice: true).hasPrefix("building"))
    }

    @Test func waitingForAutomationAsksForThePasscodeAfterAWhile() {
        let log = "Command line invocation:\n    xcodebuild test-without-building\n"
        let early = RunnerManager.startingStage(fullLog: log, quietFor: 5, onDevice: true)
        #expect(early.contains("waiting for the device to allow UI automation"))
        #expect(!early.contains("passcode"))
        let late = RunnerManager.startingStage(fullLog: log, quietFor: 75, onDevice: true)
        #expect(late.contains("(for 75 s)"))
        #expect(late.contains("passcode"))
    }

    @Test func theSimulatorNeverAsksForAPasscode() {
        let stage = RunnerManager.startingStage(fullLog: "Command line invocation:\n", quietFor: 300, onDevice: false)
        #expect(!stage.contains("passcode"))
    }

    @Test func openOnceTestsRun() {
        let log = "Command line invocation:\n[Default] Running tests...\n"
        #expect(RunnerManager.startingStage(fullLog: log, quietFor: 0, onDevice: true).contains("turning VoiceOver on"))
    }
}
