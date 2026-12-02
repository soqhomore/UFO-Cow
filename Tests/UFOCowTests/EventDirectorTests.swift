import Testing

private let frame = 1.0 / 60.0

/// 실제 화면처럼 프레임 간격으로 tick을 돌려 대기 상태로 돌아올 때까지 진행한다.
@discardableResult
private func runToIdle(_ director: EventDirector, from start: Double, step: Double = frame) -> Double {
    var now = start
    while director.state != .idle {
        now += step
        director.tick(now: now)
        precondition(now - start < 60, "연출이 끝나지 않음")
    }
    return now
}

@Suite struct ChoreographyTests {
    let choreography = Choreography()

    @Test func 도입부_총길이는_제안값의_합() {
        #expect(abs(choreography.timing.introTotal - 4.0) < 1e-9)
    }

    @Test func 회복이_끝나면_소는_기본값과_정확히_같다() {
        let landed = choreography.introPose(at: choreography.timing.introTotal)
        #expect(landed.cowLift == 0)
        #expect(landed.cowRotation == 0)
        #expect(landed.cowScaleX == 1)
        #expect(landed.cowScaleY == 1)
        #expect(landed.legSwing == 0)
    }

    @Test func 회복_직전에도_원래_크기에_수렴한다() {
        let nearEnd = choreography.introPose(at: choreography.timing.introTotal - 1e-6)
        #expect(abs(nearEnd.cowScaleX - 1) < 1e-4)
        #expect(abs(nearEnd.cowScaleY - 1) < 1e-4)
        #expect(abs(nearEnd.cowLift) < 1e-3)
    }

    @Test func 납치는_정확히_한_바퀴_돈다() {
        let t = choreography.timing
        let abductEnd = t.arrive + t.aim + t.abduct - 1e-9
        #expect(abs(choreography.introPose(at: abductEnd).cowRotation - 2 * .pi) < 1e-6)
        // 공중 정지부터는 0으로 되돌린 값(2π와 같은 각도)을 쓴다.
        #expect(choreography.introPose(at: abductEnd + 0.01).cowRotation == 0)
    }

    @Test func 조준_중에는_소가_움직이지_않는다() {
        let t = choreography.timing
        let midAim = choreography.introPose(at: t.arrive + t.aim / 2)
        #expect(midAim.cowLift == 0)
        #expect(midAim.cowRotation == 0)
        #expect(midAim.beamAlpha > 0)
    }

    @Test func 투하_중반에는_광선이_꺼져_있다() {
        let t = choreography.timing
        let dropStart = t.arrive + t.aim + t.abduct + t.hover
        #expect(choreography.introPose(at: dropStart + t.drop * 0.5).beamAlpha == 0)
    }

    @Test func 동작_줄이기에서는_회전하지_않는다() {
        var reduced = Choreography()
        reduced.reduceMotion = true
        for i in 0...400 {
            let pose = reduced.introPose(at: Double(i) * 0.01)
            #expect(pose.cowRotation == 0)
            #expect(pose.legSwing == 0)
            #expect(pose.ufoOffsetX == 0)
        }
    }

    @Test func 높이에_맞추면_낙하가_길어지되_착지는_기본값() {
        var tall = Choreography()
        tall.fit(liftHeight: 700)
        #expect(tall.timing.drop > choreography.timing.drop)
        #expect(tall.timing.drop <= choreography.timing.drop * 2)
        let t = tall.timing
        #expect(tall.introPose(at: t.arrive + t.aim + t.abduct + t.hover).cowLift == 700)
        #expect(tall.introPose(at: t.introTotal) == choreography.introPose(at: choreography.timing.introTotal))

        var short = Choreography()
        short.fit(liftHeight: 50)
        #expect(short.timing.drop == choreography.timing.drop)
    }

    @Test func 퇴장이_끝나면_기본값() {
        #expect(choreography.leavingPose(at: choreography.timing.leave, fromBob: 2.5) == .rest)
    }
}

@Suite struct EventDirectorTests {
    @Test func 정상_흐름은_문서의_상태_순서를_따른다() {
        let director = EventDirector()
        var seen: [PetState] = []
        director.onStateChange = { _, to in seen.append(to) }
        #expect(director.start(.demo, now: 100))
        runToIdle(director, from: 100)
        #expect(seen == [.arriving, .abducting, .dropping, .showing, .leaving, .idle])
    }

    @Test func 정보_표시는_8초_뒤_자동으로_닫힌다() {
        let director = EventDirector()
        director.start(.demo, now: 0)
        director.tick(now: 4.0 + 7.9)
        #expect(director.state == .showing)
        director.tick(now: 4.0 + 8.0 + 0.01)
        #expect(director.state == .leaving)
    }

    @Test func 연속_20회_재생해도_기본값이_틀어지지_않는다() {
        let director = EventDirector()
        var now = 0.0
        for _ in 0..<20 {
            #expect(director.start(.demo, now: now))
            // 프레임 간격이 일정하지 않아도 결과가 같아야 한다.
            now = runToIdle(director, from: now, step: frame * Double.random(in: 0.5...2.5))
            #expect(director.pose == .rest)
            now += 0.05
        }
    }

    @Test func 진행_중에는_새_이벤트를_거절한다() {
        let director = EventDirector()
        #expect(director.start(.demo, now: 0))
        for t in stride(from: 0.0, through: 12.0, by: 0.5) {
            director.tick(now: t)
            if director.state.isRunningEvent {
                #expect(!director.start(PetEvent(line: "끼어들기", isTestContent: true), now: t))
                #expect(director.currentEvent == .demo)
            }
        }
    }

    @Test(arguments: [0.3, 1.2, 2.5, 3.3, 3.8, 6.0, 12.3])
    func 어느_시점에_취소해도_기본값으로_복구된다(at time: Double) {
        let director = EventDirector()
        director.start(.demo, now: 0)
        director.tick(now: time)
        director.cancel()
        #expect(director.state == .idle)
        #expect(director.pose == .rest)
        #expect(director.currentEvent == nil)
        // 다시 시작할 수 있어야 한다.
        #expect(director.start(.demo, now: time + 1))
    }

    @Test func 일시_정지는_진행_중인_연출을_버리고_재개_후_이어_붙이지_않는다() {
        let director = EventDirector()
        director.start(.demo, now: 0)
        director.tick(now: 2.0)
        director.pause()
        #expect(director.state == .paused)
        #expect(director.pose == .rest)
        #expect(!director.start(.demo, now: 2.5))
        director.tick(now: 50)
        #expect(director.pose == .rest)
        director.resume()
        #expect(director.state == .idle)
        director.tick(now: 51)
        #expect(director.state == .idle)
    }

    @Test func 클릭_닫기는_정보_표시_중에만_동작한다() {
        let director = EventDirector()
        director.start(.demo, now: 0)
        director.tick(now: 1.0)
        director.dismiss(now: 1.0)
        #expect(director.state == .abducting)
        director.tick(now: 5.0)
        director.dismiss(now: 5.0)
        #expect(director.state == .leaving)
        runToIdle(director, from: 5.0)
        #expect(director.pose == .rest)
    }

    @Test func 프레임이_없어도_종료_시각에_한_번만_끝난다() throws {
        let director = EventDirector()
        var finishes = 0
        director.onStateChange = { _, state in if state == .idle { finishes += 1 } }
        director.start(.demo, now: 123.45)
        let deadline = try #require(director.finishDeadline)
        #expect(director.tick(now: deadline) == .rest)
        director.tick(now: deadline + 1)
        #expect(finishes == 1)
        #expect(director.finishDeadline == nil)
    }

    @Test func 말풍선_닫기와_중단은_종료_시각에_반영된다() throws {
        let director = EventDirector()
        director.start(.demo, now: 0)
        let deadline = try #require(director.finishDeadline)
        let now = director.choreography.introDuration + 0.1
        director.tick(now: now)
        director.dismiss(now: now)
        let early = try #require(director.finishDeadline)
        #expect(early < deadline)
        director.tick(now: early)
        #expect(director.state == .idle)
        director.start(.demo, now: early)
        director.pause()
        #expect(director.finishDeadline == nil)
        director.resume()
        director.start(.demo, now: deadline)
        director.cancel()
        #expect(director.finishDeadline == nil)
    }

    @Test func 절전처럼_시간이_크게_건너뛰어도_한_번에_정리된다() {
        let director = EventDirector()
        director.start(.demo, now: 0)
        director.tick(now: 0.1)
        director.tick(now: 3600)
        #expect(director.state == .idle)
        #expect(director.pose == .rest)
    }
}
