import Foundation

/// Единая модель записи буфера обмена.
/// Совместима с KMP-приложением (composeApp/shared): те же поля и JSON-ключи.
struct ClipEntry: Codable, Identifiable, Hashable {
    var id: Int64 = 0
    var contentType: ContentType = .text
    var text: String?
    var imagePath: String?
    var sourceDeviceId: String
    var sourceDeviceName: String
    /// epoch millis
    var createdAt: Int64
    var contentHash: String
    var pinned: Bool = false
    var tags: [String] = []

    enum CodingKeys: String, CodingKey {
        case id, contentType, text, imagePath
        case sourceDeviceId, sourceDeviceName
        case createdAt, contentHash, pinned, tags
    }

    init(id: Int64 = 0,
         contentType: ContentType = .text,
         text: String? = nil,
         imagePath: String? = nil,
         sourceDeviceId: String,
         sourceDeviceName: String,
         createdAt: Int64,
         contentHash: String,
         pinned: Bool = false,
         tags: [String] = [])
    {
        self.id = id
        self.contentType = contentType
        self.text = text
        self.imagePath = imagePath
        self.sourceDeviceId = sourceDeviceId
        self.sourceDeviceName = sourceDeviceName
        self.createdAt = createdAt
        self.contentHash = contentHash
        self.pinned = pinned
        self.tags = tags
    }
}

enum ContentType: String, Codable, CaseIterable {
    case text = "TEXT"
    case image = "IMAGE"
}

/// Информация об обнаруженном пире в локальной сети.
struct PeerInfo: Identifiable, Hashable {
    var id: String { deviceId }
    let deviceId: String
    let displayName: String
    let host: String
    let port: Int
}

/// Служебное сообщение протокола синхронизации (совместимо с Windows-клиентом).
struct SyncMessage: Codable {
    var type: String
    var deviceId: String = ""
    var deviceName: String = ""
    var entry: ClipEntry?
    var entries: [ClipEntry] = []
    /// TCP-порт, на котором слушает отправитель (0 если неизвестен).
    var port: Int = 0
}
