import Testing
@testable import VOFocusKit

@Suite struct UnexpectedStopTests {
    @Test func namesTheLogsLastError() {
        let reason = RunnerManager.unexpectedStopReason(logError: "Lost connection to the test manager service.", exitStatus: 65)
        #expect(reason.contains("stopped unexpectedly"))
        #expect(reason.contains("Lost connection to the test manager service."))
        #expect(!reason.contains("status 65"))
        #expect(reason.contains("VoiceOver may still be on"))
    }

    @Test func fallsBackToTheExitStatus() {
        let reason = RunnerManager.unexpectedStopReason(logError: nil, exitStatus: 65)
        #expect(reason.contains("xcodebuild exited with status 65."))
    }
}

@Suite struct RestartedTestProcessTests {
    @Test func findsXcodebuildsRestartLine() {
        let log = """
            Restarting after unexpected exit, crash, or test timeout; summary will include totals from previous launches.

            Test Suite 'Selected tests' started at 2026-01-01 10:00:00.000.
            \t Executed 0 tests, with 0 failures (0 unexpected) in 0.000 (0.000) seconds
            """
        #expect(RunnerManager.restartedTestProcess(inLog: log)?.contains("exited unexpectedly") == true)
        #expect(RunnerManager.restartedTestProcess(inLog: "Test Suite 'Selected tests' started") == nil)
        #expect(RunnerManager.restartedTestProcess(inLog: nil) == nil)
    }

    @Test func saysWhenTheLogHasNoReason() {
        #expect(RunnerManager.unexpectedStopReason(logError: nil, exitStatus: nil).contains("Its log doesn't say why."))
    }
}
