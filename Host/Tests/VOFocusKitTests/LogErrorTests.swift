import Testing
@testable import VOFocusKit

@Suite struct LogErrorTests {
    @Test func readsTestingFailedAndAddsAHint() throws {
        let log = """
            error: the following command failed with exit code 0 but produced no further output
            Testing failed:
            \tVOFocusRunner-Runner (9360) encountered an error (The test runner failed to initialize for UI testing. (Underlying Error: Timed out while enabling automation mode.))

            ** TEST EXECUTE FAILED **
            """
        let error = try #require(RunnerManager.lastError(inLog: log))
        #expect(error.hasPrefix("VOFocusRunner-Runner (9360) encountered an error"))
        #expect(error.contains("Enable UI Automation"))
    }

    @Test func skipsTheHarmlessExitCodeZeroLine() {
        #expect(RunnerManager.lastError(inLog: "error: the following command failed with exit code 0 but produced no further output") == nil)
    }

    @Test func keepsAnUnknownErrorAsIs() {
        #expect(RunnerManager.lastError(inLog: "x\nerror: Something new\ny") == "error: Something new")
    }
}
