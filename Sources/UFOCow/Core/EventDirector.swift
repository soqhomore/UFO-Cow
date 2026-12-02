import Foundation

/// 연출 종류. 배달 내용과 따로 고른다.
enum PetAct: Equatable {
    /// 납치·회전·투하.
    case abduction
    /// 조금 떠올랐다가 그냥 떨어진다.
    case failedAbduction
    /// 상태 알림. 정보를 먼저 띄우고 짧게 연출한다. calm이면 움직임 없이 나타나기만 한다.
    case alert(calm: Bool)
}

/// 배달물. line은 소가 하는 말 전체. 측정치나 사실도 말 안에 녹여 한 문단으로 말한다.
struct PetEvent: Equatable {
    var line: String
    var isTestContent: Bool
    var act: PetAct = .abduction
    /// 최근 기록의 항목. 정보 표시 중 클릭하면 이 항목의 상세 카드를 연다.
    var recordID: UUID? = nil

    static let demo = PetEvent(line: "이거 알려주려고 4광년 날아왔어.", isTestContent: true)
}

/// 인계서 4장의 상태. 도입부의 세부 단계(조준·공중 정지·회복)는 Choreography가 다룬다.
enum PetState: Equatable {
    case idle, arriving, abducting, dropping, showing, leaving, paused

    var isRunningEvent: Bool {
        switch self {
        case .idle, .paused: return false
        default: return true
        }
    }
}

/// 상태 머신을 소유하고 한 번에 하나의 연출만 진행한다.
/// 시간은 호출자가 넣어 주므로 실제로 기다리지 않고 검증할 수 있다.
final class EventDirector {
    var choreography: Choreography
    private(set) var state: PetState = .idle
    private(set) var pose: PetPose = .rest
    private(set) var currentEvent: PetEvent?

    var onStateChange: ((_ from: PetState, _ to: PetState) -> Void)?

    private var introStartedAt = 0.0
    private var showStartedAt = 0.0
    private var leaveStartedAt = 0.0
    private var leaveFromBob = 0.0

    init(choreography: Choreography = Choreography()) {
        self.choreography = choreography
    }

    var finishDeadline: TimeInterval? {
        switch state {
        case .idle, .paused: return nil
        case .leaving: return leaveStartedAt + choreography.timing.leave
        default: return introStartedAt + choreography.introDuration + choreography.timing.showMax + choreography.timing.leave
        }
    }

    /// 대기 중일 때만 시작한다. 진행 중이거나 일시 정지 상태면 거절한다.
    @discardableResult
    func start(_ event: PetEvent, now: Double) -> Bool {
        guard state == .idle else { return false }
        currentEvent = event
        choreography.act = event.act
        introStartedAt = now
        transition(to: .arriving)
        pose = choreography.introPose(at: 0)
        return true
    }

    @discardableResult
    func tick(now: Double) -> PetPose {
        switch state {
        case .idle, .paused:
            pose = .rest

        case .arriving, .abducting, .dropping:
            let t = now - introStartedAt
            if let phase = choreography.introPhase(at: t) {
                transition(to: Self.state(for: phase))
                pose = choreography.introPose(at: t)
            } else {
                showStartedAt = introStartedAt + choreography.introDuration
                transition(to: .showing)
                return tick(now: now)
            }

        case .showing:
            let t = now - showStartedAt
            if t < choreography.timing.showMax {
                pose = choreography.showingPose(at: t)
            } else {
                beginLeaving(at: showStartedAt + choreography.timing.showMax)
                return tick(now: now)
            }

        case .leaving:
            let t = now - leaveStartedAt
            if now < leaveStartedAt + choreography.timing.leave {
                pose = choreography.leavingPose(at: t, fromBob: leaveFromBob)
            } else {
                finish()
            }
        }
        return pose
    }

    /// 정보 표시 중 클릭으로 닫기. 다른 단계에서는 무시한다.
    func dismiss(now: Double) {
        guard state == .showing else { return }
        beginLeaving(at: now)
        pose = choreography.leavingPose(at: 0, fromBob: leaveFromBob)
    }

    /// 종료·잠금·절전 등으로 중단. 중간 상태를 남기지 않고 기본값으로 복구한다.
    func cancel() {
        guard state.isRunningEvent else { return }
        finish()
    }

    func pause() {
        pose = .rest
        currentEvent = nil
        transition(to: .paused)
    }

    func resume() {
        guard state == .paused else { return }
        transition(to: .idle)
    }

    // MARK: 내부

    private func beginLeaving(at time: Double) {
        leaveFromBob = choreography.bob(at: time - showStartedAt)
        leaveStartedAt = time
        transition(to: .leaving)
    }

    private func finish() {
        pose = .rest
        currentEvent = nil
        transition(to: .idle)
    }

    private func transition(to next: PetState) {
        guard next != state else { return }
        let previous = state
        state = next
        onStateChange?(previous, next)
    }

    private static func state(for phase: IntroPhase) -> PetState {
        switch phase {
        case .arriving, .aiming: return .arriving
        case .abducting, .hovering: return .abducting
        case .dropping, .recovering: return .dropping
        }
    }
}
