import Foundation

/// 측정값과 측정 시각. 오래된 값은 판정에 쓰지 않는다.
struct Measured<Value: Equatable>: Equatable {
    var value: Value
    var at: Date

    func isFresh(at now: Date, maxAge: TimeInterval) -> Bool {
        now.timeIntervalSince(at) <= maxAge
    }
}

struct DiskSpace: Equatable {
    var availableBytes: Int64
    var totalBytes: Int64

    var availableGB: Double { Double(availableBytes) / 1_000_000_000 }
    var totalGB: Double { Double(totalBytes) / 1_000_000_000 }
    var availableFraction: Double { totalBytes > 0 ? Double(availableBytes) / Double(totalBytes) : 0 }
}

struct BatteryReading: Equatable {
    /// 0~100
    var percent: Double
    var isCharging: Bool
    var onExternalPower: Bool
}

enum BatteryStatus: Equatable {
    /// 배터리가 없는 맥. 기능을 숨긴다.
    case absent
    /// 읽기 실패. 임의 수치로 대체하지 않는다.
    case unreadable
    case reading(Measured<BatteryReading>)
}

/// 한 시점의 시스템 정보. nil은 아직 측정 전·절전 직후·측정 실패를 뜻한다.
struct SystemSnapshot: Equatable {
    /// 시스템 전체 CPU 사용률 0~1.
    var cpu: Measured<Double>?
    var disk: Measured<DiskSpace>?
    var battery: BatteryStatus = .unreadable

    static let cpuMaxAge: TimeInterval = 30
    static let diskMaxAge: TimeInterval = 15 * 60
    static let batteryMaxAge: TimeInterval = 5 * 60

    func freshCPU(at now: Date) -> Measured<Double>? {
        guard let cpu, cpu.isFresh(at: now, maxAge: Self.cpuMaxAge) else { return nil }
        return cpu
    }

    func freshDisk(at now: Date) -> DiskSpace? {
        guard let disk, disk.isFresh(at: now, maxAge: Self.diskMaxAge) else { return nil }
        return disk.value
    }

    func freshBattery(at now: Date) -> BatteryReading? {
        guard case .reading(let reading) = battery,
              reading.isFresh(at: now, maxAge: Self.batteryMaxAge) else { return nil }
        return reading.value
    }
}

/// 누적 CPU 틱. 두 번 측정한 차이로 사용률을 구한다.
struct CPUTicks: Equatable {
    var user: UInt64
    var system: UInt64
    var nice: UInt64
    var idle: UInt64

    var busy: UInt64 { user + system + nice }
    var total: UInt64 { busy + idle }
}

/// 두 측정 사이의 전체 CPU 사용률(0~1). 카운터가 되돌아가거나 차이가 없으면 값 없음.
func cpuUsage(from old: CPUTicks, to new: CPUTicks) -> Double? {
    guard new.user >= old.user, new.system >= old.system, new.nice >= old.nice, new.idle >= old.idle,
          new.total > old.total else { return nil }
    let usage = Double(new.busy - old.busy) / Double(new.total - old.total)
    return min(1, max(0, usage))
}
