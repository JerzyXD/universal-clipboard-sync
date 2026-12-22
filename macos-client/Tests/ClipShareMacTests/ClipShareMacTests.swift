import XCTest
@testable import ClipShareMac

final class ClipShareMacTests: XCTestCase {
    func testSha256Hex() {
        // Known SHA-256 of "abc"
        XCTAssertEqual(Hashing.sha256Hex("abc"),
                       "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testAddressParser() {
        XCTAssertEqual(AddressParser.parse("192.168.1.5:8080")?.host, "192.168.1.5")
        XCTAssertEqual(AddressParser.parse("ws://my-mac.local:1234")?.port, 1234)
        XCTAssertNil(AddressParser.parse("garbage"))
        XCTAssertNil(AddressParser.parse("host"))
    }

    func testSyncMessageCodable() {
        let entry = ClipEntry(
            contentType: .text,
            text: "hello",
            sourceDeviceId: "dev-1",
            sourceDeviceName: "Test",
            createdAt: 1700000000000,
            contentHash: "abc"
        )
        let message = SyncMessage(type: "entry", deviceId: "dev-1", deviceName: "Test", entry: entry)
        let data = try! JSONEncoder().encode(message)
        let decoded = try! JSONDecoder().decode(SyncMessage.self, from: data)
        XCTAssertEqual(decoded.type, "entry")
        XCTAssertEqual(decoded.entry?.text, "hello")
        XCTAssertEqual(decoded.entry?.contentHash, "abc")
    }

    func testClipHistoryStore() throws {
        let path = NSTemporaryDirectory() + "clipshare-test-\(UUID().uuidString).db"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let store = try ClipHistoryStore(path: path)

        let entry = ClipEntry(
            text: "first entry",
            sourceDeviceId: "d1",
            sourceDeviceName: "D1",
            createdAt: 1000,
            contentHash: Hashing.sha256Hex("first entry")
        )
        XCTAssertNotNil(store.addEntry(entry))
        // Дедупликация по хешу
        XCTAssertNil(store.addEntry(entry))

        let history = store.history()
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history.first?.text, "first entry")

        // Поиск
        let found = store.search("first")
        XCTAssertEqual(found.count, 1)

        // Закрепление и удаление
        store.setPinned(id: history.first!.id, pinned: true)
        XCTAssertTrue(store.history().first?.pinned == true)
        store.delete(id: history.first!.id)
        XCTAssertEqual(store.history().count, 0)
    }
}
