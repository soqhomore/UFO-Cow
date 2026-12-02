import Foundation
import Testing

private let seoul: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Seoul")!
    return calendar
}()

/// 2026-11-24 09:00 (서울)
private let t0 = seoul.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 9))!

private func at(_ seconds: TimeInterval) -> Date { t0.addingTimeInterval(seconds) }

private func snapshot(battery: Double? = nil, external: Bool = false, charging: Bool = false,
                      diskGB: Double? = nil, totalGB: Double = 500,
                      cpu: Double? = nil, measuredAt: Date) -> SystemSnapshot {
    var s = SystemSnapshot()
    if let battery {
        s.battery = .reading(Measured(value: BatteryReading(percent: battery, isCharging: charging,
                                                            onExternalPower: external), at: measuredAt))
    } else {
        s.battery = .absent
    }
    if let diskGB {
        s.disk = Measured(value: DiskSpace(availableBytes: Int64(diskGB * 1e9), totalBytes: Int64(totalGB * 1e9)),
                          at: measuredAt)
    }
    if let cpu { s.cpu = Measured(value: cpu, at: measuredAt) }
    return s
}

/// observe 후 candidate. 알림이 나오면 발송 처리까지 한다.
private func fire(_ policy: inout AlertPolicy, _ s: SystemSnapshot, now: Date,
                  alertsToday: Int = 0, lastEnd: Date? = nil) -> AlertKind? {
    policy.observe(s, now: now)
    guard let kind = policy.candidate(now: now, alertsToday: alertsToday, lastEventEndedAt: lastEnd,
                                      calendar: seoul) else { return nil }
    policy.markFired(kind, now: now, calendar: seoul)
    return kind
}

@Suite struct CPUUsageTests {
    @Test func 두_측정의_차이로_전체_사용률을_구한다() {
        let a = CPUTicks(user: 100, system: 50, nice: 0, idle: 850)
        let b = CPUTicks(user: 160, system: 80, nice: 10, idle: 1000)
        #expect(cpuUsage(from: a, to: b) == 100.0 / 250.0)
    }

    @Test func 카운터가_되돌아가거나_차이가_없으면_값_없음() {
        let a = CPUTicks(user: 100, system: 50, nice: 0, idle: 850)
        #expect(cpuUsage(from: a, to: a) == nil)
        #expect(cpuUsage(from: a, to: CPUTicks(user: 10, system: 60, nice: 0, idle: 900)) == nil)
    }
}

@Suite struct AlertPolicyTests {
    @Test func 배터리_20퍼센트_경계() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 20.5, measuredAt: t0), now: t0) == nil)
        #expect(fire(&p, snapshot(battery: 20, measuredAt: at(10)), now: at(10)) == .batteryLow)
    }

    @Test func 전원이_연결돼_있으면_배터리_알림_없음() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 5, external: true, measuredAt: t0), now: t0) == nil)
    }

    @Test func 같은_상태에서는_2시간에_한_번() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 18, measuredAt: t0), now: t0) == .batteryLow)
        let almost = at(2 * 3600 - 1)
        #expect(fire(&p, snapshot(battery: 17, measuredAt: almost), now: almost) == nil)
        let later = at(2 * 3600)
        #expect(fire(&p, snapshot(battery: 17, measuredAt: later), now: later) == .batteryLow)
    }

    @Test func 배터리_25퍼센트를_넘었다가_다시_내려오면_재무장() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 18, measuredAt: t0), now: t0) == .batteryLow)
        #expect(fire(&p, snapshot(battery: 25, measuredAt: at(60)), now: at(60)) == nil)
        #expect(fire(&p, snapshot(battery: 19, measuredAt: at(120)), now: at(120)) == nil, "25%까지는 재무장 아님")
        #expect(fire(&p, snapshot(battery: 26, measuredAt: at(180)), now: at(180)) == nil)
        #expect(fire(&p, snapshot(battery: 19, measuredAt: at(240)), now: at(240)) == .batteryLow)
    }

    @Test func 충전하면_재무장() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 18, measuredAt: t0), now: t0) == .batteryLow)
        #expect(fire(&p, snapshot(battery: 18, external: true, charging: true, measuredAt: at(60)), now: at(60)) == nil)
        #expect(fire(&p, snapshot(battery: 18, measuredAt: at(120)), now: at(120)) == .batteryLow)
    }

    @Test func 매우_부족이_우선이고_일반_부족이_이어서_나오지_않는다() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 9, diskGB: 5, measuredAt: t0), now: t0) == .batteryCritical)
        // 디스크 알림은 다음 차례에 나간다. 배터리 일반 부족은 중복이므로 나가지 않는다.
        #expect(fire(&p, snapshot(battery: 9, diskGB: 5, measuredAt: at(10)), now: at(10)) == .diskLow)
        #expect(fire(&p, snapshot(battery: 9, measuredAt: at(20)), now: at(20)) == nil)
        let hour = at(3600)
        #expect(fire(&p, snapshot(battery: 8, measuredAt: hour), now: hour) == .batteryCritical)
    }

    @Test func 매우_부족은_하루_제한과_조용한_시간을_우회한다() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(battery: 15, measuredAt: t0), now: t0, alertsToday: 4) == nil)
        #expect(fire(&p, snapshot(battery: 15, measuredAt: t0), now: t0, lastEnd: at(-60)) == nil)
        #expect(fire(&p, snapshot(battery: 9, measuredAt: t0), now: t0, alertsToday: 4, lastEnd: at(-60))
                == .batteryCritical)
    }

    @Test func 직전_이벤트_후_5분은_기다린다() {
        var p = AlertPolicy()
        let s = snapshot(diskGB: 5, measuredAt: t0)
        #expect(fire(&p, s, now: t0, lastEnd: at(-299)) == nil)
        #expect(fire(&p, s, now: t0, lastEnd: at(-300)) == .diskLow)
    }

    @Test func 디스크는_GB_또는_비율_기준이고_하루_한_번() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(diskGB: 10, totalGB: 100, measuredAt: t0), now: t0) == nil)
        #expect(fire(&p, snapshot(diskGB: 40, totalGB: 1000, measuredAt: t0), now: t0) == .diskLow, "4%")
        #expect(fire(&p, snapshot(diskGB: 5, measuredAt: at(3600)), now: at(3600)) == nil)
        let nextDay = at(15 * 3600 + 1)  // 다음 날 00:00:01
        #expect(fire(&p, snapshot(diskGB: 5, measuredAt: nextDay), now: nextDay) == .diskLow)
    }

    @Test func CPU는_경과_시간으로_60초_지속을_확인한다() {
        var p = AlertPolicy()
        // 샘플이 몇 개든 측정 시각 기준으로 60초가 지나야 충족.
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: t0), now: t0) == nil)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(59)), now: at(59)) == nil)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(60)), now: at(60)) == .cpuHigh)
    }

    @Test func CPU가_중간에_내려가면_처음부터_다시_잰다() {
        var p = AlertPolicy()
        _ = fire(&p, snapshot(cpu: 0.9, measuredAt: t0), now: t0)
        _ = fire(&p, snapshot(cpu: 0.8, measuredAt: at(30)), now: at(30))
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(40)), now: at(40)) == nil)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(90)), now: at(90)) == nil)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(100)), now: at(100)) == .cpuHigh)
    }

    @Test func CPU_알림은_70퍼센트_미만_60초로_해제되고_30분_쿨다운() {
        var p = AlertPolicy()
        _ = fire(&p, snapshot(cpu: 0.9, measuredAt: t0), now: t0)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(60)), now: at(60)) == .cpuHigh)
        // 해제 전에는 30분이 지나도 다시 알리지 않는다.
        #expect(fire(&p, snapshot(cpu: 0.95, measuredAt: at(2000)), now: at(2000)) == nil)
        _ = fire(&p, snapshot(cpu: 0.5, measuredAt: at(2010)), now: at(2010))
        _ = fire(&p, snapshot(cpu: 0.5, measuredAt: at(2070)), now: at(2070))
        #expect(!p.cpuAlerting)
        _ = fire(&p, snapshot(cpu: 0.9, measuredAt: at(2080)), now: at(2080))
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(2140)), now: at(2140)) == .cpuHigh)
    }

    @Test func CPU_쿨다운_30분() {
        var p = AlertPolicy()
        _ = fire(&p, snapshot(cpu: 0.9, measuredAt: t0), now: t0)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(60)), now: at(60)) == .cpuHigh)
        _ = fire(&p, snapshot(cpu: 0.5, measuredAt: at(100)), now: at(100))
        _ = fire(&p, snapshot(cpu: 0.5, measuredAt: at(160)), now: at(160))
        _ = fire(&p, snapshot(cpu: 0.9, measuredAt: at(200)), now: at(200))
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(1859)), now: at(1859)) == nil)
        #expect(fire(&p, snapshot(cpu: 0.9, measuredAt: at(1860)), now: at(1860)) == .cpuHigh)
    }

    @Test func 오래된_측정값은_쓰지_않는다() {
        var p = AlertPolicy()
        let old = snapshot(battery: 5, measuredAt: t0)
        #expect(fire(&p, old, now: at(SystemSnapshot.batteryMaxAge + 1)) == nil)
    }

    @Test func 배터리_없는_맥은_배터리_알림_없음() {
        var p = AlertPolicy()
        #expect(fire(&p, snapshot(measuredAt: t0), now: t0) == nil)
    }
}

@Suite struct EventSchedulerTests {
    private func makeScheduler(random: @escaping () -> Double = { 0 }) -> EventScheduler {
        EventScheduler(now: t0, calendar: seoul, random: random)
    }

    private let quiet = SystemSnapshot(battery: .absent)

    @Test func 다음_방문은_30분에서_60분_사이() {
        let low = makeScheduler(random: { 0 })
        #expect(low.nextRandomAt == at(30 * 60))
        let high = makeScheduler(random: { 0.999 })
        #expect(high.nextRandomAt! < at(60 * 60))
        #expect(high.nextRandomAt! > at(59 * 60))
    }

    @Test func 예약_시간_전에는_아무것도_안_한다() {
        let s = makeScheduler()
        #expect(s.next(now: at(30 * 60 - 1), snapshot: quiet, petIsIdle: true, photosAvailable: false) == nil)
        #expect(s.next(now: at(30 * 60), snapshot: quiet, petIsIdle: true, photosAvailable: false) != nil)
    }

    @Test func 펫이_바쁘면_기다렸다가_한_번만_보낸다() {
        let s = makeScheduler()
        #expect(s.next(now: at(1800), snapshot: quiet, petIsIdle: false, photosAvailable: false) == nil)
        #expect(s.next(now: at(1810), snapshot: quiet, petIsIdle: true, photosAvailable: false) != nil)
        #expect(s.next(now: at(1820), snapshot: quiet, petIsIdle: true, photosAvailable: false) == nil)
    }

    @Test func 끝난_뒤에_다음_시간을_새로_잡는다() {
        let s = makeScheduler()
        _ = s.next(now: at(1800), snapshot: quiet, petIsIdle: true, photosAvailable: false)
        #expect(s.nextRandomAt == nil)
        s.eventFinished(now: at(1810))
        #expect(s.nextRandomAt == at(1810 + 1800))
    }

    @Test func 보류_중에는_놓친_이벤트를_쌓지_않는다() {
        let s = makeScheduler()
        s.hold()
        // 보류 중에는 알림 조건이 맞아도 보내지 않는다.
        let low = SystemSnapshot(battery: .reading(Measured(
            value: BatteryReading(percent: 5, isCharging: false, onExternalPower: false), at: at(5000))))
        #expect(s.next(now: at(5000), snapshot: low, petIsIdle: true, photosAvailable: false) == nil)
        // 세 시간 뒤 재개해도 밀린 방문은 없고 지금부터 다시 잡는다.
        s.release(now: at(3 * 3600))
        #expect(s.nextRandomAt == at(3 * 3600 + 1800))
        #expect(s.next(now: at(3 * 3600 + 1), snapshot: quiet, petIsIdle: true, photosAvailable: false) == nil)
    }

    @Test func 하루_6회까지만_보내고_다음_날_다시() {
        let s = makeScheduler()
        var sent = 0
        for _ in 0..<20 {
            guard let now = s.nextRandomAt, now < at(15 * 3600) else { break }  // 같은 날 안에서만
            if s.next(now: now, snapshot: quiet, petIsIdle: true, photosAvailable: false) != nil {
                sent += 1
                s.eventFinished(now: now)
            }
        }
        #expect(sent == 6)
        #expect(s.counts.random == 6)
        // 7번째 시도는 내일로 미뤄진다.
        let midnight = seoul.date(byAdding: .day, value: 1, to: seoul.startOfDay(for: t0))!
        #expect(s.nextRandomAt! >= midnight)
        let tomorrow = s.nextRandomAt!
        #expect(s.next(now: tomorrow, snapshot: quiet, petIsIdle: true, photosAvailable: false) != nil)
        #expect(s.counts.random == 1)
    }

    @Test func 저장된_횟수는_같은_날일_때만_이어받는다() {
        let today = DailyCounts(day: seoul.startOfDay(for: t0), random: 4, alerts: 2)
        #expect(EventScheduler(now: t0, calendar: seoul, counts: today).counts == today)
        let yesterday = DailyCounts(day: seoul.startOfDay(for: at(-86400)), random: 6, alerts: 4)
        #expect(EventScheduler(now: t0, calendar: seoul, counts: yesterday).counts.random == 0)
    }

    @Test func 알림은_랜덤보다_먼저고_하루_4회까지() {
        let s = makeScheduler()
        var alerts = 0
        // 배터리 18%가 계속되면 2시간마다 알림 조건이 다시 충족된다. 하루 4회에서 멈춰야 한다.
        for i in 0..<6 {
            let now = at(Double(i) * 2.5 * 3600)
            let low = SystemSnapshot(battery: .reading(Measured(
                value: BatteryReading(percent: 18, isCharging: false, onExternalPower: false), at: now)))
            if case .alert = s.next(now: now, snapshot: low, petIsIdle: true, photosAvailable: false) {
                alerts += 1
                s.eventFinished(now: now)
            }
        }
        #expect(alerts == 4)
        #expect(s.counts.alerts == 4)
    }

    @Test func 사진이_없으면_TMI와_헛짓만_비율대로() {
        // TMI 0.5, 헛짓 0.2를 0.7로 정규화. 0.5/0.7 ≈ 0.714 미만이면 TMI.
        let rolls = [0.0, 0.7, 0.72]
        let expected: [RandomKind] = [.tmi, .tmi, .nonsense]
        for (roll, kind) in zip(rolls, expected) {
            let s = makeScheduler(random: { roll })
            let due = s.nextRandomAt!
            #expect(s.next(now: due, snapshot: quiet, petIsIdle: true, photosAvailable: false) == .random(kind))
        }
    }

    @Test func 사진이_있으면_사진도_후보() {
        // 0.5 + 0.3 + 0.2 = 1. 0.6이면 사진.
        let s = makeScheduler(random: { 0.6 })
        #expect(s.next(now: s.nextRandomAt!, snapshot: quiet, petIsIdle: true, photosAvailable: true)
                == .random(.photo))
    }
}

@Suite struct ActTests {
    @Test func 알림은_도입_없이_바로_표시된다() {
        let director = EventDirector()
        director.start(PetEvent(line: "x", isTestContent: true, act: .alert(calm: false)), now: 0)
        director.tick(now: 0.016)
        #expect(director.state == .showing)
    }

    @Test func 조용한_알림은_소와_UFO가_움직이지_않는다() {
        var c = Choreography()
        c.act = .alert(calm: true)
        for i in 0...100 {
            let pose = c.showingPose(at: Double(i) * 0.02)
            #expect(pose.cowLift == 0)
            #expect(pose.ufoOffsetX == 0)
        }
    }

    @Test func 납치_실패는_조금만_뜨고_기본값으로_돌아온다() {
        var c = Choreography()
        c.fit(liftHeight: 800)
        c.act = .failedAbduction
        let t = c.timing
        let top = c.introPose(at: t.arrive + t.aim + t.abduct + t.hover)
        #expect(top.cowLift == c.failedLiftMax)
        #expect(c.introPose(at: c.introDuration) == Choreography().introPose(at: Choreography().introDuration))
    }

    @Test func 연출_종류가_바뀌어도_반복_후_기본값() {
        let director = EventDirector()
        var now = 0.0
        let acts: [PetAct] = [.abduction, .failedAbduction, .alert(calm: false), .alert(calm: true)]
        for act in acts + acts {
            #expect(director.start(PetEvent(line: "x", isTestContent: true, act: act), now: now))
            while director.state != .idle {
                now += 1.0 / 60
                director.tick(now: now)
            }
            #expect(director.pose == .rest)
        }
    }
}
