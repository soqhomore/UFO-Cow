import Darwin
import Foundation
import IOKit.ps

/// 실제 시스템 값을 읽는다. 판정은 하지 않고 SystemSnapshot만 채운다.
final class SystemMonitor {
    private(set) var snapshot = SystemSnapshot()
    /// 상태 카드의 CPU 그래프용 최근 측정값. 10초 간격으로 최대 5분.
    private(set) var cpuHistory: [Double] = []
    static let cpuHistoryLimit = 30
    /// 전원 연결·분리 등 배터리 상태가 바뀌면 호출된다.
    var onPowerChange: (() -> Void)?

    static let diskInterval: TimeInterval = 5 * 60

    private let host = mach_host_self()
    private var lastTicks: CPUTicks?
    private var lastDiskRead: Date?
    private var powerSource: CFRunLoopSource?

    func start() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<SystemMonitor>.fromOpaque(context).takeUnretainedValue()
            monitor.readBattery(now: Date())
            monitor.onPowerChange?()
        }, context)?.takeRetainedValue() else { return }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
        powerSource = source
    }

    /// CPU는 호출마다(10초 간격 가정), 디스크는 5분마다, 배터리는 매번 읽는다.
    func refresh(now: Date) {
        sampleCPU(now: now)
        if lastDiskRead.map({ now.timeIntervalSince($0) >= Self.diskInterval }) ?? true {
            readDisk(now: now)
        }
        readBattery(now: now)
    }

    /// 절전에서 돌아온 직후의 CPU 차이는 쓰지 않는다. 디스크는 바로 다시 읽는다.
    func resetAfterWake() {
        lastTicks = nil
        snapshot.cpu = nil
        cpuHistory = []
        lastDiskRead = nil
    }

    // MARK: CPU

    private func sampleCPU(now: Date) {
        guard let ticks = readTicks() else {
            lastTicks = nil
            snapshot.cpu = nil
            return
        }
        defer { lastTicks = ticks }
        guard let previous = lastTicks, let usage = cpuUsage(from: previous, to: ticks) else {
            snapshot.cpu = nil
            return
        }
        snapshot.cpu = Measured(value: usage, at: now)
        cpuHistory.append(usage)
        if cpuHistory.count > Self.cpuHistoryLimit { cpuHistory.removeFirst(cpuHistory.count - Self.cpuHistoryLimit) }
    }

    private func readTicks() -> CPUTicks? {
        var info = host_cpu_load_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(host, HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return nil }
        let t = info.cpu_ticks
        return CPUTicks(user: UInt64(t.0), system: UInt64(t.1), nice: UInt64(t.3), idle: UInt64(t.2))
    }

    // MARK: 디스크

    /// 시작 디스크의 '중요한 용도로 쓸 수 있는 공간'(정리 가능한 공간 포함)과 전체 용량.
    private func readDisk(now: Date) {
        lastDiskRead = now
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]
        guard let values = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let available = values.volumeAvailableCapacityForImportantUsage,
              let total = values.volumeTotalCapacity, total > 0 else {
            snapshot.disk = nil
            return
        }
        snapshot.disk = Measured(value: DiskSpace(availableBytes: available, totalBytes: Int64(total)), at: now)
    }

    // MARK: 배터리

    private func readBattery(now: Date) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            snapshot.battery = .unreadable
            return
        }
        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue()
                    as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType else { continue }
            guard let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let max = description[kIOPSMaxCapacityKey] as? Int, max > 0 else {
                snapshot.battery = .unreadable
                return
            }
            let reading = BatteryReading(
                percent: min(100, Double(current) / Double(max) * 100),
                isCharging: description[kIOPSIsChargingKey] as? Bool ?? false,
                onExternalPower: description[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue)
            snapshot.battery = .reading(Measured(value: reading, at: now))
            return
        }
        snapshot.battery = .absent
    }
}
