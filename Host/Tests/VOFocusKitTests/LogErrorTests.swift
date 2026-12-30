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

    @Test func hintsAtTrustingTheDeveloper() throws {
        let log = """
            Testing failed:
            \tThe application could not be launched because the Developer App Certificate is not trusted.
            \tVOFocusRunner-Runner encountered an error (Failed to install or launch the test runner.)
            """
        let error = try #require(RunnerManager.lastError(inLog: log))
        #expect(error.contains("Settings > General > VPN & Device Management"))
    }

    @Test func hintsAtTheFreeAccountsAppLimit() throws {
        let log = """
            Testing failed:
            \tVOFocusRunner-Runner encountered an error (Failed to install or launch the test runner. (Underlying Error: Unable to Install “VOFocus Runner”. This device has reached the maximum number of installed apps using a free developer profile: {(
            """
        let error = try #require(RunnerManager.lastError(inLog: log))
        #expect(error.contains("only 3 apps"))
    }

    @Test func hintsAtDeveloperServicesWhenXcodeCantSeeTheDevice() throws {
        let log = """
            xcodebuild: error: Unable to find a destination matching the provided destination specifier:
            \t\t{ platform:iOS, id:00000000-0000000000000001 }
            """
        let error = try #require(RunnerManager.lastError(inLog: log))
        #expect(error.contains("devicectl device info ddiServices"))
    }

    @Test func hintsAtRegisteringANewDevice() throws {
        let log = """
            /tmp/VOFocus.xcodeproj: error: Device "Test iPhone" isn't registered in your developer account. The device must be registered in order to be included in a provisioning profile. (in target 'VOFocusRunner' from project 'VOFocus')
            /tmp/VOFocus.xcodeproj: error: Provisioning profile "iOS Team Provisioning Profile: *" doesn't include the currently selected device "Test iPhone" (identifier 00000000-0000000000000001).
            """
        let error = try #require(RunnerManager.lastError(inLog: log))
        #expect(error.contains("Register the device with your team"))
    }

    @Test func skipsTheHarmlessExitCodeZeroLine() {
        #expect(RunnerManager.lastError(inLog: "error: the following command failed with exit code 0 but produced no further output") == nil)
    }

    @Test func keepsAnUnknownErrorAsIs() {
        #expect(RunnerManager.lastError(inLog: "x\nerror: Something new\ny") == "error: Something new")
    }

    @Test func stopNeedsTheRunnersOwnLine() {
        #expect(RunnerManager.reportedStop(inLog: "VOFOCUS POST /shutdown -> 200 (3 ms)\r\nVOFOCUS_STOPPED\r\n"))
        #expect(RunnerManager.reportedStop(inLog: "a\nVOFOCUS_STOPPED"))
        // A label or bundle ID that mentions it isn't the runner stopping.
        #expect(!RunnerManager.reportedStop(inLog: "VOFOCUS launch: com.example.VOFOCUS_STOPPED failed"))
        #expect(!RunnerManager.reportedStop(inLog: ""))
    }

    @Test func recognizesAFailedTestSession() {
        #expect(RunnerManager.testFailed(inLog: "Testing failed:\n\tsomething"))
        #expect(RunnerManager.testFailed(inLog: "** TEST EXECUTE FAILED **"))
        #expect(!RunnerManager.testFailed(inLog: "VOFOCUS_READY port=8740\n** TEST EXECUTE SUCCEEDED **"))
    }
}

@Suite struct AllowlistTests {
    let phone = DeviceCheck.Device(name: "Test iPhone", udid: "00000000-0000000000000001", osVersion: "27.2",
                                   paired: true, developerMode: true)

    @Test func unsetAllowsAnyDevice() {
        #expect(DeviceCheck.allowlist(nil) == nil)
        #expect(DeviceCheck.allowlist(" , ") == nil)
        #expect(DeviceCheck.allows(phone, allowlist: nil))
    }

    @Test func matchesByNameOrUDID() {
        #expect(DeviceCheck.allowlist("Test iPhone, 00000000-0000000000000009") == ["Test iPhone", "00000000-0000000000000009"])
        #expect(DeviceCheck.allows(phone, allowlist: ["Test iPhone"]))
        #expect(DeviceCheck.allows(phone, allowlist: ["00000000-0000000000000001"]))
        #expect(!DeviceCheck.allows(phone, allowlist: ["simulator"]))
    }

    @Test func theServersOwnDeviceIsAlwaysAllowed() {
        #expect(DeviceCheck.allows(phone, allowlist: ["simulator"], fixed: "Test iPhone"))
    }
}

@Suite struct PostureRestoreTests {
    @Test func putsBackWhatTheDeviceShowed() {
        // A freshly booted Simulator reports unknown while showing portrait.
        #expect(RunnerManager.orientationToRestore("unknown") == "portrait")
        #expect(RunnerManager.orientationToRestore("faceUp") == "faceUp")
        #expect(RunnerManager.orientationToRestore("landscapeLeft") == "landscapeLeft")
    }
}
