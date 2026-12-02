import Foundation

/// 출처를 확인한 TMI 한 줄. fact는 사실, petComment는 캐릭터의 창작 농담이다.
struct TMIItem: Codable, Equatable {
    var id: String
    var fact: String
    var petComment: String
    var sourceURL: String
    /// 출처를 확인한 날짜 (yyyy-MM-dd).
    var verifiedAt: String

    var sourceHost: String { URL(string: sourceURL)?.host ?? sourceURL }
}

enum TMILibrary {
    /// 앱에 포함된 JSON 배열을 읽는다. 표시할 때 네트워크를 쓰지 않는다.
    static func decode(_ data: Data) throws -> [TMIItem] {
        try JSONDecoder().decode([TMIItem].self, from: data)
    }
}
