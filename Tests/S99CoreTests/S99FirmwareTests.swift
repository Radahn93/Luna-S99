import XCTest
@testable import S99Core

final class S99FirmwareTests: XCTestCase {
    /// Shaped like the list on the official download page, December 2026.
    private let list = """
    {"code":0,"message":"请求成功","data":[
      {"tag_name":"键盘","product_list":[
        {"product_name":"VGN S99V2","download_links":[{"link_name":"键盘固件","links":[{"type":"V9.99","url":""}]}]},
        {"product_name":"VGN S87","download_links":""},
        {"product_name":"VGN S99/PRO","download_links":[
          {"link_name":"V HUB 驱动","link_type":"","links":[{"type":"V HUB 驱动","url":"https://download.vgnlab.com.cn/"}]},
          {"link_name":"S99/PRO 键盘固件","link_type":"最新V1.14","links":[
            {"type":"V1.09","url":"https://cdn.vgnclub.com/keyboard/VGN-S99-99-CSC36D-V0109-20230720.exe"},
            {"type":"V1.14","url":"https://cdn.vgnclub.com/vgn/driver/S99/VGN-S99-CSC298-V0114-20231020.exe"},
            {"type":"V1.04","url":"https://cdn.vgnclub.com/keyboard/VGN-S99-99-CSC62D-V0104-20230530.exe"}]},
          {"link_name":"S99/PRO 接收器固件","link_type":"最新V1.01","links":[{"type":"V7.01","url":"https://cdn.vgnclub.com/vgn/driver/S99/VGN-S99-2.4GDongle.exe"}]}
        ]}
      ]}
    ]}
    """

    func testNewestKeyboardFirmwareIsFound() throws {
        let release = try S99FirmwareService.latestRelease(in: Data(list.utf8))
        XCTAssertEqual(release.version, S99FirmwareVersion(major: 1, minor: 14))
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: try XCTUnwrap(release.date))
        XCTAssertEqual([day.year, day.month, day.day], [2023, 10, 20])
    }

    func testMissingOrBrokenListsAreErrorsRatherThanUpToDate() {
        func error(_ json: String) -> S99FirmwareError? {
            do { _ = try S99FirmwareService.latestRelease(in: Data(json.utf8)); return nil } catch { return error as? S99FirmwareError }
        }
        XCTAssertEqual(error("<html>"), .unreadable)
        XCTAssertEqual(error(#"{"code":0,"data":[]}"#), .notListed)
        XCTAssertEqual(error(#"{"data":[{"product_list":[{"product_name":"VGN S99/PRO","download_links":[]}]}]}"#), .notListed)
    }

    func testVersionsReadFromTheKeyboardCompareWithTheList() throws {
        var payload = [UInt8](repeating: 0, count: 24)
        payload[5] = 0x01
        payload[4] = 0x09
        let installed = try XCTUnwrap(S99FirmwareVersion(S99Protocol.parseFirmwareVersion(secondChunkPayload: payload)))
        XCTAssertEqual(installed.description, "1.09")
        let latest = S99FirmwareRelease(version: S99FirmwareVersion(major: 1, minor: 14), date: nil)
        XCTAssertTrue(latest.isNewer(than: installed))
        XCTAssertFalse(latest.isNewer(than: S99FirmwareVersion(major: 1, minor: 14)))
        XCTAssertFalse(latest.isNewer(than: S99FirmwareVersion(major: 2, minor: 0)))
        XCTAssertNil(S99FirmwareVersion("--"))
    }

    func testSettingsSavedBeforeTheAppearanceOptionStillLoad() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ProfileStore(directory: folder)
        var data = S99StudioPersistedData()
        data.lowBatteryAlertThreshold = 33
        try store.save(data)
        XCTAssertFalse(try String(contentsOf: store.fileURL, encoding: .utf8).contains("appearance"))
        XCTAssertEqual(store.load().lowBatteryAlertThreshold, 33)
        XCTAssertNil(store.load().appearance)

        data.appearance = .dark
        try store.save(data)
        XCTAssertEqual(store.load().appearance, .dark)
    }
}
