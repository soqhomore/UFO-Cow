import Foundation

enum RandomKind: Equatable {
    case tmi, photo, nonsense
}

/// 스케줄러가 고른 배달. 문구와 연출은 EventContent가 정한다.
enum Delivery: Equatable {
    case random(RandomKind)
    case alert(AlertKind)
}

/// 인계서 5장의 랜덤 이벤트 제안 기본값.
struct ScheduleRules {
    var randomInterval: ClosedRange<TimeInterval> = 30 * 60 ... 60 * 60
    var dailyRandomMax = 6
    var tmiWeight = 0.5
    var photoWeight = 0.3
    var nonsenseWeight = 0.2
}

/// 기기 현지 날짜 기준 하루 횟수. 앱을 다시 켜도 이어지도록 저장한다.
struct DailyCounts: Codable, Equatable {
    var day: Date
    var random = 0
    var alerts = 0
}

/// 랜덤 방문과 상태 알림 중 지금 시작할 배달 하나를 고른다.
/// 시간·난수·측정값을 주입받아 실제로 기다리지 않고 검증할 수 있다.
final class EventScheduler {
    var rules: ScheduleRules
    private(set) var alerts: AlertPolicy
    let calendar: Calendar
    private let random: () -> Double

    private(set) var counts: DailyCounts
    private(set) var nextRandomAt: Date?
    private(set) var lastEventEndedAt: Date?
    /// 일시 정지·잠금·절전 중. 이벤트를 보류하고 놓친 것을 쌓지 않는다.
    private(set) var isHeld = false

    init(now: Date,
         rules: ScheduleRules = ScheduleRules(),
         alertRules: AlertRules = AlertRules(),
         calendar: Calendar = .current,
         counts: DailyCounts? = nil,
         random: @escaping () -> Double = { Double.random(in: 0..<1) }) {
        self.rules = rules
        self.alerts = AlertPolicy(rules: alertRules)
        self.calendar = calendar
        self.random = random
        let today = calendar.startOfDay(for: now)
        self.counts = counts.flatMap { $0.day == today ? $0 : nil } ?? DailyCounts(day: today)
        scheduleRandom(from: now)
    }

    func hold() {
        isHeld = true
        nextRandomAt = nil
    }

    /// 재개. 다음 랜덤 시간을 지금부터 새로 잡는다.
    func release(now: Date) {
        guard isHeld else { return }
        isHeld = false
        scheduleRandom(from: now)
    }

    /// 어떤 이벤트든(데모 포함) 끝나면 호출한다. 다음 랜덤 시간은 끝난 시점부터 잡는다.
    func eventFinished(now: Date) {
        lastEventEndedAt = now
        if !isHeld { scheduleRandom(from: now) }
    }

    /// 새 측정을 반영하고, 펫이 대기 중이면 지금 시작할 배달을 고른다.
    /// 배달을 돌려줄 때 횟수와 쿨다운을 함께 기록하므로 호출자는 반드시 그 배달을 시작해야 한다.
    func next(now: Date, snapshot: SystemSnapshot, petIsIdle: Bool, photosAvailable: Bool) -> Delivery? {
        alerts.observe(snapshot, now: now)
        guard !isHeld, petIsIdle else { return nil }
        rollDay(now)

        if let kind = alerts.candidate(now: now, alertsToday: counts.alerts,
                                       lastEventEndedAt: lastEventEndedAt, calendar: calendar) {
            alerts.markFired(kind, now: now, calendar: calendar)
            // 매우 부족한 배터리는 하루 제한을 우회하므로 횟수에 넣지 않는다.
            if kind != .batteryCritical { counts.alerts += 1 }
            return .alert(kind)
        }

        guard let due = nextRandomAt, now >= due else { return nil }
        guard counts.random < rules.dailyRandomMax else {
            // 오늘 몫을 다 썼으면 내일 첫 방문을 예약한다.
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: counts.day) ?? now
            scheduleRandom(from: tomorrow)
            return nil
        }
        counts.random += 1
        nextRandomAt = nil
        return .random(randomKind(photosAvailable: photosAvailable))
    }

    // MARK: 내부

    private func scheduleRandom(from start: Date) {
        let range = rules.randomInterval
        nextRandomAt = start.addingTimeInterval(range.lowerBound + (range.upperBound - range.lowerBound) * random())
    }

    private func rollDay(_ now: Date) {
        let today = calendar.startOfDay(for: now)
        if counts.day != today { counts = DailyCounts(day: today) }
    }

    /// 사진을 쓸 수 없으면 후보에서 빼고 나머지 가중치를 정규화한다. 직접 누른 재생도 같은 비율을 쓴다.
    func randomKind(photosAvailable: Bool) -> RandomKind {
        let options: [(RandomKind, Double)] = [
            (.tmi, rules.tmiWeight),
            (.photo, photosAvailable ? rules.photoWeight : 0),
            (.nonsense, rules.nonsenseWeight),
        ]
        let total = options.reduce(0) { $0 + $1.1 }
        var roll = random() * total
        for (kind, weight) in options where weight > 0 {
            if roll < weight { return kind }
            roll -= weight
        }
        return .nonsense
    }
}
