import AppKit

@main
enum UFOCowMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let controller = PetController()
    private lazy var coordinator = PetCoordinator(controller: controller)
    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()
    /// 컨트롤러는 SoakRun을 약하게 참조하므로 여기서 붙잡아 둔다.
    private var soakRun: SoakRun?

    private static let introShownKey = "didShowIntro"

    func applicationDidFinishLaunching(_ notification: Notification) {
        setUpStatusItem()
        controller.contextMenuProvider = { [weak self] in self?.makeMenu(includeHeader: false) ?? NSMenu() }
        controller.show()
        observeSystemInterruptions()

        if let count = Self.soakCount() {
            let run = SoakRun(controller: controller, count: count)
            soakRun = run
            run.start()
            return
        }
        coordinator.start()
        if !UserDefaults.standard.bool(forKey: Self.introShownKey) {
            // 첫 실행에 한 번, 무음으로 소개 동작을 보여 준다.
            UserDefaults.standard.set(true, forKey: Self.introShownKey)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.coordinator.deliverNow(.tmi)
            }
        }
    }

    // MARK: 메뉴 막대

    private func setUpStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let image = NSImage(systemSymbolName: "antenna.radiowaves.left.and.right",
                               accessibilityDescription: "UFO Cow") {
            image.isTemplate = true
            item.button?.image = image
        } else {
            item.button?.title = "UFO"
        }
        statusMenu.delegate = self
        item.menu = statusMenu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        menu.removeAllItems()
        for item in makeMenu(includeHeader: true).items {
            item.menu?.removeItem(item)
            menu.addItem(item)
        }
    }

    private func makeMenu(includeHeader: Bool) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if includeHeader {
            let title = NSMenuItem(title: "UFO Cow · 단계 C", action: nil, keyEquivalent: "")
            title.isEnabled = false
            menu.addItem(title)
            let note = NSMenuItem(title: "임시 그림 · TMI \(coordinator.tmiItems.count)개 (목표 50)",
                                  action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
            menu.addItem(.separator())
        }

        let status = NSMenuItem(title: "내 상태 보기", action: #selector(showStatus), keyEquivalent: "")
        status.target = self
        status.isEnabled = controller.canFetch
        menu.addItem(status)

        let fetch = NSMenuItem(title: "지금 하나 가져와", action: #selector(fetchNow), keyEquivalent: "")
        fetch.target = self
        fetch.isEnabled = controller.canPlayManually
        menu.addItem(fetch)

        let pick = NSMenuItem(title: "골라서 가져오기 (확인용)", action: nil, keyEquivalent: "")
        let pickMenu = NSMenu()
        pickMenu.autoenablesItems = false
        let kinds: [(String, RandomKind, Bool)] = [("TMI", .tmi, true),
                                                   ("사진", .photo, coordinator.photos.hasReadyPhoto),
                                                   ("납치 실패 (헛짓)", .nonsense, true)]
        for (i, (name, _, available)) in kinds.enumerated() {
            let item = NSMenuItem(title: name, action: #selector(deliverKind(_:)), keyEquivalent: "")
            item.target = self
            item.tag = i
            item.isEnabled = controller.canPlayManually && available
            pickMenu.addItem(item)
        }
        pickMenu.addItem(.separator())
        let previews: [(String, AlertKind)] = [("알림 미리보기: 배터리 부족", .batteryLow),
                                               ("알림 미리보기: 배터리 매우 부족", .batteryCritical),
                                               ("알림 미리보기: 디스크 부족", .diskLow),
                                               ("알림 미리보기: CPU 높음 (조용한 알림)", .cpuHigh)]
        for (name, kind) in previews {
            let item = NSMenuItem(title: name, action: #selector(previewAlert(_:)), keyEquivalent: "")
            item.target = self
            item.tag = kind.rawValue
            item.isEnabled = controller.canPlayManually
            pickMenu.addItem(item)
        }
        pick.submenu = pickMenu
        menu.addItem(pick)

        menu.addItem(.separator())
        let photoStatus = NSMenuItem(title: coordinator.photoStatusText, action: nil, keyEquivalent: "")
        photoStatus.isEnabled = false
        menu.addItem(photoStatus)
        let choose = NSMenuItem(title: "사진 폴더 고르기…", action: #selector(choosePhotoFolder), keyEquivalent: "")
        choose.target = self
        menu.addItem(choose)
        if coordinator.photos.status != .off {
            let clear = NSMenuItem(title: "사진 폴더 해제", action: #selector(clearPhotoFolder), keyEquivalent: "")
            clear.target = self
            menu.addItem(clear)
        }
        let excludedCount = coordinator.photos.excluded.count
        if excludedCount > 0 {
            let reset = NSMenuItem(title: "다시 안 보기 목록 비우기 (\(excludedCount)장)",
                                   action: #selector(resetExclusions), keyEquivalent: "")
            reset.target = self
            menu.addItem(reset)
        }

        menu.addItem(.separator())
        let moveMenu = NSMenu()
        let moves: [(String, PetController.Movement)] = [("천천히 걷기 (기본)", .walk), ("제자리에 멈춤", .stay)]
        for (name, movement) in moves {
            let item = NSMenuItem(title: name, action: #selector(setMovement(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = movement.rawValue
            item.state = controller.movement == movement ? .on : .off
            moveMenu.addItem(item)
        }
        let move = NSMenuItem(title: "소 움직임", action: nil, keyEquivalent: "")
        move.submenu = moveMenu
        menu.addItem(move)

        let pauseTitle = controller.isPaused ? "다시 깨우기" : "잠시 조용히 (자동 방문·알림 멈춤)"
        let pause = NSMenuItem(title: pauseTitle, action: #selector(togglePause), keyEquivalent: "")
        pause.target = self
        menu.addItem(pause)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "UFO Cow 종료", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)
        return menu
    }

    @objc private func fetchNow() { coordinator.deliverNow() }

    @objc private func deliverKind(_ sender: NSMenuItem) {
        let kinds: [RandomKind] = [.tmi, .photo, .nonsense]
        coordinator.deliverNow(kinds[sender.tag])
    }

    /// 폴더를 고르는 창은 사용자가 직접 연 것이므로 이때만 앱을 앞으로 가져온다.
    @objc private func choosePhotoFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "이 폴더에서 발굴"
        panel.message = "사진을 꺼내 올 폴더를 고르세요. 하위 폴더까지 읽기만 하고 원본은 바꾸지 않습니다."
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            coordinator.choosePhotoFolder(url)
        }
    }

    @objc private func setMovement(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String, let movement = PetController.Movement(rawValue: raw) {
            controller.movement = movement
        }
    }

    @objc private func clearPhotoFolder() { coordinator.clearPhotoFolder() }

    @objc private func resetExclusions() { coordinator.resetPhotoExclusions() }

    @objc private func showStatus() { controller.showHome(.status) }

    @objc private func previewAlert(_ sender: NSMenuItem) {
        if let kind = AlertKind(rawValue: sender.tag) { coordinator.previewAlert(kind) }
    }

    @objc private func togglePause() {
        controller.isPaused ? coordinator.resume() : coordinator.pause()
    }

    @objc private func quit() {
        controller.interrupt()
        NSApp.terminate(nil)
    }

    // MARK: 잠금·절전

    /// 멈춤 알림 → 그 멈춤을 푸는 알림. 멈춤 알림 이름을 보류 사유로 쓴다.
    private static let interruptionPairs: [(stop: Notification.Name, resume: Notification.Name)] = [
        (NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification),
        (NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification),
        (NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification),
    ]
    private static let screenLocked = Notification.Name("com.apple.screenIsLocked")
    private static let screenUnlocked = Notification.Name("com.apple.screenIsUnlocked")

    private func observeSystemInterruptions() {
        let workspace = NSWorkspace.shared.notificationCenter
        for pair in Self.interruptionPairs {
            workspace.addObserver(self, selector: #selector(systemInterrupted(_:)), name: pair.stop, object: nil)
            workspace.addObserver(self, selector: #selector(systemResumed(_:)), name: pair.resume, object: nil)
        }
        let distributed = DistributedNotificationCenter.default()
        distributed.addObserver(self, selector: #selector(systemInterrupted(_:)), name: Self.screenLocked, object: nil)
        distributed.addObserver(self, selector: #selector(systemResumed(_:)), name: Self.screenUnlocked, object: nil)
    }

    @objc private func systemInterrupted(_ notification: Notification) {
        coordinator.suspend(reason: notification.name.rawValue)
    }

    @objc private func systemResumed(_ notification: Notification) {
        let stop = notification.name == Self.screenUnlocked
            ? Self.screenLocked
            : Self.interruptionPairs.first { $0.resume == notification.name }?.stop
        if let stop { coordinator.wake(reason: stop.rawValue) }
    }

    // MARK: 반복 검증 모드

    /// `--soak N`: 데모를 N회 연속 재생하고 매번 노드 값이 처음과 같은지 확인한 뒤 종료한다.
    private static func soakCount() -> Int? {
        let args = CommandLine.arguments
        guard let index = args.firstIndex(of: "--soak") else { return nil }
        let next = args.index(after: index)
        return next < args.endIndex ? Int(args[next]) ?? 20 : 20
    }
}

/// 실제 화면 루프에서 연속 재생 후 각도·크기·위치가 누적해서 틀어지지 않는지 확인한다.
final class SoakRun {
    private let controller: PetController
    private let total: Int
    private var completed = 0
    private var baseline: [String: Double] = [:]
    private var baselineOrigin = CGPoint.zero
    private var failures = 0

    init(controller: PetController, count: Int) {
        self.controller = controller
        self.total = count
    }

    func start() {
        controller.director.choreography.timing.showMax = 0.3
        controller.persistsPreferences = false
        controller.walkingSuppressed = true
        controller.onEventFinished = { [weak self] in self?.check() }
        log("soak: \(total)회 시작 (표시 0.3초, 도입 시간은 창 높이에 따라 다름)")
        // 창 높이를 화면에 맞춘 뒤 첫 프레임이 그려진 다음의 값을 기준으로 삼는다.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [self] in
            baseline = controller.sceneSnapshot()
            baselineOrigin = controller.windowOrigin
            next()
        }
    }

    private func next() {
        if !controller.fetchNow() {
            log("soak: 시작 거절됨 — 상태가 대기가 아님")
            failures += 1
            finish()
        }
    }

    private func check() {
        completed += 1
        let now = controller.sceneSnapshot()
        let drifted = baseline.keys.sorted().filter { baseline[$0] != now[$0] }
        let originMoved = controller.windowOrigin != baselineOrigin
        if drifted.isEmpty && !originMoved {
            log("soak \(completed)/\(total): 기본값과 동일")
        } else {
            failures += 1
            let detail = drifted.map { "\($0) \(baseline[$0] ?? .nan) → \(now[$0] ?? .nan)" }
            log("soak \(completed)/\(total): 틀어짐 \(detail) 창 이동=\(originMoved)")
        }
        if completed < total {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [self] in next() }
        } else {
            checkInterruption()
        }
    }

    /// 잠금·해제를 흉내 내, 돌아온 뒤 대기 중 반응이 다시 예약되는지 확인한다.
    private func checkInterruption() {
        controller.interrupt()
        let silenced = !controller.isIdleReactionScheduled
        controller.resumeAfterInterruption()
        if silenced && controller.isIdleReactionScheduled {
            log("soak 잠금·해제: 대기 중 반응이 다시 예약됨")
        } else {
            failures += 1
            log("soak 잠금·해제: 실패 (중단 중 멈춤=\(silenced), 해제 후 예약=\(controller.isIdleReactionScheduled))")
        }
        checkFrameLoss(phases: [.arriving, .showing, .leaving])
    }

    private func fail(_ message: String) {
        log("soak 실패: " + message)
        failures += 1
        finish()
    }

    private func checkFrameLoss(phases: ArraySlice<PetState>) {
        guard let phase = phases.first else { checkWalking(); return }
        controller.suppressFramesFrom = phase
        var completions = 0
        controller.onEventFinished = { [weak self] in
            guard let self else { return }
            completions += 1
            guard completions == 1, self.controller.framesSuppressed,
                  self.controller.canFetch, self.controller.isIdleReactionScheduled,
                  self.controller.sceneSnapshot() == self.baseline else {
                return self.fail("프레임 중단 뒤 복구 실패: " + String(describing: phase))
            }
            self.controller.suppressFramesFrom = nil
            // 실제 입력과 같은 핸들러로 들어 올렸다가 놓는다.
            let origin = self.controller.windowOrigin
            let mouse = CGPoint(x: origin.x + PetScene.cowRest.x, y: origin.y + PetScene.cowRest.y)
            self.controller.mouseDown(at: mouse)
            self.controller.mouseDragged(to: CGPoint(x: mouse.x, y: mouse.y + 32))
            let lifted = self.controller.windowOrigin.y
            self.controller.mouseUp()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                guard lifted > origin.y, self.controller.windowOrigin.y < lifted,
                      self.controller.canFetch, completions == 1 else {
                    return self.fail("드래그·착지 또는 완료 횟수 오류")
                }
                self.checkFrameLoss(phases: phases.dropFirst())
            }
        }
        guard controller.fetchNow(), let deadline = controller.director.finishDeadline else {
            return fail("프레임 중단 검증 시작 실패")
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, deadline - CACurrentMediaTime()) + 2) {
            if completions == 0 { self.fail("프레임 없이 연출 종료 시간 초과") }
        }
    }

    private func checkWalking() {
        controller.walkingSuppressed = false
        controller.movement = .walk
        let origin = controller.windowOrigin
        let deadline = CACurrentMediaTime() + 60
        let timer = Timer(timeInterval: 0.1, repeats: true) { [self] timer in
            let tail = controller.sceneSnapshot()["cowTail.rotation"] ?? 0
            if controller.windowOrigin.x != origin.x && abs(tail) > 0.001 {
                timer.invalidate()
                log("soak: 세 단계 프레임 중단 뒤 드래그·착지·걷기·꼬리 움직임 확인")
                finish()
            } else if CACurrentMediaTime() >= deadline {
                fail("복구 뒤 걷기 또는 꼬리 움직임 시간 초과")
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

    private func finish() {
        log("soak 결과: \(completed)회 중 실패 \(failures)회")
        exit(failures == 0 && completed == total ? 0 : 1)
    }

    private func log(_ message: String) {
        print(message)
        fflush(stdout)
    }
}
