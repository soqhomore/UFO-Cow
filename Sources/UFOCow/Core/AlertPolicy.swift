import Foundation

/// 상태 알림 종류. 선언 순서가 동시 충족 시 우선순위다.
enum AlertKind: Int, CaseIterable, Comparable {
    case batteryCritical, batteryLow, diskLow, cpuHigh

    static func < (a: AlertKind, b: AlertKind) -> Bool { a.rawValue < b.rawValue }
}

/// 인계서 5장의 제안 기본값.
struct AlertRules {
    var batteryLowPercent = 20.0
    var batteryCriticalPercent = 10.0
    var batteryRearmPercent = 25.0
    var batteryLowCooldown: TimeInterval = 2 * 3600
    var batteryCriticalCooldown: TimeInterval = 3600
    var diskMinGB = 10.0
    var diskMinFraction = 0.05
    var cpuHigh = 0.85
    var cpuCalm = 0.70
    var cpuSustain: TimeInterval = 60
    var cpuCooldown: TimeInterval = 30 * 60
    var dailyMax = 4
    var quietAfterEvent: TimeInterval = 5 * 60
}

/// 상태 알림의 임계값·재무장·쿨다운을 판정한다. 시간은 호출자가 넣어 준다.
struct AlertPolicy {
    var rules = AlertRules()
    private(set) var batteryLowFiredAt: Date?
    private(set) var batteryCriticalFiredAt: Date?
    private(set) var diskFiredDay: Date?
    private(set) var cpuHighSince: Date?
    private(set) var cpuCalmSince: Date?
    private(set) var cpuAlerting = false
    private(set) var cpuFiredAt: Date?
    /// candidate는 observe에 넘긴 마지막 측정을 기준으로 판단한다.
    private(set) var lastSnapshot = SystemSnapshot()

    /// 새 측정 뒤 호출해 재무장과 지속 시간을 갱신한다. 같은 측정을 여러 번 넣어도 결과가 같다.
    mutating func observe(_ snapshot: SystemSnapshot, now: Date) {
        lastSnapshot = snapshot
        if let battery = snapshot.freshBattery(at: now),
           battery.onExternalPower || battery.isCharging || battery.percent > rules.batteryRearmPercent {
            batteryLowFiredAt = nil
            batteryCriticalFiredAt = nil
        }

        // 지속 조건은 샘플 개수가 아니라 측정 시각으로 판단한다. 값이 끊기면 처음부터 다시 잰다.
        guard let cpu = snapshot.freshCPU(at: now) else {
            cpuHighSince = nil
            cpuCalmSince = nil
            return
        }
        if cpu.value > rules.cpuHigh {
            cpuHighSince = cpuHighSince ?? cpu.at
            cpuCalmSince = nil
        } else {
            cpuHighSince = nil
            if cpu.value < rules.cpuCalm {
                cpuCalmSince = cpuCalmSince ?? cpu.at
                if let since = cpuCalmSince, cpu.at.timeIntervalSince(since) >= rules.cpuSustain {
                    cpuAlerting = false
                }
            } else {
                cpuCalmSince = nil
            }
        }
    }

    /// 지금 보낼 알림 하나. 상태는 바꾸지 않는다.
    func candidate(now: Date, alertsToday: Int, lastEventEndedAt: Date?, calendar: Calendar) -> AlertKind? {
        var due: [AlertKind] = []

        if let battery = lastSnapshot.freshBattery(at: now), !battery.onExternalPower {
            if battery.percent <= rules.batteryCriticalPercent,
               cooled(batteryCriticalFiredAt, rules.batteryCriticalCooldown, now) {
                due.append(.batteryCritical)
            } else if battery.percent <= rules.batteryLowPercent,
                      cooled(batteryLowFiredAt, rules.batteryLowCooldown, now) {
                due.append(.batteryLow)
            }
        }
        if let disk = lastSnapshot.freshDisk(at: now),
           disk.availableGB < rules.diskMinGB || disk.availableFraction < rules.diskMinFraction,
           diskFiredDay != calendar.startOfDay(for: now) {
            due.append(.diskLow)
        }
        if !cpuAlerting, let since = cpuHighSince, now.timeIntervalSince(since) >= rules.cpuSustain,
           cooled(cpuFiredAt, rules.cpuCooldown, now) {
            due.append(.cpuHigh)
        }

        if due.contains(.batteryCritical) { return .batteryCritical }
        let quiet = lastEventEndedAt.map { now.timeIntervalSince($0) >= rules.quietAfterEvent } ?? true
        guard quiet, alertsToday < rules.dailyMax else { return nil }
        return due.min()
    }

    mutating func markFired(_ kind: AlertKind, now: Date, calendar: Calendar) {
        switch kind {
        case .batteryCritical:
            // 같은 시점에 일반 부족 알림이 이어서 나가지 않게 한다.
            batteryCriticalFiredAt = now
            batteryLowFiredAt = now
        case .batteryLow:
            batteryLowFiredAt = now
        case .diskLow:
            diskFiredDay = calendar.startOfDay(for: now)
        case .cpuHigh:
            cpuFiredAt = now
            cpuAlerting = true
        }
    }

    // MARK: 내부

    private func cooled(_ firedAt: Date?, _ cooldown: TimeInterval, _ now: Date) -> Bool {
        firedAt.map { now.timeIntervalSince($0) >= cooldown } ?? true
    }
}
