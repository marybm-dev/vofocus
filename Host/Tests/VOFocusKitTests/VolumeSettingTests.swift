import Testing
@testable import VOFocusKit

@Suite struct VolumeSettingTests {
    @Test func defaultsToAQuarter() {
        #expect(VolumeSetting.level(nil) == 0.25)
        #expect(VolumeSetting.level("") == 0.25)
        #expect(VolumeSetting.level("loud") == 0.25)
    }

    @Test func takesAPercentageOrKeep() {
        #expect(VolumeSetting.level("20") == 0.2)
        #expect(VolumeSetting.level("34%") == 0.34)
        #expect(VolumeSetting.level("150") == 1)
        #expect(VolumeSetting.level("keep") == nil)
        #expect(VolumeSetting.level("KEEP") == nil)
    }
}
