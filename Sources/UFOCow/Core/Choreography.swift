import Foundation

/// 한 시점에 장면의 각 노드가 가져야 할 값.
/// 장면은 매 프레임 이 값을 기본 위치에 대한 절대값으로 적용하므로 연출을 반복해도 오차가 누적되지 않는다.
struct PetPose: Equatable {
    var cowLift: Double = 0
    var cowRotation: Double = 0
    var cowScaleX: Double = 1
    var cowScaleY: Double = 1
    var legSwing: Double = 0
    var ufoOffsetX: Double = 0
    var ufoBob: Double = 0
    var ufoTilt: Double = 0
    var ufoAlpha: Double = 0
    var beamAlpha: Double = 0
    var payloadAlpha: Double = 0

    static let rest = PetPose()
}

/// 인계서 4장의 제안 시간(초).
struct ChoreographyTiming {
    var arrive = 0.7
    var aim = 0.3
    var abduct = 1.8
    var hover = 0.25
    var drop = 0.5
    var recover = 0.45
    var showMax = 8.0
    var leave = 0.6

    var introTotal: Double { arrive + aim + abduct + hover + drop + recover }
}

enum IntroPhase: Equatable {
    case arriving, aiming, abducting, hovering, dropping, recovering
}

/// 납치·투하 한 번의 연출을 경과 시간의 순수 함수로 정의한다.
struct Choreography {
    var timing = ChoreographyTiming()
    var reduceMotion = false
    var act: PetAct = .abduction
    var liftHeight = 140.0
    var ufoEntryOffset = -120.0
    var ufoExitOffset = 130.0
    var beamStrength = 0.85
    /// 납치 실패는 이 높이 이상 올라가지 않는다.
    var failedLiftMax = 44.0
    var failedDrop = 0.35
    /// 알림에서 UFO가 들어오는 시간과 소가 들썩이는 시간.
    var alertArrive = 0.6
    var alertHop = 0.35

    /// 소를 UFO까지 들어 올릴 높이에 맞춘다. 낙하 시간은 높이의 제곱근에 비례하되 기본값의 2배를 넘지 않는다.
    mutating func fit(liftHeight height: Double) {
        let base = Choreography()
        liftHeight = height
        let ratio = (max(height, 0) / base.liftHeight).squareRoot()
        timing.drop = base.timing.drop * min(2, max(1, ratio))
    }

    // MARK: 도입부 (등장 → 회복)

    func introPhase(at t: Double) -> IntroPhase? {
        var end = 0.0
        for (phase, duration) in phases {
            end += duration
            if t < end { return phase }
        }
        return nil
    }

    func introPose(at t: Double) -> PetPose {
        var start = 0.0
        for (phase, duration) in phases {
            if t < start + duration {
                let p = clamp01((t - start) / duration)
                return pose(for: phase, progress: p)
            }
            start += duration
        }
        return showingPose(at: 0)
    }

    // MARK: 정보 표시와 퇴장

    func showingPose(at t: Double) -> PetPose {
        var pose = PetPose.rest
        pose.ufoAlpha = 1
        pose.ufoBob = bob(at: t)
        pose.payloadAlpha = 1
        if case .alert(let calm) = act {
            // 정보는 이미 떠 있고, UFO가 뒤따라 들어오며 소가 한 번 들썩인다.
            let arrive = clamp01(t / alertArrive)
            pose.ufoAlpha = min(1, arrive * 1.6)
            if !(calm || reduceMotion) {
                pose.ufoOffsetX = ufoEntryOffset * (1 - easeOutCubic(arrive))
                let hop = (t - alertArrive) / alertHop
                pose.cowLift = (0..<1).contains(hop) ? 14 * sin(.pi * hop) : 0
            }
        }
        return pose
    }

    func bob(at t: Double) -> Double {
        reduceMotion ? 0 : 3 * sin(t * 2 * .pi / 1.6)
    }

    func leavingPose(at t: Double, fromBob startBob: Double) -> PetPose {
        guard t < timing.leave else { return .rest }
        let p = clamp01(t / timing.leave)
        let e = easeInCubic(p)
        var pose = PetPose.rest
        pose.ufoBob = startBob * (1 - p)
        pose.ufoOffsetX = (reduceMotion ? 0 : ufoExitOffset) * e
        pose.ufoTilt = reduceMotion ? 0 : 0.22 * e
        pose.ufoAlpha = 1 - p
        pose.payloadAlpha = max(0, 1 - p * 2)
        return pose
    }

    // MARK: 내부

    /// 도입부 전체 길이. 알림은 도입 없이 바로 정보를 띄운다.
    var introDuration: Double { phases.reduce(0) { $0 + $1.1 } }

    private var phases: [(IntroPhase, Double)] {
        if case .alert = act { return [] }
        let drop = isFailed ? failedDrop : timing.drop
        return [(.arriving, timing.arrive), (.aiming, timing.aim), (.abducting, timing.abduct),
                (.hovering, timing.hover), (.dropping, drop), (.recovering, timing.recover)]
    }

    private var isFailed: Bool { act == .failedAbduction }

    private var lift: Double {
        if reduceMotion { return 36 }
        return isFailed ? min(liftHeight, failedLiftMax) : liftHeight
    }

    private func pose(for phase: IntroPhase, progress p: Double) -> PetPose {
        var pose = PetPose.rest
        pose.ufoAlpha = 1

        switch phase {
        case .arriving:
            let e = easeOutCubic(p)
            pose.ufoOffsetX = (reduceMotion ? 0 : ufoEntryOffset) * (1 - e)
            pose.ufoTilt = reduceMotion ? 0 : -0.2 * (1 - e)
            pose.ufoAlpha = min(1, p * 1.6)

        case .aiming:
            // 광선이 먼저 켜지고 한 번 깜빡인다. 소는 아직 반응하지 않는다.
            let flicker = (0.35..<0.5).contains(p) ? 0.35 : 1.0
            pose.beamAlpha = beamStrength * easeOutCubic(p) * flicker

        case .abducting:
            pose.beamAlpha = beamStrength
            pose.cowLift = lift * easeInOutSine(p)
            if !reduceMotion {
                // 실패하면 한 바퀴 대신 버둥거리기만 한다.
                pose.cowRotation = isFailed ? 0.3 * sin(2 * .pi * p) * (1 - p) : 2 * .pi * easeInOutCubic(p)
                // 다리는 몸통 회전보다 늦게 따라온다.
                pose.legSwing = -0.45 * sin(.pi * p) + 0.08 * sin(6 * .pi * p) * (1 - p)
            }

        case .hovering:
            pose.beamAlpha = beamStrength
            pose.cowLift = lift
            if !reduceMotion { pose.legSwing = 0.12 * sin(.pi * p) }

        case .dropping:
            // 광선이 꺼져서 떨어진다.
            pose.beamAlpha = beamStrength * max(0, 1 - p * 4)
            pose.cowLift = lift * (1 - p * p)
            let squash = smoothstep(0.85, 1, p)
            pose.cowScaleY = 1 - 0.22 * squash
            pose.cowScaleX = 1 + 0.18 * squash
            if !reduceMotion { pose.legSwing = 0.3 * sin(.pi * p) }

        case .recovering:
            // 납작 → 살짝 늘어남 → 원래 크기. 작은 반동 1회.
            let s = cos(1.5 * .pi * p) * pow(1 - p, 1.5)
            pose.cowScaleY = 1 - 0.22 * s
            pose.cowScaleX = 1 + 0.18 * s
            pose.cowLift = reduceMotion ? 0 : 20 * max(0, sin(.pi * p)) * (1 - p)
            pose.payloadAlpha = p
        }
        return pose
    }
}

// MARK: 이징

func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }
func easeOutCubic(_ p: Double) -> Double { 1 - pow(1 - p, 3) }
func easeInCubic(_ p: Double) -> Double { p * p * p }
func easeInOutSine(_ p: Double) -> Double { -(cos(.pi * p) - 1) / 2 }
func easeInOutCubic(_ p: Double) -> Double {
    p < 0.5 ? 4 * p * p * p : 1 - pow(-2 * p + 2, 3) / 2
}
func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = clamp01((x - a) / (b - a))
    return t * t * (3 - 2 * t)
}
