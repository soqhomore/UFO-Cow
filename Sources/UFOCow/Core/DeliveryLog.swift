import Foundation

/// 최근 배달 한 건. 사진은 원본 사본 대신 경로만 보관한다.
struct DeliveryRecord: Codable, Equatable {
    enum Kind: String, Codable {
        case tmi, photo, nonsense, alert
    }

    var id = UUID()
    var date: Date
    var kind: Kind
    var line: String
    var fact: String?
    var tmiID: String?
    var photoPath: String?
}

/// 최근 배달 기록. 최신이 앞에 오며 최대 20개만 남긴다.
struct DeliveryLog: Codable, Equatable {
    static let limit = 20
    private(set) var records: [DeliveryRecord] = []

    mutating func add(_ record: DeliveryRecord) {
        records.insert(record, at: 0)
        if records.count > Self.limit { records.removeLast(records.count - Self.limit) }
    }

    func record(_ id: UUID) -> DeliveryRecord? {
        records.first { $0.id == id }
    }
}
