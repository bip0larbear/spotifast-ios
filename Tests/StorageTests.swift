import XCTest
@testable import Spotifast

final class StorageTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("storage-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    private func file(_ name: String, daysOld: Double = 0) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data(count: 10_000).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-daysOld * 24 * 3600)], ofItemAtPath: url.path)
        return url
    }

    func testAutomaticRoomFitsThePhone() {
        let gb: Int64 = 1_000_000_000
        XCTAssertEqual(SongCacheSize.automatic(free: 200 * gb, used: 0), 2 * gb, "never more than 2 GB by itself")
        XCTAssertEqual(SongCacheSize.automatic(free: 10 * gb, used: 0), gb / 2)
        XCTAssertEqual(SongCacheSize.automatic(free: gb / 2, used: 0), gb / 10, "a full phone keeps only a few songs")
        XCTAssertEqual(SongCacheSize.automatic(free: 9 * gb, used: gb), SongCacheSize.automatic(free: 10 * gb, used: 0),
                       "the room shouldn't shrink as the cache fills")
        XCTAssertEqual(SongCacheSize.automatic(free: nil, used: 0), gb / 2)
        XCTAssertEqual(SongCacheSize.gb1.bytes(free: gb, used: 0), gb, "a chosen size is kept")
    }

    func testOnlyLeftoverDownloadsAreRemoved() throws {
        let left = try file(".tmpAb12"), other = try file("shared.txt")
        Storage.removeLeftoverDownloads(in: folder)
        XCTAssertFalse(FileManager.default.fileExists(atPath: left.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: other.path))
    }

    func testLikedSongsListIsNeverTidiedAway() throws {
        let store = TrackStore(folder: folder)
        _ = try file("liked-liked.json", daysOld: 200)
        let old = try file("playlist-x.json", daysOld: 200)
        store.tidy()
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("liked-liked.json").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
    }

    func testOldFilesGoAndRecentOnesStay() throws {
        let old = try file("old", daysOld: 40), recent = try file("recent", daysOld: 3)
        XCTAssertGreaterThanOrEqual(Storage.size(of: folder), 20_000)
        Storage.removeOld(in: folder, days: 30)
        XCTAssertFalse(FileManager.default.fileExists(atPath: old.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: recent.path))
    }
}
