import AppKit

/// 사용자가 고른 사진 폴더. 폴더 기억·인덱싱·반복 방지·제외 목록·다음 사진 미리 준비를 맡는다.
/// 인덱싱과 썸네일은 배경에서 하고, 상태는 메인 스레드에서만 바꾼다.
final class PhotoLibrary {
    enum Status: Equatable {
        case off
        case scanning
        case ready(count: Int)
        case empty
        /// 폴더가 사라졌거나 읽을 권한이 없다. 다시 골라야 한다.
        case noAccess
    }

    static let thumbnailPixels = 480
    private static let bookmarkKey = "photoFolderBookmark"
    private static let pathKey = "photoFolderPath"
    private static let bagKey = "photoBag"
    private static let excludedKey = "photoExcluded"

    private(set) var status: Status = .off
    private(set) var folder: URL?
    private(set) var excluded: Set<String>
    /// 상태가 바뀌면 메인 스레드에서 호출된다.
    var onChange: (() -> Void)?

    private var photos: [String] = []
    private var bag: ShuffleBag<String>
    private var ready: (path: String, image: CGImage)?
    private var preparing = false
    private var generation = 0
    private let queue = DispatchQueue(label: "ufocow.photos", qos: .utility)
    private let defaults = UserDefaults.standard

    init() {
        excluded = Set(defaults.stringArray(forKey: Self.excludedKey) ?? [])
        bag = defaults.data(forKey: Self.bagKey)
            .flatMap { try? JSONDecoder().decode(ShuffleBag<String>.self, from: $0) } ?? ShuffleBag()
    }

    var hasReadyPhoto: Bool { ready != nil }

    /// 다시 골라야 할 때도 이전 폴더 이름을 보여 준다.
    var folderName: String? {
        folder?.lastPathComponent
            ?? defaults.string(forKey: Self.pathKey).map { URL(fileURLWithPath: $0).lastPathComponent }
    }

    // MARK: 폴더

    /// 앱 시작 시 저장한 폴더를 다시 연다. 실패하면 재선택 안내 상태가 된다.
    func restore() {
        guard let data = defaults.data(forKey: Self.bookmarkKey) else { return }
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI],
                                 relativeTo: nil, bookmarkDataIsStale: &stale) else {
            setStatus(.noAccess)
            return
        }
        if stale { remember(url) }
        folder = url
        rescan()
    }

    func choose(_ url: URL) {
        remember(url)
        folder = url
        bag = ShuffleBag()
        saveBag()
        rescan()
    }

    func clear() {
        generation += 1
        defaults.removeObject(forKey: Self.bookmarkKey)
        defaults.removeObject(forKey: Self.pathKey)
        folder = nil
        photos = []
        ready = nil
        preparing = false
        setStatus(.off)
    }

    /// 폴더를 다시 읽는다. 절전에서 돌아왔을 때나 사진이 사라졌을 때 쓴다.
    func rescan() {
        guard let folder else { return }
        generation += 1
        let current = generation
        ready = nil
        preparing = false
        setStatus(.scanning)
        queue.async { [weak self] in
            let result = PhotoScan.scan(folder: folder)
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                switch result {
                case .unreadable:
                    self.photos = []
                    self.setStatus(.noAccess)
                case .photos(let urls):
                    self.photos = urls.map(\.path)
                    self.status = .scanning
                    self.updateCountStatus()
                    self.prepareNext()
                }
            }
        }
    }

    // MARK: 배달

    /// 미리 준비한 사진을 꺼내고 다음 사진을 준비한다.
    func take() -> (path: String, image: CGImage)? {
        guard let photo = ready else { return nil }
        ready = nil
        prepareNext()
        return photo
    }

    /// 다시 안 보기. 앱 내부 제외 목록에만 넣고 원본은 건드리지 않는다.
    func exclude(_ path: String) {
        excluded.insert(path)
        defaults.set(Array(excluded), forKey: Self.excludedKey)
        if ready?.path == path {
            ready = nil
            prepareNext()
        }
        updateCountStatus()
    }

    func resetExclusions() {
        excluded = []
        defaults.removeObject(forKey: Self.excludedKey)
        updateCountStatus()
        prepareNext()
    }

    /// 최근 기록의 사진을 다시 볼 때. 파일이 없거나 읽을 수 없으면 nil.
    func thumbnail(for path: String, completion: @escaping (CGImage?) -> Void) {
        queue.async {
            let image = PhotoScan.thumbnail(of: URL(fileURLWithPath: path), maxPixel: Self.thumbnailPixels)
            DispatchQueue.main.async { completion(image) }
        }
    }

    // MARK: 내부

    /// 반복 방지 가방에서 하나 골라 배경에서 썸네일을 만든다. 읽지 못하는 파일은 이번 실행에서 빼고 다시 고른다.
    private func prepareNext(attempts: Int = 5) {
        guard ready == nil, !preparing, attempts > 0, folder != nil,
              let path = bag.draw(from: photos, excluding: excluded, pick: { Int.random(in: 0..<$0) }) else { return }
        saveBag()
        preparing = true
        let current = generation
        queue.async { [weak self] in
            let image = PhotoScan.thumbnail(of: URL(fileURLWithPath: path), maxPixel: Self.thumbnailPixels)
            DispatchQueue.main.async {
                guard let self, self.generation == current else { return }
                self.preparing = false
                if let image {
                    self.ready = (path, image)
                    self.onChange?()
                } else {
                    self.photos.removeAll { $0 == path }
                    self.updateCountStatus()
                    self.prepareNext(attempts: attempts - 1)
                }
            }
        }
    }

    private var availableCount: Int { photos.filter { !excluded.contains($0) }.count }

    private func updateCountStatus() {
        guard folder != nil, status != .noAccess else { return }
        setStatus(availableCount > 0 ? .ready(count: availableCount) : .empty)
    }

    private func remember(_ url: URL) {
        if let data = try? url.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil) {
            defaults.set(data, forKey: Self.bookmarkKey)
        }
        defaults.set(url.path, forKey: Self.pathKey)
    }

    private func saveBag() {
        if let data = try? JSONEncoder().encode(bag) { defaults.set(data, forKey: Self.bagKey) }
    }

    private func setStatus(_ next: Status) {
        status = next
        onChange?()
    }
}
