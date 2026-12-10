import Foundation
import Testing
@testable import VOFocusKit

@Suite struct DeviceListTests {
    static func listing(_ hardware: String, name: String) -> Data {
        Data("""
            {"result":{"devices":[{
              "hardwareProperties":{"reality":"physical","platform":"iOS","udid":"00000000-0000000000000001"\(hardware)},
              "deviceProperties":{"name":"\(name)","osVersionNumber":"27.2","developerModeStatus":"enabled"},
              "connectionProperties":{"pairingState":"paired"}}]}}
            """.utf8)
    }

    @Test func recognizesABrokenDeveloperTunnel() {
        #expect(DeviceCheck.isTunnelBroken(
            "ERROR: Failed to allocate RSD device. (com.apple.mobiledevice error -402653181 (0xE8000003))"))
        #expect(!DeviceCheck.isTunnelBroken("ERROR: The operation couldn’t be completed. (Timed out)"))
    }

    @Test func showsTheModel() throws {
        let device = try #require(DeviceCheck.parseDevices(Self.listing(
            #","marketingName":"iPhone 17e","productType":"iPhone18,5""#, name: "Test iPhone")).first)
        #expect(device.model == "iPhone 17e")
        #expect(device.nameAndModel == "Test iPhone (iPhone 17e)")
    }

    @Test func fallsBackToTheProductType() throws {
        let device = try #require(DeviceCheck.parseDevices(Self.listing(#","productType":"iPhone18,5""#, name: "Test iPhone")).first)
        #expect(device.nameAndModel == "Test iPhone (iPhone18,5)")
    }

    @Test func doesNotRepeatAModelTheNameSays() throws {
        let device = try #require(DeviceCheck.parseDevices(Self.listing(
            #","marketingName":"iPhone 14 Pro""#, name: "Test iPhone 14 Pro")).first)
        #expect(device.nameAndModel == "Test iPhone 14 Pro")
        let bare = try #require(DeviceCheck.parseDevices(Self.listing("", name: "Test iPhone")).first)
        #expect(bare.nameAndModel == "Test iPhone")
    }
}
