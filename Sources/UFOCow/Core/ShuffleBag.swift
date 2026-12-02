import Foundation

/// 한 순환 안에서는 같은 항목을 다시 고르지 않는다. 모두 쓰면 새 순환을 시작하되,
/// 직전 항목이 바로 다시 나오지 않게 한다. 항목 목록은 바뀔 수 있으므로(사진 폴더 등) 매번 받는다.
struct ShuffleBag<ID: Hashable & Codable>: Codable {
    private(set) var used: Set<ID> = []
    private(set) var last: ID?

    init() {}

    /// pick(n)은 0..<n 중 하나를 고른다. 고를 것이 없으면 nil.
    mutating func draw(from items: [ID], excluding excluded: Set<ID> = [], pick: (Int) -> Int) -> ID? {
        let pool = items.filter { !excluded.contains($0) }
        guard !pool.isEmpty else { return nil }
        // 사라진 항목은 순환 기록에서도 지운다.
        used.formIntersection(pool)
        var fresh = pool.filter { !used.contains($0) }
        if fresh.isEmpty {
            used = []
            fresh = pool.count > 1 ? pool.filter { $0 != last } : pool
        }
        let chosen = fresh[min(fresh.count - 1, max(0, pick(fresh.count)))]
        used.insert(chosen)
        last = chosen
        return chosen
    }
}
