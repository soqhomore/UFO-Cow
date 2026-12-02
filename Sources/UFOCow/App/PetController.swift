import AppKit
import SpriteKit

/// 패널·장면·상태 머신을 연결한다. 마우스 통과, 드래그, 대기 중 작은 반응, 화면 경계 처리를 맡는다.
final class PetController: NSObject {
    let director = EventDirector()
    var contextMenuProvider: (() -> NSMenu)?
    /// 연출이 끝나 기본값이 화면에 적용된 직후 호출된다.
    var onEventFinished: (() -> Void)?
    /// 소를 눌렀을 때 여는 상태 카드. 열 때마다 새로 묻는다.
    var cardProvider: ((HomeTab) -> CardContent)?
    private static let homeTabKey = "petHomeTab"
    private var selectedTab = HomeTab(rawValue: UserDefaults.standard.string(forKey: homeTabKey) ?? "") ?? .status
    /// 정보 표시 중 말풍선을 누르면, 그 배달의 상세 카드를 열도록 기록 ID를 넘긴다.
    var onOpenRecord: ((UUID) -> Void)?

    private let panel: PetPanel
    private let view: PetView
    private let scene: PetScene
    private let card = CardPanel()
    private let shortcuts = ShortcutStore()
    private lazy var shortcutEditor = ShortcutEditor(store: shortcuts) { [weak self] in
        guard let self, self.card.isVisible, self.card.displayedTab == .shortcuts else { return }
        self.showHome(.shortcuts, anchorTop: self.card.frame.maxY)
    }
    private var cardDuration: TimeInterval = 10
    private var currentImage: CGImage?
    private var passthroughTimer: Timer?
    private var twitchTimer: Timer?
    private var cardTimer: Timer?
    /// 대기 중 반응·걷기 예약이 어떤 경로로든 끊겼으면 다시 잡는다.
    private var idleWatchdog: Timer?
    /// 꼬리 반응이 끝나는 시각. 완료 콜백 대신 시각으로 판단해, 그리기가 멈춰도 끝나지 않은 채 남지 않는다.
    private var twitchUntil: TimeInterval = 0
    private var isTwitching: Bool { CACurrentMediaTime() < twitchUntil }
    /// 잠금·절전으로 중단된 동안. 이때는 걷기·반응을 예약하지 않는다.
    private var interrupted = false
    private var walkTimer: Timer?
    /// x는 창의 정확한 위치. 창 좌표는 정수로 맞춰지므로 작은 이동이 반올림돼 빨라지지 않게 따로 쌓는다.
    private var walk: (direction: CGFloat, endsAt: TimeInterval, last: TimeInterval, x: CGFloat)?
    private static let movementKey = "cowMovement"
    private static let walkSpeed: CGFloat = 14
    private var finishTimer: Timer?
    private var lastFrameAt: TimeInterval = 0
    /// 반복 검증에서 지정한 단계부터 프레임 전달만 중단한다.
    var suppressFramesFrom: PetState? { didSet { framesSuppressed = false } }
    private(set) var framesSuppressed = false
    var persistsPreferences = true
    private var drag: (mouseStart: CGPoint, originStart: CGPoint, moved: Bool)?
    /// 들려 있는 소의 흔들림: 각도, 각속도, 마우스 가로 속도(pt/s), 마지막 드래그 시각.
    private var carry = (angle: CGFloat(0), spin: CGFloat(0), velocity: CGFloat(0), lastX: CGFloat(0),
                         lastTime: TimeInterval(0))
    private var carryLastFrame: TimeInterval?
    /// 내려놓은 뒤 착지 연출이 끝날 때까지 그리기를 계속하는 시각.
    private var settleUntil: TimeInterval = 0
    /// 내려놓은 직후에는 UFO가 바로 오지 않게 잠깐 기다린다.
    private var quietUntil: TimeInterval = 0
    private static let afterDropQuiet: TimeInterval = 3
    /// 놓았을 때 바닥으로 떨어지는 중: 아래로 향하는 속도(pt/s), 정확한 창 y, 직전 프레임 시각.
    private var fall: (speed: CGFloat, y: CGFloat, last: TimeInterval)?
    /// 떨어지기는 화면 그리기와 따로 돌린다. 그리기가 잠깐 멈춰도 공중에 남지 않게.
    private var fallTimer: Timer?
    private static let gravity: CGFloat = 2600
    /// 소가 서 있는 바닥. 창 아래 끝이 보이는 영역 바닥에서 이만큼 위.
    private static let groundInset: CGFloat = 4

    /// 들려 있거나 떨어지는 중.
    private var isCarried: Bool { drag?.moved == true || fall != nil }

    private static let originKey = "petWindowOrigin"

    override init() {
        scene = PetScene(size: PetScene.minimumSize)
        panel = PetPanel(contentSize: PetScene.minimumSize)
        view = PetView(frame: CGRect(origin: .zero, size: PetScene.minimumSize))
        super.init()

        view.allowsTransparency = true
        view.ignoresSiblingOrder = true
        view.controller = self
        panel.contentView = view
        view.presentScene(scene)

        scene.onFrame = { [weak self] now in
            guard let self else { return }
            if let phase = self.suppressFramesFrom {
                if self.director.state == phase { self.framesSuppressed = true }
                if self.framesSuppressed { return }
            } else {
                self.framesSuppressed = false
            }
            self.renderFrame(now: now)
        }
        director.onStateChange = { [weak self] _, to in self?.stateChanged(to: to) }
        // 카드 위에 마우스가 있으면 자동 닫기를 멈추고, 벗어나면 다시 센다.
        card.onEditShortcuts = { [weak self] in self?.shortcutEditor.open() }
        card.onSelectTab = { [weak self] tab in
            guard let self, tab != self.selectedTab else { return }
            self.showHome(tab, anchorTop: self.card.frame.maxY)
        }
        card.onHover = { [weak self] inside in
            guard let self else { return }
            inside ? self.cardTimer?.invalidate() : self.restartCardTimer()
        }
    }

    func show() {
        panel.setFrameOrigin(savedOrigin() ?? defaultOrigin())
        clampToScreens()
        panel.orderFrontRegardless()
        startPassthroughTracking()
        startIdleWatchdog()
        scheduleIdle()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification,
                                               object: nil)
    }

    // MARK: 명령

    var isPaused: Bool { director.state == .paused }
    var canFetch: Bool { director.state == .idle && !isCarried }
    /// 자동 방문·알림을 시작해도 되는가. 소를 들고 있거나 막 내려놓았으면 기다린다.
    var canAutoFetch: Bool { canFetch && CACurrentMediaTime() >= quietUntil }
    var canPlayManually: Bool { director.state != .paused }

    /// 사용자가 직접 누른 재생. 진행 중인 연출이 있으면 끊고 새로 시작한다. 일시 정지 중에는 하지 않는다.
    @discardableResult
    func playNow(_ event: PetEvent = .demo, image: CGImage? = nil) -> Bool {
        guard canPlayManually else { return false }
        if director.state.isRunningEvent { cancelEvent() }
        return fetchNow(event, image: image)
    }

    /// 배달 시작. 진행 중이거나 일시 정지 상태면 무시한다. image가 있으면 배달물을 사진으로 바꾼다.
    @discardableResult
    func fetchNow(_ event: PetEvent = .demo, image: CGImage? = nil) -> Bool {
        guard canFetch else { return false }
        stopIdle()
        hideCard()
        director.choreography.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        director.choreography.fit(liftHeight: Double(scene.maxLift))
        guard director.start(event, now: CACurrentMediaTime()) else { return false }
        lastFrameAt = CACurrentMediaTime()
        scheduleEventFinish()
        currentImage = image
        scene.setPayload(image)
        wakeRenderer()
        return true
    }

    func pause() {
        stopIdle()
        director.pause()
        wakeRenderer()
    }

    func resume() {
        director.resume()
        scheduleIdle()
    }

    /// 잠금·절전 등. 진행 중인 연출을 버리고 기본 상태로 돌아간다.
    func interrupt() {
        interrupted = true
        stopIdle()
        hideCard()
        // 들고 있거나 떨어지던 중이면 연출 없이 바로 바닥에 둔다.
        if isCarried {
            scene.endCarry(animated: false)
            stopFall()
            let ground = groundY
            place(origin: CGPoint(x: panel.frame.minX, y: ground),
                  near: CGPoint(x: panel.frame.minX + PetScene.cowRest.x, y: ground + PetScene.cowRest.y))
            saveOrigin()
        }
        drag = nil
        cancelEvent()
        wakeRenderer()
    }

    /// 잠금·절전에서 돌아왔을 때. 멈춰 있던 장면을 풀고 걷기·반응을 다시 예약한다.
    func resumeAfterInterruption() {
        interrupted = false
        wakeRenderer()
        scheduleIdle()
    }

    var windowOrigin: CGPoint { panel.frame.origin }

    /// 대기 중 소의 움직임. 기본은 천천히 걷기.
    enum Movement: String {
        case walk, stay
    }

    var movement: Movement = Movement(rawValue: UserDefaults.standard.string(forKey: movementKey) ?? "") ?? .walk {
        didSet {
            if persistsPreferences { UserDefaults.standard.set(movement.rawValue, forKey: Self.movementKey) }
            stopWalk()
            scheduleWalk()
        }
    }

    /// 반복 검증처럼 소가 제자리에 있어야 할 때 저장값을 바꾸지 않고 걷기를 끈다.
    var walkingSuppressed = false {
        didSet { if walkingSuppressed { stopWalk() } }
    }

    // MARK: 상세 카드

    var isCardVisible: Bool { card.isVisible }

    /// 소를 눌렀을 때의 상태 카드.
    func showHome(_ tab: HomeTab? = nil, anchorTop: CGFloat? = nil) {
        let next = tab ?? selectedTab
        guard let content = cardProvider?(next) else { return }
        if selectedTab != next {
            selectedTab = next
            UserDefaults.standard.set(next.rawValue, forKey: Self.homeTabKey)
        }
        showCard(content, anchorTop: anchorTop)
    }

    /// 소 위쪽에 카드를 띄운다. 화면 밖으로 나가지 않게 맞춘다.
    func showCard(_ content: CardContent, anchorTop: CGFloat? = nil) {
        card.display(content, shortcuts: content.homeTab == .shortcuts ? shortcuts.entries(selectedOnly: true) : [])
        let frame = panel.frame
        var origin = CGPoint(x: frame.minX + PetScene.cowRest.x - CardPanel.width / 2,
                             y: anchorTop.map { $0 - card.frame.height } ?? (frame.minY + PetScene.cardBottom))
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
            origin.x = min(max(origin.x, visible.minX + 4), visible.maxX - CardPanel.width - 4)
            origin.y = max(visible.minY + 4, min(origin.y, visible.maxY - card.frame.height - 4))
        }
        card.setFrameOrigin(origin)
        card.orderFrontRegardless()
        cardDuration = content.duration
        restartCardTimer()
        // 카드가 소를 따라다니지 않으므로 카드가 떠 있는 동안은 걷지 않는다.
        stopWalk()
    }

    func hideCard() {
        cardTimer?.invalidate()
        cardTimer = nil
        guard card.isVisible else { return }
        card.orderOut(nil)
        scheduleWalk()
    }

    private func restartCardTimer() {
        cardTimer?.invalidate()
        guard card.isVisible, !card.frame.contains(NSEvent.mouseLocation) else { return }
        let timer = Timer(timeInterval: cardDuration, repeats: false) { [weak self] _ in self?.hideCard() }
        RunLoop.main.add(timer, forMode: .common)
        cardTimer = timer
    }

    func sceneSnapshot() -> [String: Double] { scene.snapshot() }

    /// 대기 중 꼬리 반응이 예약돼 있는가. 반복 검증에서 잠금·해제 뒤 예약이 살아났는지 본다.
    var isIdleReactionScheduled: Bool { twitchTimer?.isValid == true }

    // MARK: 프레임

    private func renderFrame(now: TimeInterval) {
        lastFrameAt = now
        stepWalk(now: now)
        stepCarry(now: now)
        advanceEvent(now: now)
        // 대기 중에는 렌더링을 멈춰 유휴 CPU를 줄인다.
        if !director.state.isRunningEvent && now >= twitchUntil && walk == nil
            && !isCarried && now >= settleUntil {
            view.isPaused = true
        }
    }

    private func advanceEvent(now: TimeInterval) {
        let wasRunning = director.state.isRunningEvent
        scene.apply(director.tick(now: now), time: now)
        if wasRunning && director.state == .idle {
            updatePassthrough()
            onEventFinished?()
        }
    }

    private func cancelEvent() {
        guard director.state.isRunningEvent else { return }
        director.cancel()
        scene.apply(director.pose, time: CACurrentMediaTime())
        updatePassthrough()
        onEventFinished?()
    }

    private func scheduleEventFinish() {
        finishTimer?.invalidate()
        guard let deadline = director.finishDeadline else { return }
        let delay = max(0, deadline - CACurrentMediaTime())
        let timer = Timer(fire: Date(timeIntervalSinceNow: delay), interval: 0, repeats: false) { [weak self] timer in
            guard let self, self.finishTimer === timer else { return }
            let now = CACurrentMediaTime()
            guard now >= deadline else { self.scheduleEventFinish(); return }
            if now - self.lastFrameAt > 1 {
                NSLog("UFOCow: 연출 종료 복구, 상태=%@ 마지막 프레임 이후 %.1f초",
                      String(describing: self.director.state), now - self.lastFrameAt)
            }
            self.advanceEvent(now: now)
            self.wakeRenderer()
        }
        finishTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func wakeRenderer() {
        view.isPaused = false
        // 잠자기·잠금 등에서 SpriteKit이 장면을 스스로 멈춰 둘 수 있다. 뷰를 풀어도 장면이 멈춰 있으면 직접 푼다.
        if scene.isPaused {
            NSLog("UFOCow: 뷰를 풀었는데도 장면이 일시 정지돼 있어 다시 풉니다.")
            scene.isPaused = false
        }
    }

    private func stateChanged(to state: PetState) {
        if !state.isRunningEvent {
            finishTimer?.invalidate()
            finishTimer = nil
        }
        switch state {
        case .showing:
            if let event = director.currentEvent { scene.showBubble(for: event, image: currentImage) }
        case .leaving:
            scene.hideBubble(animated: true)
        case .idle:
            scene.hideBubble(animated: false)
            currentImage = nil
            scene.setPayload(nil)
            scheduleIdle()
        case .paused:
            scene.hideBubble(animated: false)
            currentImage = nil
            scene.setPayload(nil)
        case .arriving, .abducting, .dropping:
            break
        }
    }

    // MARK: 대기 중 작은 반응

    private func scheduleTwitch() {
        twitchTimer?.invalidate()
        guard director.state == .idle, !interrupted else { return }
        let timer = Timer(timeInterval: Double.random(in: 8...20), repeats: false) { [weak self] _ in
            self?.twitch()
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        twitchTimer = timer
    }

    private func twitch() {
        // 걷는 중 등 지금은 못 하면 건너뛰고 다음 차례를 잡는다. 그냥 돌아가면 반응이 영영 끊긴다.
        guard director.state == .idle, drag == nil, !isCarried, !isTwitching, walk == nil else {
            scheduleTwitch()
            return
        }
        twitchUntil = CACurrentMediaTime() + PetScene.twitchDuration
        scene.playIdleTwitch()
        wakeRenderer()
        scheduleTwitch()
    }

    private func stopTwitch() {
        twitchTimer?.invalidate()
        twitchTimer = nil
        if isTwitching {
            scene.stopIdleTwitch()
            twitchUntil = 0
        }
    }

    private func scheduleIdle() {
        scheduleTwitch()
        scheduleWalk()
    }

    private func stopIdle() {
        stopTwitch()
        stopWalk()
    }

    // MARK: 걷기

    /// 한참 쉬다가 몇 초 걷기를 반복한다. 대기 중이고 카드·드래그가 없을 때만.
    private func scheduleWalk() {
        walkTimer?.invalidate()
        guard movement == .walk, !walkingSuppressed, !interrupted, director.state == .idle, walk == nil else { return }
        let timer = Timer(timeInterval: Double.random(in: 6...18), repeats: false) { [weak self] _ in
            self?.startWalk()
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        walkTimer = timer
    }

    private func startWalk() {
        guard movement == .walk, !walkingSuppressed, director.state == .idle, drag == nil, !isCarried,
              !card.isVisible, !isTwitching, let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else {
            scheduleWalk()
            return
        }
        // 가장자리 가까이면 안쪽으로, 아니면 아무 쪽으로.
        let x = panel.frame.minX + PetScene.cowRest.x
        var direction: CGFloat = Bool.random() ? 1 : -1
        if x - visible.minX < 160 { direction = 1 }
        if visible.maxX - x < 160 { direction = -1 }
        let now = CACurrentMediaTime()
        walk = (direction, now + Double.random(in: 3...8), now, panel.frame.minX)
        scene.setFacing(left: direction < 0)
        scene.startWalkCycle()
        // 천천히 걷는 동안은 초당 30번만 그려도 충분하다. CPU를 아낀다.
        view.preferredFramesPerSecond = 30
        wakeRenderer()
    }

    /// 프레임마다 창을 옆으로 조금씩 옮긴다. 화면 끝에 닿거나 시간이 다 되면 멈춘다.
    private func stepWalk(now: TimeInterval) {
        guard var current = walk else { return }
        guard let visible = (panel.screen ?? NSScreen.main)?.visibleFrame else { stopWalk(); return }
        let dt = min(0.1, now - current.last)
        current.last = now
        current.x += current.direction * Self.walkSpeed * CGFloat(dt)
        walk = current
        let x = current.x + PetScene.cowRest.x
        // 가장자리에 내려놓은 소가 안쪽으로 걷기 시작하는 경우는 허용한다.
        let hitEdge = current.direction < 0 ? x < visible.minX + 60 : x > visible.maxX - 60
        if !hitEdge && current.x.rounded() != panel.frame.minX {
            panel.setFrameOrigin(CGPoint(x: current.x.rounded(), y: panel.frame.minY))
        }
        if hitEdge || now >= current.endsAt { stopWalk(); scheduleWalk() }
    }

    private func stopWalk() {
        walkTimer?.invalidate()
        walkTimer = nil
        guard walk != nil else { return }
        walk = nil
        view.preferredFramesPerSecond = 60
        scene.stopWalkCycle()
        saveOrigin()
    }

    /// 예약이 놓쳐진 경우를 위한 안전망. 대기 중인데 걷기·반응 타이머가 없으면 다시 잡는다.
    private func startIdleWatchdog() {
        let timer = Timer(timeInterval: 20, repeats: true) { [weak self] _ in self?.checkIdleSchedule() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        idleWatchdog = timer
    }

    private func checkIdleSchedule() {
        guard director.state == .idle, !interrupted, drag == nil, !isCarried else { return }
        if let current = walk, CACurrentMediaTime() >= current.endsAt {
            stopWalk()
            wakeRenderer()
        }
        if twitchTimer?.isValid != true && !isTwitching { scheduleTwitch() }
        if walk == nil && walkTimer?.isValid != true && !card.isVisible { scheduleWalk() }
    }

    // MARK: 마우스 통과

    /// 패널 전체가 클릭을 가로채지 않도록, 커서가 소나 말풍선 위에 있을 때만 마우스를 받는다.
    private func startPassthroughTracking() {
        let timer = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
            self?.updatePassthrough()
        }
        timer.tolerance = 0.03
        RunLoop.main.add(timer, forMode: .common)
        passthroughTimer = timer
    }

    private func updatePassthrough() {
        // 놓는 신호를 놓쳐 버튼이 이미 떼어져 있으면 여기서 놓은 것으로 처리한다.
        if let current = drag, NSEvent.pressedMouseButtons & 1 == 0 {
            drag = nil
            if current.moved { release() }
        }
        let interactive: Bool
        if drag != nil {
            interactive = true
        } else {
            let mouse = NSEvent.mouseLocation
            let local = panel.convertPoint(fromScreen: mouse)
            interactive = panel.frame.contains(mouse) && scene.isInteractive(at: scene.convertPoint(fromView: local))
        }
        if panel.ignoresMouseEvents == interactive {
            panel.ignoresMouseEvents = !interactive
        }
    }

    // MARK: 클릭과 드래그

    func mouseDown(at mouse: CGPoint) {
        // 떨어지는 중에 잡으면 그 자리에서 다시 들린다.
        let caught = fall != nil
        stopFall()
        // 걷는 중이면 멈춘 뒤 잡아야 드래그 기준점이 어긋나지 않는다.
        stopWalk()
        drag = (mouse, panel.frame.origin, caught)
    }

    func mouseDragged(to mouse: CGPoint) {
        // 드래그는 대기 중에만 허용한다.
        guard var current = drag, director.state == .idle || director.state == .paused else { return }
        let dx = mouse.x - current.mouseStart.x
        let dy = mouse.y - current.mouseStart.y
        if !current.moved && hypot(dx, dy) < 3 { return }
        if !current.moved {
            stopIdle()
            hideCard()
            scene.startCarry()
            carry = (0, 0, 0, mouse.x, CACurrentMediaTime())
            carryLastFrame = nil
            wakeRenderer()
        }
        current.moved = true
        drag = current
        move(origin: CGPoint(x: current.originStart.x + dx, y: current.originStart.y + dy), near: mouse)

        // 마우스 가로 속도. 흔들림은 프레임마다 stepCarry가 계산한다.
        let now = CACurrentMediaTime()
        let dt = now - carry.lastTime
        if dt > 0.004 {
            let measured = (mouse.x - carry.lastX) / CGFloat(dt)
            carry.velocity = carry.velocity * 0.5 + measured * 0.5
            carry.lastX = mouse.x
            carry.lastTime = now
        }
    }

    /// 지금 화면에서 소가 서는 창 y.
    private var groundY: CGFloat {
        let anchor = CGPoint(x: panel.frame.minX + PetScene.cowRest.x, y: panel.frame.minY + PetScene.cowRest.y)
        let screen = NSScreen.screens.first { $0.frame.contains(anchor) } ?? panel.screen ?? NSScreen.main
        return (screen?.visibleFrame.minY ?? 0) + Self.groundInset
    }

    /// 점점 빨라지며 떨어진다. 버둥거림과 흔들림은 착지할 때까지 이어진다.
    private func stepFall(now: TimeInterval) {
        guard var current = fall else { return }
        let dt = CGFloat(min(0.05, max(0, now - current.last)))
        current.last = now
        current.speed += Self.gravity * dt
        current.y -= current.speed * dt
        let ground = groundY
        if current.y <= ground {
            stopFall()
            place(origin: CGPoint(x: panel.frame.minX, y: ground), near: CGPoint(x: panel.frame.minX, y: ground))
            land()
            return
        }
        fall = current
        move(origin: CGPoint(x: panel.frame.minX, y: current.y.rounded()),
              near: CGPoint(x: panel.frame.minX + PetScene.cowRest.x, y: current.y + PetScene.cowRest.y))
    }

    private func stopFall() {
        fallTimer?.invalidate()
        fallTimer = nil
        fall = nil
    }

    /// 들고 있던 소를 놓는다. 바닥 위면 떨어뜨리고, 이미 바닥이면 바로 착지.
    private func release() {
        let y = panel.frame.minY
        guard y - groundY > 2 else { return land() }
        fall = (0, y, CACurrentMediaTime())
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.stepFall(now: CACurrentMediaTime())
        }
        RunLoop.main.add(timer, forMode: .common)
        fallTimer = timer
        wakeRenderer()
    }

    /// 착지: 찌그러졌다 복구하고, UFO는 잠시 뒤에야 올 수 있다.
    private func land() {
        scene.endCarry(animated: true)
        let now = CACurrentMediaTime()
        settleUntil = now + 0.5
        quietUntil = now + Self.afterDropQuiet
        wakeRenderer()
        clampToScreens()
        saveOrigin()
        scheduleIdle()
    }

    /// 들려 있는 소를 매달린 추처럼 흔든다. 움직이는 반대쪽으로 기울고, 멈추면 몇 번 흔들리다 선다.
    private func stepCarry(now: TimeInterval) {
        guard isCarried else { return }
        let dt = CGFloat(min(0.05, max(0, now - (carryLastFrame ?? now))))
        carryLastFrame = now
        // 마우스가 멈추면 속도를 빠르게 잊는다.
        if now - carry.lastTime > 0.06 { carry.velocity *= CGFloat(exp(-12 * Double(dt))) }
        let target = max(-0.55, min(0.55, carry.velocity * 0.0018))
        carry.spin += (70 * (target - carry.angle) - 7 * carry.spin) * dt
        carry.angle += carry.spin * dt
        scene.setCarryTilt(carry.angle)
    }

    func mouseUp() {
        guard let current = drag else { return }
        drag = nil
        if current.moved {
            release()
            return
        }
        switch director.state {
        case .showing:
            // 말풍선을 누르면 닫고, 사실·사진이 있는 배달이면 상세 카드를 연다.
            let record = director.currentEvent?.recordID
            director.dismiss(now: CACurrentMediaTime())
            scheduleEventFinish()
            wakeRenderer()
            if let record { onOpenRecord?(record) }
        case .idle, .paused:
            // 소를 누르면 상태 카드를 열고, 다시 누르면 닫는다.
            if isCardVisible {
                hideCard()
            } else {
                showHome()
                twitch()
            }
        default:
            break
        }
    }

    func rightMouseDown(_ event: NSEvent, in view: NSView) {
        guard let menu = contextMenuProvider?() else { return }
        NSMenu.popUpContextMenu(menu, with: event, for: view)
    }

    // MARK: 화면 경계

    @objc private func screensChanged() {
        clampToScreens()
    }

    private func defaultOrigin() -> CGPoint {
        let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame
            ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        return CGPoint(x: visible.maxX - PetScene.minimumSize.width - 40, y: visible.minY + 4)
    }

    /// 소가 어느 화면의 보이는 영역 안에 남도록 창 위치를 고치고,
    /// UFO가 화면 위쪽 끝에 뜨도록 창 높이를 그 화면의 위쪽 끝까지 늘린다.
    private func clampToScreens() {
        let rest = PetScene.cowRest
        place(origin: panel.frame.origin, near: CGPoint(x: panel.frame.minX + rest.x, y: panel.frame.minY + rest.y))
    }

    /// 창을 origin에 두되 소가 화면 안에 남게 맞추고, 창 높이는 그 화면의 위쪽 끝까지로 맞춘다.
    /// 소 위로 UFO 자리(최소 높이)가 필요하므로, 서 있는 소는 화면 맨 위 근처에 두지 않는다.
    private func place(origin target: CGPoint, near point: CGPoint) {
        let rest = PetScene.cowRest
        let minimum = PetScene.minimumSize
        var anchor = CGPoint(x: target.x + rest.x, y: target.y + rest.y)
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        anchor.x = min(max(anchor.x, visible.minX + 40), visible.maxX - 40)
        anchor.y = min(max(anchor.y, visible.minY + 50), visible.maxY - (minimum.height - rest.y))
        let origin = CGPoint(x: anchor.x - rest.x, y: anchor.y - rest.y)
        let frame = CGRect(x: origin.x, y: origin.y, width: minimum.width, height: visible.maxY - origin.y)
        if panel.frame != frame {
            panel.setFrame(frame, display: true)
        }
    }

    /// 들고 있거나 떨어지는 동안에는 창 크기를 바꾸지 않고 위치만 옮긴다.
    /// 매 순간 크기를 바꾸면 SpriteKit 그림이 새로 그려지기 전에 눌린 채로 보인다. 크기는 착지 때 맞춘다.
    private func move(origin target: CGPoint, near point: CGPoint) {
        let rest = PetScene.cowRest
        let screen = NSScreen.screens.first { $0.frame.contains(point) } ?? NSScreen.main ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else { return }
        var anchor = CGPoint(x: target.x + rest.x, y: target.y + rest.y)
        anchor.x = min(max(anchor.x, visible.minX + 40), visible.maxX - 40)
        // 소 몸이 화면 위로 사라지지 않을 만큼만 올라간다.
        anchor.y = min(max(anchor.y, visible.minY + 50), visible.maxY - 40)
        let origin = CGPoint(x: anchor.x - rest.x, y: anchor.y - rest.y)
        if panel.frame.origin != origin { panel.setFrameOrigin(origin) }
    }

    private func savedOrigin() -> CGPoint? {
        guard let values = UserDefaults.standard.array(forKey: Self.originKey) as? [Double],
              values.count == 2 else { return nil }
        return CGPoint(x: values[0], y: values[1])
    }

    private func saveOrigin() {
        guard persistsPreferences else { return }
        let origin = panel.frame.origin
        UserDefaults.standard.set([Double(origin.x), Double(origin.y)], forKey: Self.originKey)
    }
}
