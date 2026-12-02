import AppKit

/// 측정·스케줄러·내용(TMI·사진)·기록·펫을 잇는다. 10초마다 측정하고, 펫이 대기 중이면 배달 하나를 시작한다.
final class PetCoordinator {
    static let tickInterval: TimeInterval = 10
    private static let countsKey = "dailyCounts"
    private static let tmiBagKey = "tmiBag"
    private static let logKey = "deliveryLog"

    let controller: PetController
    let monitor = SystemMonitor()
    let scheduler: EventScheduler
    let photos = PhotoLibrary()
    let tmiItems: [TMIItem]
    private var tmiBag: ShuffleBag<String>
    private(set) var log: DeliveryLog
    /// 방금 배달한 사진의 썸네일. 상세 카드에서 다시 읽지 않도록 몇 장만 들고 있는다.
    private var recentImages: [(id: UUID, image: CGImage)] = []
    /// 지금 떠 있는 상세 카드의 기록. 늦게 온 썸네일이 다른 카드를 덮어쓰지 않게 확인한다.
    private var shownRecordID: UUID?
    private var timer: Timer?
    /// 잠금·절전 등 보류 사유. 모두 풀려야 다시 예약한다.
    private var suspendReasons: Set<String> = []

    private static let timeFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    init(controller: PetController) {
        self.controller = controller
        let saved = UserDefaults.standard.data(forKey: Self.countsKey)
            .flatMap { try? JSONDecoder().decode(DailyCounts.self, from: $0) }
        scheduler = EventScheduler(now: Date(), counts: saved)
        let defaults = UserDefaults.standard
        tmiItems = Bundle.main.url(forResource: "tmi", withExtension: "json", subdirectory: "TMI")
            .flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? TMILibrary.decode($0) } ?? []
        if tmiItems.isEmpty { NSLog("UFOCow: TMI 묶음을 읽지 못해 TMI 대신 헛짓을 보냅니다.") }
        tmiBag = defaults.data(forKey: Self.tmiBagKey)
            .flatMap { try? JSONDecoder().decode(ShuffleBag<String>.self, from: $0) } ?? ShuffleBag()
        log = defaults.data(forKey: Self.logKey)
            .flatMap { try? JSONDecoder().decode(DeliveryLog.self, from: $0) } ?? DeliveryLog()
    }

    func start() {
        monitor.onPowerChange = { [weak self] in self?.tick(sample: false) }
        monitor.start()
        photos.restore()
        controller.onEventFinished = { [weak self] in self?.scheduler.eventFinished(now: Date()) }
        controller.cardProvider = { [weak self] tab in
            self?.shownRecordID = nil
            if tab == .status, let self { return self.statusCard() }
            return CardContent(title: tab.title, homeTab: tab)
        }
        controller.onOpenRecord = { [weak self] id in self?.showRecord(id) }

        let timer = Timer(timeInterval: Self.tickInterval, repeats: true) { [weak self] _ in
            self?.tick(sample: true)
        }
        timer.tolerance = 2
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        tick(sample: true)
    }

    // MARK: 일시 정지·잠금·절전

    func pause() {
        scheduler.hold()
        controller.pause()
    }

    func resume() {
        controller.resume()
        if suspendReasons.isEmpty { scheduler.release(now: Date()) }
    }

    /// 진행 중인 연출을 버리고 모든 이벤트를 보류한다. 놓친 이벤트는 쌓지 않는다.
    func suspend(reason: String) {
        suspendReasons.insert(reason)
        scheduler.hold()
        controller.interrupt()
    }

    /// 보류 사유가 모두 풀리면 측정을 새로 시작하고 랜덤 시간을 지금부터 다시 잡는다.
    func wake(reason: String) {
        guard suspendReasons.remove(reason) != nil, suspendReasons.isEmpty else { return }
        controller.resumeAfterInterruption()
        monitor.resetAfterWake()
        photos.rescan()
        if !controller.isPaused { scheduler.release(now: Date()) }
    }

    // MARK: 직접 재생

    /// 지금 하나 가져와. 자동 방문과 같은 비율로 고르지만 하루 횟수에는 넣지 않는다.
    func deliverNow() {
        deliver(scheduler.randomKind(photosAvailable: photos.hasReadyPhoto), now: Date(), manual: true)
    }

    /// 종류를 골라 가져오기 (확인용). 진짜 내용이며 기록에 남는다.
    func deliverNow(_ kind: RandomKind) {
        deliver(kind, now: Date(), manual: true)
    }

    /// 메뉴의 알림 미리보기. 실제 판정과 횟수·기록에 영향을 주지 않으며 테스트 문구로 표시한다.
    func previewAlert(_ kind: AlertKind) {
        let now = Date()
        var fake = SystemSnapshot()
        fake.cpu = Measured(value: 0.91, at: now)
        fake.disk = Measured(value: DiskSpace(availableBytes: 8_200_000_000, totalBytes: 494_000_000_000), at: now)
        let percent = kind == .batteryCritical ? 8.0 : 18.0
        fake.battery = .reading(Measured(value: BatteryReading(percent: percent, isCharging: false,
                                                               onExternalPower: false), at: now))
        var event = EventContent.alert(kind, snapshot: fake, now: now, isTestContent: true)
        if kind != .cpuHigh { event.act = .alert(calm: false) }
        controller.playNow(event)
    }

    // MARK: 사진 폴더

    func choosePhotoFolder(_ url: URL) { photos.choose(url) }
    func clearPhotoFolder() { photos.clear() }
    func resetPhotoExclusions() { photos.resetExclusions() }

    var photoStatusText: String {
        let name = photos.folderName ?? ""
        switch photos.status {
        case .off: return "사진 폴더: 고르지 않음"
        case .scanning: return "사진 폴더: \(name) · 읽는 중"
        case .ready(let count): return "사진 폴더: \(name) · \(count)장"
        case .empty: return "사진 폴더: \(name) · 읽을 사진 없음"
        case .noAccess: return "사진 폴더: \(name) · 열 수 없음, 다시 골라 주세요"
        }
    }

    // MARK: 주기 작업

    private func tick(sample: Bool) {
        guard suspendReasons.isEmpty else { return }
        let now = Date()
        if sample { monitor.refresh(now: now) }
        guard let delivery = scheduler.next(now: now, snapshot: monitor.snapshot, petIsIdle: controller.canAutoFetch,
                                            photosAvailable: photos.hasReadyPhoto) else { return }
        saveCounts()
        switch delivery {
        case .random(let kind):
            deliver(kind, now: now, manual: false)
        case .alert(let kind):
            var event = EventContent.alert(kind, snapshot: monitor.snapshot, now: now)
            let entry = DeliveryRecord(date: now, kind: .alert, line: event.line)
            event.recordID = entry.id
            if controller.fetchNow(event) { remember(entry) }
        }
    }

    /// 랜덤 배달 하나를 만들어 시작한다. 사진이 준비되지 않았으면 TMI, TMI가 없으면 헛짓으로 대신한다.
    private func deliver(_ kind: RandomKind, now: Date, manual: Bool) {
        var event: PetEvent
        var image: CGImage?
        var recordKind = DeliveryRecord.Kind.nonsense
        var tmiID: String?
        var photoPath: String?

        if kind == .photo, let photo = photos.take() {
            event = EventContent.photo()
            image = photo.image
            recordKind = .photo
            photoPath = photo.path
        } else if kind != .nonsense, let item = drawTMI() {
            event = EventContent.tmi(item)
            recordKind = .tmi
            tmiID = item.id
        } else {
            event = EventContent.nonsense(pick: { Int.random(in: 0..<$0) })
        }

        // 실제로 시작한 배달만 기록에 남긴다.
        let entry = DeliveryRecord(date: now, kind: recordKind, line: event.line, tmiID: tmiID, photoPath: photoPath)
        event.recordID = entry.id
        let started = manual ? controller.playNow(event, image: image) : controller.fetchNow(event, image: image)
        guard started else { return }
        remember(entry)
        if let image {
            recentImages.insert((entry.id, image), at: 0)
            recentImages = Array(recentImages.prefix(3))
        }
    }

    private func drawTMI() -> TMIItem? {
        guard let id = tmiBag.draw(from: tmiItems.map(\.id), pick: { Int.random(in: 0..<$0) }) else { return nil }
        if let data = try? JSONEncoder().encode(tmiBag) { UserDefaults.standard.set(data, forKey: Self.tmiBagKey) }
        return tmiItems.first { $0.id == id }
    }

    private func remember(_ entry: DeliveryRecord) {
        log.add(entry)
        if let data = try? JSONEncoder().encode(log) { UserDefaults.standard.set(data, forKey: Self.logKey) }
    }

    private func saveCounts() {
        guard let data = try? JSONEncoder().encode(scheduler.counts) else { return }
        UserDefaults.standard.set(data, forKey: Self.countsKey)
    }

    // MARK: 상태 카드

    private static let okColor = Broadcast.neon
    private static let warnColor = Broadcast.amber
    private static let badColor = Broadcast.red

    /// 소를 눌렀을 때의 카드. 실측값만 아이콘·숫자·그래프로 보여 준다.
    private func statusCard() -> CardContent {
        let now = Date()
        let snapshot = monitor.snapshot
        let rules = AlertRules()
        var gauges: [CardContent.Gauge] = []

        // CPU: 최근 5분 흐름
        if let cpu = snapshot.freshCPU(at: now) {
            let color = cpu.value > rules.cpuHigh ? Self.badColor
                : cpu.value > rules.cpuCalm ? Self.warnColor : Self.okColor
            gauges.append(.init(symbol: "cpu", title: "CPU", value: EventContent.percent(cpu.value),
                                detail: "최근 5분", graph: .spark(monitor.cpuHistory, color)))
        } else {
            gauges.append(.init(symbol: "cpu", title: "CPU", value: "측정 중",
                                detail: snapshot.cpu.map { "측정값 오래됨 · \(time($0.at))" } ?? "10초 뒤에 첫 값이 나와"))
        }

        // 디스크: 사용한 만큼 채운 막대
        if let disk = snapshot.disk?.value {
            let used = 1 - disk.availableFraction
            let low = disk.availableGB < rules.diskMinGB || disk.availableFraction < rules.diskMinFraction
            let stale = snapshot.freshDisk(at: now) == nil ? " · 오래됨" : ""
            gauges.append(.init(symbol: "internaldrive", title: "저장 공간",
                                value: EventContent.percent(used), caption: "사용",
                                detail: "\(EventContent.gb(disk.availableGB)) 남음 / \(EventContent.gb(disk.totalGB))\(stale)",
                                graph: .bar(used, low ? Self.badColor : Self.okColor)))
        } else {
            gauges.append(.init(symbol: "internaldrive", title: "저장 공간", value: "읽기 실패"))
        }

        // 배터리: 없는 맥에서는 숨긴다
        switch snapshot.battery {
        case .absent:
            break
        case .unreadable:
            gauges.append(.init(symbol: "battery.0", title: "배터리", value: "읽기 실패"))
        case .reading(let battery):
            let b = battery.value
            let level = b.percent / 100
            let power = b.isCharging ? "충전 중" : (b.onExternalPower ? "전원 연결됨" : "배터리 사용 중")
            let color = b.percent <= rules.batteryCriticalPercent ? Self.badColor
                : b.percent <= rules.batteryLowPercent ? Self.warnColor : Self.okColor
            gauges.append(.init(symbol: Self.batterySymbol(b), title: "배터리", value: EventContent.percent(level),
                                detail: power, graph: .bar(level, color)))
        }

        // 측정 시각은 줄마다 적지 않고 머리글에 한 번만 적는다. CPU는 10초마다 새로 잰다.
        let measuredAt = snapshot.cpu?.at ?? now
        return CardContent(title: HomeTab.status.title, homeTab: .status, subtitle: "\(time(measuredAt)) 실측", gauges: gauges)
    }

    private static func batterySymbol(_ battery: BatteryReading) -> String {
        if battery.isCharging { return "battery.100.bolt" }
        switch battery.percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }

    // MARK: 배달 상세

    /// 최근 기록 한 건의 상세 카드. 사진은 파일이 사라졌으면 읽을 수 없음으로 표시한다.
    func showRecord(_ id: UUID) {
        guard let record = log.record(id) else { return }
        shownRecordID = id
        let close = CardContent.Action(title: "닫기") { [weak self] in self?.controller.hideCard() }
        let when = "\(Self.dayFormat.string(from: record.date)) 배달"

        switch record.kind {
        case .tmi:
            let item = tmiItems.first { $0.id == record.tmiID }
            var content = CardContent(title: "TMI", subtitle: "Fact file · 출처 확인", duration: 15)
            content.lines = [record.line]
            if let item {
                content.lines.append("출처: \(item.sourceHost) · \(item.verifiedAt) 확인")
                content.buttons = [CardContent.Action(title: "출처 열기") {
                    if let url = URL(string: item.sourceURL) { NSWorkspace.shared.open(url) }
                }, close]
            } else {
                content.buttons = [close]
            }
            content.lines.append(when)
            controller.showCard(content)

        case .photo:
            guard let path = record.photoPath else { return }
            let url = URL(fileURLWithPath: path)
            var content = CardContent(title: "발굴한 사진", subtitle: "Excavated from your drive", duration: 20)
            content.lines = [url.lastPathComponent, Self.shortFolder(of: url), when]
            guard FileManager.default.fileExists(atPath: path) else {
                content.lines.insert("읽을 수 없음: 옮겨졌거나 지워진 사진", at: 0)
                content.buttons = [close]
                controller.showCard(content)
                return
            }
            content.buttons = [
                CardContent.Action(title: "다시 묻어") { [weak self] in self?.controller.hideCard() },
                CardContent.Action(title: "다시 안 보기") { [weak self] in
                    self?.photos.exclude(path)
                    self?.controller.hideCard()
                },
                CardContent.Action(title: "원본 열기") { NSWorkspace.shared.open(url) },
            ]
            if let cached = recentImages.first(where: { $0.id == id }) {
                content.image = cached.image
                controller.showCard(content)
            } else {
                // 오래된 기록은 썸네일을 다시 만든다. 그동안 글자만 먼저 보여 준다.
                controller.showCard(content)
                photos.thumbnail(for: path) { [weak self] image in
                    guard let self, let image, self.controller.isCardVisible, self.shownRecordID == id else { return }
                    content.image = image
                    self.controller.showCard(content)
                }
            }

        case .alert, .nonsense:
            var content = CardContent(title: record.kind == .alert ? "상태 알림" : "헛짓 기록",
                                      subtitle: record.kind == .alert ? "Alert" : "Nothing found")
            content.lines = [record.line, when]
            content.buttons = [close]
            controller.showCard(content)
        }
    }

    /// 홈 폴더는 ~로 줄여 보여 준다.
    private static func shortFolder(of url: URL) -> String {
        let folder = url.deletingLastPathComponent().path
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return folder.hasPrefix(home) ? "~" + folder.dropFirst(home.count) : folder
    }

    private static let dayFormat: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "M월 d일 HH:mm"
        return formatter
    }()

    private func time(_ date: Date) -> String { Self.timeFormat.string(from: date) }
}
